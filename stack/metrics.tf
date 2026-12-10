# ─────────────────────────────────────────────────────────────────────────
# OBSERVABILIDAD (O2b) — métricas del PROPIO agente.
#
# Este es el "circuito 2": observar al agente (el "circuito 1" es la alerta de
# 5xx del target, en observability.tf). El agente emite logs JSON estructurados
# (O1) con campos como event / status / latency_ms / tokens_total (O2a). Aquí
# definimos LOG-BASED METRICS: Cloud Logging lee esos logs según entran, los que
# casan con el filtro suman a un contador/distribución, y el resultado aparece
# como métrica en Cloud Monitoring (lista para dashboard y SLO en O5).
#
# NADIE "inyecta" números extra: la métrica se DERIVA de los campos del log. Por
# eso O1 (JSON) tenía que ir primero.
#
# IAM: crear log-based metrics necesita roles/logging.configWriter en la SA del
# CD. Ese grant va en infra/ (bootstrap humano), NO aquí, para que el pipeline no
# pueda concederse permisos a sí mismo. Debe aplicarse ANTES de que el CD aplique
# este stack, o el apply falla con permiso denegado.
# ─────────────────────────────────────────────────────────────────────────

# 1) FIABILIDAD — desenlaces por estado (contador, etiquetado por 'status').
# Responde: ¿cuántos incidentes se remediaron vs escalaron? Es el numerador/
# denominador del SLI "% remediado con éxito" que fijaremos como SLO en O5.
resource "google_logging_metric" "agent_incident_outcomes" {
  name   = "aisre/agent/incident_outcomes"
  filter = "resource.type=\"cloud_run_revision\" resource.labels.service_name=\"${google_cloud_run_v2_service.agent.name}\" jsonPayload.event=\"incident_outcome\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
    unit        = "1"
    labels {
      key         = "status"
      value_type  = "STRING"
      description = "Desenlace del incidente: remediated, escalated..."
    }
  }

  # De cada log casado, extrae el valor del campo JSON hacia la etiqueta 'status'.
  label_extractors = {
    status = "EXTRACT(jsonPayload.status)"
  }
}

# 2) LATENCIA — duración del ciclo completo de cura (distribución, en ms).
# Responde: ¿cuánto tarda el agente en curar? Alimenta el SLI de latencia (p. ej.
# "p95 < 60s"). Una distribución guarda percentiles, no solo la media.
resource "google_logging_metric" "agent_cycle_latency_ms" {
  name   = "aisre/agent/cycle_latency_ms"
  filter = "resource.type=\"cloud_run_revision\" resource.labels.service_name=\"${google_cloud_run_v2_service.agent.name}\" jsonPayload.event=\"incident_outcome\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "DISTRIBUTION"
    unit        = "ms"
  }

  # El número que mide la distribución sale del campo latency_ms del log.
  value_extractor = "EXTRACT(jsonPayload.latency_ms)"

  # Buckets exponenciales: 100ms, 200, 400... hasta ~6.5M ms. Cubre de sobra el
  # ciclo real (~10-20s) con buena resolución en los valores bajos.
  bucket_options {
    exponential_buckets {
      num_finite_buckets = 16
      growth_factor      = 2
      scale              = 100
    }
  }
}

# 3) COSTE — tokens de Gemini por diagnóstico (distribución).
# Los tokens son la MATERIA PRIMA del coste (coste = tokens × precio). El € se
# calcula en el dashboard (O5) multiplicando por la tarifa; aquí medimos el dato
# real que da Gemini. Es el SLI económico (gancho FinOps).
resource "google_logging_metric" "agent_diagnose_tokens" {
  name   = "aisre/agent/diagnose_tokens"
  filter = "resource.type=\"cloud_run_revision\" resource.labels.service_name=\"${google_cloud_run_v2_service.agent.name}\" jsonPayload.event=\"diagnose_usage\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "DISTRIBUTION"
    unit        = "1"
  }

  value_extractor = "EXTRACT(jsonPayload.tokens_total)"

  bucket_options {
    exponential_buckets {
      num_finite_buckets = 16
      growth_factor      = 2
      scale              = 100
    }
  }
}
