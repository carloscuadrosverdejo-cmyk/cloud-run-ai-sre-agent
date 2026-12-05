"""
Agente AI-SRE — el 'médico' del pilar.

Flujo: recibe por PUSH la alerta de Cloud Monitoring -> DIAGNOSTICA con Gemini
(solo explica) -> DECIDE con un policy gate determinista -> REMEDIA con rollback
de tráfico a la última revisión sana.

PRINCIPIO DE ORO: el LLM EXPLICA, la política ESTÁTICA actúa.
"""
import base64
import json
import logging
import os

from flask import Flask, request
from google.cloud import run_v2

logging.basicConfig(level=logging.INFO)
log = logging.getLogger("aisre-agent")

app = Flask(__name__)

PROJECT = os.environ.get("PROJECT_ID", "")
REGION = os.environ.get("REGION", "")  # región de Cloud Run (us-central1): manda revisiones/tráfico.

# OJO: Gemini NO vive donde vive Cloud Run. A dic-2026 los modelos Gemini 3 solo
# se sirven desde la ubicación "global" (los 2.0 se retiraron en jun-2026). Por eso
# la ubicación del LLM es independiente de REGION.
GEMINI_LOCATION = os.environ.get("GEMINI_LOCATION", "global")
GEMINI_MODEL = os.environ.get("GEMINI_MODEL", "gemini-3.7-flash")

_seen_incidents: set[str] = set()


@app.get("/healthz")
def healthz():
    return "ok", 200


# ── Diagnóstico con Gemini (el LLM EXPLICA; nunca decide la acción) ───────
def diagnose(incident: dict) -> str:
    # Import perezoso: si la librería/credenciales fallan, no tumba el arranque.
    from google import genai

    labels = incident.get("resource", {}).get("labels", {})
    mlabels = incident.get("metric", {}).get("labels", {})
    contexto = (
        f"servicio: {labels.get('service_name')}\n"
        f"revisión afectada: {labels.get('revision_name')}\n"
        f"código HTTP: {mlabels.get('response_code')} (clase {mlabels.get('response_code_class')})\n"
        f"valor observado: {incident.get('observed_value')} (umbral {incident.get('threshold_value')})\n"
        f"resumen: {incident.get('summary', '')}"
    )
    prompt = (
        "Eres un SRE experto. Un servicio en Google Cloud Run está sirviendo errores.\n"
        f"Datos del incidente:\n{contexto}\n\n"
        "En 2-3 frases y en español, explica la causa MÁS PROBABLE y qué debería "
        "revisar un humano. NO propongas ejecutar acciones: de la remediación se "
        "encarga una política automática."
    )
    client = genai.Client(vertexai=True, project=PROJECT, location=GEMINI_LOCATION)
    resp = client.models.generate_content(model=GEMINI_MODEL, contents=prompt)
    return (resp.text or "").strip()


# ── Control de Cloud Run (las "manos") ───────────────────────────────────
def _short(name: str) -> str:
    return name.split("/")[-1]


def list_revisions(service: str):
    client = run_v2.RevisionsClient()
    parent = f"projects/{PROJECT}/locations/{REGION}/services/{service}"
    return list(client.list_revisions(parent=parent))


def pick_last_healthy(revisions, bad_revision: str):
    candidates = []
    for r in revisions:
        if _short(r.name) == bad_revision:
            continue
        ready = any(
            c.type_ == "Ready" and c.state == run_v2.Condition.State.CONDITION_SUCCEEDED
            for c in r.conditions
        )
        if ready:
            candidates.append(r)
    candidates.sort(key=lambda r: r.create_time, reverse=True)
    return candidates[0] if candidates else None


def rollback_traffic(service: str, revision: str):
    client = run_v2.ServicesClient()
    name = f"projects/{PROJECT}/locations/{REGION}/services/{service}"
    svc = client.get_service(name=name)
    svc.traffic = [
        run_v2.TrafficTarget(
            type_=run_v2.TrafficTargetAllocationType.TRAFFIC_TARGET_ALLOCATION_TYPE_REVISION,
            revision=revision,
            percent=100,
        )
    ]
    client.update_service(service=svc).result()


# ── Policy gate (decide SI actuar, con hechos; sin LLM) ──────────────────
def decide_and_remediate(service: str, bad_revision: str):
    revisions = list_revisions(service)
    healthy = pick_last_healthy(revisions, bad_revision)
    if healthy is None:
        log.warning("POLICY: sin revisión sana para %s -> escalar a humano", service)
        return "escalate"
    healthy_name = _short(healthy.name)
    log.info("POLICY: rollback de %s -> %s (revisión sana)", bad_revision, healthy_name)
    rollback_traffic(service, healthy_name)
    log.info("REMEDIADO: 100%% del tráfico de %s a %s", service, healthy_name)
    return healthy_name


# ── Endpoint que invoca Pub/Sub (push) ───────────────────────────────────
@app.post("/")
def handle_push():
    envelope = request.get_json(silent=True)
    if not envelope or "message" not in envelope:
        log.warning("push sin 'message'")
        return "", 204

    data_b64 = envelope["message"].get("data", "")
    try:
        payload = json.loads(base64.b64decode(data_b64))
    except Exception as e:  # noqa: BLE001
        log.error("no pude decodificar: %s", e)
        return "", 204

    incident = payload.get("incident", {})
    incident_id = incident.get("incident_id", "")
    state = incident.get("state", "")
    labels = incident.get("resource", {}).get("labels", {})
    service = labels.get("service_name", "")
    revision = labels.get("revision_name", "")

    log.info("INCIDENTE id=%s state=%s service=%s revision=%s",
             incident_id, state, service, revision)

    if state != "open":
        log.info("estado '%s' != open -> no actúo", state)
        return "", 204
    if incident_id in _seen_incidents:
        log.info("incidente %s ya procesado -> idempotencia", incident_id)
        return "", 204
    _seen_incidents.add(incident_id)

    # 1) DIAGNÓSTICO (best-effort): el LLM explica. NUNCA bloquea la cura.
    try:
        explicacion = diagnose(incident)
        log.info("DIAGNOSTICO (Gemini): %s", explicacion)
    except Exception as e:  # noqa: BLE001
        log.warning("diagnóstico no disponible (seguimos igual): %s", e)

    # 2) DECIDE + 3) REMEDIA (deterministas; no dependen del LLM).
    try:
        decide_and_remediate(service, revision)
    except Exception as e:  # noqa: BLE001
        log.exception("fallo remediando %s: %s", service, e)
        _seen_incidents.discard(incident_id)
        return "", 500

    return "", 204


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "8080")))
