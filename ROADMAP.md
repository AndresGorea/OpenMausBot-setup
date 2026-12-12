# Roadmap — Maus Home Server

Plan de evolución por versiones. Se diferencia explícitamente entre **entregas ya verificadas en el repositorio/servidor** y **propuestas planificadas**.

---

## Entregas completadas

### `v2.0.0` (2026-12-11) — Reconstrucción completa e infraestructura aislada
- Arranque headless fiable con **UEFI (OVMF) + Q35** y `network-config` explícito en `cloud-init`.
- Discos independientes `system.qcow2` (30 GiB) y `data.qcow2` (50 GiB) cifrado con **LUKS2** (`standard` y `strict`) + swap cifrada efímera.
- Despliegue oficial **OpenMausBot** con **Podman rootless Quadlet** (`@sha256` fijado) y `OMB_OFF_THE_GRID=1`.
- Firewall `nftables` dedicado `inet maus_guard` con watchdog fail-closed.
- Caddy único en loopback, acceso por túnel SSH o **Tailscale Serve**, backups Restic pull-only y actualizador con cooldown/rollback.
- Documentación inicial, CI en GitHub Actions y suite de pruebas Python + KVM real.

### `v2.0.1` (2026-12-12) — Estabilización en servidor real Debian 13 y consolidación
- Correcciones reales tras despliegue en hardware Debian 13 + Tailscale:
  - Formato versionado oficial de imagen `debian-13-genericcloud-amd64-<build>.qcow2` y permisos `manifest.json` sin root.
  - Ejecución segura de `runuser -u omb` (`cd /` + `env -C /home/omb`).
  - Reconocimiento de VM propia en ejecución en `preflight.sh` e idempotencia de swap `/dev/dm-*`.
  - Arranque de unidad Quadlet generada mediante `systemctl --user restart`.
  - Bloque `:8080` + `bind 127.0.0.1` en Caddy para aceptar `Host` de Tailscale Serve (`421` al resto).
  - Entrecomillado POSIX de patrones `--exclude` con espacios (`Code Cache`) en `backup.sh`.
- Consolidación técnica del proyecto: `ARCHITECTURE.md` con 7 diagramas Mermaid, 7 ADRs (`docs/adr/`), `docs/configuracion.md`, `BACKLOG.md`, `ROADMAP.md`, `CONTRIBUTING.md`, plantillas GitHub, `.editorconfig` y docstrings/tests ampliados.

---

## Próximas versiones propuestas

### `v2.1.0` — Validación física integral y fiabilidad operativa *(Propuesto)*
- **`MHS-005`**: Completar checklist de pruebas físicas pendientes (pruebas negativas de red en vivo, escritorio `trycua/xfce-cua` bajo carga en 8 GiB, `mausctl restore` y túnel SSH cliente).
- **`MHS-001`**: Permitir `VM_NAME` personalizado sin rechazo en scripts del invitado.
- **`MHS-003` y `MHS-004`**: Mejorar diagnóstico de `doctor` sin TTY/sudo y gestión de recarga Caddy.

### `v2.2.0` — Resiliencia de backups remotos y automatización avanzada *(Propuesto)*
- **`MHS-002`**: Soporte oficial para repositorios Restic remotos (`sftp:` / NAS) evitando punto único de fallo en disco local.
- **`MHS-007`**: Rotación guiada de clave SSH `guest_ed25519` (`mausctl rotate-ssh`).
- **`MHS-008`**: Salida JSON estructurada en `mausctl status --json`.

### `v3.0.0` — Endurecimiento adicional y verificación criptográfica de contenedores *(Propuesto)*
- **`MHS-006`**: Verificación criptográfica de imágenes OCI (Cosign/attestations) si upstream la publica.
- Evaluación completa de aislamiento interno `OMB_BOT_BOX=1` bajo Podman rootless cuando sea estable upstream.

> [!NOTE]
> El detalle, criterios de aceptación y prioridades de cada elemento (`MHS-XXX`) se mantienen en [BACKLOG.md](BACKLOG.md).
