# Guía de instalación

## Requisitos previos

- **Anfitrión**: Debian GNU/Linux 13 (`trixie`) `x86_64` con `/dev/kvm`, mínimo 2 núcleos lógicos, `MemAvailable >= 4096 MiB` y `>= 90 GiB` libres en `/var/lib`.
- **Usuario**: cuenta normal con permisos `sudo` (nunca ejecutar `./install.sh` directamente como `root`).
- **Red**: subred virtual libre (predeterminada `192.168.247.0/24`) sin solapamiento con LAN ni VPN.

## Flujo por etapas

```bash
git clone https://github.com/AndresGorea/OpenMausBot-setup.git
cd OpenMausBot-setup
chmod 700 .
./install.sh --check
./install.sh --plan
./install.sh --apply
```

### Fases internas y reanudación

El instalador registra su progreso atómicamente en `/var/lib/maus-homeserver/state.json` y el inventario de recursos creados en `/etc/maus-homeserver/manifest.json`. Todos los parámetros y variables configurables están documentados en [docs/configuracion.md](configuracion.md):

1. `preflight`: valida sistema, KVM, RAM, disco, rutas y ausencia de colisiones ajenas.
2. `packages`: registra qué dependencias ya existían y cuáles instala este proyecto.
3. `ssh_key`: crea `/var/lib/maus-homeserver/ssh/guest_ed25519` (`0600`) fuera del repo Git.
4. `image`: descarga la imagen Debian 13 fijada y comprueba tanto `SHA512SUMS` como `DEBIAN_IMAGE_SHA512`.
5. `disks`: crea `system.qcow2` (30 GiB) y `data.qcow2` (50 GiB). **Nunca sobrescribe un `data.qcow2` existente**.
6. `seed`: genera `seed.iso` con `user-data`, `meta-data` y `network-config` v2 emparejado por MAC.
7. `firewall` y `network`: valida y carga `inet maus_guard` en `nftables` antes de definir/iniciar `maus-isolated`.
8. `vm_define` y `vm_boot`: crea la VM UEFI (OVMF) + Q35 + `serial=MAUS_DATA`, inicia `maus-vm.service`, espera DHCP + SSH + `cloud-init`.
9. `guest_bootstrap` y `guest_maintenance`: cifra/monta `data.qcow2` con LUKS2, configura `omb` rootless Podman Quadlet, Caddy TLS, `unattended-upgrades` y `maus-update.timer`.
10. `backup_init` y `access_setup`: inicializa el repositorio Restic cifrado y configura el modo de acceso elegido (`ssh` o `tailscale`).

Si se interrumpe con `Ctrl+C`, pérdida de SSH o reinicio, basta volver a ejecutar `./install.sh --apply` o `/usr/local/libexec/maus-homeserver/resume.sh`.

## Cómo actualizar el instalador sin reinstalar OpenMausBot

1. Actualiza el checkout Git del instalador (`git pull`).
2. Vuelve a ejecutar `./install.sh --apply` (con tu `--config` si usaste uno). El instalador actualizará los scripts en `/usr/local/libexec/maus-homeserver/`, validará las unidades y **preservará** `system.qcow2`, `data.qcow2`, claves y configuración existente de OpenMausBot.
