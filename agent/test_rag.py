"""Tests del corpus de conocimiento (RAG R1), sin red ni nube."""
import pathlib

import rag


def test_load_runbooks_lee_el_corpus_real():
    docs = rag.load_runbooks()
    # El corpus curado en R1 (503, 502, 500, rollback).
    assert len(docs) >= 4
    ids = {d["id"] for d in docs}
    assert "503-revision-no-arranca" in ids
    assert "rollback-remediacion" in ids
    # Cada doc trae id, titulo y texto no vacios.
    for d in docs:
        assert d["id"] and d["titulo"] and d["texto"].strip()


def test_titulo_sale_del_primer_encabezado():
    assert rag._titulo("# Mi Runbook\n\ntexto", "fb") == "Mi Runbook"
    assert rag._titulo("sin encabezado", "fallback") == "fallback"


def test_orden_determinista_por_nombre_de_fichero(tmp_path: pathlib.Path):
    (tmp_path / "b.md").write_text("# B\n", encoding="utf-8")
    (tmp_path / "a.md").write_text("# A\n", encoding="utf-8")
    docs = rag.load_runbooks(tmp_path)
    assert [d["id"] for d in docs] == ["a", "b"]


def test_directorio_inexistente_devuelve_vacio(tmp_path: pathlib.Path):
    assert rag.load_runbooks(tmp_path / "no-existe") == []


# ── R2: recuperacion (offline, con un embebedor FALSO y determinista) ───────
def _fake_embed(textos: list[str]) -> list[list[float]]:
    """Embebedor de pega (sin nube): vector por conteo de palabras clave. Basta
    para testear que la recuperacion ordena bien por similitud."""
    claves = ("503", "502", "500", "memoria", "rollback", "despliegue", "oom")
    return [[float(t.lower().count(c)) for c in claves] for t in textos]


def test_cosine_identico_y_ortogonal():
    assert rag._cosine([1.0, 0.0], [1.0, 0.0]) == 1.0
    assert rag._cosine([1.0, 0.0], [0.0, 1.0]) == 0.0


def test_retrieve_trae_el_runbook_mas_cercano():
    idx = rag.build_index(rag.load_runbooks(), embed_fn=_fake_embed)
    top = rag.retrieve("suben los 503, la revision no arranca", idx, k=1, embed_fn=_fake_embed)
    assert top[0]["id"] == "503-revision-no-arranca"
    assert top[0]["score"] > 0


def test_retrieve_respeta_k():
    idx = rag.build_index(rag.load_runbooks(), embed_fn=_fake_embed)
    assert len(rag.retrieve("memoria oom en picos", idx, k=2, embed_fn=_fake_embed)) == 2


def test_get_index_cachea(monkeypatch):
    # get_index construye el indice UNA vez y luego lo reutiliza (cache perezoso).
    rag._INDEX = None
    llamadas = {"n": 0}

    def fake_build(docs, embed_fn=None):
        llamadas["n"] += 1
        return [{"id": "x", "titulo": "X", "texto": "t", "vector": [1.0]}]

    monkeypatch.setattr(rag, "build_index", fake_build)
    monkeypatch.setattr(rag, "load_runbooks", lambda: [])
    a = rag.get_index()
    b = rag.get_index()
    assert a is b
    assert llamadas["n"] == 1
    rag._INDEX = None  # limpiar para no contaminar otros tests
