# Artifact Registry: el "almacén de imágenes" Docker del pilar.
# Las imágenes (target, y luego el agente) se guardan aquí y Cloud Run las
# despliega desde aquí.
resource "google_artifact_registry_repository" "images" {
  # checkov:skip=CKV_GCP_84:CMEK innecesario en un pilar de pruebas. Las imágenes ya se cifran en reposo con claves gestionadas por Google; CMEK añade coste y operación de Cloud KMS sin valor aquí. Riesgo aceptado; se revisaría para datos regulados.
  location      = var.region
  repository_id = "aisre"
  format        = "DOCKER"
  description   = "Imágenes del pilar AI-SRE"
}
