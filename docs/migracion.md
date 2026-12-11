# Migración y ampliación de recursos

## 1. Trasladar Maus Home Server a otro servidor físico

1. Detén ordenadamente la VM en el servidor origen: `mausctl stop` (verifica `sudo virsh -c qemu:///system domstate maus` -> `shut off`).
2. Crea un backup Restic previo (`mausctl backup`) y copia fuera del servidor:
   - `/var/lib/libvirt/images/maus/data.qcow2`
   - `/etc/maus-homeserver/maus-homeserver.conf`
   - `/var/lib/maus-homeserver/backups/restic/` y `/var/lib/maus-homeserver/restic-password`
   - Si usas perfil `standard`: copia protegida de `/etc/maus-keys/data.key` extraída de la VM (o añade temporalmente una frase de paso LUKS antes de migrar).
3. En el servidor destino Debian 13:
   - Coloca `data.qcow2` en `/var/lib/libvirt/images/maus/data.qcow2` (`chmod 0600`) **antes** de ejecutar `./install.sh --apply`.
   - Ejecuta `./install.sh --apply --config tu-config.conf` (o restaura desde Restic tras instalar una VM limpia con `mausctl restore`).

## 2. Ampliar RAM y vCPU de la VM

En servidores de 8 GiB se recomienda mantener **3584 MiB** y **2 vCPU** para no comprometer los servicios del anfitrión. Si amplías RAM física del servidor:

1. Detén la VM: `mausctl stop`.
2. Ajusta memoria/vCPU con `virsh`:
   ```bash
   sudo virsh -c qemu:///system setmaxmem maus 6144M --config
   sudo virsh -c qemu:///system setmem maus 6144M --config
   sudo virsh -c qemu:///system setvcpus maus 4 --maximum --config
   sudo virsh -c qemu:///system setvcpus maus 4 --config
   ```
3. Ajusta también `OMB_CONTAINER_MEMORY_MAX` en `/var/lib/maus-data/` o `localVm.memoryGb` en `config.json` dentro de la VM si procede, y arranca con `mausctl start`.
