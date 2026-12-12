# Registros de Decisiones de Arquitectura (ADR)

Este directorio documenta las decisiones técnicas estructurales de **Maus Home Server**, su contexto real, las alternativas evaluadas y sus implicaciones operativas.

| ID | Título | Estado | Fecha |
|---|---|---|---|
| [ADR-0001](0001-uefi-ovmf-q35-headless-vm.md) | Firmware UEFI (OVMF) y máquina Q35 para VM Debian 13 sin salida gráfica | Aceptado | 2026-12-11 |
| [ADR-0002](0002-podman-rootless-quadlet-pinned-digest.md) | Podman rootless Quadlet con imagen oficial fijada por digest `@sha256` | Aceptado | 2026-12-11 |
| [ADR-0003](0003-separated-luks2-data-disk.md) | Separación física de discos `system.qcow2` y `data.qcow2` con LUKS2 | Aceptado | 2026-12-11 |
| [ADR-0004](0004-nftables-dedicated-table-and-watchdog.md) | Tabla `nftables` dedicada `inet maus_guard` y watchdog fail-closed | Aceptado | 2026-12-11 |
| [ADR-0005](0005-single-loopback-caddy-and-tailscale-serve.md) | Caddy único en loopback dentro de la VM con modos SSH y Tailscale Serve | Aceptado | 2026-12-12 |
| [ADR-0006](0006-pull-only-restic-backups-and-safe-updates.md) | Copias Restic pull-only desde el anfitrión y actualizador con cooldown/rollback | Aceptado | 2026-12-11 |
| [ADR-0007](0007-fhs-separation-and-manifest-lifecycle.md) | Separación FHS entre repositorio y estado con instalador por manifiesto | Aceptado | 2026-12-11 |
