# Runbook: 500 — errores internos por memoria (OOM) en picos de tráfico

## Síntoma
**HTTP 500** que aparecen o empeoran **en picos de tráfico**. El contenedor se queda
sin memoria (**OOM**, *Out Of Memory*) y Cloud Run lo reinicia, cortando peticiones.

## Causas probables (en este sistema)
- **Límite de memoria** de la revisión demasiado bajo para la carga real.
- **Fuga de memoria** (*memory leak*) en el código que se agrava con el tiempo/carga.
- Picos de concurrencia: muchas peticiones simultáneas por instancia.
- Cargas de trabajo pesadas (payloads grandes) sin *streaming* ni límites.

## Qué revisar
1. `get_recent_logs`: buscar `OOMKilled`, `memory limit exceeded`, reinicios del contenedor.
2. ¿Los 500 **coinciden con picos** de `request_count`?
3. `list_revisions_health`: ¿la revisión actual es la que introdujo el consumo alto?

## Remediación (la que aplica el agente)
Si el consumo alto llegó con un **despliegue reciente** → **rollback** a la revisión
anterior lo cura. Si es un problema de **capacidad/leak de fondo**, el rollback **no
cura**: el agente **verifica, ve que sigue roto y escala a un humano** (no improvisa).
El ajuste de límites de memoria o concurrencia es una **acción humana**, no del agente.

## Prevención
- Dimensionar memoria/concurrencia según carga observada (SLO de recursos).
- Pruebas de carga antes de release; alertas de uso de memoria.
