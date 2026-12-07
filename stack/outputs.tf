# URL pública del target: la usaremos para hacerle curl y, más adelante,
# para que la alerta de 5xx apunte a este servicio.
output "target_url" {
  description = "URL del servicio Cloud Run target."
  value       = google_cloud_run_v2_service.target.uri
}

output "alerts_topic" {
  description = "Topic de Pub/Sub donde Monitoring publica las alertas (input del agente)."
  value       = google_pubsub_topic.alerts.id
}

output "dlq_subscription" {
  description = "Suscripción PULL donde se retienen los incidentes 'veneno' (dead-letter) para inspección manual."
  value       = google_pubsub_subscription.alerts_dlq.name
}
