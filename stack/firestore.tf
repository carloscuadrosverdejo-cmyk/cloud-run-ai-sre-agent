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

# NOTA: el rol de proyecto datastore.user del agente se concede en el BOOTSTRAP
# (infra/app_grants.tf), no aquí — así stack/ no toca IAM de proyecto y la SA
# del CI no necesita projectIamAdmin. [Opción A del CD]
