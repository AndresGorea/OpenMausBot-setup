> **Language / Idioma:** **English** | [Español](es/pruebas.md)

# Automated Testing & Real-Hardware Validation Plan

## 1. Running Tests

```bash
# Full suite (static security, unit tests, mocked E2E, and real KVM/UEFI if /dev/kvm exists)
bash tests/run_all.sh

# Python suite only
python3 -m unittest discover -s tests -v

# Python bytecode syntax compilation
python3 -m py_compile scripts/lib/*.py scripts/release-select.py tests/*.py

# Static security, PII/secret, and Markdown link audit
python3 tests/test_static_security.py

# Real KVM UEFI boot, cloud-init, and data.qcow2 persistence tests
bash tests/test_kvm_boot.sh
```

---

## 2. Test Suite Matrix

| Suite | What It Verifies | Requirements |
|---|---|---|
| `tests/test_static_security.py` | `bash -n`, `shellcheck` (if installed), `xmllint`, `nft -c -f` in `userns`, systemd units, config example load/validate, valid relative Markdown links, and anti-PII/secret/binary audit | Standard (unprivileged, no KVM) |
| `tests/test_release.py` | Stable release selection, 48 h cooldown, fast-track, prerelease/draft exclusion, no downgrades | Python 3 |
| `tests/test_state_manifest.py` | Atomic phase state machine (`state.json`) and persistent manifest (`manifest.json`) | Python 3 |
| `tests/test_render_config.py` | Strict `maus-homeserver.conf` validation, default template↔config parity (`nft`, XML, timer), `Caddyfile` (`ssh` & `tailscale`), `cloud-init` | Python 3 / Bash |
| `tests/test_installer_e2e.py` | `install.sh --check/--plan/--apply`, route/VM conflicts, `flock` lock, resume after interruption, `data.qcow2` preservation, `uninstall.sh --plan/--keep-data/--purge-data/--remove-packages` | Bash + Python 3 (in `/tmp`) |
| `tests/test_updater_backup.py` | Update guards (active desktop, low disk, invalid digest, `root` user rejection, health failure + full rollback) and mocked encrypted Restic backup/restore cycle | Bash + Python 3 |
| `tests/test_kvm_boot.sh` | **Real KVM tests**: reproduces SeaBIOS `-vga none` boot loop, verifies UEFI (OVMF) + Q35 + `seed.iso` + SSH + `virtio-MAUS_DATA`, preserves data after full `system.qcow2` replacement, confirms fail-closed `data.qcow2` absence detection | `/dev/kvm` + QEMU + OVMF |

---

## 3. Adding New Tests

- Add Python unit/regression modules as `tests/test_<name>.py` using `unittest.TestCase` (auto-discovered by `unittest discover`).
- Keep tests unprivileged using `tempfile.TemporaryDirectory()`, `MAUS_ROOT_PREFIX`, and the overrides listed in [docs/configuracion.md](configuracion.md).
- Never embed personal usernames, real LAN IPs, or real tailnet hostnames in test fixtures (forbidden patterns live solely inside `tests/test_static_security.py`).

---

## 4. Verified Results (Automated Suite + Physical Debian 13 Server)

### 4.1 Automated + Real KVM Suite
- **`python3 -m unittest discover -s tests -v`**: `22` tests run (`21` passed, `1` skipped locally when `shellcheck` is absent; `shellcheck` runs mandatory in `.github/workflows/ci.yml`).
- **`bash tests/test_kvm_boot.sh`**: **4/4** real KVM/UEFI checks passed against `debian-13-genericcloud-amd64-20261209-2687.qcow2`.
- **GitHub Actions CI (`.github/workflows/ci.yml`)**: `bash -n`, `shellcheck -x -S warning`, `xmllint`, `sudo nft -c -f`, `py_compile`, 22 Python tests, and clean reproducible `.zip` packaging all green.

### 4.2 Verified on Physical Debian 13 Hardware (`8 GiB` RAM)
- Full idempotent installation via `./install.sh --apply --access tailscale --tailscale-fqdn <node>.ts.net` (SHA-512 image check, UEFI OVMF boot, `cloud-init`, LUKS2 `data.qcow2`, encrypted swap, rootless Podman 5.4.2, `podman-remote` 5.8.3 SHA-256, `ghcr.io/milind-soni/openmausbot@sha256:524ea3...`).
- **Observed idle footprint**:
  - Host (`7.5 GiB` usable): `2.6 GiB` `MemAvailable` with the VM running.
  - Guest (`3.3 GiB` usable): `673 MiB` used (`2.7 GiB` available), `system.qcow2` `5.7 GiB / 30 GiB` (21%), `data.qcow2` `56 MiB / 49 GiB` (1%).
- **`mausctl doctor`**: `0` critical issue(s).
- **Tailscale Serve + Caddy `:8080`**: `curl https://<node>.ts.net/api/health` → `HTTP/2 200` (`{"app":"openmausbot"}`) + verified pairing via `mausctl pair`.
- **Pull-only Restic backup (`mausctl backup`)**: completed and verified (`check --read-data-subset=5%`).

---

## 5. Remaining Checks on Final Physical Hardware

The following scenarios pass in mocked tests and remain **pending direct execution on the physical server**:

1. **Live negative firewall checks (`inet maus_guard`)**: verify timeout/drop and counter increments in `sudo nft list table inet maus_guard` when probing gateway (`192.168.247.1:22`), host LAN IP, and host Tailscale IP from `mausctl guest`; verify no ports (`8443`, `8799`, `8800`, `18799`) listen on LAN.
2. **Private desktop under load on 8 GiB**: launch 1 `trycua/xfce-cua` desktop (`2 GiB` / `2 CPU`), test browser & `mausctl desktop-tools`, and record host RAM/swap usage.
3. **External client SSH tunnel (`./scripts/connect.sh` + `mausctl cert-export`)** under `ACCESS_MODE=ssh`.
4. **Live `mausctl restore`** and weekly release update against a live GHCR release (`mausctl update now`).
5. **Full physical host reboot under `strict` profile** verifying interactive `mausctl unlock`.
