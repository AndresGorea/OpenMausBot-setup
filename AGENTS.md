# AGENTS.md — Coding Agent Guide

## Repository Purpose

`maus-homeserver` installs, hardens, operates, and cleanly uninstalls a private self-hosted environment for **OpenMausBot** on a physical Debian 13 (`x86_64`) server running **exclusively** an isolated KVM/QEMU virtual machine containing rootless Podman, OpenMausBot, private desktops (`localVm`), Caddy TLS, and maintenance automation.

## Architecture Summary

- **Debian 13 Host**: KVM/QEMU + `libvirt` (`maus-isolated` NAT), dedicated `nftables` table `inet maus_guard`, fail-closed watchdog, `systemd` units (`maus-vm`, `maus-guard-watchdog`, `maus-backup`, `maus-tunnel`), encrypted pull-only Restic backups, and `mausctl` CLI.
- **Debian 13 Guest (`maus`, `192.168.247.10`)**: UEFI firmware (OVMF), separated `system.qcow2` (30 GiB) + `data.qcow2` (`serial=MAUS_DATA`, 50 GiB, LUKS2 + ext4 at `/var/lib/maus-data`), ephemeral encrypted swap (`/dev/urandom`), unprivileged `omb` user (no `sudo`), rootless Podman + `openmausbot.container` Quadlet pinned by `@sha256:...` digest, single loopback Caddy TLS, `unattended-upgrades`, and `maus-update.timer`.

## Non-Negotiable Constraints

1. **Never install OpenMausBot on the host** or mount the host Podman/Docker socket or host directories inside the VM.
2. **Never run `nft flush ruleset`**: operate strictly on `table inet maus_guard`.
3. **Never store state, keys, certificates, or VM disks inside the Git repository**: use FHS paths (`/etc/maus-homeserver`, `/var/lib/maus-homeserver`, `/var/cache/maus-homeserver`, `/var/log/maus-homeserver`, `/var/lib/libvirt/images/maus`). Isolated tests may set `MAUS_ROOT_PREFIX` under `/tmp`.
4. **Never reformat `data.qcow2` if it already has a LUKS2 header or `MAUS_DATA` label**: always preserve existing data unless explicit `--purge-data --confirm-purge` is passed.
5. **Never commit personal data, real LAN IPs, real tailnet IDs, passwords, or keys** in code, docs, or commit messages.
6. **Never rewrite existing Git history without explicit user approval**.
7. **Never fabricate test outputs or hide errors**. Explicitly state whenever a check requires real physical hardware rather than mocks.

## Coding and Documentation Conventions

- All Bash scripts use `#!/usr/bin/env bash` and `set -euo pipefail`.
- Never use `eval` on external inputs or `source` directly on user-editable configuration files; use the allowlisted parser in `scripts/lib/config.sh`.
- Validate arguments, paths, names, ports, and CIDRs before calling `virsh`, `nft`, `ssh`, `podman`, or `rm`.
- Write state, unit, and config files atomically (`mktemp` + `chmod` + `mv` / `install`, or `mkstemp` + `os.replace`).
- **Language rule**: all source code, docstrings, comments, CLI messages, configs, templates, and tests are in **English**. Primary documentation (`README.md`, `ARCHITECTURE.md`, `docs/`) is in **English**, with a synchronized **Spanish** translation kept in `README.es.md` and `docs/es/`.

## Documentation & Change Workflow

Every change must leave the repository installable, understandable, and maintainable without prior context:

- **Docs follow code**: document any new or changed command, flag, config key, port, path, or unit in the relevant doc (`docs/configuracion.md` for parameters) in **both** English and Spanish (`docs/` + `docs/es/`, `README.md` + `README.es.md`). Keep relative links valid.
- **No duplication**: cross-reference instead of copying content between documents.
- **Architecture**: update `ARCHITECTURE.md` (Mermaid diagrams) when components or flows change; add an ADR in `docs/adr/` for non-trivial technical decisions.
- **Planning**: keep `BACKLOG.md` / `ROADMAP.md` honest — never mark something as implemented or verified unless it actually is; distinguish mocked tests from real-hardware checks.
- **Code docs**: docstrings/comments explain *why* (constraints, edge cases, non-obvious decisions), not *what*. No redundant comments.
- **Changelog**: add entries under `## [Unreleased]` in `CHANGELOG.md` (Keep a Changelog + SemVer).
- **Commits**: Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`, `test:`), logically grouped, no PII in messages. Commit author must be the repository owner's configured Git identity.
- **Before pushing**: run `bash tests/run_all.sh`, review `git status` / `git diff` for secrets or stray files, push without `--force` (unless the owner explicitly requests a history rewrite), and confirm GitHub Actions CI is green.
- **Real-server fixes**: when a bug is found on real hardware, add a regression test where feasible and a troubleshooting entry in `docs/resolucion-problemas.md`.
- **Minimal scope**: no unrequested features, dependencies, files, or refactors; prefer the simplest robust solution.

## Validation Commands

```bash
# Full suite (static security, unit tests, mocked E2E, and real KVM/UEFI if /dev/kvm exists)
bash tests/run_all.sh

# Python tests only
python3 -m unittest discover -s tests -v

# Python bytecode compilation check
python3 -m py_compile scripts/lib/*.py scripts/release-select.py tests/*.py

# Static security, PII/secret, Bash syntax, XML, nftables, and Markdown link audit
python3 tests/test_static_security.py

# Real KVM UEFI boot and data.qcow2 persistence tests
bash tests/test_kvm_boot.sh

# Clean reproducible distribution ZIP
./scripts/package-release.sh
```

## Acceptance Criteria

- `tests/run_all.sh` exits `0`.
- `unshare -Urn nft -c -f config/maus-guard.nft` (or `sudo nft -c -f` in CI) passes without errors.
- `xmllint --noout config/network.xml` validates without errors.
- `tests/test_kvm_boot.sh` reproduces the SeaBIOS `-vga none` failure, confirms UEFI OVMF boot with `cloud-init` + SSH, verifies data persistence across `system.qcow2` replacement, and confirms fail-closed `data.qcow2` absence detection.
- `./scripts/package-release.sh` generates a clean `.zip` free of secrets, local state, or VM binaries.
