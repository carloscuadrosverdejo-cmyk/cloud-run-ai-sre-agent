# Imagen del agente. A diferencia del target, aquí sí hay dependencias.
FROM python:3.12-slim

WORKDIR /app

# Instalamos deps primero (capa cacheada mientras requirements.txt no cambie).
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY main.py .

ENV PORT=8080

# gunicorn como servidor WSGI. 1 worker basta (scale-to-zero, poca
# concurrencia); hilos para no bloquear mientras llamamos a APIs externas.
CMD exec gunicorn --bind :$PORT --workers 1 --threads 8 --timeout 0 main:app
