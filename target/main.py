"""
Servicio 'target' — el paciente del pilar AI-SRE.

Comportamiento controlado por variables de entorno (así simulamos deploys):
  APP_VERSION : etiqueta de la versión (para distinguir revisiones).
  FAIL        : si "true", responde 500 en "/" (simula una revisión mala que
                arranca bien pero sirve errores -> dispara alerta de 5xx).

'/healthz' SIEMPRE responde 200 (el contenedor arranca sano); lo que falla es
el tráfico de negocio en "/". Es el escenario realista: un deploy que pasa el
health check pero sirve 5xx, y hay que hacer rollback de tráfico.
"""
import os
from http.server import BaseHTTPRequestHandler, HTTPServer

APP_VERSION = os.environ.get("APP_VERSION", "v1")
FAIL = os.environ.get("FAIL", "false").lower() == "true"


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            self._respond(200, "ok")
            return
        if FAIL:
            self._respond(500, f"broken ({APP_VERSION})\n")
        else:
            self._respond(200, f"hello from {APP_VERSION}\n")

    def _respond(self, code: int, body: str):
        payload = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *args):
        # Cloud Run ya captura stdout; silenciamos el log por request.
        pass


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    print(f"target {APP_VERSION} escuchando en :{port} (FAIL={FAIL})", flush=True)
    HTTPServer(("", port), Handler).serve_forever()
