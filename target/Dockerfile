# Imagen mínima: la app solo usa la librería estándar de Python (sin deps).
FROM python:3.12-slim

WORKDIR /app
COPY main.py .

# Cloud Run inyecta el puerto en $PORT (por defecto 8080).
ENV PORT=8080
EXPOSE 8080

CMD ["python", "main.py"]
