terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0"
    }
  }

  # Backend remoto en GCS. El bucket se crea en scripts/bootstrap.ps1
  # ANTES del primer `terraform init`.
  backend "gcs" {
    bucket = "rutaclara-514519-tfstate"
    prefix = "cloud-run-ai-sre-agent"
  }
}
