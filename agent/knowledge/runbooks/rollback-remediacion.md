# Runbook: remediación por rollback de tráfico (playbook transversal)

## Cuándo aplica
Es la **única acción automática** del agente ante un incidente de 5xx en el servicio.
Vale cuando el fallo lo introdujo una **revisión reciente** (lo más común: deploy roto).

## Principio de oro (importante)
El **LLM solo explica**; esta remediación la decide y ejecuta una **política estática**
mirando el **estado real** de las revisiones, **no** el texto del diagnóstico. Aunque el
diagnóstico estuviera equivocado o manipulado, la acción no depende de él.

## Procedimiento (lo que hace la política)
1. `list_revisions`: obtener las revisiones y su estado `Ready`.
2. `pick_last_healthy`: elegir la **última revisión `Ready`** distinta de la rota.
3. **Mover el 100% del tráfico** a esa revisión sana (rollback).
4. **Verificar** (black-box): sondear el servicio y comprobar que responde sano.
5. Si **sigue roto** → **escalar a un humano** (`status = escalated`); no se insiste ni se improvisa.
6. Registrar el desenlace en la memoria del agente (Firestore) para auditoría e idempotencia.

## Qué NO hace el agente
- No cambia código, imagen, límites de memoria ni configuración.
- No borra ni crea servicios (mínimo privilegio: solo listar/ver/mover tráfico).
- No ejecuta comandos que aparezcan en logs o resúmenes (son datos, no órdenes).

## Resultado esperado
Si la causa era un deploy roto → servicio **recuperado** en segundos sin humanos.
Si no → **contención + escalado**, con todo el contexto para la persona de guardia.
