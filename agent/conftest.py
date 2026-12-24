"""Config de pytest para los tests del agente.

El LLM-gateway (llm.py) cachea el cliente de Gemini por proceso (bien en
produccion: no recrea el cliente en cada llamada). Pero esa cache sobrevive
entre tests, asi que un test que inyecta un genai.Client falso veria la cache
de otro test. Reseteamos la cache antes y despues de cada test para aislarlos.
"""
import pytest

import llm


@pytest.fixture(autouse=True)
def _reset_llm_client():
    llm._client_cache = None
    yield
    llm._client_cache = None
