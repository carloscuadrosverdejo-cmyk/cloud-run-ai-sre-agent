# ─────────────────────────────────────────────────────────────────────────
# EL AGENTE — servicio Cloud Run privado, suscrito al topic por PUSH.
#
# Cadena de autenticación del push (OIDC):
#   Pub/Sub  --(token OIDC como 'pubsub_invoker')-->  agente (Cloud Run privado)
#   - El agente NO es público: solo quien tenga run.invoker puede llamarlo.
#   - Pub/Sub se autentica como la SA 'pubsub_invoker', que SÍ tiene run.invoker.
#   - Para que Pub/Sub pueda firmar ese token como esa SA, el service agent de
#     Pub/Sub necesita serviceAccountTokenCreator sobre ella.
# ─────────────────────────────────────────────────────────────────────────

# SA con la que CORRE el agente (la "segunda SA"). Distinta de la del CI.
# Aquí le colgaremos (en incrementos siguientes) los permisos para mover
# tráfico, leer logs, llamar a Gemini y escribir en Firestore.
resource "google_service_account" "agent_runtime" {
  account_id   = "aisre-agent"
  display_name = "AI-SRE agent runtime"
}

# SA que USA Pub/Sub para autenticarse al invocar el agente (identidad del push).
resource "google_service_account" "pubsub_invoker" {
  account_id   = "aisre-pubsub-invoker"
  display_name = "AI-SRE Pub/Sub push invoker"
}

# El servicio del agente. PRIVADO (sin allUsers): solo Pub/Sub lo invoca.
resource "google_cloud_run_v2_service" "agent" {
  name                = "agent"
  location            = var.region
  deletion_protection = false
  ingress             = "INGRESS_TRAFFIC_ALL" # el push llega por URL pública; el control es por IAM.

  template {
    service_account = google_service_account.agent_runtime.email

    scaling {
      min_instance_count = 0 # scale-to-zero: $0 hasta que llega una alerta.
      max_instance_count = 2
    }

    containers {
      image = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}/agent:${var.agent_image_tag}"

      ports {
        container_port = 8080
      }

      env {
        name  = "PROJECT_ID"
        value = var.project_id
      }
      env {
        name  = "REGION"
        value = var.region
      }

      # Gemini (el diagnóstico) NO vive en var.region. A dic-2026 los Gemini 3 solo
      # se sirven desde la ubicación "global"; los 2.0 se retiraron en jun-2026.
      env {
        name  = "GEMINI_LOCATION"
        value = "global"
      }
      env {
        name  = "GEMINI_MODEL"
        value = var.gemini_model
      }

      resources {
        limits   = { cpu = "1", memory = "512Mi" }
        cpu_idle = true
      }
    }
  }

  # La imagen la despliega el pipeline de app; Terraform no la revierte.
  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }
}

# Solo 'pubsub_invoker' puede invocar al agente (NO es público).
resource "google_cloud_run_v2_service_iam_member" "agent_invoker" {
  name     = google_cloud_run_v2_service.agent.name
  location = var.region
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.pubsub_invoker.email}"
}

# El service agent de Pub/Sub puede firmar tokens OIDC como 'pubsub_invoker'.
resource "google_service_account_iam_member" "pubsub_token_creator" {
  service_account_id = google_service_account.pubsub_invoker.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = "serviceAccount:service-${data.google_project.this.number}@gcp-sa-pubsub.iam.gserviceaccount.com"
}

# Suscripción PUSH: Pub/Sub empuja cada alerta al agente, con token OIDC.
resource "google_pubsub_subscription" "agent" {
  name  = "aisre-agent-push"
  topic = google_pubsub_topic.alerts.id

  ack_deadline_seconds = 60

  push_config {
    push_endpoint = google_cloud_run_v2_service.agent.uri

    oidc_token {
      service_account_email = google_service_account.pubsub_invoker.email
      # audience por defecto = push_endpoint; Cloud Run valida que coincida.
    }
  }

  depends_on = [google_cloud_run_v2_service_iam_member.agent_invoker]
}

# ── Permisos de la SA runtime del agente (sus "manos") ───────────────────
# Gestionar servicios Cloud Run (listar revisiones, mover tráfico).
# NOTA: run.admin a nivel proyecto es amplio; en prod se acotaría a run.developer
# o a un rol custom con solo run.services.get/update + run.revisions.list.
resource "google_project_iam_member" "agent_run_admin" {
  project = var.project_id
  role    = "roles/run.admin"
  member  = "serviceAccount:${google_service_account.agent_runtime.email}"
}

# update_service exige actAs sobre la SA con la que corre el target (la default
# de Compute, ya que al target no le pusimos SA propia).
resource "google_service_account_iam_member" "agent_actas_target_runtime" {
  service_account_id = "projects/${var.project_id}/serviceAccounts/${data.google_project.this.number}-compute@developer.gserviceaccount.com"
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.agent_runtime.email}"
}

# update_service (enviando el servicio completo) RE-VALIDA que el operador pueda
# leer la imagen del contenedor -> la SA del agente necesita lectura en el repo.
# Acotado SOLO al repo 'aisre' (mínimo privilegio).
resource "google_artifact_registry_repository_iam_member" "agent_ar_reader" {
  project    = var.project_id
  location   = var.region
  repository = google_artifact_registry_repository.images.name
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:${google_service_account.agent_runtime.email}"
}

# El agente llama a Gemini (Vertex AI) para el diagnóstico -> aiplatform.user.
resource "google_project_iam_member" "agent_aiplatform_user" {
  project = var.project_id
  role    = "roles/aiplatform.user"
  member  = "serviceAccount:${google_service_account.agent_runtime.email}"
}
