# ─────────────────────────────────────────────────────────────────────────
# State del STACK de app, SEPARADO del state del bootstrap.
#
# El state del bootstrap vive en el bucket  rutaclara-514519-tfstate
# El state del stack vivirá en este bucket  rutaclara-514519-tfstate-stack
#
# Aislamiento: abajo damos a la SA del CI acceso SOLO a este bucket. Así el
# pipeline puede leer/escribir el state del stack, pero NO puede ni asomarse
# al state del bootstrap (donde está el WIF y su propia identidad).
# ─────────────────────────────────────────────────────────────────────────

resource "google_storage_bucket" "stack_tfstate" {
  # checkov:skip=CKV_GCP_62:Bucket solo de state de Terraform (sin datos de negocio), ya privado (public_access_prevention) y versionado. La auditoria de acceso la cubre Cloud Audit Logs a nivel proyecto; el access logging de bucket exigiria un bucket de logs dedicado (coste/complejidad) con beneficio marginal. Riesgo aceptado y documentado.
  name                        = "${var.project_id}-tfstate-stack"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  versioning {
    enabled = true
  }
}

# La SA del CI puede leer/escribir objetos SOLO en el bucket del stack.
# (No le damos nada sobre rutaclara-514519-tfstate -> no toca el bootstrap.)
resource "google_storage_bucket_iam_member" "ci_stack_state" {
  bucket = google_storage_bucket.stack_tfstate.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.ci_deployer.email}"
}
