# ─────────────────────────────────────────────────────────────────────────
# Roles de la SA del CI (aisre-ci-deployer) para APLICAR el stack de app.
#
# SOLO roles de RECURSO. Deliberadamente SIN roles/resourcemanager.projectIamAdmin:
# el pipeline NO puede conceder IAM a nivel de proyecto, así que no puede escalar
# privilegios (ni a sí mismo ni a nadie). Los grants de IAM de proyecto del agente
# los hace este bootstrap a mano (app_grants.tf), nunca el pipeline. [Opción A]
#
# El acceso al bucket de estado del stack ya se concede en stack_state.tf.
# ─────────────────────────────────────────────────────────────────────────
locals {
  # Qué cubre cada rol:
  #   run.admin               -> servicios Cloud Run del stack + su IAM
  #   iam.serviceAccountAdmin -> crear las SAs del stack + poner IAM sobre ellas
  #   iam.serviceAccountUser  -> actAs al desplegar Cloud Run que corre COMO esas SAs
  #   pubsub.admin            -> topics, subscripciones + su IAM
  #   monitoring.editor       -> canal de notificación + alert policy
  #   logging.configWriter    -> crear/gestionar log-based metrics del stack (O2b).
  #                              Mínimo para log metrics; NO logging.admin.
  #   datastore.owner         -> crear/gestionar la base Firestore
  #   artifactregistry.admin  -> repo de imágenes + su IAM
  #   browser                 -> data.google_project (resourcemanager.projects.get)
  ci_deployer_roles = [
    "roles/run.admin",
    "roles/iam.serviceAccountAdmin",
    "roles/iam.serviceAccountUser",
    "roles/pubsub.admin",
    "roles/monitoring.editor",
    "roles/logging.configWriter",
    "roles/datastore.owner",
    "roles/artifactregistry.admin",
    "roles/browser",
  ]
}

resource "google_project_iam_member" "ci_deployer" {
  # checkov:skip=CKV_GCP_41:el CI necesita serviceAccountUser (actAs) para desplegar
  #   Cloud Run que corre COMO esas SAs. Se podria acotar a SAs concretas en prod;
  #   aqui el riesgo lo acota la condicion WIF (solo runs de main de este repo).
  # checkov:skip=CKV_GCP_49:serviceAccountAdmin es inevitable a nivel de proyecto
  #   (crear SAs nuevas no es acotable a recurso). Deliberadamente SIN projectIamAdmin,
  #   asi que el pipeline no puede concederse roles nuevos -> sin escalada.
  # checkov:skip=CKV_GCP_42:los roles *admin/owner (pubsub, datastore, artifactregistry)
  #   son los minimos para que el pipeline gestione los recursos del stack.
  for_each = toset(local.ci_deployer_roles)
  project  = var.project_id
  role     = each.value
  member   = "serviceAccount:${google_service_account.ci_deployer.email}"
}
