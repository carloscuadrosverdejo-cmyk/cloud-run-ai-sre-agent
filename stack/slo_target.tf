# ─────────────────────────────────────────────────────────────────────────
# OBSERVABILIDAD (O5c) — SLO de DISPONIBILIDAD del target (el "paciente").
#
# Los SLOs de O5b miden al AGENTE (el médico: ¿se auto-cura?). Este mide al
# TARGET de cara al USUARIO: ¿cuántas peticiones se sirven sin error 5xx?
# Es el SLI de disponibilidad clásico ("los tres/cuatro nueves").
#
# Cero código: usa la métrica NATIVA de Cloud Run run.googleapis.com/request_count,
# etiquetada por response_code_class (2xx/4xx/5xx) — la misma que dispara la
# alerta del Circuito 1. Los 4xx NO cuentan como fallo (culpa del cliente); solo
# los 5xx.
#
# Conexión clave: el agente existe para PROTEGER este budget. Cada minuto que el
# target sirve 5xx lo quema; cuanto menor sea el MTTR del agente, menos se gasta.
#
# Sin IAM nuevo: el SA del CD ya tiene monitoring.editor (servicios + SLOs).
# ─────────────────────────────────────────────────────────────────────────

# Servicio de monitorización que representa al target (distinto del del agente).
resource "google_monitoring_custom_service" "target" {
  service_id   = "target"
  display_name = "Target (paciente)"
}

# SLO · DISPONIBILIDAD — 99% de peticiones sin 5xx, ventana móvil de 30 días.
# SLI = ratio: total − 5xx (buenas) / total. Usamos total + bad(=5xx), que es
# la forma natural de expresar "buenas = todas menos las que fallan".
resource "google_monitoring_slo" "target_availability" {
  service      = google_monitoring_custom_service.target.service_id
  slo_id       = "availability-no-5xx"
  display_name = "Disponibilidad: 99% de peticiones sin 5xx (30d)"

  goal                = 0.99
  rolling_period_days = 30

  request_based_sli {
    good_total_ratio {
      # Denominador: todas las peticiones al target.
      total_service_filter = "metric.type=\"run.googleapis.com/request_count\" resource.type=\"cloud_run_revision\" resource.label.\"service_name\"=\"${google_cloud_run_v2_service.target.name}\""
      # Malas: solo las respuestas de clase 5xx.
      bad_service_filter = "metric.type=\"run.googleapis.com/request_count\" resource.type=\"cloud_run_revision\" resource.label.\"service_name\"=\"${google_cloud_run_v2_service.target.name}\" metric.label.\"response_code_class\"=\"5xx\""
    }
  }
}
