# ─────────────────────────────────────────────────────────────────────────
# PRIVILEGIOS DEL AGENTE — concedidos aquí, en el bootstrap (humano), NO en stack/.
#
# Motivo: conceder IAM a nivel de proyecto exige projectIamAdmin. Si estos grants
# vivieran en stack/, la SA del CI necesitaría ese rol para aplicarlos y podría
# escalar privilegios. Manteniéndolos en el bootstrap, el pipeline nunca toca IAM
# de proyecto. [Opción A del CD: el pipeline gestiona recursos; los privilegios
# los conceden humanos.]
#
# Se conceden al EMAIL determinista de la SA del agente, que se CREA en stack/.
# google_project_iam_member no exige que el miembro exista todavía: el binding
# queda escrito y surte efecto en cuanto stack/ crea esa SA.
# ─────────────────────────────────────────────────────────────────────────
locals {
  agent_sa = "serviceAccount:aisre-agent@${var.project_id}.iam.gserviceaccount.com"

  # Roles de PROYECTO del agente (minimo privilegio). El poder de REMEDIAR ya NO es
  # run.admin, sino un rol CUSTOM con los 4 permisos exactos (ver abajo, S3):
  #   aiplatform.user -> llamar a Gemini en Vertex (diagnóstico)
  #   datastore.user  -> leer/escribir incidentes en Firestore (memoria)
  #   logging.viewer  -> LEER logs de una revisión (herramienta get_recent_logs del
  #                      diagnóstico). SOLO LECTURA: ni escribe ni configura logs.
  #                      Mínimo privilegio: logging.viewer, NO logging.admin.
  #   cloudtrace.agent-> EXPORTAR spans/trazas a Cloud Trace (O3). Solo escribe
  #                      trazas (cloudtrace.traces.patch); no las lee ni configura.
  agent_project_roles = [
    "roles/aiplatform.user",
    "roles/datastore.user",
    "roles/logging.viewer",
    "roles/cloudtrace.agent",
  ]
}

# Rol PERSONALIZADO para REMEDIAR: exactamente los permisos que usa el codigo, en
# lugar de roles/run.admin (minimo privilegio, S3). Mapeo a agent/main.py:
#   run.revisions.list  -> list_revisions()            (QUE revision esta rota)
#   run.services.get    -> get_service()   en rollback_traffic()
#   run.services.update -> update_service() mover el trafico (el rollback en si)
#   run.operations.get  -> esperar a que la operacion de update termine (.result())
# Si en produccion hiciera falta otra accion, se anade AQUI el permiso justo.
resource "google_project_iam_custom_role" "agent_remediator" {
  role_id     = "aisreAgentRemediator"
  title       = "AI-SRE Agent Remediator"
  description = "Permisos minimos del agente para remediar el target (reemplaza run.admin)."
  permissions = [
    "run.operations.get",
    "run.revisions.list",
    "run.services.get",
    "run.services.update",
  ]
}

resource "google_project_iam_member" "agent_remediator" {
  project = var.project_id
  role    = google_project_iam_custom_role.agent_remediator.id
  member  = local.agent_sa
}

resource "google_project_iam_member" "agent_runtime" {
  for_each = toset(local.agent_project_roles)
  project  = var.project_id
  role     = each.value
  member   = local.agent_sa
}
