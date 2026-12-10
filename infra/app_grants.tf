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

  # Roles de PROYECTO del agente (antes en stack/agent.tf y stack/firestore.tf):
  #   run.admin       -> mover tráfico / listar revisiones del target (remediar)
  #   aiplatform.user -> llamar a Gemini en Vertex (diagnóstico)
  #   datastore.user  -> leer/escribir incidentes en Firestore (memoria)
  #   logging.viewer  -> LEER logs de una revisión (herramienta get_recent_logs del
  #                      diagnóstico). SOLO LECTURA: ni escribe ni configura logs.
  #                      Mínimo privilegio: logging.viewer, NO logging.admin.
  #   cloudtrace.agent-> EXPORTAR spans/trazas a Cloud Trace (O3). Solo escribe
  #                      trazas (cloudtrace.traces.patch); no las lee ni configura.
  agent_project_roles = [
    "roles/run.admin",
    "roles/aiplatform.user",
    "roles/datastore.user",
    "roles/logging.viewer",
    "roles/cloudtrace.agent",
  ]
}

resource "google_project_iam_member" "agent_runtime" {
  # checkov:skip=CKV_GCP_42:run.admin es la "mano" del agente para listar revisiones
  #   y mover trafico del target (remediar). Riesgo aceptado en el piloto; en prod
  #   se acotaria a un rol custom (run.services.update + run.revisions.list).
  # checkov:skip=CKV_GCP_49:ninguno de estos roles gestiona SAs; el skip cubre el
  #   caso en que run.admin se interprete como impersonacion. Sin projectIamAdmin
  #   no hay escalada de privilegios posible desde esta SA.
  for_each = toset(local.agent_project_roles)
  project  = var.project_id
  role     = each.value
  member   = local.agent_sa
}
