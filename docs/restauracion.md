# Restauración y recuperación ante desastres

## 1. Restaurar datos desde Restic (`mausctl restore`)

1. Lista los snapshots disponibles y verifica el repositorio:
   ```bash
   mausctl backup --list
   mausctl backup --verify
   ```
2. Simula comprobación de un snapshot concreto:
   ```bash
   /usr/local/libexec/maus-homeserver/restore.sh --snapshot latest --check
   ```
3. Restaura (conserva automáticamente los datos actuales en `/var/lib/maus-data/pre-restore-<fecha>` antes de sustituir):
   ```bash
   mausctl restore --snapshot latest
   ```

## 2. Reinstalar la VM conservando `data.qcow2` intacto

Si necesitas reconstruir el sistema operativo de la VM (por corrupción de `system.qcow2` o actualización mayor de Debian):

1. Detén la VM y ejecuta desinstalación conservando datos:
   ```bash
   ./uninstall.sh --keep-data
   ```
2. Vuelve a instalar con `./install.sh --apply` (usando tu mismo `ENCRYPTION_PROFILE`).
3. El instalador detecta `data.qcow2` existente, **no lo formatea**, lo adjunta a la nueva VM, `guest-bootstrap.sh` reconoce la firma `crypto_LUKS` / `MAUS_DATA` y monta tus conversaciones, bots, credenciales y workspaces intactos.

## 3. Recuperación de actualización fallida de OpenMausBot

El actualizador `guest-update.sh` realiza rollback automático ante cualquier fallo de salud tras cambiar la imagen. Si un corte eléctrico interrumpió la ventana de actualización y queda el marcador `/var/lib/maus-data/.maus-maintenance/in-progress`:

```bash
mausctl update logs
mausctl update rollback
```
