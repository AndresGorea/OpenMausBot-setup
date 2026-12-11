# Almacenamiento y discos independientes

## Separación física de sistema y datos

Maus Home Server utiliza dos discos virtuales QCOW2 dinámicos en el anfitrión (`/var/lib/libvirt/images/maus/`):

| Disco | Tamaño inicial | Identificador estable en VM | Contenido |
|---|---|---|---|
| `system.qcow2` | 30 GiB dinámicos | `/dev/vda` | Debian 13 minimal, paquetes, Caddy, unidades systemd, swap cifrada (`/swap-maus`) |
| `data.qcow2` | 50 GiB dinámicos | `/dev/disk/by-id/virtio-MAUS_DATA` | Volumen LUKS2 + ext4 `MAUS_DATA` montado en `/var/lib/maus-data` |

## Qué reside dentro de `/var/lib/maus-data`

- `/var/lib/maus-data/openmausbot/.openmausbot/`: configuración (`config.json`), base de datos SQLite, sesiones emparejadas, bots, memorias y credenciales de proveedores/motores IA.
- `/var/lib/maus-data/openmausbot/workspaces/` y `task-workspaces/`: carpetas de trabajo y perfiles de navegador persistentes de los escritorios privados.
- `/var/lib/maus-data/.env`, `server.env`, `podman.unit`: versión digest fijada de OpenMausBot y variables del servicio.
- `/var/lib/maus-data/bin/podman-remote`: cliente estático verificado por SHA-256.
- `/var/lib/maus-data/.maus-maintenance/`: registros y backups locales de actualización.
- `/var/lib/maus-data/.maus-data-mounted`: archivo centinela que verifica montaje real antes de iniciar `openmausbot.service`.

## Garantía fail-closed ante ausencia del disco de datos

La unidad Quadlet `openmausbot.container` declara `RequiresMountsFor=/var/lib/maus-data` y `ExecStartPre=/usr/bin/test -f /var/lib/maus-data/.maus-data-mounted`. Si `data.qcow2` falta, está dañado o bloqueado (perfil `strict`), OpenMausBot **no puede arrancar** ni escribir datos nuevos por error en el disco de sistema.

## Cómo ampliar el disco de datos

1. Detén la VM ordenadamente: `mausctl stop`.
2. Haz backup previo: comprueba tu último snapshot Restic o copia offline `data.qcow2`.
3. Amplía el disco virtual en el anfitrión (ejemplo +20 GiB): `sudo qemu-img resize /var/lib/libvirt/images/maus/data.qcow2 +20G`.
4. Arranca la VM (`mausctl start`), desbloquea si usas `strict`, y dentro del invitado amplía contenedor LUKS y ext4:
   ```bash
   sudo cryptsetup resize maus-data
   sudo resize2fs /dev/mapper/maus-data
   ```
