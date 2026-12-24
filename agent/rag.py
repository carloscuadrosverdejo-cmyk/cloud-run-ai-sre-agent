"""Base de conocimiento del agente (RAG) — R1: carga del corpus.

Primer incremento del pilar Conocimiento. Aqui SOLO cargamos el corpus (los
runbooks en Markdown que viven en knowledge/runbooks/). En R2 vendran los
embeddings y la recuperacion por similitud; en R3, inyectar lo recuperado en el
prompt de diagnose() (grounding). La leccion de R1: **un RAG es tan bueno como
su corpus**, asi que empezamos por curar conocimiento real y especifico.
"""
import math
import os
import pathlib
from collections.abc import Callable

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


# ── R2: embeddings + recuperacion por similitud ─────────────────────────────
# Embedding = convertir el SIGNIFICADO de un texto en un vector (lista de numeros),
# de modo que textos parecidos quedan CERCA. Recuperar = embeber la consulta y
# traer los runbooks cuyo vector apunta en la direccion mas parecida (coseno).
# A esta escala (4 runbooks) un barrido lineal es el instrumento CORRECTO; un
# vector DB (pgvector/Vertex) solo hace falta con miles/millones de docs.
EMBED_MODEL = os.environ.get("EMBED_MODEL", "text-embedding-004")


def embed_texts(textos: list[str]) -> list[list[float]]:
    """Convierte textos -> vectores con el modelo de embeddings de Vertex. Llama a
    la nube (como diagnose/el juez): online, se verifica a mano. Import perezoso
    para no exigir las libs ni credenciales al cargar el modulo (tests offline)."""
    from google import genai

    import main  # reusa PROJECT / ubicacion del agente.

    client = genai.Client(vertexai=True, project=main.PROJECT, location=main.GEMINI_LOCATION)
    resp = client.models.embed_content(model=EMBED_MODEL, contents=textos)
    return [list(e.values or []) for e in (resp.embeddings or [])]


def _cosine(a: list[float], b: list[float]) -> float:
    """Similitud coseno: el 'angulo' entre dos vectores. 1 = misma direccion
    (mismo significado), 0 = sin relacion. Puro Python, sin numpy."""
    num = sum(x * y for x, y in zip(a, b, strict=True))
    na = math.sqrt(sum(x * x for x in a))
    nb = math.sqrt(sum(y * y for y in b))
    if na == 0 or nb == 0:
        return 0.0
    return num / (na * nb)


def build_index(
    docs: list[dict],
    embed_fn: Callable[[list[str]], list[list[float]]] | None = None,
) -> list[dict]:
    """INGESTA: embebe cada runbook UNA vez y guarda su vector junto al doc. El
    'vector store' aqui es una simple lista en memoria (lo correcto a esta escala).
    embed_fn es inyectable para poder testear la recuperacion sin nube."""
    embed_fn = embed_fn or embed_texts
    vectores = embed_fn([d["texto"] for d in docs])
    return [{**d, "vector": v} for d, v in zip(docs, vectores, strict=True)]


def retrieve(
    consulta: str,
    indice: list[dict],
    k: int = 2,
    embed_fn: Callable[[list[str]], list[list[float]]] | None = None,
) -> list[dict]:
    """CONSULTA: embebe la consulta y devuelve los k runbooks mas cercanos por
    coseno, con su score. Es el corazon de RAG; en R3 la consulta sera el incidente
    y lo recuperado se inyectara en el prompt de diagnose() (grounding)."""
    embed_fn = embed_fn or embed_texts
    qv = embed_fn([consulta])[0]
    puntuados = [(_cosine(qv, d["vector"]), d) for d in indice]
    puntuados.sort(key=lambda p: p[0], reverse=True)
    return [
        {"id": d["id"], "titulo": d["titulo"], "texto": d["texto"], "score": round(s, 4)}
        for s, d in puntuados[:k]
    ]


# Indice del corpus, construido UNA vez por proceso (cache perezoso). El agente es
# scale-to-zero: normalmente se construye en frio por incidente, pero dentro de una
# instancia caliente se reutiliza en vez de re-embeber el corpus en cada llamada.
_INDEX: list[dict] | None = None


def get_index() -> list[dict]:
    """Indice del corpus (lo construye la 1a vez, luego cachea en el proceso)."""
    global _INDEX
    if _INDEX is None:
        _INDEX = build_index(load_runbooks())
    return _INDEX
