# URL pública del target: la usaremos para hacerle curl y, más adelante,
# para que la alerta de 5xx apunte a este servicio.
output "target_url" {
  description = "URL del servicio Cloud Run target."
  value       = google_cloud_run_v2_service.target.uri
}
