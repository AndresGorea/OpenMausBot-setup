# Changelog

Todos los cambios relevantes de este proyecto se documentan aquí.

## [2.0.0] - 2026-12-11

### Corregido
- **Arranque UEFI fiable en Debian 13 genericcloud**: diagnosticado y reproducido en KVM el bucle infinito de GRUB (`Booting 'Debian GNU/Linux'`) al usar SeaBIOS con `-vga none`. Migrado a Q35 + UEFI (OVMF) + consola serie registrada en `/var/log/maus-homeserver/vm-console.log` + `network-config` explícito en `seed.iso`.
- **Separación total entre código y datos**: eliminada la carpeta `.state/` dentro del repositorio; todo estado operativo, claves SSH, manifiesto, cachés, logs y backups residen en rutas FHS del sistema (`/etc/maus-homeserver`, `/var/lib/maus-homeserver`, `/var/cache/maus-homeserver`, `/var/log/maus-homeserver`, `/var/lib/libvirt/images/maus`).
- **Preflight idempotente**: `scripts/preflight.sh` reconoce ahora la red `maus-isolated` propia declarada en el manifiesto sin confundirla con una colisión externa, manteniendo bloqueo ante redes ajenas.
- **Limpieza de datos personales**: eliminados usuarios, contraseñas e IPs LAN particulares de la documentación y código fuente; toda configuración es parametrizable.

### Añadido / Mejorado
- **Podman Quadlet oficial con digest fijado**: alineado con el despliegue oficial `deploy/podman/install.sh --local-vm` de OpenMausBot (Podman 5.4.2 en Debian 13, `podman-remote` 5.8.3 verificado por SHA-256, `ghcr.io/milind-soni/openmausbot@sha256:...`), evitando compilaciones desde código que agotaban 3,5 GiB de RAM.
- **Discos independientes y cifrado en reposo**: separación entre `system.qcow2` (30 GiB dinámicos) y `data.qcow2` (50 GiB dinámicos con identificador `virtio-MAUS_DATA`), cifrado LUKS2 (`standard` con keyfile y `strict` con desbloqueo manual) y swap cifrada efímera por arranque. Guard fail-closed que impide arrancar OpenMausBot si el disco de datos no está montado.
- **Firewall `inet maus_guard` reforzado y watchdog**: bloqueo de `fib daddr type local`, interfaces VPN/contenedores (`tailscale*`, `wg*`, `tun*`, `docker*`, `virbr*`), RFC1918/CGNAT/link-local/metadata/multicast, IPv6 y suplantación de IP origen, más `maus-guard-watchdog.timer`.
- **Acceso privado HTTPS unificado**: Caddy único en loopback con TLS 1.2/1.3, headers de seguridad, WebSockets y SSE sin buffering, webhooks deshabilitados por defecto y modo opcional para **Tailscale Serve** del anfitrión sin exponer puertos LAN ni usar Funnel.
- **Privacidad por defecto**: `OMB_OFF_THE_GRID=1` y `privacy.offTheGrid: true` activados por defecto; retención acotada en `journald`.
- **Backups cifrados fuera de la VM**: copias pull automatizadas con Restic hacia repositorio cifrado en el anfitrión (7 diarias, 4 semanales, 3 mensuales), verificación parcial y restauración guiada.
- **Actualizador con guardia de seguridad y rollback**: comprobación de firma/digest, pausa con escritorios activos, comprobación de delta de usuario/capacidades en la imagen nueva y rollback automático de imagen + entorno + datos ante fallo de salud.
- **Desinstalador seguro por manifiesto (`uninstall.sh`)**: modos `--plan`, `--keep-data` (predeterminado), `--purge-data` con confirmación explícita y `--remove-packages` simulado.
- **CLI unificado `mausctl` y `doctor`**: diagnóstico integral, control del ciclo de vida, perfiles de aplicaciones de escritorio con reaplicación persistente y exportación diagnóstica sanitizada.
- **Documentación completa en español, suite de pruebas automatizadas (incluida prueba real KVM) y CI en GitHub Actions**.

## [0.1.0] - 2026-12-11
- Prototipo inicial en repositorio (`f792582`, `4245a89`, `fd59100`).
