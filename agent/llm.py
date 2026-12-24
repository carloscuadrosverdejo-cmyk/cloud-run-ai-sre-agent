"""LLM-gateway (la 'centralita' del modelo).

TODAS las llamadas a Gemini pasan por aqui: diagnose() del agente, el juez de
las evals y los embeddings del RAG. Un solo sitio para:
  - CLIENTE unico (creado una vez, con timeout).
  - RESILIENCIA: reintentos con backoff ante errores pasajeros (429/5xx/deadline).
  - TELEMETRIA: un evento 'llm_call' por llamada (modelo, quien llama, latencia,
    reintentos, ok/error) -> coste y fiabilidad de TODO el sistema en un sitio.

Es FONTANERIA: no decide nada (principio de oro intacto), solo transporta y
registra. Cache de respuestas y fallback de modelo caben aqui el dia que hagan
falta; de momento, KISS. Import de 'main' perezoso para evitar ciclo de imports.
"""
import os
import time
from collections.abc import Callable
from typing import Any

# Config por entorno (defaults sanos para un diagnostico best-effort que no debe
# demorar la cura): 60 s de techo por llamada, 2 reintentos, backoff exponencial.
LLM_TIMEOUT_MS = int(os.environ.get("LLM_TIMEOUT_MS", "60000"))
LLM_MAX_RETRIES = int(os.environ.get("LLM_MAX_RETRIES", "2"))
LLM_BACKOFF_S = float(os.environ.get("LLM_BACKOFF_S", "1.0"))

# Codigos HTTP que SI merece la pena reintentar (fallo pasajero del servidor o
# limite de ritmo). Un 4xx de cliente (p. ej. 400/403) NO se reintenta: reintentar
# un error nuestro solo gasta tiempo y dinero.
_RETRYABLE = {429, 500, 502, 503, 504}

_client_cache: Any = None


def _client() -> Any:
    """Cliente Gemini unico del proceso, con timeout. Perezoso: si la libreria o
    las credenciales fallan, no se rompe al importar el modulo."""
    global _client_cache
    if _client_cache is None:
        from google import genai
        from google.genai import types as genai_types

        import main  # fuente unica de PROJECT / ubicacion.

        _client_cache = genai.Client(
            vertexai=True,
            project=main.PROJECT,
            location=main.GEMINI_LOCATION,
            http_options=genai_types.HttpOptions(timeout=LLM_TIMEOUT_MS),
        )
    return _client_cache


def _es_reintentable(e: Exception) -> bool:
    """True si el error parece pasajero (merece reintento). Mira el codigo si el
    SDK lo expone; si no, cae a buscar el codigo o 'timeout/deadline' en el texto."""
    code = getattr(e, "code", None) or getattr(e, "status_code", None)
    if code in _RETRYABLE:
        return True
    texto = str(e).lower()
    return "timeout" in texto or "deadline" in texto or any(str(c) in texto for c in _RETRYABLE)


def _con_resiliencia(fn: Callable[[], Any], *, caller: str, model: str) -> Any:
    """Ejecuta fn() con reintentos+backoff y emite 'llm_call'. Reintenta solo
    errores reintentables y hasta LLM_MAX_RETRIES; si no, re-lanza (best-effort:
    el que llama ya degrada)."""
    import main

    intento = 0
    t0 = time.perf_counter()
    while True:
        try:
            resp = fn()
            main.log_event("llm_call", caller=caller, model=model, reintentos=intento,
                           latency_ms=round((time.perf_counter() - t0) * 1000), ok=True)
            return resp
        except Exception as e:  # noqa: BLE001
            if intento < LLM_MAX_RETRIES and _es_reintentable(e):
                time.sleep(LLM_BACKOFF_S * (2 ** intento))
                intento += 1
                continue
            main.log_event("llm_call", caller=caller, model=model, reintentos=intento,
                           latency_ms=round((time.perf_counter() - t0) * 1000),
                           ok=False, error=str(e), severity="WARNING")
            raise


def generate(*, contents: Any, config: Any, model: str, caller: str = "") -> Any:
    """Genera contenido (texto/tool-use/JSON). Envuelve client.models.generate_content."""
    return _con_resiliencia(
        lambda: _client().models.generate_content(model=model, contents=contents, config=config),
        caller=caller, model=model,
    )


def embed(*, textos: list[str], model: str, caller: str = "") -> Any:
    """Convierte textos a vectores. Envuelve client.models.embed_content."""
    return _con_resiliencia(
        lambda: _client().models.embed_content(model=model, contents=textos),
        caller=caller, model=model,
    )
