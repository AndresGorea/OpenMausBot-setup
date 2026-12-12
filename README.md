> **Language / Idioma:** **English** | [Español](README.es.md)

# Maus Home Server

Safe, idempotent, and resumable installer and operations toolkit for deploying **[OpenMausBot](https://github.com/milind-soni/OpenMausBot)** on a **Debian 13 (Trixie, x86_64)** home server inside an isolated **KVM/QEMU** virtual machine, with **rootless Podman**, a separated **LUKS2**-encrypted data disk, private **HTTPS** access, and encrypted **Restic** backups.

> [!IMPORTANT]
> This repository contains only infrastructure, scripts, templates, automated tests, and documentation (no secrets, keys, or personal data). Both the automated test suite (static security checks, unit tests, isolated E2E mocks, and real KVM/UEFI boot tests) **and** a live deployment on physical Debian 13 hardware (`8 GiB` RAM, Tailscale Serve HTTPS, `openmausbot` healthy on `/api/health`, `mausctl doctor` with `0` critical issues, and verified Restic backup) have passed. See [docs/pruebas.md](docs/pruebas.md) and [BACKLOG.md](BACKLOG.md) for the exact breakdown of verified checks vs. pending extended hardware checks.

---

## Purpose and Key Capabilities

**[OpenMausBot](https://github.com/milind-soni/OpenMausBot)** (Apache-2.0) runs AI assistants with terminal access, an integrated Chromium browser, and private Linux desktops (`trycua/xfce-cua`). Running it directly on a shared **8 GiB RAM** home server exposes the host unnecessarily. **Maus Home Server** isolates the workload by providing:

- **Compute isolation**: Dedicated Debian 13 VM (UEFI OVMF + Q35); OpenMausBot is never installed on the host and has zero access to host sockets or directories.
- **Fail-closed network isolation**: Dedicated `nftables` table `inet maus_guard` (never running `nft flush ruleset`) paired with an automatic watchdog timer (`maus-guard-watchdog.timer`).
- **Strict OS/data separation & encryption at rest**: `system.qcow2` (30 GiB) separated from `data.qcow2` (50 GiB LUKS2, `standard` and `strict` profiles) plus ephemeral encrypted swap on every boot.
- **Rootless Podman Quadlet**: Unprivileged user `omb` (no `sudo`) running the official image pinned by `@sha256:...` digest, avoiding RAM-heavy source builds.
- **Private HTTPS access**: Single loopback Caddy reverse proxy (`tls internal` over SSH tunnel or private **Tailscale Serve** integration without Funnel or open LAN ports).
- **Pull-only backups & guarded updates**: Daily encrypted Restic backups pulled from the host and weekly OpenMausBot release checks with 48 h cooldown, active-desktop deferral, non-root image guard, and automatic rollback.
- **Manifest-driven lifecycle**: Resumable phase tracking (`state.json`) and clean uninstall (`--keep-data` by default, `--purge-data` only on explicit confirmation).

---

## Technology Stack

| Layer | Technology | Version / Reference |
|---|---|---|
| Host hypervisor | QEMU/KVM + `libvirt` + OVMF (UEFI Q35) | Debian 13 (`trixie`) |
| Network isolation | `nftables` (`table inet maus_guard`) + `systemd` timers | Debian 13 |
| Guest OS | Debian 13 `genericcloud` (`cloud-init` NoCloud) + `cryptsetup` LUKS2 | Pinned build + SHA-512 |
| Containers | Rootless Podman + Quadlet + `podman-remote` | Podman `5.4.x` / `podman-remote` `5.8.3` |
| HTTPS proxy | Caddy (`tls internal` / Tailscale Serve) | Caddy `2.6.x` |
| Backups & CLI | Restic (SSH pull-only) + Bash / Python 3 (`mausctl`) | Debian 13 + Python `3.13` |

---

## Prerequisites

- **Physical server**: Debian GNU/Linux 13 (`trixie`), `x86_64`, non-root user with `sudo`.
- **Hardware**: CPU with hardware virtualization (`/dev/kvm` available), minimum 2 logical cores (4 recommended).
- **Memory**: Minimum `4096 MiB` available RAM (`MemAvailable`) to run the `3584 MiB` VM safely alongside host services.
- **Storage**: Minimum `90 GiB` free in `/var/lib` (thin 30 GiB OS + 50 GiB data disks plus image cache and backups).
- **Networking**: Non-overlapping virtual IPv4 `/24` subnet (default `192.168.247.0/24`).

---

## Quick Start

```bash
git clone https://github.com/AndresGorea/OpenMausBot-setup.git
cd OpenMausBot-setup
chmod 700 .
./install.sh --check
./install.sh --plan
./install.sh --apply
```

Once complete:

```bash
mausctl doctor   # Verify 0 critical issues
mausctl pair     # Generate web/app pairing code & QR
```

---

## Step-by-Step Installation, Updates, and Uninstall

### 1. Custom Installation Options

```bash
# Option A: Default mode (SSH tunnel + Caddy internal TLS)
./install.sh --apply

# Option B: Custom configuration file (see docs/configuracion.md)
cp config/maus-homeserver.conf.example /tmp/my-maus.conf
./install.sh --apply --config /tmp/my-maus.conf

# Option C: Strict LUKS2 profile (manual passphrase via `mausctl unlock` on each reboot)
./install.sh --apply --profile strict

# Option D: Host Tailscale Serve (requires MagicDNS + HTTPS Certificates enabled)
./install.sh --apply --access tailscale --tailscale-fqdn server.tailnet.ts.net
```

If interrupted (`Ctrl+C`, dropped SSH session), re-run `./install.sh --apply` or `/usr/local/libexec/maus-homeserver/resume.sh` to resume from the last incomplete phase without regenerating SSH keys or formatting `data.qcow2`.

### 2. Private HTTPS Access

- **SSH tunnel (default)**: Export Caddy's public CA (`mausctl cert-export maus-ca.crt`), verify its SHA-256 fingerprint on console, open the tunnel from your client PC via `./scripts/connect.sh user@server.example`, and visit `https://localhost:8443` ([docs/https.md](docs/https.md)).
- **Tailscale Serve**: Enable MagicDNS and HTTPS Certificates in your tailnet, run `mausctl tailscale apply` if not configured at install time, and visit `https://server.tailnet.ts.net` ([docs/tailscale.md](docs/tailscale.md)).

### 3. Updating and Uninstalling

```bash
# Refresh host installer scripts without touching VM, data disk, or backups
git pull --ff-only
./install.sh --apply

# Manage OpenMausBot updates inside the VM
mausctl update check
mausctl update now
mausctl update rollback

# Dry-run and safe uninstall keeping data.qcow2 and Restic backups (default)
./uninstall.sh --plan
./uninstall.sh --keep-data

# Irreversible full purge (requires explicit confirmation)
./uninstall.sh --purge-data
```

---

## Development vs. Production Execution

| Environment | How it runs | Scope |
|---|---|---|
| **Production** | `./install.sh --apply` deploys scripts and configs into system FHS paths (`/usr/local/bin/mausctl`, `/usr/local/libexec/maus-homeserver`, `/etc/maus-homeserver`, `/var/lib/...`). Installed operations do not depend on the Git checkout. | Real KVM/QEMU VM + `systemd` |
| **Development / Testing** | `bash tests/run_all.sh` or `python3 -m unittest discover -s tests -v`. Uses `MAUS_ROOT_PREFIX` in `/tmp` to test installer, uninstaller, renderer, and backups unprivileged, plus `tests/test_kvm_boot.sh` when `/dev/kvm` is present. | Isolated sandbox + optional KVM |

---

## CLI Commands (`mausctl`)

| Command | Description |
|---|---|
| `mausctl status` | Host, VM, firewall, disk, RAM, Podman, `/api/health`, and CA cert status |
| `mausctl doctor` | Full health diagnostics with actionable remediation commands |
| `mausctl start` \| `stop [--force]` \| `restart` | Fail-closed VM lifecycle (`inet maus_guard` enforced before start) |
| `mausctl console` \| `guest [command...]` | Attach to serial console (`Ctrl+]`) or run admin commands via SSH |
| `mausctl pair [--phone\|--label NAME]` | Generate OpenMausBot pairing code and QR |
| `mausctl unlock` | Unlock LUKS2 data disk (`strict` profile) and start services |
| `mausctl cert-export [file.crt]` | Export Caddy's public root CA certificate only |
| `mausctl connect user@server` | Open client-side SSH tunnel |
| `mausctl tailscale [apply\|status\|off]` | Manage Tailscale Serve on the host |
| `mausctl update [now\|check\|rollback\|logs\|pause\|enable]` | Control guarded OpenMausBot image updates |
| `mausctl backup [--init\|--now\|--verify\|--list]` | Manage encrypted pull-only Restic backups |
| `mausctl restore [--snapshot ID] [--check] [--yes]` | Verify and restore data from Restic |
| `mausctl desktop-tools CONTAINER [PROFILE]` | Install utility packages inside a `cua` desktop container |
| `mausctl diag-export [output.tar.gz]` | Export sanitized diagnostics without secrets, IPs, emails, or `*.ts.net` |
| `mausctl uninstall [options]` | Run the manifest-driven safe uninstaller |

---

## Configuration and Practical Examples

Configuration uses strict `KEY=VALUE` files derived from [config/maus-homeserver.conf.example](config/maus-homeserver.conf.example) (no `.env` with `eval`). All **46 keys**, environment overrides, ports, and FHS paths are documented in [docs/configuracion.md](docs/configuracion.md).

```bash
# Example 1: Verify health and create your first encrypted Restic backup
mausctl doctor
mausctl backup
mausctl backup --list

# Example 2: Install office and multimedia utilities inside an active desktop container
mausctl status
mausctl desktop-tools cua-my-bot recommended

# Example 3: Export a sanitized diagnostic archive for troubleshooting
mausctl diag-export /tmp/maus-diag.tar.gz
```

---

## Repository Structure

```text
maus-homeserver/
├── install.sh / uninstall.sh      # Idempotent host installer and manifest uninstaller
├── config/                        # Example config, systemd units, network.xml, maus-guard.nft
├── templates/                     # {{VAR}} templates (Caddyfile, nftables, libvirt, backup timer)
├── scripts/                       # Host lifecycle, guest provisioning, backup/restore, mausctl
│   └── lib/                       # Shared libraries (common.sh, config.sh, state.py, render.py)
├── tests/                         # Static security, unit, mocked E2E, and real KVM/UEFI tests
├── docs/                          # English guides, ADRs (docs/adr/), and Spanish mirror (docs/es/)
├── ARCHITECTURE.md                # Full technical architecture with 7 Mermaid diagrams
├── BACKLOG.md / ROADMAP.md        # Feature inventory, technical debt, prioritized backlog & roadmap
├── README.es.md                   # Complete Spanish README linking to docs/es/
└── CONTRIBUTING.md / SECURITY.md  # Contribution guide, security policy, and CHANGELOG.md
```

---

## Troubleshooting Quick Reference

| Symptom | Likely Cause | Fix |
|---|---|---|
| OpenMausBot healthy, but `mausctl pair` shows `Reach ✗` | Expected inside the VM because `inet maus_guard` isolates it from tailnet/LAN | Ensure `mausctl tailscale apply` or SSH tunnel is active on host and open the URL from your client |
| `tailscale apply` reports HTTPS certificates disabled | MagicDNS or HTTPS Certificates disabled in Tailscale admin | Enable both at `https://login.tailscale.com/admin/dns` and re-run `mausctl tailscale apply` |
| `mausctl doctor` shows data disk NOT mounted | `strict` encryption profile after VM reboot | Run `mausctl unlock` and enter your LUKS2 passphrase |
| `mausctl doctor` reports `[FAIL]` without TTY | Cached `sudo` credentials expired in non-interactive shell | Refresh `sudo -v` in an interactive terminal and re-run `mausctl doctor` |
| `preflight.sh` reports IPv4 route conflict | Default `192.168.247.0/24` already in use by LAN/VPN | Override `VM_SUBNET`, `VM_GATEWAY`, `VM_IP`, and `VM_DHCP_*` in your `--config` file |

See [docs/resolucion-problemas.md](docs/resolucion-problemas.md) for serial console debugging and recovery procedures.

---

## Known Limitations

- `inet maus_guard` blocks LAN, host, VPN, and reserved ranges, while allowing public Internet egress and not defending against host `root` or kernel compromise.
- `VM_NAME` must remain `maus` until guest hostname assertions are parameterized (`MHS-001` in [BACKLOG.md](BACKLOG.md)).
- Default local `BACKUP_REPO` lives on the host filesystem; copy `/var/lib/maus-homeserver/backups/restic` periodically to an external drive or NAS for hardware failure resilience.

---

## Documentation Index

- **Architecture & Decisions**: [ARCHITECTURE.md](ARCHITECTURE.md) · [docs/adr/README.md](docs/adr/README.md) · [docs/arquitectura.md](docs/arquitectura.md) · [docs/decisiones-tecnicas.md](docs/decisiones-tecnicas.md)
- **Installation & Operations**: [docs/instalacion.md](docs/instalacion.md) · [docs/configuracion.md](docs/configuracion.md) · [docs/administracion.md](docs/administracion.md) · [docs/migracion.md](docs/migracion.md) · [docs/desinstalacion.md](docs/desinstalacion.md)
- **Security & Networking**: [docs/seguridad.md](docs/seguridad.md) · [docs/modelo-amenazas.md](docs/modelo-amenazas.md) · [docs/redes.md](docs/redes.md) · [docs/https.md](docs/https.md) · [docs/tailscale.md](docs/tailscale.md)
- **Data, Maintenance & Support**: [docs/almacenamiento.md](docs/almacenamiento.md) · [docs/cifrado.md](docs/cifrado.md) · [docs/copias-seguridad.md](docs/copias-seguridad.md) · [docs/restauracion.md](docs/restauracion.md) · [docs/actualizaciones.md](docs/actualizaciones.md) · [docs/escritorios.md](docs/escritorios.md) · [docs/resolucion-problemas.md](docs/resolucion-problemas.md)
- **Testing, Planning & Spanish Docs**: [docs/pruebas.md](docs/pruebas.md) · [docs/desarrollo.md](docs/desarrollo.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [BACKLOG.md](BACKLOG.md) · [ROADMAP.md](ROADMAP.md) · [CHANGELOG.md](CHANGELOG.md) · [SECURITY.md](SECURITY.md) · [Documentación en Español](README.es.md)
