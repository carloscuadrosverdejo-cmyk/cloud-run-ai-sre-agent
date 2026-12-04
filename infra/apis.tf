# Habilita todas las APIs necesarias de forma idempotente.
# PROYECTO COMPARTIDO: deletion_policy = "ABANDON" para que un
# `terraform destroy` NO desactive estas APIs (otras cargas del
# proyecto podrían depender de ellas).
resource "google_project_service" "services" {
  for_each = toset(var.gcp_services)

  service         = each.value
  deletion_policy = "ABANDON"
}
