# ADR-0003: Separación física de discos `system.qcow2` y `data.qcow2` con LUKS2

- **Estado**: Aceptado
- **Fecha**: 2026-12-11

## Contexto

La versión inicial redimensionaba un único disco virtual para sistema operativo y datos de OpenMausBot. Esto impedía reinstalar la VM o sustituir la imagen Debian 13 sin arriesgar conversaciones, configuraciones y workspaces, y mezclaba archivos temporales del sistema con datos sensibles.

## Decisión

1. Separar el almacenamiento en dos imágenes QCOW2 dinámicas:
   - `system.qcow2` (`30 GiB` por defecto): sistema operativo Debian 13, paquetes, Podman y Caddy.
   - `data.qcow2` (`50 GiB` por defecto, `serial=MAUS_DATA`): cifrado con LUKS2 (`aes-xts-plain64`, 512 bits, `argon2id`), sistema de archivos `ext4` con etiqueta `MAUS_DATA` montado en `/var/lib/maus-data`.
2. Soportar dos perfiles de cifrado:
   - `standard`: keyfile `/etc/maus-keys/data.key` (`0400`) en el invitado para arranque desatendido tras reinicios, protegiendo copias offline de `data.qcow2`.
   - `strict`: solo frase de paso manual introducida con `mausctl unlock` tras cada arranque/reinicio.
3. Bloqueo fail-closed en ambos extremos: `guest-bootstrap.sh` nunca reformatea un volumen con firma LUKS2 o `MAUS_DATA` existente, y `openmausbot.container` exige `ExecStartPre=/usr/bin/test -f /var/lib/maus-data/.maus-data-mounted`.
4. Swap cifrada efímera en `/swap-maus` usando clave aleatoria `/dev/urandom` en cada arranque.

## Alternativas evaluadas

- **Disco único cifrado completo en invitado**: complica reemplazar `system.qcow2` o depurar arranque UEFI/cloud-init de forma aislada.
- **Carpeta compartida `virtiofs` desde el anfitrión**: violaría el principio de aislamiento estricto anfitrión↔VM.

## Consecuencias

- Se puede reinstalar `system.qcow2` desde cero conservando intacto `data.qcow2` (comprobado en `tests/test_kvm_boot.sh`).
- En perfil `standard`, perder `/etc/maus-keys/data.key` (por ejemplo al desinstalar con `--keep-data` y borrar `system.qcow2` sin respaldo de clave o Restic) impide descifrar `data.qcow2`, por lo que `mausctl backup` debe ejecutarse regularmente.

## Referencias

- [docs/almacenamiento.md](../almacenamiento.md)
- [docs/cifrado.md](../cifrado.md)
- [scripts/guest-bootstrap.sh](../../../scripts/guest-bootstrap.sh)
- [scripts/unlock-data.sh](../../../scripts/unlock-data.sh)
