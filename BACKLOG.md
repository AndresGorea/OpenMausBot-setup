> **Language / Idioma:** **English** | [Español](docs/es/BACKLOG.md)

# Technical & Product Backlog — Maus Home Server

Living inventory of verified capabilities, partial features, technical debt, and prioritized future work. **Verified functionality** is strictly separated from **future proposals**.

---

## 1. Current Capability Inventory

### 1.1 Implemented and Verified (Physical Debian 13 Server + Automated KVM/E2E Suite)

- Idempotent, resumable 15-phase installer (`install.sh` + `resume.sh` + `state.py` + `manifest.json`).
- Read-only host preflight with IPv4 conflict detection and safe own-VM/network reuse (`preflight.sh`).
- Reliable headless Debian 13 VM boot with UEFI (OVMF) + Q35 + NoCloud `cloud-init` (`network-config` v2 by MAC) + serial console logging.
- Separated `system.qcow2` (30 GiB) and `data.qcow2` (50 GiB `virtio-MAUS_DATA`), LUKS2 encryption (`standard` keyfile and `strict` manual `mausctl unlock`), plus ephemeral encrypted swap.
- Dedicated `nftables` table `inet maus_guard` (never calling `flush ruleset`) paired with `maus-guard-watchdog.timer` fail-closed protection.
- Rootless Podman Quadlet (`omb` user with no `sudo`) running `ghcr.io/milind-soni/openmausbot@sha256:...` with `OMB_OFF_THE_GRID=1` and cgroup caps (`MemoryMax=3072M`, `TasksMax=1024`, `ShmSize=512m`).
- Single loopback Caddy proxy inside the VM (`https://localhost:8443` and `:8080` enforcing Tailscale `Host`).
- Tailscale Serve integration (`mausctl tailscale apply|status|off` + `maus-tunnel.service`), live-verified returning `HTTP/2 200` on `/api/health` and working pairing via `mausctl pair`.
- Encrypted pull-only Restic backups (`mausctl backup`, daily/weekly/monthly retention, 5% data check), live-verified on physical server.
- Unified `mausctl` CLI, sanitized `diag-export.sh`, and manifest-driven uninstaller (`--plan`, `--keep-data`, `--purge-data`, `--remove-packages`).
- Automated test suite (22 Python tests + 4 real KVM/UEFI boot tests in `tests/test_kvm_boot.sh`), GitHub Actions CI, and reproducible packaging (`package-release.sh`).

### 1.2 Implemented & Tested in Mocks (Pending Physical Hardware Verification)

- Live weekly auto-update cycle (`maus-update.timer` / `guest-update.sh` / `release-select.py`) against a newly published GHCR release and live rollback.
- Full `mausctl restore` drill on production server.
- Sustained load & memory profiling with active `trycua/xfce-cua` private desktop + `mausctl desktop-tools` on 8 GiB host.
- Default **SSH tunnel + Caddy internal CA (`scripts/connect.sh` + `mausctl cert-export`)** end-to-end test from an external client PC.
- Live negative `inet maus_guard` firewall probes from inside the VM toward real host LAN and Tailscale IPs.
- Full host reboot test using `strict` LUKS2 profile with interactive `mausctl unlock`.

### 1.3 Partial or Experimental

- **Internal `OMB_BOT_BOX=1` sandboxing**: conditionally supported upstream under Podman, disabled by default (`bot box: off (podman)`), pending compatibility verification if manually enabled.
- **Webhook receiver (`ENABLE_WEBHOOKS=1`)**: `/hooks/*` routing exists in Caddy, disabled (`404`) by default unless explicitly opted in.

---

## 2. Known Limitations, Bugs, and Technical Debt

| Type | Observed Behavior in Current Codebase | Impact | Reference |
|---|---|---|---|
| **Technical limitation** | `guest-bootstrap.sh`, `guest-maintenance.sh`, and `unlock-data.sh` assert `$(hostname -s) == maus`, preventing custom `VM_NAME` values without editing guest scripts. | Medium (blocks custom VM names). | `MHS-001` |
| **Network boundary** | `inet maus_guard` blocks LAN/host/VPN/reserved IPv4 and IPv6, but permits public Internet egress (required for AI/web); cannot stop HTTPS exfiltration or host `root` compromise. | By design. | [docs/modelo-amenazas.md](docs/modelo-amenazas.md) |
| **Operational risk** | Default `BACKUP_REPO` sits on the same physical host drive; NVMe failure or host compromise affects both VM and local backups unless replicated off-host. | High if not copied off-host. | `MHS-002` |
| **UX friction** | `mausctl doctor` and `mausctl status` call `virsh`/`nft` via `sudo`; expired `sudo` cache in non-interactive shells produces misleading `[FAIL]` lines. | Low-Medium. | `MHS-003` |
| **Caddy tech debt** | `Caddyfile` disables `admin off`, so `systemctl reload caddy` fails on `:2019`; internal scripts use `restart caddy`, but a manual `reload` still fails. | Low. | `MHS-004` |
| **Legacy Git history** | Initial v0.1 prototype commits (`f792582`..`fd59100`) remain in history by policy; clean via `--orphan` or `git filter-repo` before making the repo public. | High before public release. | [docs/seguridad.md](docs/seguridad.md) |
| **Local ShellCheck gap** | Hosts without `shellcheck` installed skip `test_shellcheck_if_installed` locally; enforced strictly in GitHub Actions CI. | Low. | [docs/pruebas.md](docs/pruebas.md) |

---

## 3. Prioritized Backlog

### High / Critical Priority

| ID | Category | Task | Description | Status | Priority | Complexity | Dependencies | Acceptance Criteria |
|---|---|---|---|---|---|---|---|---|
| `MHS-001` | Reliability | Parameterize guest hostname guard | Replace hardcoded `$(hostname -s) == maus` in `guest-bootstrap.sh`, `guest-maintenance.sh`, and `unlock-data.sh` with `VM_NAME` read from `/etc/maus-homeserver/maus-homeserver.conf`. | Pending | High | Low | None | Installing with `VM_NAME=maus-test` succeeds end-to-end and passes unit tests. |
| `MHS-002` | Security / DR | Native remote Restic target support (SFTP / rclone / NAS) | Extend `config.sh` + `backup.sh` + `restore.sh` to support `sftp:` / `rest:` repositories and host credentials under `/var/lib/maus-homeserver/`. | Pending | High | Medium | None | Encrypted backups and restores succeed against a remote repo with unit/E2E coverage. |
| `MHS-005` | Testing | Complete remaining physical server checklist | Execute live firewall negative checks, `trycua/xfce-cua` memory profiling on 8 GiB, `mausctl restore`, and external SSH client tunnel checks. | In progress | High | Low | Physical server | Every item in [docs/pruebas.md](docs/pruebas.md) has observed real-hardware results recorded. |

### Medium Priority

| ID | Category | Task | Description | Status | Priority | Complexity | Dependencies | Acceptance Criteria |
|---|---|---|---|---|---|---|---|---|
| `MHS-003` | UX / Observability | Clear `sudo` permission warnings in `doctor` and `status` | Detect failed non-interactive `sudo` calls and emit `[WARN] sudo privileges required` instead of false `[FAIL]` messages. | Pending | Medium | Low | None | Running `mausctl doctor` without `sudo` cache or TTY prints `[WARN]` accurately. |
| `MHS-004` | Reliability | Systemd drop-in for `caddy.service` inside VM | Add drop-in override for `ExecReload` or clean `caddy validate` behavior compatible with `admin off`. | Pending | Medium | Low | None | `systemctl reload caddy` succeeds cleanly or safely restarts after validation. |
| `MHS-006` | Security | Optional Cosign OCI signature check in updater | Verify upstream Cosign signatures in `guest-bootstrap.sh` and `guest-update.sh` if/when `milind-soni/OpenMausBot` publishes them. | Proposed | Medium | Medium | Upstream GHCR | Signature verification passes before `podman pull` / digest switch. |
| `MHS-007` | Operations | `mausctl rotate-ssh` for `guest_ed25519` | Automate admin SSH key rotation between host and guest without reinstalling the VM. | Proposed | Medium | Medium | None | `mausctl rotate-ssh` rotates key, updates `authorized_keys`, verifies SSH, and retires old key. |

### Low Priority

| ID | Category | Task | Description | Status | Priority | Complexity | Dependencies | Acceptance Criteria |
|---|---|---|---|---|---|---|---|---|
| `MHS-008` | UX | Structured JSON output in `mausctl status --json` | Emit machine-readable JSON health/resource metrics for external monitoring scripts. | Proposed | Low | Low | None | `mausctl status --json` outputs valid JSON covered by unit tests. |
| `MHS-009` | Maintenance | Highlight missing local `shellcheck` in `tests/run_all.sh` | Print an explicit warning when `shellcheck` is skipped locally. | Proposed | Low | Low | None | Clear warning printed without breaking minimal dev environments. |
| `MHS-010` | Public release | Pre-publication orphan-branch helper checklist | Document/assist squashing legacy v0.1 history prior to switching the GitHub repo from private to public. | Proposed | Low | Low | Owner decision | Verified clean history export steps with zero impact while repo stays private. |
