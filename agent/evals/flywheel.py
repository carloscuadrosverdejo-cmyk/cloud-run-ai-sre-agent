#!/usr/bin/env python3
"""Flywheel (E4): convierte un incidente REAL (Firestore) en el ESQUELETO de un
caso golden, listo para que un HUMANO lo revise y lo pegue en run_evals.GOLDEN.

Rueda de inercia: cada incidente que el agente NO supo resolver (status=escalated)
alimenta el examen -> el examen cubre mas casuistica -> el agente mejora -> menos
incidentes de ese tipo. La energia del fallo no se tira: se reaprovecha.

DOS matices que importan:
  - El flywheel NO inyecta casos solo: DIBUJA el borrador. Un humano decide que es
    una "buena respuesta" (las keywords de relevancia) y CURA el caso antes de que
    entre al examen (human-in-the-loop + principio de oro). Por eso ves TODOs.
  - Es el puente ONLINE -> OFFLINE: lee incidentes reales EN VIVO (Firestore) para
    alimentar el examen FIJO que corremos a mano (run_evals.py).

Nota honesta: Firestore guarda service + bad_revision + desenlace, NO el payload
original completo de la alerta (metric/response_code/summary). Lo que falta queda
como TODO para rellenar desde la alerta original.

Uso:
  PROJECT_ID=... REGION=... python flywheel.py                 # ultimos escalados
  PROJECT_ID=... REGION=... python flywheel.py <incident_id>   # uno concreto
"""
from __future__ import annotations

import json
import os
import sys

# El agente (main.py) vive en la carpeta padre; lo ponemos en el path para importarlo
# y reutilizar su PROJECT / base de datos / coleccion (una sola fuente de verdad).
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

MAX_DEFECTO = 5  # cuantos escalados recientes dibujar si no pasas un id concreto.


def incidente_desde_doc(doc: dict) -> dict:
    """Reconstruye el payload del incidente con lo que Firestore guardo; lo que no
    persistio (codigo HTTP, resumen) queda como TODO para rellenar a mano."""
    return {
        "incident_id": doc.get("incident_id", ""),
        "state": "open",
        "resource": {"labels": {
            "service_name": doc.get("service", ""),
            "revision_name": doc.get("bad_revision", ""),
        }},
        "metric": {"labels": {"response_code": "TODO", "response_code_class": "5xx"}},
        "observed_value": "TODO",
        "threshold_value": "0.05",
        "summary": "TODO: describe el sintoma (rellenar desde la alerta original)",
    }


def doc_a_caso(doc: dict) -> dict:
    """De un incidente de Firestore al ESQUELETO de un caso golden (con TODOs)."""
    return {
        "nombre": (f"TODO renombrar - incidente real {doc.get('incident_id', '?')} "
                   f"(status={doc.get('status', '?')}, motivo={doc.get('reason', '-')})"),
        "incident": incidente_desde_doc(doc),
        # La relevancia es un JUICIO HUMANO: que deberia mencionar un buen diagnostico
        # PARA ESTA casuistica. El flywheel no lo adivina, lo deja para que lo cures.
        "relevancia": ["TODO: palabras clave de un buen diagnostico para este caso"],
    }


def run() -> int:
    if not os.environ.get("PROJECT_ID"):
        print("ERROR: define PROJECT_ID (y REGION) y ten credenciales de GCP activas.")
        print("  gcloud auth application-default login")
        return 2

    from google.cloud import firestore
    from google.cloud.firestore_v1.base_query import FieldFilter

    import main  # se importa DESPUES de comprobar el env (3rd-party primero).

    fs = firestore.Client(project=main.PROJECT, database=main.FIRESTORE_DB)
    col = fs.collection(main.INCIDENTS)

    args = sys.argv[1:]
    if args:
        # Un incidente concreto por id (p.ej. el que te chivo una alerta).
        snap = col.document(args[0]).get()
        if not snap.exists:
            print(f"No existe el incidente '{args[0]}' en la coleccion {main.INCIDENTS}.")
            return 1
        docs = [snap]
    else:
        # COMBUSTIBLE del flywheel: los que el agente NO resolvio (escalated).
        q = col.where(filter=FieldFilter("status", "==", "escalated")).limit(MAX_DEFECTO)
        docs = list(q.stream())

    casos: list[dict] = [doc_a_caso(d.to_dict() or {}) for d in docs]
    if not casos:
        print("No hay incidentes 'escalated' que convertir: nada nuevo que aprender hoy.")
        print("(El agente resolvio todo con rollback, o aun no ha fallado nada nuevo.)")
        return 0

    print(f"# {len(casos)} borrador(es) de caso golden. REVISA y rellena los TODO,")
    print("# luego pega cada bloque dentro de GOLDEN en run_evals.py. (Es dict Python valido.)")
    print()
    for caso in casos:
        print(json.dumps(caso, ensure_ascii=False, indent=4) + ",")
        print()
    return 0


if __name__ == "__main__":
    sys.exit(run())
