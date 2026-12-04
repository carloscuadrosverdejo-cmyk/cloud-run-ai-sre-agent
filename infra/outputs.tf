output "project_id" {
  value       = var.project_id
  description = "Proyecto GCP del pilar."
}

output "region" {
  value       = var.region
  description = "Región por defecto."
}

output "enabled_services" {
  value       = sort([for s in google_project_service.services : s.service])
  description = "APIs habilitadas por Terraform."
}

# Estos dos valores los necesitará el workflow de GitHub Actions para
# autenticarse contra GCP vía WIF (sin claves).
output "ci_service_account_email" {
  value       = google_service_account.ci_deployer.email
  description = "Email de la SA que el CI impersona."
}

output "workload_identity_provider" {
  value       = google_iam_workload_identity_pool_provider.github.name
  description = "Nombre del provider WIF (para google-github-actions/auth)."
}
