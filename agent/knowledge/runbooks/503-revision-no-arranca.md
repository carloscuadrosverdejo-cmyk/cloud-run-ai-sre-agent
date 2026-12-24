# Runbook: 503 — la revisión no arranca (backend no disponible)

## Síntoma
Tasa alta de respuestas **HTTP 503** en el servicio. Cloud Run no tiene un backend
sano al que enrutar: la última revisión desplegada **no llega a estado `Ready`**.

## Causas probables (en este sistema)
- Imagen de contenedor **rota o inexistente** (tag mal publicado en Artifact Registry).
- El contenedor **no escucha en el puerto** que Cloud Run espera (`$PORT`, 8080).
- El **health check falla** en el arranque, así que la revisión nunca pasa a `Ready`.
- Variable de entorno o secreto **faltante** que hace *crashear* el arranque.

## Qué revisar
1. `list_revisions_health`: ¿cuál es la última revisión y está `Ready=false`?
2. Logs de arranque de esa revisión (`get_recent_logs`): errores de *startup*,
   `container failed to start`, puerto, `ImagePullBackOff`.
3. ¿Coincide el inicio del 503 con un **despliegue reciente**?

## Remediación (la que aplica el agente)
**Rollback de tráfico a la última revisión `Ready`** (la última sana conocida).
El servicio vuelve a servir mientras un humano arregla la revisión rota.

## Prevención
- Gate de despliegue: *smoke test* del *tag* candidato **antes** de migrar tráfico.
- Despliegue progresivo (canary) para que una revisión rota no reciba el 100%.
