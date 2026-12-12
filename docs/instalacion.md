> **Language / Idioma:** **English** | [Español](es/instalacion.md)

# Installation Guide

## Prerequisites

- **Host**: Debian GNU/Linux 13 (`trixie`) `x86_64` with `/dev/kvm`, at least 2 logical CPU cores, `MemAvailable >= 4096 MiB`, and `>= 90 GiB` free in `/var/lib`.
- **User**: normal non-root account with `sudo` privileges (never run `./install.sh` directly as `root`).
- **Network**: non-overlapping virtual `/24` subnet (default `192.168.247.0/24`).

## Staged Workflow

```bash
git clone https://github.com/AndresGorea/OpenMausBot-setup.git
cd OpenMausBot-setup
chmod 700 .
./install.sh --check
./install.sh --plan
./install.sh --apply
```

### Internal Phases and Resumption

The installer persists progress atomically in `/var/lib/maus-homeserver/state.json` and records created resources in `/etc/maus-homeserver/manifest.json`. All configurable parameters and environment variables are documented in [docs/configuracion.md](configuracion.md):

1. `preflight`: validates OS, KVM, RAM, disk, routes, and absence of external collisions.
2. `packages`: records preexisting vs. newly installed host APT packages.
3. `ssh_key`: generates `/var/lib/maus-homeserver/ssh/guest_ed25519` (`0600`) outside the Git repo.
4. `image`: downloads the pinned Debian 13 cloud image and validates both `SHA512SUMS` and `DEBIAN_IMAGE_SHA512`.
5. `disks`: creates `system.qcow2` (30 GiB) and `data.qcow2` (50 GiB). **Never overwrites an existing `data.qcow2`**.
6. `seed`: builds `seed.iso` with `user-data`, `meta-data`, and explicit MAC-matched `network-config` v2.
7. `firewall` & `network`: validates and loads `inet maus_guard` in `nftables` before defining/starting `maus-isolated`.
8. `vm_define` & `vm_boot`: creates the UEFI (OVMF) + Q35 VM with `serial=MAUS_DATA`, starts `maus-vm.service`, and waits for DHCP + SSH + `cloud-init`.
9. `guest_bootstrap` & `guest_maintenance`: encrypts/mounts `data.qcow2` with LUKS2, configures unprivileged `omb` rootless Podman Quadlet, Caddy TLS, `unattended-upgrades`, and `maus-update.timer`.
10. `backup_init` & `access_setup`: initializes the encrypted Restic repository and configures the chosen access mode (`ssh` or `tailscale`).

If interrupted via `Ctrl+C`, dropped SSH, or reboot, re-run `./install.sh --apply` or `/usr/local/libexec/maus-homeserver/resume.sh`.

## Updating Installer Scripts Without Reinstalling OpenMausBot

1. Pull updates in your Git checkout (`git pull --ff-only`).
2. Re-run `./install.sh --apply` (passing your `--config` if used). Existing `system.qcow2`, `data.qcow2`, SSH keys, and OpenMausBot state are preserved intact.
