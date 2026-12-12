# Execution Plan — Maus Home Server v2.0.1

Living record of milestones, code/documentation changes, test results, technical decisions, and remaining items.

---

## Milestone 0: Initial Audit & Boot Failure Reproduction (Completed)

- **Objective**: Inspect prototype v1, verify upstream `milind-soni/OpenMausBot` (`main` / `v0.1.202`, Apache-2.0), and reproduce the `Booting 'Debian GNU/Linux'` hang in KVM.
- **Results**: Confirmed SeaBIOS + `-vga none` triggers an infinite GRUB reboot loop on `debian-13-genericcloud-amd64.qcow2`, whereas **UEFI (OVMF) + `-vga none` + Q35** boots Linux `6.12.121+deb13-cloud-amd64`, finishes `cloud-init`, and brings up SSH in ~6 s.
- **Key Decisions**: Adopt UEFI OVMF + Q35 and upstream's official rootless Podman Quadlet deployment pinned by `@sha256:...`.

## Milestone 1–7: v2.0.0 Rebuild, Security Hardening, Tests & CI (Completed)

- Implemented parameterized `config/maus-homeserver.conf.example`, `scripts/lib/{common.sh,config.sh,state.py,render.py}`, `install.sh`, `uninstall.sh`, `preflight.sh`, `resume.sh`, `vm-start`, `vm-stop`, `guard-watchdog.sh`, `guest-bootstrap.sh`, `guest-maintenance.sh`, `guest-update.sh`, `release-select.py`, `unlock-data.sh`, `backup.sh`, `restore.sh`, `tailscale-setup.sh`, `mausctl`, and full test suite + GitHub Actions CI.

## Milestone 8: Real Debian 13 Hardware Validation & Fixes (Completed)

- **Objective**: Deploy on physical Debian 13 hardware (8 GiB RAM) with Tailscale Serve HTTPS and resolve real-world deployment edge cases.
- **Fixes Applied**: `b2c0275` (versioned Debian cloud image name), `6c5cc06` (non-root manifest/backup/console permissions), `dc6f71f` (`cd /` + `env -C /home/omb` for `runuser`), `0feb933` (own running VM memory check), `a2afa0c` (`/dev/dm-*` swap idempotency), `fb0a818` (`systemctl --user restart` for generated Quadlet unit), `a1fa1be` (Caddy `:8080` + `bind 127.0.0.1` Tailscale `Host` matching), `cec6273` (POSIX quoting for `tar` `--exclude` with spaces).
- **Results**: `mausctl doctor` `0` critical issues, `https://<node>.ts.net/api/health` returning `HTTP/2 200` (`{"app":"openmausbot"}`), `mausctl pair` working from external browser, and encrypted Restic backup verified.

## Milestone 9: Consolidation, Bilingual Docs (EN Root + ES Mirror), & Standardization (Completed)

- **Objective**: Complete dead-code cleanup, add docstrings, create `ARCHITECTURE.md` (7 Mermaid diagrams), 7 ADRs (`docs/adr/`), `docs/configuracion.md`, `BACKLOG.md`, `ROADMAP.md`, `CONTRIBUTING.md`, GitHub templates, `.editorconfig`, translate all code/comments/CLI/tests and primary docs to English, and preserve the full Spanish mirror in `README.es.md` and `docs/es/`.
