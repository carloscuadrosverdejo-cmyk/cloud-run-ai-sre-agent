# ─────────────────────────────────────────────────────────────────────────
# MEMORIA DEL AGENTE — Firestore (modo nativo).
#
# Dos usos: (1) idempotencia persistente (sobrevive al scale-to-zero del
# agente) y (2) registro de incidentes para auditoría. Sin coste fijo: se
# paga por operación/almacenamiento, y nuestro uso cabe de sobra en la capa
# gratuita diaria. La API (firestore.googleapis.com) ya se habilita en el
# bootstrap (infra/); aquí creamos la BASE DE DATOS y damos permiso a la SA.
# ─────────────────────────────────────────────────────────────────────────

resource "google_firestore_database" "agent_memory" {
  project     = var.project_id
  name        = "(default)" # la capa gratuita aplica a la base "(default)".
  location_id = var.region  # regional us-central1: lo más barato y alineado con el resto.
  type        = "FIRESTORE_NATIVE"

  # En un pilar la borramos sin fricción; en prod activaríamos la protección.
  deletion_policy         = "DELETE"
  delete_protection_state = "DELETE_PROTECTION_DISABLED"
}

# La SA runtime del agente lee/escribe incidentes.
# Firestore usa los roles de Datastore: datastore.user = leer y escribir datos.
resource "google_project_iam_member" "agent_datastore_user" {
  project = var.project_id
  role    = "roles/datastore.user"
  member  = "serviceAccount:${google_service_account.agent_runtime.email}"
}
