"""Base de conocimiento del agente (RAG) — R1: carga del corpus.

Primer incremento del pilar Conocimiento. Aqui SOLO cargamos el corpus (los
runbooks en Markdown que viven en knowledge/runbooks/). En R2 vendran los
embeddings y la recuperacion por similitud; en R3, inyectar lo recuperado en el
prompt de diagnose() (grounding). La leccion de R1: **un RAG es tan bueno como
su corpus**, asi que empezamos por curar conocimiento real y especifico.
"""
import pathlib

# El corpus vive junto a este modulo, asi se despliega con el agente.
RUNBOOKS_DIR = pathlib.Path(__file__).parent / "knowledge" / "runbooks"


def _titulo(texto: str, fallback: str) -> str:
    """Primer encabezado Markdown (# ...) como titulo; si no hay, el nombre."""
    for linea in texto.splitlines():
        if linea.startswith("# "):
            return linea[2:].strip()
    return fallback


def load_runbooks(directorio: pathlib.Path | None = None) -> list[dict]:
    """Lee los runbooks (*.md) del corpus -> [{id, titulo, texto}].

    Es la INGESTA minima de RAG (de momento sin trocear ni embeber). Determinista
    (ordenado por nombre de fichero) y sin red. Si no hay corpus, devuelve lista
    vacia: el RAG es best-effort y el agente debe degradar, no romperse."""
    base = directorio or RUNBOOKS_DIR
    if not base.is_dir():
        return []
    docs: list[dict] = []
    for ruta in sorted(base.glob("*.md")):
        texto = ruta.read_text(encoding="utf-8")
        docs.append({"id": ruta.stem, "titulo": _titulo(texto, ruta.stem), "texto": texto})
    return docs
