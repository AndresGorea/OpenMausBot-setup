# Decisiones técnicas y fuentes oficiales

Este documento resume las decisiones principales y las fuentes oficiales consultadas. El detalle completo de contexto, alternativas evaluadas y consecuencias se encuentra en los [Registros de Decisiones de Arquitectura (docs/adr/)](adr/README.md) y en [ARCHITECTURE.md](../ARCHITECTURE.md).

## Decisiones clave de arquitectura (v2.0.0+)

1. **UEFI (OVMF) + Q35 en lugar de Legacy BIOS (SeaBIOS) con `-vga none`** ([ADR-0001](adr/0001-uefi-ovmf-q35-headless-vm.md)): reproducido en KVM real sobre `debian-13-genericcloud-amd64.qcow2` que SeaBIOS + `-vga none` provoca un bucle de reinicio en GRUB (`Booting 'Debian GNU/Linux'`). UEFI con OVMF arranca en modo headless real con consola serie completa en ~6 s.
2. **Podman rootless Quadlet + imagen precompilada fijada por digest** ([ADR-0002](adr/0002-podman-rootless-quadlet-pinned-digest.md)): alineado con el despliegue oficial `deploy/podman/install.sh --local-vm` de OpenMausBot en Debian 13 (Podman 5.4.2, `ghcr.io/milind-soni/openmausbot@sha256:...`), evitando compilaciones desde código que agotaban 3,5 GiB de RAM.
3. **Discos separados `system.qcow2` (30 GiB) + `data.qcow2` (50 GiB) con LUKS2** ([ADR-0003](adr/0003-separated-luks2-data-disk.md)): permite reinstalar o actualizar el SO del invitado sin tocar conversaciones ni workspaces, con perfiles `standard` y `strict`.
4. **Tabla dedicada `nftables inet maus_guard` + watchdog fail-closed** ([ADR-0004](adr/0004-nftables-dedicated-table-and-watchdog.md)): aislamiento de LAN, VPN, host y rangos reservados sin ejecutar jamás `nft flush ruleset`.
5. **Caddy único en loopback dentro de la VM (modos SSH y Tailscale Serve)** ([ADR-0005](adr/0005-single-loopback-caddy-and-tailscale-serve.md)): evita proxies duplicados, exige `X-Forwarded-Proto: https` para pairing y valida `Host` exacto en `:8080`.
6. **Backups Restic pull-only desde el anfitrión y actualizador con rollback** ([ADR-0006](adr/0006-pull-only-restic-backups-and-safe-updates.md)): el bot nunca tiene credenciales de escritura sobre el repositorio de backups y cada actualización valida no-root y salud.
7. **Separación FHS entre código y estado + manifiesto de desinstalación** ([ADR-0007](adr/0007-fhs-separation-and-manifest-lifecycle.md)): independencia total frente al checkout Git, parser seguro sin `eval` y retirada segura de recursos.
8. **Licencia MIT para el instalador**:
   - *Nota para el propietario*: se ha incluido `LICENSE` (MIT) y `NOTICE` aclarando que OpenMausBot mantiene su propia licencia `Apache-2.0`. Confirma si deseas mantener MIT antes de publicar públicamente.

## Fuentes oficiales y versiones consultadas (2026-12-11)

- OpenMausBot (`milind-soni/OpenMausBot`, `main` / `v0.1.202`, `deploy/podman/install.sh`, `deploy/update.sh`, `docs/self-hosting.md`, `docs/approval-levels.md`, `docs/analytics.md`, `apps/docs/content/docs/computers/local-vm.mdx`).
- Debian 13 Trixie Cloud Images (`https://cloud.debian.org/images/cloud/trixie/20261209-2687/`, kernel `6.12.121+deb13-cloud-amd64`, `cloud-init` 25.1.4).
- Podman rootless & Quadlet (`https://docs.podman.io/`), `podman-remote` v5.8.3.
- nftables (`https://wiki.nftables.org/`), Caddy (`https://caddyserver.com/docs/`), Restic (`https://restic.readthedocs.io/`), Tailscale Serve & Certificate Transparency (`https://tailscale.com/kb/`).
