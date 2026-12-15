# Servicio Cloud Run "target" — el PACIENTE del pilar.
# Un deploy puede dejarlo sirviendo 5xx; el agente lo curará con rollback.

locals {
  # Construimos la referencia a la imagen desde el repo que creamos en registry.tf.
  # Al referenciar el recurso, Terraform sabe que el registry debe existir ANTES
  # que el servicio (dependencia implícita, sin depends_on manual).
  target_image = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}/target:${var.target_image_tag}"
}

resource "google_cloud_run_v2_service" "target" {
  name     = "target"
  location = var.region

  # Permite 'terraform destroy' sin bloqueo (es un pilar de pruebas).
  deletion_protection = false

  # Tráfico entrante desde Internet (servicio público; sin datos sensibles).
  ingress = "INGRESS_TRAFFIC_ALL"

  # ── Separación de planos ──────────────────────────────────────────────
  # La IMAGEN y las ENV las despliega el pipeline de app (gcloud run deploy);
  # el TRÁFICO lo mueve el AGENTE al remediar. Terraform NO gestiona esos
  # campos -> no los revierte en el siguiente apply. Terraform se queda con
  # el "cascarón" (que el servicio exista, scaling, IAM, ingress) + la
  # observabilidad. Sin esto, un apply desharía un deploy o un rollback.
  lifecycle {
    ignore_changes = [
      template[0].containers[0].image,
      template[0].containers[0].env,
      traffic,
    ]
  }

  template {
    scaling {
      min_instance_count = 0 # scale-to-zero: $0 cuando nadie lo usa.
      max_instance_count = 2
    }

    containers {
      image = local.target_image

      ports {
        container_port = 8080 # coincide con el ENV PORT del Dockerfile.
      }

      # Variables que controlan el comportamiento (ver target/main.py).
      env {
        name  = "APP_VERSION"
        value = "v1"
      }
      env {
        name  = "FAIL"
        value = "false" # v1 es la revisión SANA.
      }

      resources {
        limits = {
          cpu    = "1"
          memory = "256Mi"
        }
        # CPU solo asignada durante la request -> más barato con scale-to-zero.
        cpu_idle = true
      }
    }
  }
}

# EXPOSICION (riesgo aceptado en el piloto, S3): el target es PUBLICO (allUsers +
# run.invoker, con ingress ALL) para poder hacerle curl y generar tráfico/errores
# en la demo. Es un servicio de PEGA, sin datos ni usuarios reales. En produccion
# se endureceria: exigir autenticacion o limitar ingress (p. ej. solo interno/LB).
# NOTA: esta exposicion publica es tambien la SUPERFICIE por donde un atacante
# puede inyectar texto en los logs (de ahi el guardrail S1 en agent/main.py).
resource "google_cloud_run_v2_service_iam_member" "target_public" {
  name     = google_cloud_run_v2_service.target.name
  location = var.region
  role     = "roles/run.invoker"
  member   = "allUsers"
}
