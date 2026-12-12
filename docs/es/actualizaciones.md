# Actualizaciones automáticas

## 1. OpenMausBot (`maus-update.timer`)

- **Frecuencia**: semanal (`Sun *-*-* 04:00:00` + retraso aleatorio de 15 min), ejecutado como usuario sin privilegios `omb`.
- **Política de selección (`scripts/release-select.py`)**:
  - Solo versiones estables `vX.Y.Z` (excluye borradores y `prerelease`).
  - Espera predeterminada de **48 horas** tras la publicación (`UPDATE_COOLDOWN_HOURS=48`).
  - Permite adelantar manualmente un parche crítico de seguridad con `--security-tag vX.Y.Z`.
  - Nunca realiza `git pull` de `main` ni compila desde código en el invitado de 3,5 GiB; descarga la imagen oficial precompilada `ghcr.io/milind-soni/openmausbot` y la fija por `@sha256:...`.
- **Guardias previas**:
  - Bloqueo `flock`, comprobación de marcador `in-progress`, pausa automática si `unattended-upgrade` o `apt-get` está corriendo, pausa si hay escritorios privados activos (`com.openmausbot.local-vm=1`), comprobación de RAM libre (`>= 768 MiB`) y espacio (`>= 2*datos + 4 GiB`).
  - **Guardia de cadena de suministro**: rechaza la actualización si la nueva imagen cambia `User` a `root` o vacío.
- **Copia y rollback**: antes de cambiar la imagen detiene `openmausbot.service`, verifica consistencia SQLite + `tar`, aplica el nuevo digest y valida dos veces `/api/health`. Ante fallo de arranque o migración incompatible restaura datos, `.env` y unidad Quadlet anteriores automáticamente.

## 2. Sistema operativo invitado y anfitrión

- **Invitado Debian 13**: `unattended-upgrades` aplica parches de seguridad oficiales (`Automatic-Reboot "false"`). `mausctl status` y `mausctl doctor` avisan cuando `/var/run/reboot-required` está presente para que reinicies en un momento seguro (`mausctl restart`).
- **Anfitrión físico**: este proyecto **no** instala actualizaciones automáticas globales en el anfitrión para no interferir con tus otros servicios. Mantén el anfitrión actualizado manualmente según tu política habitual (`sudo apt update && sudo apt upgrade`).
