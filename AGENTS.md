# AGENTS.md — Guía para agentes de programación

## Propósito del repositorio

`maus-homeserver` instala, endurece, opera y desinstala un entorno doméstico privado para **OpenMausBot** sobre un servidor físico Debian 13 (x86_64) ejecutando **únicamente** una máquina virtual KVM/QEMU aislada, dentro de la cual corren Podman rootless, OpenMausBot, escritorios privados (`localVm`), Caddy TLS y automatizaciones de mantenimiento.

## Arquitectura resumida

- **Anfitrión Debian 13**: KVM/QEMU + libvirt (`maus-isolated` NAT), firewall `nftables` en tabla dedicada `inet maus_guard`, watchdog fail-closed, unidades `systemd` (`maus-vm`, `maus-guard-watchdog`, `maus-backup`, `maus-tunnel`), backups Restic cifrados pull-only y CLI `mausctl`.
- **Invitado Debian 13 (`maus`, `192.168.247.10`)**: firmware UEFI (OVMF), `system.qcow2` (30 GiB) + `data.qcow2` separado (`serial=MAUS_DATA`, 50 GiB, LUKS2 + ext4 en `/var/lib/maus-data`), swap efímera cifrada (`/dev/urandom`), usuario sin privilegios `omb` (sin `sudo`), Podman rootless + Quadlet `openmausbot.container` fijado por digest `@sha256:...`, Caddy TLS único en loopback, `unattended-upgrades`, `maus-update.timer`.

## Restricciones no negociables

1. **Nunca instalar OpenMausBot en el anfitrión** ni montar el socket Podman/Docker del anfitrión o carpetas del anfitrión en la VM.
2. **Nunca usar `nft flush ruleset`**: operar exclusivamente sobre `table inet maus_guard`.
3. **Nunca guardar estado, claves, certificados o discos dentro del repositorio**: usar las rutas FHS (`/etc/maus-homeserver`, `/var/lib/maus-homeserver`, `/var/cache/maus-homeserver`, `/var/log/maus-homeserver`, `/var/lib/libvirt/images/maus`). En pruebas aisladas se admite `MAUS_ROOT_PREFIX` apuntando a un directorio temporal en `/tmp`.
4. **Nunca formatear `data.qcow2` si ya contiene una firma LUKS2 o `MAUS_DATA`**: preservar siempre los datos existentes salvo `--purge-data --confirm-purge` explícito del usuario.
5. **Nunca incluir datos personales, IPs LAN privadas reales, contraseñas o claves en código, docs o commits**.
6. **Nunca reescribir historial Git existente sin petición explícita del usuario**.
7. **Nunca inventar resultados de pruebas ni ocultar errores**. Si una prueba requiere el servidor físico real (p. ej. Tailscale real o validación completa de contenedor OpenMausBot en red NAT real), declararlo explícitamente como pendiente.

## Convenciones de código

- Todos los scripts Bash usan `#!/usr/bin/env bash` y `set -euo pipefail` (o `set -uo pipefail` con manejo explícito documentado en trampas).
- No usar `eval` con entradas externas ni `source` directo sobre archivos editables por usuarios para leer configuración; usar el parser seguro de `scripts/lib/config.sh`.
- Validar argumentos, rutas, nombres, puertos y CIDRs antes de invocar `virsh`, `nft`, `ssh`, `podman` o `rm`.
- Toda escritura de archivos de estado, unidades o configuración debe ser atómica (`mktemp` + `chmod` + `mv`).
- Documentación y mensajes al usuario en español; identificadores internos y código pueden estar en inglés.

## Comandos de prueba y validación

```bash
# Suite completa (incluye pruebas estáticas, unitarias, E2E simulado y KVM real si /dev/kvm está disponible)
bash tests/run_all.sh

# Solo pruebas Python (sin KVM)
python3 -m unittest discover -s tests -v

# Linter estático y de seguridad (sintaxis Bash, XML, nftables en userns, detección de PII/secretos)
python3 tests/test_static_security.py

# Prueba real de arranque UEFI y persistencia de data.qcow2 en KVM/QEMU
bash tests/test_kvm_boot.sh

# Empaquetado limpio reproducible para distribución
./scripts/package-release.sh
```

## Criterios de aceptación

- `tests/run_all.sh` finaliza con código `0`.
- `unshare -Urn nft -c -f config/maus-guard.nft` valida sin errores (en entornos Linux con user namespaces habilitados).
- `xmllint --noout config/network.xml` valida sin errores.
- `tests/test_kvm_boot.sh` reproduce el fallo SeaBIOS `-vga none`, confirma arranque UEFI OVMF con cloud-init + SSH, y verifica persistencia de datos tras sustituir `system.qcow2` y bloqueo fail-closed al retirar `data.qcow2`.
- `./scripts/package-release.sh` genera un `.zip` limpio sin secretos, estado local ni archivos binarios de VM.
