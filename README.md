# cloud-run-ai-sre-agent

Agente **AI-SRE** serverless y *event-driven* sobre GCP. Detecta un servicio de Cloud Run que falla, lo **diagnostica con Gemini (Vertex AI)**, aplica una remediación **gobernada por política** (rollback de tráfico a la última revisión sana), verifica la recuperación y deja traza de cada run.

> **Modelo de seguridad:** el LLM solo *explica*; **todas las acciones salen de una allowlist estática de políticas**. Un diagnóstico erróneo nunca puede provocar una acción destructiva. Pensado para laboratorio / pilar, no para producción crítica.

## Arquitectura

```
[deploy revisión mala] → Cloud Run (target) → 5xx
        │
   Cloud Monitoring (alert policy + SLO)
        │  notification channel = Pub/Sub
        ▼
   Pub/Sub topic ──push (Eventarc)──► Cloud Run (AGENTE, scale-to-zero)
                                            │
      detect → diagnose (Gemini) → policy (allowlist + guardrails)
             → remediate (rollback tráfico) → verify → state + trace + email
```

- **Local (dev):** Terraform corre con tus credenciales (ADC).
- **CI (GitHub Actions):** Workload Identity Federation (tokens efímeros, sin claves).

## Roadmap por fases

| Fase | Entregable |
|---|---|
| **0 · Bootstrap** | APIs habilitadas, bucket de state TF, WIF, esqueleto del repo |
| 1 · Target + observabilidad | Servicio Cloud Run demo + alert policy + SLO + dashboard |
| 2 · Pipeline de eventos | Alerta → Pub/Sub → agente (recibe el incidente) |
| 3 · Núcleo del agente | detect + policy + guardrails + remediate + verify (determinista) |
| 4 · Diagnóstico Gemini | Vertex AI Gemini Flash (advisory, JSON) |
| 5 · Evals + CI | Golden set + scoring + regresión de prompts en CI |
| 6 · SRE polish + docs | SLOs del agente, dashboard, docs, teardown |

## Stack

Python 3.12 · Terraform · Cloud Run · Vertex AI (Gemini Flash) · Firestore · Pub/Sub + Eventarc · Cloud Monitoring/Logging/Trace · Secret Manager · GitHub Actions + Workload Identity Federation.

## Coste estimado

~**$1–5/mes** (todo scale-to-zero y dentro de free tiers; el mayor variable son los tokens de Vertex, céntimos por diagnóstico).

## Estado actual

**Fase 0 — Bootstrap.** Ver [`infra/`](infra/) y [`scripts/bootstrap.ps1`](scripts/bootstrap.ps1).
