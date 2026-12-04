terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 6.0"
    }
  }

  # Backend PROPIO del stack: bucket distinto al del bootstrap.
  # Este bucket lo crea el bootstrap (infra/stack_state.tf) ANTES del
  # primer `terraform init` aquí.
  backend "gcs" {
    bucket = "rutaclara-514519-tfstate-stack"
    prefix = "cloud-run-ai-sre-agent"
  }
}
