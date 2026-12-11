# Decisiones técnicas y fuentes oficiales

## Decisiones clave de arquitectura (v2.0.0)

1. **UEFI (OVMF) + Q35 en lugar de Legacy BIOS (SeaBIOS) con `-vga none`**:
   - *Motivo*: reproducido en KVM real sobre `debian-13-genericcloud-amd64.qcow2` que SeaBIOS + `-vga none` provoca un bucle de reinicio en GRUB (`Booting 'Debian GNU/Linux'`). UEFI con OVMF arranca en modo headless real con consola serie completa en ~6 s.
2. **Podman rootless Quadlet + imagen precompilada fijada por digest en lugar de compilar desde código (`podman-compose --build`)**:
   - *Motivo*: OpenMausBot upstream ofrece ya soporte oficial `deploy/podman/install.sh --local-vm` con Podman >= 4.9 (Debian 13 trae 5.4.2) e imagen publicada `ghcr.io/milind-soni/openmausbot@sha256:...`. Compilar desde fuentes dentro de la VM consumía ~6 GiB y corría alto riesgo de OOM en un equipo de 8 GiB.
3. **Discos separados `system.qcow2` (30 GiB) + `data.qcow2` (50 GiB) con LUKS2**:
   - *Motivo*: permite reinstalar o actualizar el SO del invitado sin tocar conversaciones, configuraciones ni workspaces, y habilita cifrado independiente en reposo con perfiles `standard` (keyfile, desatendido) y `strict` (frase de paso manual).
4. **Caddy único dentro de la VM frente a Caddy doble**:
   - *Motivo*: evita proxies duplicados y asegura que todas las peticiones remotas lleven `X-Forwarded-For` y `X-Forwarded-Proto: https` para que OpenMausBot exija siempre emparejamiento.
5. **Backups Restic pull-only desde el anfitrión**:
   - *Motivo*: el bot nunca tiene credenciales ni acceso de escritura al almacenamiento de backups, protegiendo las copias frente a compromiso del asistente.
6. **Licencia MIT para el instalador**:
   - *Nota para el propietario*: se ha incluido `LICENSE` (MIT) y `NOTICE` aclarando que OpenMausBot mantiene su propia licencia `Apache-2.0`. Confirma si deseas mantener MIT antes de publicar.

## Fuentes oficiales y versiones consultadas (2026-12-11)

- OpenMausBot (`milind-soni/OpenMausBot`, `main` / `v0.1.202`, `deploy/podman/install.sh`, `deploy/update.sh`, `docs/self-hosting.md`, `docs/approval-levels.md`, `docs/analytics.md`, `apps/docs/content/docs/computers/local-vm.mdx`).
- Debian 13 Trixie Cloud Images (`https://cloud.debian.org/images/cloud/trixie/20261209-2687/`, kernel `6.12.121+deb13-cloud-amd64`, `cloud-init` 25.1.4).
- Podman rootless & Quadlet (`https://docs.podman.io/`), `podman-remote` v5.8.3.
- nftables (`https://wiki.nftables.org/`), Caddy (`https://caddyserver.com/docs/`), Restic (`https://restic.readthedocs.io/`), Tailscale Serve & Certificate Transparency (`https://tailscale.com/kb/`).
