> **Language / Idioma:** **English** | [Español](es/migracion.md)

# Migration and Resource Scaling

## 1. Moving Maus Home Server to Another Physical Host

1. Gracefully stop the VM on the source server: `mausctl stop` (verify `sudo virsh -c qemu:///system domstate maus` → `shut off`).
2. Run a fresh Restic backup (`mausctl backup`) and copy off-server:
   - `/var/lib/libvirt/images/maus/data.qcow2`
   - `/etc/maus-homeserver/maus-homeserver.conf`
   - `/var/lib/maus-homeserver/backups/restic/` and `/var/lib/maus-homeserver/restic-password`
   - Under `standard` encryption: a protected copy of `/etc/maus-keys/data.key` extracted from the VM (or add a temporary LUKS passphrase slot beforehand).
3. On the destination Debian 13 host:
   - Place `data.qcow2` at `/var/lib/libvirt/images/maus/data.qcow2` (`chmod 0600`) **before** running `./install.sh --apply`.
   - Run `./install.sh --apply --config your-config.conf` (or install fresh and restore via `mausctl restore`).

## 2. Scaling VM RAM and vCPUs

On 8 GiB hosts, keep **3584 MiB** RAM and **2 vCPUs** to leave safe headroom for host services. On larger hardware:

1. Stop the VM: `mausctl stop`.
2. Resize domain memory/vCPUs via `virsh`:
   ```bash
   sudo virsh -c qemu:///system setmaxmem maus 6144M --config
   sudo virsh -c qemu:///system setmem maus 6144M --config
   sudo virsh -c qemu:///system setvcpus maus 4 --maximum --config
   sudo virsh -c qemu:///system setvcpus maus 4 --config
   ```
3. Optionally adjust `OMB_CONTAINER_MEMORY_MAX` or `localVm.memoryGb` inside the VM and start with `mausctl start`.
