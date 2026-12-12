> **Language / Idioma:** **English** | [Español](es/almacenamiento.md)

# Storage & Separated Virtual Disks

## Physical Separation of OS and Persistent Data

Maus Home Server provisions two thin QCOW2 images on the host (`/var/lib/libvirt/images/maus/`):

| Disk | Default Size | Stable VM Device | Contents |
|---|---|---|---|
| `system.qcow2` | 30 GiB thin | `/dev/vda` | Minimal Debian 13 OS, packages, Caddy, systemd units, ephemeral encrypted swap (`/swap-maus`) |
| `data.qcow2` | 50 GiB thin | `/dev/disk/by-id/virtio-MAUS_DATA` | LUKS2 + `ext4` (`MAUS_DATA`) mounted at `/var/lib/maus-data` |

## Contents of `/var/lib/maus-data`

- `/var/lib/maus-data/openmausbot/.openmausbot/`: `config.json`, SQLite DBs, paired sessions, bots, memories, and AI provider keys.
- `/var/lib/maus-data/openmausbot/workspaces/` and `task-workspaces/`: durable private desktop user files and browser profiles.
- `/var/lib/maus-data/.env`, `server.env`, `podman.unit`: digest-pinned OpenMausBot release state and service env.
- `/var/lib/maus-data/bin/podman-remote`: SHA-256 verified static CLI.
- `/var/lib/maus-data/.maus-maintenance/`: update logs and pre-update rollback snapshots.
- `/var/lib/maus-data/.maus-data-mounted`: sentinel checked before `openmausbot.service` starts.

## Fail-Closed Mount Guard

Quadlet unit `openmausbot.container` enforces `RequiresMountsFor=/var/lib/maus-data` and `ExecStartPre=/usr/bin/test -f /var/lib/maus-data/.maus-data-mounted`. If `data.qcow2` is missing, corrupt, or locked (`strict`), OpenMausBot cannot start or write orphaned state onto `system.qcow2`.

## Resizing `data.qcow2`

1. Gracefully stop the VM: `mausctl stop`.
2. Ensure you have a fresh `mausctl backup`.
3. Grow the QCOW2 disk on the host (e.g. +20 GiB): `sudo qemu-img resize /var/lib/libvirt/images/maus/data.qcow2 +20G`.
4. Start the VM (`mausctl start`), run `mausctl unlock` if `strict`, and expand LUKS + ext4 inside the guest:
   ```bash
   sudo cryptsetup resize maus-data
   sudo resize2fs /dev/mapper/maus-data
   ```
