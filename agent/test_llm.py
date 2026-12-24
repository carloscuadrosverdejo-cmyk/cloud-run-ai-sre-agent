"""Tests del LLM-gateway: la logica de RESILIENCIA (reintentos/backoff) sin red.

La llamada real a Gemini (generate/embed) se verifica a mano (online); aqui
fijamos lo determinista: que reintente lo pasajero, NO reintente un 4xx de
cliente, y agote los reintentos como toca."""
import pytest

import llm


class _ErrHttp(Exception):
    def __init__(self, code: int):
        super().__init__(f"boom {code}")
        self.code = code


def test_es_reintentable_por_codigo():
    assert llm._es_reintentable(_ErrHttp(503)) is True
    assert llm._es_reintentable(_ErrHttp(429)) is True
    assert llm._es_reintentable(_ErrHttp(400)) is False


def test_es_reintentable_por_texto():
    assert llm._es_reintentable(Exception("deadline exceeded")) is True
    assert llm._es_reintentable(Exception("algo 502 raro")) is True
    assert llm._es_reintentable(Exception("bad request")) is False


def test_reintenta_y_acaba_ok(monkeypatch):
    monkeypatch.setattr(llm.time, "sleep", lambda _s: None)  # sin esperas reales
    intentos = {"n": 0}

    def fn():
        intentos["n"] += 1
        if intentos["n"] == 1:
            raise _ErrHttp(503)
        return "ok"

    assert llm._con_resiliencia(fn, caller="test", model="m") == "ok"
    assert intentos["n"] == 2  # fallo pasajero + reintento con exito


def test_no_reintenta_error_de_cliente(monkeypatch):
    monkeypatch.setattr(llm.time, "sleep", lambda _s: None)
    intentos = {"n": 0}

    def fn():
        intentos["n"] += 1
        raise _ErrHttp(400)

    with pytest.raises(_ErrHttp):
        llm._con_resiliencia(fn, caller="test", model="m")
    assert intentos["n"] == 1  # un 4xx no se reintenta


def test_agota_reintentos(monkeypatch):
    monkeypatch.setattr(llm.time, "sleep", lambda _s: None)
    monkeypatch.setattr(llm, "LLM_MAX_RETRIES", 2)
    intentos = {"n": 0}

    def fn():
        intentos["n"] += 1
        raise _ErrHttp(503)

    with pytest.raises(_ErrHttp):
        llm._con_resiliencia(fn, caller="test", model="m")
    assert intentos["n"] == 3  # 1 inicial + 2 reintentos
