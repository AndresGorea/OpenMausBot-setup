> **Language / Idioma:** **English** | [Español](es/decisiones-tecnicas.md)

# Technical Decisions and Official Sources

This summary lists key architectural choices and upstream references. Full context, evaluated alternatives, and consequences are documented in [docs/adr/](adr/README.md) and [ARCHITECTURE.md](../ARCHITECTURE.md).

## Key Architectural Decisions (v2.0.0+)

1. **UEFI (OVMF) + Q35 over Legacy BIOS (SeaBIOS) with `-vga none`** ([ADR-0001](adr/0001-uefi-ovmf-q35-headless-vm.md)): reproduced on real KVM hardware that SeaBIOS + `-vga none` causes an infinite GRUB boot loop on `debian-13-genericcloud-amd64.qcow2`. UEFI OVMF boots reliably headless with full serial console output in ~6 s.
2. **Rootless Podman Quadlet + digest-pinned prebuilt image over in-VM source builds** ([ADR-0002](adr/0002-podman-rootless-quadlet-pinned-digest.md)): matches upstream OpenMausBot `deploy/podman/install.sh --local-vm` on Debian 13 (Podman 5.4.2, `ghcr.io/milind-soni/openmausbot@sha256:...`), avoiding ~6 GiB source builds that cause OOM on 8 GiB hosts.
3. **Separated `system.qcow2` (30 GiB) + LUKS2 `data.qcow2` (50 GiB)** ([ADR-0003](adr/0003-separated-luks2-data-disk.md)): allows replacing the guest OS without touching conversations or workspaces, supporting `standard` and `strict` LUKS2 profiles.
4. **Dedicated `nftables` table `inet maus_guard` + fail-closed watchdog** ([ADR-0004](adr/0004-nftables-dedicated-table-and-watchdog.md)): isolates LAN, host, VPN, and reserved ranges without ever calling `nft flush ruleset`.
5. **Single loopback Caddy proxy inside the VM (SSH & Tailscale Serve modes)** ([ADR-0005](adr/0005-single-loopback-caddy-and-tailscale-serve.md)): avoids double proxying, enforces `X-Forwarded-Proto: https` for pairing, and matches exact `Host` on `:8080`.
6. **Host pull-only Restic backups & rollback-capable updater** ([ADR-0006](adr/0006-pull-only-restic-backups-and-safe-updates.md)): the assistant holds zero backup credentials and every update validates non-root execution and `/api/health`.
7. **FHS host separation & manifest lifecycle** ([ADR-0007](adr/0007-fhs-separation-and-manifest-lifecycle.md)): full independence from the Git checkout, safe allowlisted config parsing without `eval`, and resource tracking via `manifest.json`.
8. **MIT License for installer scripts**: `LICENSE` (MIT) and `NOTICE` clarify that OpenMausBot remains under its own `Apache-2.0` license.

## Official Sources & Consulted Versions

- OpenMausBot (`milind-soni/OpenMausBot`, `main` / `v0.1.202`, `deploy/podman/install.sh`, `deploy/update.sh`, `docs/self-hosting.md`, `docs/approval-levels.md`, `docs/analytics.md`, `apps/docs/content/docs/computers/local-vm.mdx`).
- Debian 13 Trixie Cloud Images (`https://cloud.debian.org/images/cloud/trixie/20261209-2687/`, kernel `6.12.121+deb13-cloud-amd64`, `cloud-init` 25.1.4).
- Podman rootless & Quadlet (`https://docs.podman.io/`), `podman-remote` v5.8.3.
- `nftables` (`https://wiki.nftables.org/`), Caddy (`https://caddyserver.com/docs/`), Restic (`https://restic.readthedocs.io/`), Tailscale Serve & Certificate Transparency (`https://tailscale.com/kb/`).
