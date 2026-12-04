variable "project_id" {
  type        = string
  description = "ID del proyecto GCP donde vive el pilar."
}

variable "region" {
  type        = string
  description = "Región por defecto (free-tier friendly)."
  default     = "us-central1"
}

variable "github_owner" {
  type        = string
  description = "Usuario u organización de GitHub dueña del repo."
  default     = "carloscuadrosverdejo-cmyk"
}

variable "github_repo" {
  type        = string
  description = "Nombre del repositorio de GitHub (para la condición de WIF)."
  default     = "cloud-run-ai-sre-agent"
}

variable "github_owner_id" {
  type        = string
  description = "ID numérico INMUTABLE del dueño en GitHub (evita reuso de nombre). `gh api user --jq .id`"
  default     = "364117703"
}

variable "gcp_services" {
  type        = list(string)
  description = "APIs de GCP que el pilar necesita habilitadas."
  default = [
    "cloudresourcemanager.googleapis.com",
    "serviceusage.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "sts.googleapis.com",
    "run.googleapis.com",
    "cloudbuild.googleapis.com",
    "artifactregistry.googleapis.com",
    "aiplatform.googleapis.com",
    "firestore.googleapis.com",
    "pubsub.googleapis.com",
    "eventarc.googleapis.com",
    "monitoring.googleapis.com",
    "logging.googleapis.com",
    "cloudtrace.googleapis.com",
    "secretmanager.googleapis.com",
    "storage.googleapis.com",
  ]
}
