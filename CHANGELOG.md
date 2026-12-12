# Changelog

Todos los cambios relevantes de este proyecto se documentan aquí siguiendo [Keep a Changelog](https://keepachangelog.com/es-ES/1.0.0/) y [Semantic Versioning](https://semver.org/lang/es/).

## [Unreleased]

## [2.0.1] - 2026-12-12

### Corregido
- **Descarga de imagen Debian 13**: normalizado el nombre versionado oficial `debian-13-genericcloud-amd64-<build>.qcow2` en configuración por defecto y `install.sh` (`b2c0275`).
- **Permisos no-root y ejecución `runuser`**: ejecutada la actualización de `/etc/maus-homeserver/manifest.json` vía `maus_as_root`, ajustada la propiedad de `ssh/`/`cache/`/`log/` en `maus_ensure_host_dirs` y fijado `cd /` + `env -C /home/omb` en todos los comandos `runuser -u omb` (`6c5cc06`, `dc6f71f`).
- **Idempotencia de preflight y swap**: reconocido el consumo ya reservado de la propia VM `maus` en ejecución en `preflight.sh` (`0feb933`) y comprobación de `swapon` mediante ruta real `readlink -f /dev/mapper/swap-maus` (`a2afa0c`).
- **Arranque de unidad Podman Quadlet**: sustituido `systemctl --user enable --now` por `systemctl --user restart` sobre la unidad generada `openmausbot.service` (`fb0a818`).
- **Listener Caddy para Tailscale Serve**: actualizado `:8080` + `bind 127.0.0.1` en `scripts/lib/render.py` para aceptar el encabezado `Host` de Tailscale Serve y validar `@allowed_host` (`a1fa1be`).
- **Backups Restic con espacios en exclusiones**: entrecomillado POSIX individual de patrones `--exclude` por SSH hacia `tar` para evitar roturas con `Code Cache` (`cec6273`).
- **Hardening menor de utilidades**: `scripts/connect.sh` prefiere ahora `/usr/local/libexec/maus-homeserver/tunnel.sh` si existe y `scripts/diag-export.sh` redacta también nombres `*.ts.net`; eliminados imports Python sin uso, `docs/acceptance.md`/`docs/recovery.md` obsoletos y sincronizado `config/maus-guard.nft` con su plantilla.

### Añadido / Mejorado
- **Arquitectura técnica y ADRs**: añadidos `ARCHITECTURE.md` con 7 diagramas Mermaid (general, componentes, máquina de estados, secuencia, flujo de datos, despliegue y ER) y 7 registros en `docs/adr/`.
- **Documentación integral**: añadidos `docs/configuracion.md` (46 parámetros, variables de entorno, puertos, rutas y logs), `BACKLOG.md`, `ROADMAP.md`, `CONTRIBUTING.md`, `.editorconfig` y plantillas GitHub (`PULL_REQUEST_TEMPLATE.md` + `ISSUE_TEMPLATE/`).
- **Calidad y pruebas**: añadidos docstrings y comentarios de intención, comprobación `py_compile` en CI y nuevas pruebas de validación de enlaces Markdown y sincronización plantilla↔config.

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
