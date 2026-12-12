# Architecture Decision Records (ADR)

This directory documents the structural technical decisions of **Maus Home Server**, their real-world context, evaluated alternatives, and operational consequences.

| ID | Title | Status | Date |
|---|---|---|---|
| [ADR-0001](0001-uefi-ovmf-q35-headless-vm.md) | UEFI (OVMF) firmware and Q35 machine for headless Debian 13 VM | Accepted | 2026-12-11 |
| [ADR-0002](0002-podman-rootless-quadlet-pinned-digest.md) | Rootless Podman Quadlet with official image pinned by `@sha256` digest | Accepted | 2026-12-11 |
| [ADR-0003](0003-separated-luks2-data-disk.md) | Physical separation of `system.qcow2` and LUKS2-encrypted `data.qcow2` | Accepted | 2026-12-11 |
| [ADR-0004](0004-nftables-dedicated-table-and-watchdog.md) | Dedicated `nftables` table `inet maus_guard` and fail-closed watchdog | Accepted | 2026-12-11 |
| [ADR-0005](0005-single-loopback-caddy-and-tailscale-serve.md) | Single loopback Caddy proxy inside the VM for SSH tunnel and Tailscale Serve | Accepted | 2026-12-12 |
| [ADR-0006](0006-pull-only-restic-backups-and-safe-updates.md) | Host pull-only Restic backups and cooldown/rollback release updater | Accepted | 2026-12-11 |
| [ADR-0007](0007-fhs-separation-and-manifest-lifecycle.md) | Host FHS separation and manifest-driven installer/uninstaller lifecycle | Accepted | 2026-12-11 |
