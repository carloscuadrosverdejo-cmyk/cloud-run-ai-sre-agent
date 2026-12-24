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
