# ─────────────────────────────────────────────────────────────────────────
# OBSERVABILIDAD (O5b) — SLOs (objetivos explícitos).
#
# Cierra la cadena MÉTRICA -> SLI -> SLO:
#   · MÉTRICA: cualquier número (las log-based de O2b).
#   · SLI (Service Level Indicator): la métrica ELEGIDA como señal de salud,
#     normalmente un ratio buenos/total.
#   · SLO (Service Level Objective): el OBJETIVO sobre ese SLI (p. ej. 90%),
#     medido en una ventana de tiempo. Lo que sobra del objetivo es el
#     "error budget": cuánto te puedes permitir fallar antes de incumplir.
#
# No medimos nada nuevo: estos SLOs se construyen sobre las métricas que ya
# existen. Los tokens (coste) NO son un SLO: son indicador económico, no de
# fiabilidad (no toda métrica es un SLI).
#
# Sin IAM nuevo: el SA del CD ya tiene monitoring.editor (crea servicios y SLOs).
# ─────────────────────────────────────────────────────────────────────────

# El "servicio" bajo el que cuelgan los SLOs. Un servicio custom (no atado a un
# recurso concreto) nos deja agrupar los SLOs del agente en un sitio.
resource "google_monitoring_custom_service" "agent" {
  service_id   = "aisre-agent"
  display_name = "AI-SRE Agent"
}

# SLO 1 · FIABILIDAD — 90% de incidentes remediados en ventana móvil de 7 días.
# SLI = ratio: buenos (status=remediated) / total (remediated + escalated).
resource "google_monitoring_slo" "remediation_success" {
  service      = google_monitoring_custom_service.agent.service_id
  slo_id       = "remediation-success"
  display_name = "Fiabilidad: 90% de incidentes remediados (7d)"

  goal                = 0.9
  rolling_period_days = 7

  request_based_sli {
    good_total_ratio {
      # Denominador: todos los desenlaces.
      total_service_filter = "metric.type=\"logging.googleapis.com/user/aisre/agent/incident_outcomes\" resource.type=\"cloud_run_revision\""
      # Numerador: solo los remediados con éxito.
      good_service_filter = "metric.type=\"logging.googleapis.com/user/aisre/agent/incident_outcomes\" resource.type=\"cloud_run_revision\" metric.label.\"status\"=\"remediated\""
    }
  }
}

# SLO 2 · LATENCIA — 95% de los ciclos de cura por debajo de 60s, ventana 7 días.
# SLI = "corte" sobre la distribución: se cuentan como buenos los valores dentro
# del rango [0, 60000] ms.
resource "google_monitoring_slo" "cycle_latency" {
  service      = google_monitoring_custom_service.agent.service_id
  slo_id       = "cycle-latency-60s"
  display_name = "Latencia: 95% de ciclos < 60s (7d)"

  goal                = 0.95
  rolling_period_days = 7

  request_based_sli {
    distribution_cut {
      distribution_filter = "metric.type=\"logging.googleapis.com/user/aisre/agent/cycle_latency_ms\" resource.type=\"cloud_run_revision\""
      range {
        min = 0
        max = 60000
      }
    }
  }
}
