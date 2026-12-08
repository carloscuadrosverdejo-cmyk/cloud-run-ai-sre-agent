"""Tests de la logica DETERMINISTA del agente (sin nube, sin red).

Cubren las dos piezas mas propensas a bugs y que NO dependen del LLM:
  - `_probe`: traduccion de respuestas HTTP a un codigo (incluye el caso
    "no respondio" = 0, que NO debe contar como sano).
  - `verify_healthy`: la verificacion black-box post-rollback.
  - `pick_last_healthy` y el camino "escalar" del policy gate.

El LLM (diagnose) NO se testea aqui: explica, no decide. Lo critico es la
politica, y es justo lo que fijamos con estos tests.
"""
import types

from google.cloud import run_v2

import main


# ── _probe ────────────────────────────────────────────────────────────────
class _FakeResp:
    def __init__(self, status: int) -> None:
        self.status = status

    def __enter__(self):
        return self

    def __exit__(self, *_a):
        return False


def test_probe_devuelve_status_en_200(monkeypatch):
    monkeypatch.setattr(main.urllib.request, "urlopen", lambda url, timeout=3: _FakeResp(200))
    assert main._probe("http://x") == 200


def test_probe_devuelve_codigo_en_httperror(monkeypatch):
    def boom(url, timeout=3):
        raise main.urllib.error.HTTPError("http://x", 503, "err", None, None)

    monkeypatch.setattr(main.urllib.request, "urlopen", boom)
    # Un 5xx ES una respuesta: el servicio esta vivo pero roto.
    assert main._probe("http://x") == 503


def test_probe_devuelve_0_si_inalcanzable(monkeypatch):
    def boom(url, timeout=3):
        raise TimeoutError("sin respuesta")

    monkeypatch.setattr(main.urllib.request, "urlopen", boom)
    assert main._probe("http://x") == 0


# ── verify_healthy ──────────────────────────────────────────────────────────
def test_verify_sano_si_todas_bajo_500(monkeypatch):
    monkeypatch.setattr(main.time, "sleep", lambda _s: None)  # no dormimos en tests.
    monkeypatch.setattr(main, "_probe", lambda url, timeout=3: 200)
    assert main.verify_healthy("http://x", rounds=2, batch=2, delay=0) is True


def test_verify_falla_si_sigue_5xx(monkeypatch):
    monkeypatch.setattr(main.time, "sleep", lambda _s: None)
    monkeypatch.setattr(main, "_probe", lambda url, timeout=3: 500)
    assert main.verify_healthy("http://x", rounds=2, batch=2, delay=0) is False


def test_verify_falla_si_inalcanzable(monkeypatch):
    # 0 (no respondio) NO es sano: la condicion 0 < c < 500 debe excluirlo.
    monkeypatch.setattr(main.time, "sleep", lambda _s: None)
    monkeypatch.setattr(main, "_probe", lambda url, timeout=3: 0)
    assert main.verify_healthy("http://x", rounds=2, batch=1, delay=0) is False


# ── pick_last_healthy ───────────────────────────────────────────────────────
def _rev(name: str, ready: bool, created: int):
    estado = (
        run_v2.Condition.State.CONDITION_SUCCEEDED
        if ready
        else run_v2.Condition.State.STATE_UNSPECIFIED
    )
    cond = types.SimpleNamespace(type_="Ready", state=estado)
    return types.SimpleNamespace(name=f"svc/revisions/{name}", conditions=[cond], create_time=created)


def test_pick_elige_la_sana_mas_reciente_excluyendo_la_mala():
    revs = [_rev("v1", True, 1), _rev("v3-bad", True, 3), _rev("v2", True, 2)]
    got = main.pick_last_healthy(revs, bad_revision="v3-bad")
    assert main._short(got.name) == "v2"  # mas reciente de las sanas, sin la mala.


def test_pick_devuelve_none_si_ninguna_sana():
    assert main.pick_last_healthy([_rev("v1", False, 1)], bad_revision="vX") is None


# ── policy gate: escalado ────────────────────────────────────────────────────
def test_decide_escala_sin_revision_sana(monkeypatch):
    monkeypatch.setattr(main, "list_revisions", lambda service: [])  # no hay a donde volver.
    out = main.decide_and_remediate("svc", "badrev")
    assert out["status"] == "escalated"
    assert out["reason"] == "no_healthy_revision"


# ── eval de "plumbing" del diagnostico (mock de Gemini; NO llama al LLM real) ──
def test_diagnose_estructurado_arma_prompt_y_parsea_json(monkeypatch):
    """No evalua la CALIDAD de Gemini (eso es un harness offline), sino el
    'plumbing': que diagnose() alimente al modelo con los hechos del incidente,
    pida JSON (structured output) y parsee la respuesta a un dict estable.
    Mockeamos el cliente: determinista, sin red, apto para CI.
    """
    import google.genai as genai_mod

    capturado = {}

    class _FakeModels:
        def generate_content(self, model, contents, config=None):
            capturado["model"] = model
            capturado["prompt"] = contents
            capturado["config"] = config
            return types.SimpleNamespace(
                text='{"causa_probable": "imagen rota", "severidad": "alta", '
                '"que_revisar": ["logs de la revision"], "confianza": 0.7}'
            )

    class _FakeClient:
        def __init__(self, **kwargs):
            capturado["kwargs"] = kwargs
            self.models = _FakeModels()

    monkeypatch.setattr(genai_mod, "Client", _FakeClient)

    incident = {
        "resource": {"labels": {"service_name": "target", "revision_name": "target-00005-bad"}},
        "metric": {"labels": {"response_code": "503", "response_code_class": "5xx"}},
        "observed_value": "0.9",
        "threshold_value": "0.05",
        "summary": "5xx por encima del umbral",
    }

    out = main.diagnose(incident)

    # structured output: dict estable con los campos esperados.
    assert out["causa_probable"] == "imagen rota"
    assert out["severidad"] == "alta"
    assert out["que_revisar"] == ["logs de la revision"]
    assert out["confianza"] == 0.7
    assert capturado["kwargs"].get("vertexai") is True  # usa Vertex.
    # pidio JSON mode (structured output), no texto libre.
    assert capturado["config"].response_mime_type == "application/json"
    for hecho in ("target", "target-00005-bad", "503"):
        assert hecho in capturado["prompt"]  # el prompt lleva los hechos del incidente.


def test_parse_diagnosis_degrada_si_no_es_json():
    # Si el modelo no devuelve JSON valido, no tumbamos el flujo: texto crudo.
    out = main._parse_diagnosis("esto no es json")
    assert out["causa_probable"] == "esto no es json"
    assert out["severidad"] == "desconocida"
    assert out["que_revisar"] == []
    assert out["confianza"] is None
