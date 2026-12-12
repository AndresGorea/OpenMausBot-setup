# ADR-0006: Copias Restic pull-only desde el anfitrión y actualizador con cooldown/rollback

- **Estado**: Aceptado
- **Fecha**: 2026-12-11

## Contexto

Si la VM poseyera credenciales de escritura hacia el almacenamiento de copias de seguridad (modelo *push*), un compromiso dentro de la VM permitiría cifrar o destruir el historial de respaldos. Por otra parte, actualizar automáticamente OpenMausBot a ciegas en un equipo doméstico de 8 GiB puede interrumpir escritorios activos o dejar la aplicación inoperativa tras una regresión o cambio de privilegios en la imagen.

## Decisión

1. **Backups Restic pull-only (`scripts/backup.sh`, `maus-backup.timer`)**:
   - Solo el anfitrión almacena la contraseña de Restic (`/var/lib/maus-homeserver/restic-password`) y ejecuta `restic`.
   - El anfitrión extrae `/var/lib/maus-data/openmausbot` mediante `tar` sobre SSH (opcionalmente con `quiesce` de `openmausbot.service`), escapando individualmente cada patrón `--exclude` en POSIX para respetar rutas con espacios (`Code Cache`).
   - Aplica retención configurable (7 diarias, 4 semanales, 3 mensuales) y verificación parcial (`check --read-data-subset=5%`).
2. **Actualizador seguro (`scripts/guest-update.sh`, `scripts/release-select.py`, `maus-update.timer`)**:
   - Elige únicamente tags semver `vX.Y.Z` estables tras una ventana de enfriamiento (`UPDATE_COOLDOWN_HOURS=48`, saltable solo con `--security-tag`).
   - Aplaza la actualización si detecta contenedores de escritorio `com.openmausbot.local-vm=1` activos.
   - Rechaza cualquier imagen nueva cuyo usuario efectivo sea `root` / `0`.
   - Realiza snapshot local consistente (`sqlite3 .backup` + `tar`) antes de cambiar el digest del Quadlet; si `/api/health` falla, revierte automáticamente imagen, `.env` y datos.

## Alternativas evaluadas

- **Backup desde dentro de la VM hacia NAS por SFTP/SMB**: expondría credenciales del repositorio de respaldo al entorno menos confiable.
- **Auto-actualización por tag flotante `:latest`**: impide reproducibilidad y rollback determinista por `@sha256`.

## Consecuencias

- Compromisos dentro de la VM no pueden borrar ni descifrar snapshots históricos en el anfitrión.
- Se mantiene la recomendación explícita en documentación de replicar periódicamente `BACKUP_REPO` hacia un medio externo por si falla el NVMe único del servidor.

## Referencias

- [scripts/backup.sh](../../../scripts/backup.sh) · [scripts/restore.sh](../../../scripts/restore.sh)
- [scripts/guest-update.sh](../../../scripts/guest-update.sh) · [scripts/release-select.py](../../../scripts/release-select.py)
- [docs/copias-seguridad.md](../copias-seguridad.md) · [docs/actualizaciones.md](../actualizaciones.md)
