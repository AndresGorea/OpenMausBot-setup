# Changelog

All notable changes to this project are documented in this file, following [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Fixed
- **Clean reboot auto-start (Debian 13 guest & host tunnel)**: added `systemd-cryptsetup` explicitly to `scripts/guest-bootstrap.sh` (Debian 13 split `systemd-cryptsetup-generator` out of `systemd`, so `--no-install-recommends` previously omitted it and caused `/etc/crypttab` mounts to time out on reboot) and updated `config/maus-tunnel.service` (`StartLimitIntervalSec=0`, `Restart=always`) so the Tailscale loopback tunnel keeps retrying until VM SSH is ready instead of entering `failed` state after host boot.

## [2.0.1] - 2026-12-12

### Changed
- **English codebase & bilingual documentation**: translated all Python/Bash code comments, docstrings, CLI output, templates, configuration examples, tests, and primary root/`docs/` documentation to **English**, while preserving the complete **Spanish** documentation mirror at [README.es.md](README.es.md) and `docs/es/`.

### Fixed
- **Debian 13 cloud image download**: normalized versioned filenames (`debian-13-genericcloud-amd64-<build>.qcow2`) in default config and `install.sh` (`b2c0275`).
- **Non-root permissions & `runuser`**: routed `/etc/maus-homeserver/manifest.json` updates through `maus_as_root`, fixed host `ssh/`/`cache/`/`log/` ownership in `maus_ensure_host_dirs`, and added `cd /` + `env -C /home/omb` across all `runuser -u omb` calls (`6c5cc06`, `dc6f71f`).
- **Preflight & swap idempotency**: accounted for own running `maus` VM memory in `preflight.sh` (`0feb933`) and checked `swapon` via resolved `/dev/dm-*` device paths (`a2afa0c`).
- **Podman Quadlet service start**: replaced `systemctl --user enable --now` with `systemctl --user restart` for generated unit `openmausbot.service` (`fb0a818`).
- **Caddy Tailscale Serve listener**: switched `:8080` + `bind 127.0.0.1` in `scripts/lib/render.py` to accept Tailscale Serve's `Host` header while rejecting mismatched hosts with `421` (`a1fa1be`).
- **Restic backup tar exclusions**: POSIX single-quoted `--exclude` arguments over SSH so patterns with spaces (`Code Cache`) are not split (`cec6273`).
- **Minor utility hardening**: updated `scripts/connect.sh` to prefer `/usr/local/libexec/maus-homeserver/tunnel.sh`, extended `scripts/diag-export.sh` to redact `*.ts.net` names, removed unused Python imports and obsolete redirect stubs, and synced `config/maus-guard.nft` with its template.

### Added
- **Technical Architecture & ADRs**: added `ARCHITECTURE.md` with 7 Mermaid diagrams and 7 ADRs in `docs/adr/`.
- **Comprehensive Guides & Standards**: added `docs/configuracion.md` (46 config keys, env overrides, ports, FHS paths, logs), `BACKLOG.md`, `ROADMAP.md`, `CONTRIBUTING.md`, `.editorconfig`, and GitHub PR/Issue templates.
- **CI & Automated Checks**: added `python3 -m py_compile` to CI, Markdown relative link validation in `tests/test_static_security.py`, and template-vs-config parity checks in `tests/test_render_config.py`.

## [2.0.0] - 2026-12-11

### Fixed
- **Reliable UEFI boot on Debian 13 genericcloud**: reproduced and resolved SeaBIOS `-vga none` GRUB boot loop by migrating to Q35 + UEFI (OVMF), serial console logging, and explicit `network-config` in `seed.iso`.
- **Full separation of code and state**: removed `.state/` inside the repository in favor of system FHS paths (`/etc/maus-homeserver`, `/var/lib/maus-homeserver`, `/var/cache/maus-homeserver`, `/var/log/maus-homeserver`, `/var/lib/libvirt/images/maus`).
- **Idempotent preflight**: `scripts/preflight.sh` recognizes manifest-owned `maus-isolated` / `virbr-maus` while rejecting external conflicts.
- **PII sanitization**: removed real usernames, passwords, and LAN IPs from tracked code and docs.

### Added
- Official rootless Podman Quadlet deployment pinned by immutable `@sha256:...` digest (`podman-remote` 5.8.3 SHA-256 verified).
- Separated `system.qcow2` (30 GiB) and LUKS2-encrypted `data.qcow2` (50 GiB, `standard` and `strict` profiles) with fail-closed mount guard and ephemeral encrypted swap.
- Dedicated `inet maus_guard` firewall table and fail-closed watchdog (`maus-guard-watchdog.timer`).
- Single loopback Caddy TLS proxy with optional Tailscale Serve integration, `OMB_OFF_THE_GRID=1` privacy defaults, pull-only Restic backups, guarded weekly auto-updater with rollback, manifest-driven `uninstall.sh`, `mausctl` CLI, complete test suite, and GitHub Actions CI.

## [0.1.0] - 2026-12-11
- Initial staged KVM + Podman prototype (`f792582`, `4245a89`, `fd59100`).
