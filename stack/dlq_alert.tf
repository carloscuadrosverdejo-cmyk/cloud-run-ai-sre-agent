# ─────────────────────────────────────────────────────────────────────────
# OBSERVABILIDAD (O4) — alerta de la COLA MUERTA (DLQ).
#
# Si el agente falla con un incidente tras agotar los reintentos (5), Pub/Sub
# manda ese mensaje "veneno" a la DLQ (ver stack/agent.tf). Un mensaje ahí
# significa que la AUTO-CURACIÓN FALLÓ y un humano debe mirar. Esta alerta avisa.
#
# Diseño clave: NO usa el canal Pub/Sub (ese despierta al agente, que YA falló ->
# sería circular). Avisa a un HUMANO por email si se configura var.alert_email;
# si no, la política igual abre incidentes en la consola de Monitoring.
#
# No necesita IAM nuevo: el SA del CD ya tiene monitoring.editor (crea la política
# y el canal).
# ─────────────────────────────────────────────────────────────────────────

# Canal de email para avisar a un humano. OPCIONAL: solo se crea si hay email.
# Vacío por defecto para que el CD no necesite un input nuevo.
resource "google_monitoring_notification_channel" "human_email" {
  count        = var.alert_email == "" ? 0 : 1
  display_name = "AI-SRE humano (email)"
  type         = "email"
  labels = {
    email_address = var.alert_email
  }
}

# Alerta: hay mensajes esperando en la DLQ (num_undelivered_messages > 0).
# Nada consume esa suscripción (es para inspección humana, 7 días de retención),
# así que cualquier mensaje ahí permanece y dispara la alerta.
resource "google_monitoring_alert_policy" "dlq_backlog" {
  display_name = "DLQ: incidente 'veneno' sin procesar"
  combiner     = "OR"

  conditions {
    display_name = "Mensajes en la cola muerta > 0"

    condition_threshold {
      # Métrica de Pub/Sub: nº de mensajes sin entregar, SOLO en la suscripción DLQ.
      filter = "metric.type = \"pubsub.googleapis.com/subscription/num_undelivered_messages\" AND resource.type = \"pubsub_subscription\" AND resource.labels.subscription_id = \"${google_pubsub_subscription.alerts_dlq.name}\""

      comparison      = "COMPARISON_GT"
      threshold_value = 0    # cualquier mensaje en la DLQ es ya un problema serio.
      duration        = "0s" # sin periodo sostenido: avisar en cuanto aparezca uno.

      aggregations {
        alignment_period   = "60s"
        per_series_aligner = "ALIGN_MAX" # el máximo de mensajes en la ventana.
      }

      trigger {
        count = 1
      }
    }
  }

  # Lista de 0 o 1 canal: si no hay email, la política no empuja a ningún sitio
  # (pero igual registra el incidente en la consola de Monitoring).
  notification_channels = google_monitoring_notification_channel.human_email[*].id

  alert_strategy {
    auto_close = "1800s" # cierra solo tras 30 min sin mensajes en la DLQ.
  }
}
