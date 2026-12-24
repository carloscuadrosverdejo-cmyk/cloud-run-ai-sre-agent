# Runbook: 502 — Bad Gateway justo tras un despliegue

## Síntoma
Suben los **HTTP 502** poco después de **publicar una nueva revisión**. El backend
responde, pero de forma inválida o cerrando la conexión antes de tiempo.

## Causas probables (en este sistema)
- La **nueva revisión** introdujo un *bug* que corta respuestas a medias.
- *Timeouts* o dependencias (DB, API externa) que la nueva versión usa mal.
- Arranque **lento**: el contenedor tarda más que el margen y Cloud Run corta.
- Cambio de **puerto** o de *handler* en el código recién desplegado.

## Qué revisar
1. `list_revisions_health`: confirmar **qué revisión** recibe tráfico y desde cuándo.
2. `get_recent_logs` de la revisión nueva: excepciones, *stack traces*, cierres de conexión.
3. Correlación temporal: ¿el 502 empieza **exactamente** tras el deploy?

## Remediación (la que aplica el agente)
**Rollback de tráfico a la revisión anterior sana.** Si el 502 venía del nuevo
código, el rollback lo cura de inmediato; si no, se **verifica** y se **escala a un humano**.

## Prevención
- *Smoke test* autenticado del candidato antes de migrar tráfico.
- Revisar *timeouts* y *readiness* del contenedor en cada cambio.
