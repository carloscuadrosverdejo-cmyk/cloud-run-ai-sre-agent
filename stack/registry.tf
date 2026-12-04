# Artifact Registry: el "almacén de imágenes" Docker del pilar.
# Las imágenes (target, y luego el agente) se guardan aquí y Cloud Run las
# despliega desde aquí.
resource "google_artifact_registry_repository" "images" {
  location      = var.region
  repository_id = "aisre"
  format        = "DOCKER"
  description   = "Imágenes del pilar AI-SRE"
}
