# ─────────────────────────────────────────────────────────────────────────
# OBSERVABILIDAD (O5a) — DASHBOARD (panel único).
#
# Junta en una sola pantalla las señales de los DOS circuitos:
#   · Circuito 1 (disparador): 5xx del target -> es lo que despierta al agente.
#   · Circuito 2 (auto-observación): qué hace el agente -> desenlaces, latencia,
#     tokens (coste) y la cola muerta.
#
# Nada nuevo se mide aquí: el dashboard solo DIBUJA las métricas que ya existen
# (log-based de O2b + métricas nativas de Pub/Sub y Cloud Run). Los OBJETIVOS
# (SLO: líneas de meta sobre estos SLIs) llegan en O5b.
#
# Sin IAM nuevo: el SA del CD ya tiene monitoring.editor (crea dashboards).
# OJO: el contenido de dashboard_json NO lo valida 'terraform validate' (es un
# string); su esquema solo se comprueba al aplicar en el CD.
# ─────────────────────────────────────────────────────────────────────────

resource "google_monitoring_dashboard" "agent" {
  dashboard_json = jsonencode({
    displayName = "AI-SRE Agent — Observabilidad"
    mosaicLayout = {
      columns = 12
      tiles = [
        # Cabecera explicativa.
        {
          xPos = 0, yPos = 0, width = 12, height = 1
          widget = {
            title = "AI-SRE Agent"
            text = {
              content = "**Circuito 1 (disparador):** 5xx del target. · **Circuito 2 (agente):** desenlaces, latencia del ciclo, tokens (coste) y cola muerta (DLQ)."
              format  = "MARKDOWN"
            }
          }
        },

        # Circuito 1 — 5xx del target (lo que dispara la alerta y despierta al agente).
        {
          xPos = 0, yPos = 1, width = 6, height = 4
          widget = {
            title = "Circuito 1 · 5xx del target (disparador)"
            xyChart = {
              dataSets = [{
                plotType       = "LINE"
                legendTemplate = "5xx/s"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"run.googleapis.com/request_count\" resource.type=\"cloud_run_revision\" resource.label.\"service_name\"=\"${google_cloud_run_v2_service.target.name}\" metric.label.\"response_code_class\"=\"5xx\""
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = "ALIGN_RATE"
                      crossSeriesReducer = "REDUCE_SUM"
                    }
                  }
                }
              }]
              yAxis = { label = "req/s", scale = "LINEAR" }
            }
          }
        },

        # Circuito 2 — desenlaces por estado (remediated vs escalated) = SLI fiabilidad.
        {
          xPos = 6, yPos = 1, width = 6, height = 4
          widget = {
            title = "Circuito 2 · Desenlaces por estado"
            xyChart = {
              dataSets = [{
                plotType       = "STACKED_BAR"
                legendTemplate = "$${metric.labels.status}"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"logging.googleapis.com/user/aisre/agent/incident_outcomes\" resource.type=\"cloud_run_revision\""
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = "ALIGN_DELTA"
                      crossSeriesReducer = "REDUCE_SUM"
                      groupByFields      = ["metric.label.\"status\""]
                    }
                  }
                }
              }]
              yAxis = { label = "incidentes", scale = "LINEAR" }
            }
          }
        },

        # Circuito 2 — latencia del ciclo (p95) = SLI latencia.
        {
          xPos = 0, yPos = 5, width = 6, height = 4
          widget = {
            title = "Circuito 2 · Latencia del ciclo (p95, ms)"
            xyChart = {
              dataSets = [{
                plotType       = "LINE"
                legendTemplate = "p95"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"logging.googleapis.com/user/aisre/agent/cycle_latency_ms\" resource.type=\"cloud_run_revision\""
                    aggregation = {
                      alignmentPeriod  = "300s"
                      perSeriesAligner = "ALIGN_PERCENTILE_95"
                    }
                  }
                }
              }]
              yAxis = { label = "ms", scale = "LINEAR" }
            }
          }
        },

        # Circuito 2 — tokens por diagnóstico (p50 y p95) = indicador de COSTE.
        {
          xPos = 6, yPos = 5, width = 6, height = 4
          widget = {
            title = "Circuito 2 · Tokens por diagnóstico (coste)"
            xyChart = {
              dataSets = [
                {
                  plotType       = "LINE"
                  legendTemplate = "p50"
                  timeSeriesQuery = {
                    timeSeriesFilter = {
                      filter = "metric.type=\"logging.googleapis.com/user/aisre/agent/diagnose_tokens\" resource.type=\"cloud_run_revision\""
                      aggregation = {
                        alignmentPeriod  = "300s"
                        perSeriesAligner = "ALIGN_PERCENTILE_50"
                      }
                    }
                  }
                },
                {
                  plotType       = "LINE"
                  legendTemplate = "p95"
                  timeSeriesQuery = {
                    timeSeriesFilter = {
                      filter = "metric.type=\"logging.googleapis.com/user/aisre/agent/diagnose_tokens\" resource.type=\"cloud_run_revision\""
                      aggregation = {
                        alignmentPeriod  = "300s"
                        perSeriesAligner = "ALIGN_PERCENTILE_95"
                      }
                    }
                  }
                }
              ]
              yAxis = { label = "tokens", scale = "LINEAR" }
            }
          }
        },

        # Circuito 2 — mensajes en la cola muerta (lo que vigila O4).
        {
          xPos = 0, yPos = 9, width = 6, height = 4
          widget = {
            title = "Circuito 2 · Cola muerta (DLQ)"
            xyChart = {
              dataSets = [{
                plotType       = "LINE"
                legendTemplate = "sin procesar"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"pubsub.googleapis.com/subscription/num_undelivered_messages\" resource.type=\"pubsub_subscription\" resource.label.\"subscription_id\"=\"${google_pubsub_subscription.alerts_dlq.name}\""
                    aggregation = {
                      alignmentPeriod  = "300s"
                      perSeriesAligner = "ALIGN_MAX"
                    }
                  }
                }
              }]
              yAxis = { label = "mensajes", scale = "LINEAR" }
            }
          }
        }
      ]
    }
  })
}
