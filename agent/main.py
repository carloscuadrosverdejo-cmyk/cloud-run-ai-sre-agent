"""
Agente AI-SRE — el 'médico' del pilar.

Recibe por PUSH de Pub/Sub la alerta de Cloud Monitoring, identifica el
servicio enfermo, decide vía POLICY GATE (código determinista) y remedia con
rollback de tráfico a la última revisión sana.

PRINCIPIO DE ORO: el LLM EXPLICA, la política ESTÁTICA actúa.
(El diagnóstico con Gemini llega en el siguiente incremento; aquí ya actúa.)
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
REGION = os.environ.get("REGION", "")

# Dedupe en memoria (se pierde al escalar a cero). Luego -> Firestore.
_seen_incidents: set[str] = set()


@app.get("/healthz")
def healthz():
    return "ok", 200


# ── Control de Cloud Run (las "manos" del agente) ────────────────────────
def _short(name: str) -> str:
    """De 'projects/.../revisions/target-00002-pnn' saca 'target-00002-pnn'."""
    return name.split("/")[-1]


def list_revisions(service: str):
    client = run_v2.RevisionsClient()
    parent = f"projects/{PROJECT}/locations/{REGION}/services/{service}"
    return list(client.list_revisions(parent=parent))


def pick_last_healthy(revisions, bad_revision: str):
    """
    Política de selección: la revisión Ready más reciente que NO sea la mala.
    (En prod se afinaría con el histórico de tráfico 'última buena conocida'.)
    """
    candidates = []
    for r in revisions:
        if _short(r.name) == bad_revision:
            continue  # nunca volver a la que está rota
        ready = any(
            c.type_ == "Ready" and c.state == run_v2.Condition.State.CONDITION_SUCCEEDED
            for c in r.conditions
        )
        if ready:
            candidates.append(r)
    candidates.sort(key=lambda r: r.create_time, reverse=True)
    return candidates[0] if candidates else None


def rollback_traffic(service: str, revision: str):
    """Manda el 100% del tráfico a 'revision' (acción de remediación)."""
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
    client.update_service(service=svc).result()  # espera a que termine


# ── Policy gate (el "cerebro" determinista: decide SI actuar) ────────────
def decide_and_remediate(service: str, bad_revision: str):
    revisions = list_revisions(service)
    healthy = pick_last_healthy(revisions, bad_revision)

    # Guarda: si no hay revisión sana a la que volver, NO improvisamos.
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
        return "", 204  # basura: ack, no reintentar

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

    # Guardas
    if state != "open":
        log.info("estado '%s' != open -> no actúo", state)
        return "", 204
    if incident_id in _seen_incidents:
        log.info("incidente %s ya procesado -> idempotencia", incident_id)
        return "", 204
    _seen_incidents.add(incident_id)

    # Pipeline: (diagnose con Gemini llega luego) -> decide -> remediate
    try:
        decide_and_remediate(service, revision)
    except Exception as e:  # noqa: BLE001
        # Fallo transitorio (API lenta, etc.): 500 -> Pub/Sub reintenta.
        log.exception("fallo remediando %s: %s", service, e)
        _seen_incidents.discard(incident_id)  # permitir reintento real
        return "", 500

    return "", 204


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "8080")))
