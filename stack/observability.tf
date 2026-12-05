# ─────────────────────────────────────────────────────────────────────────
# OBSERVABILIDAD — el "sistema nervioso" del pilar.
#
# Detecta 5xx en el target -> dispara una alerta -> la PUBLICA en un topic de
# Pub/Sub. Ese topic es lo que, en la Fase 2, despertara al agente.
# Monitoring no conoce al agente: solo publica. Desacople event-driven.
# ─────────────────────────────────────────────────────────────────────────

# Buzon donde Monitoring deja la alerta. El agente sera suscriptor.
resource "google_pubsub_topic" "alerts" {
  # checkov:skip=CKV_GCP_83:CMEK innecesario en un pilar de pruebas. El topic ya se cifra en reposo con claves gestionadas por Google; CMEK añade coste y operación de Cloud KMS sin valor aquí. Riesgo aceptado; se revisaría para datos regulados.
  name = "aisre-alerts"
}

# Numero de proyecto: para construir el email del service agent de Monitoring.
data "google_project" "this" {}

# Canal de notificacion tipo Pub/Sub.
# IMPORTANTE: anadir el PRIMER canal Pub/Sub del proyecto es lo que hace que
# GCP CREE el service agent de Monitoring. Por eso el canal va ANTES, y el
# permiso de abajo depende de el.
resource "google_monitoring_notification_channel" "pubsub" {
  display_name = "AI-SRE Pub/Sub"
  type         = "pubsub"
  labels = {
    topic = google_pubsub_topic.alerts.id
  }
}

# Ya existe el service agent (lo creo el canal). Le damos pubsub.publisher
# SOLO en este topic (minimo privilegio). El email sigue el formato fijo de GCP.
resource "google_pubsub_topic_iam_member" "monitoring_publisher" {
  topic  = google_pubsub_topic.alerts.id
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:service-${data.google_project.this.number}@gcp-sa-monitoring-notification.iam.gserviceaccount.com"

  depends_on = [google_monitoring_notification_channel.pubsub]
}

# La politica de alerta: vigila la TASA de 5xx del servicio 'target'.
resource "google_monitoring_alert_policy" "target_5xx" {
  display_name = "target: 5xx detectados"
  combiner     = "OR"

  conditions {
    display_name = "Tasa de 5xx > 0"

    condition_threshold {
      # Filtramos la metrica de peticiones de Cloud Run, solo clase 5xx,
      # solo del servicio 'target'.
      filter = "metric.type = \"run.googleapis.com/request_count\" AND resource.type = \"cloud_run_revision\" AND resource.labels.service_name = \"target\" AND metric.labels.response_code_class = \"5xx\""

      comparison      = "COMPARISON_GT"
      threshold_value = 0    # cualquier 5xx dispara (demo; en prod -> umbral por SLO)
      duration        = "0s" # sin periodo sostenido (demo; en prod -> p.ej. 300s)

      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_RATE" # tasa de 5xx por segundo
      }

      trigger {
        count = 1
      }
    }
  }

  notification_channels = [google_monitoring_notification_channel.pubsub.id]

  alert_strategy {
    auto_close = "1800s" # cierra el incidente solo tras 30 min sin 5xx.
  }
}
