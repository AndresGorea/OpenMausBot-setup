# Plan de Ejecución — Maus Home Server v2.0.0

Este documento mantiene el registro vivo de hitos, cambios, pruebas, decisiones y riesgos pendientes del proyecto.

---

## Hito 0: Auditoría inicial y reproducción del fallo de arranque (Completado)

- **Objetivo**: Inspeccionar la versión v1 del repositorio, verificar el estado actual de OpenMausBot upstream y reproducir en KVM el fallo de arranque reportado (`Booting 'Debian GNU/Linux'`).
- **Cambios realizados**: Auditoría completa de archivos, historial Git y documentación upstream (`milind-soni/OpenMausBot` `main` / `v0.1.202`, Apache-2.0). Reproducción controlada 2x2 en QEMU/KVM sobre `debian-13-genericcloud-amd64.qcow2` (`20261209-2687`).
- **Archivos afectados**: Ninguno en el repo (investigación reproducida en entorno KVM aislado temporal).
- **Resultados**: Probado que SeaBIOS + `-vga none` causa un bucle infinito en GRUB (`Booting 'Debian GNU/Linux'`) tanto con HPET activado como desactivado, mientras que **UEFI (OVMF) + `-vga none` + Q35** arranca Linux `6.12.121+deb13-cloud-amd64`, ejecuta `cloud-init`, obtiene DHCP y levanta SSH en ~6 s.
- **Decisiones técnicas relevantes**: Migrar la VM a firmware UEFI OVMF y adoptar el despliegue oficial Podman rootless Quadlet (`deploy/podman/install.sh --local-vm`) con imagen precompilada `@sha256:...`.

---

## Hito 1: Gobernanza del repositorio y reglas de exclusión (Completado)

- **Objetivo**: Establecer `AGENTS.md`, `PLANS.md`, `CHANGELOG.md`, `SECURITY.md`, `LICENSE`, `NOTICE` y endurecer `.gitignore`.
- **Archivos afectados**: `.gitignore`, `LICENSE`, `NOTICE`, `SECURITY.md`, `CHANGELOG.md`, `AGENTS.md`, `PLANS.md`.
- **Riesgos pendientes**: Confirmar por el propietario la licencia MIT elegida para los scripts del instalador.

---

## Hito 2: Librerías base, configuración, plantillas, firewall y unidades systemd (Completado)

- **Objetivo**: Separar configuración parametrizada (`maus-homeserver.conf.example`), librerías seguras sin `eval`, gestor atómico de estado/manifiesto, renderizador de plantillas, firewall `inet maus_guard` reforzado y unidades systemd.
- **Archivos afectados**: `config/maus-homeserver.conf.example`, `templates/maus-guard.nft.tmpl`, `templates/network.xml.tmpl`, `templates/Caddyfile.tmpl`, `templates/maus-backup.timer.tmpl`, `config/maus-guard.nft`, `config/network.xml`, `config/maus-*.service`, `config/maus-*.timer`, `scripts/lib/common.sh`, `scripts/lib/config.sh`, `scripts/lib/state.py`, `scripts/lib/render.py`.
- **Pruebas ejecutadas**: `bash -n`, `unshare -Urn nft -c -f config/maus-guard.nft`, `xmllint --noout config/network.xml`, `tests/test_render_config.py`, `tests/test_state_manifest.py`.
- **Resultados**: Todas superadas (`OK`).

---

## Hito 3: Instalador idempotente/reanudable, ciclo de vida UEFI y desinstalador por manifiesto (Completado)

- **Objetivo**: Implementar `preflight.sh`, `install.sh` (`--check`, `--plan`, `--apply`), `resume.sh`, `vm-start`, `vm-stop`, `guard-watchdog.sh` y `uninstall.sh`.
- **Archivos afectados**: `install.sh`, `uninstall.sh`, `scripts/preflight.sh`, `scripts/ssh-common.sh`, `scripts/vm-start`, `scripts/vm-stop`, `scripts/guard-watchdog.sh`, `scripts/resume.sh`.
- **Pruebas ejecutadas**: `tests/test_installer_e2e.py` (2 suites E2E cubriendo `--check`, `--plan`, `--apply`, colisiones, reutilización de subred propia, reanudación parcial, preservación de `data.qcow2`, `--keep-data`, `--purge-data` con/sin confirmación, `--remove-packages` y reinstalación).
- **Resultados**: Superado (`OK`). Se corrigieron fallos reales detectados durante las pruebas (`python3` heredoc ocultando `stdin` en `preflight.sh` y `tailscale-setup.sh`, resolución de `MAUS_CODE_DIR` desde `/usr/local/libexec/maus-homeserver` en `common.sh`, `LC_ALL=C` y manejo de `missing` en `vm-stop`).

---

## Hito 4: Aprovisionamiento del invitado, disco de datos LUKS2, Podman Quadlet, Caddy TLS y actualizador (Completado)

- **Objetivo**: Implementar `guest-bootstrap.sh`, `guest-maintenance.sh`, `guest-update.sh`, `release-select.py` y `unlock-data.sh`.
- **Archivos afectados**: `scripts/guest-bootstrap.sh`, `scripts/guest-maintenance.sh`, `scripts/guest-update.sh`, `scripts/release-select.py`, `scripts/unlock-data.sh`.
- **Pruebas ejecutadas**: `tests/test_release.py` (5 tests) y `tests/test_updater_backup.py` (guardia de escritorios activos, rechazo de cambio a usuario `root`, rollback automático de imagen/entorno/datos ante fallo de salud).
- **Resultados**: Superado (`OK`).

---

## Hito 5: Copias de seguridad Restic pull-only, Tailscale Serve, herramientas de escritorio y `mausctl` (Completado)

- **Objetivo**: Implementar `backup.sh`, `restore.sh`, `tailscale-setup.sh`, `desktop-tools.sh`, `install-desktop-tools.sh`, `doctor.sh`, `status.sh`, `mausctl`, `diag-export.sh` y `package-release.sh`.
- **Archivos afectados**: `scripts/backup.sh`, `scripts/restore.sh`, `scripts/tailscale-setup.sh`, `scripts/tunnel-loopback.sh`, `scripts/tunnel.sh`, `scripts/connect.sh`, `scripts/cert.sh`, `scripts/desktop-tools.sh`, `scripts/install-desktop-tools.sh`, `scripts/guest.sh`, `scripts/update.sh`, `scripts/status.sh`, `scripts/doctor.sh`, `scripts/diag-export.sh`, `scripts/mausctl`, `scripts/package-release.sh`.
- **Pruebas ejecutadas**: `tests/test_updater_backup.py` (`test_backup_and_restore_cycle_with_guards`), `bash -n`, auditoría estática.
- **Resultados**: Superado (`OK`).

---

## Hito 6: Documentación completa en español y CI en GitHub Actions (Completado)

- **Objetivo**: Redactar `README.md`, los 20 documentos especializados bajo `docs/` y `.github/workflows/ci.yml`.
- **Archivos afectados**: `README.md`, `.github/workflows/ci.yml`, `docs/*.md`.
- **Pruebas ejecutadas**: Escáner de PII, secretos, enlaces locales y formato mediante `tests/test_static_security.py`.
- **Resultados**: Limpio, cero PII ni secretos en el árbol de trabajo.

---

## Hito 7: Suite de pruebas completa, validación KVM real, paquete ZIP limpio y auditoría final (Completado)

- **Objetivo**: Ejecutar `tests/run_all.sh`, `tests/test_kvm_boot.sh`, `./scripts/package-release.sh`, actualizar resultados reales y registrar commits locales limpios.
- **Pruebas ejecutadas**:
  - `bash tests/run_all.sh`: **20/20 pruebas Python** (`16.158s`, 1 omitida: `shellcheck` ausente en el host local) + **4/4 pruebas KVM reales** (`tests/test_kvm_boot.sh` con QEMU/KVM + OVMF y `debian-13-genericcloud-amd64.qcow2`).
  - `./scripts/package-release.sh v2.0.0`: paquete ZIP limpio generado desde `git archive HEAD` con `.sha256` verificable.
- **Pendiente exclusivo del servidor físico definitivo**:
  - Despliegue en Debian 13 real con red NAT `virbr-maus`, descarga de `ghcr.io/milind-soni/openmausbot`, `caddy` y `restic` reales, prueba negativa LAN/Tailscale real y medición real de RAM en el equipo de 8 GiB.

---

## Hito 8: Validación y estabilización en servidor físico Debian 13 + Tailscale (Completado)

- **Objetivo**: Desplegar sobre servidor físico Debian 13 de 8 GiB, resolver fallos reales de despliegue/permisos/Caddy/Quadlet/backup y validar acceso web HTTPS por Tailscale Serve + respaldo cifrado Restic.
- **Cambios realizados**: Correcciones reales en `install.sh`, `scripts/lib/state.py`, `scripts/lib/common.sh`, `scripts/preflight.sh`, `scripts/guest-bootstrap.sh`, `scripts/lib/render.py`, `scripts/backup.sh` y todos los callers de `runuser -u omb` (`b2c0275`, `dc6f71f`, `0feb933`, `a2afa0c`, `fb0a818`, `a1fa1be`, `cec6273`).
- **Resultados**: `mausctl doctor` con `0` problemas críticos, `/api/health` respondiendo `HTTP/2 200` por Tailscale HTTPS (`{"app":"openmausbot"}`), `mausctl pair` operativo desde navegador externo y snapshot Restic cifrado creado y verificado.

---

## Hito 9: Consolidación final, arquitectura, backlog/roadmap y estandarización (Completado)

- **Objetivo**: Realizar auditoría de código muerto, reforzar docstrings/tests, redactar `ARCHITECTURE.md` con 7 diagramas Mermaid, `docs/adr/`, `docs/configuracion.md`, `BACKLOG.md`, `ROADMAP.md`, `CONTRIBUTING.md`, plantillas GitHub, `.editorconfig` y ampliar CI.
- **Estado**: En cierre y validación final mediante `bash tests/run_all.sh` y GitHub Actions CI.
