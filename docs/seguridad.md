# Seguridad e informe de auditoría técnica

## Controles implementados

- **Aislamiento de cómputo**: OpenMausBot, sus motores CLI y sus escritorios corren dentro de una VM KVM dedicada; el anfitrión no instala OpenMausBot ni expone el socket de contenedores o directorios locales a la VM.
- **Separación de cuentas en la VM**:
  - `mausadmin`: cuenta administrativa SSH (sin contraseña, solo clave Ed25519 exclusiva del instalador).
  - `omb`: usuario sin privilegios (`sudo` prohibido y verificado por aserción) que ejecuta Podman rootless y los contenedores.
- **Socket Podman dentro de la VM**: el socket rootless de `omb` se monta únicamente en el contenedor servidor `openmausbot`, nunca dentro de los contenedores de escritorio `cua`, y permite a `omb` crear/gestionar solo sus propios contenedores rootless dentro de la VM.
- **Contenedores endurecidos**: sin `--privileged`, `MemoryMax=3072M`, `TasksMax=1024`, `ShmSize=512m`, usuario no root dentro de la imagen (`maus` UID 1001 mapeado por `UserNS=keep-id`).
- **Aislamiento de red fail-closed**: tabla `inet maus_guard` en prioridad `-10` con watchdog periódico cada 2 minutos (`maus-guard-watchdog.timer`).
- **Cadena de suministro**: imagen Debian fijada por versión + SHA-512; `podman-remote` fijado por SHA-256; imagen OpenMausBot fijada por digest `@sha256:...`; guardia de actualización que rechaza imágenes que cambien `User` a `root`.
- **Privacidad por defecto**: `OMB_OFF_THE_GRID=1` y `privacy.offTheGrid: true` desactivan eventos PostHog, check-in diario, `@devs` y favicons externos.
- **Auditoría de repositorio e historial**: el escáner `tests/test_static_security.py` prohíbe secretos, claves privadas, direcciones IP LAN de ejemplo particular, `eval`, `nft flush ruleset` y archivos binarios inesperados.

## Nota sobre historial Git heredado y limpieza opcional

Los commits históricos iniciales del prototipo previo a v2.0.0 (`f792582` y `fd59100`) incluían ejemplos de usuario/IP LAN en documentación. Por respeto a no reescribir historia ajena automáticamente, dicho historial se mantiene intacto en el repo local. **Antes de publicar en un repositorio público de GitHub**, si deseas eliminar completamente cualquier rastro en commits antiguos, puedes crear una rama raíz limpia:

```bash
git checkout --orphan clean-main
git commit -m "Initial clean release v2.0.0 of Maus Home Server"
git branch -M clean-main main
```

O utilizar `git filter-repo` sobre una copia de respaldo antes de hacer `git push`.

## Niveles de aprobación en OpenMausBot

Según la documentación oficial de OpenMausBot (`docs/approval-levels.md`), los bots nuevos pueden iniciar por defecto en modo **Full access**. Al crear cada bot, revisa sus ajustes y selecciona **Ask for approval** o **Approve for me** para tareas que naveguen sitios externos o manipulen archivos/correos sensibles (riesgo de *prompt injection*).
