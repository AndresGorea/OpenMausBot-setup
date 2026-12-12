> **Language / Idioma:** **English** | [Español](docs/es/ROADMAP.md)

# Roadmap — Maus Home Server

Versioned evolution plan distinguishing **completed, verified releases** from **proposed future milestones**.

---

## Completed Releases

### `v2.0.0` (2026-12-11) — Full Rebuild & Isolated Runtime
- Reliable headless boot with **UEFI (OVMF) + Q35** and explicit `cloud-init` `network-config`.
- Separated `system.qcow2` (30 GiB) and **LUKS2**-encrypted `data.qcow2` (50 GiB, `standard` and `strict` profiles) + ephemeral encrypted swap.
- Official **OpenMausBot** deployment via **rootless Podman Quadlet** (`@sha256` digest-pinned) and `OMB_OFF_THE_GRID=1`.
- Dedicated `nftables` table `inet maus_guard` with fail-closed watchdog.
- Single loopback Caddy proxy, SSH tunnel and **Tailscale Serve** support, pull-only Restic backups, and cooldown/rollback updater.
- Spanish documentation, GitHub Actions CI, and Python + real KVM/UEFI test suite.

### `v2.0.1` (2026-12-12) — Physical Server Stabilization, Consolidation & Bilingual Release
- Real-hardware fixes verified on Debian 13 + Tailscale Serve:
  - Official versioned Debian 13 image naming (`debian-13-genericcloud-amd64-<build>.qcow2`) and non-root `manifest.json` updates.
  - Safe `runuser -u omb` invocation (`cd /` + `env -C /home/omb`).
  - Own-VM memory check in `preflight.sh` and `/dev/dm-*` idempotent swap detection.
  - Generated Quadlet unit startup via `systemctl --user restart`.
  - Caddy `:8080` + `bind 127.0.0.1` listener matching Tailscale Serve `Host` header (`421` otherwise).
  - POSIX single-quoting for `tar` `--exclude` patterns containing spaces (`Code Cache`) in `backup.sh`.
- Full technical consolidation and bilingual layout:
  - English codebase, comments, docstrings, CLI messages, configs, templates, and primary docs (`README.md`, `ARCHITECTURE.md`, `docs/adr/`, `docs/configuracion.md`, `BACKLOG.md`, `ROADMAP.md`, `CONTRIBUTING.md`, GitHub templates, `.editorconfig`) with complete Spanish documentation preserved in `README.es.md` and `docs/es/`.

---

## Proposed Future Releases

### `v2.1.0` — Full Physical Validation & Operational Polish *(Proposed)*
- **`MHS-005`**: Complete remaining live hardware checks (firewall negative tests, `trycua/xfce-cua` memory load on 8 GiB, `mausctl restore`, client SSH tunnel).
- **`MHS-001`**: Support custom `VM_NAME` values dynamically in guest scripts.
- **`MHS-003` & `MHS-004`**: Improve non-interactive `sudo` diagnostics in `doctor` and Caddy reload ergonomics.

### `v2.2.0` — Off-Host Restic Backups & Key Rotation *(Proposed)*
- **`MHS-002`**: Native remote Restic targets (`sftp:` / NAS) to eliminate single-disk failure risk.
- **`MHS-007`**: Guided `guest_ed25519` SSH key rotation (`mausctl rotate-ssh`).
- **`MHS-008`**: Machine-readable `mausctl status --json`.

### `v3.0.0` — Supply-Chain Verification & Inner Sandboxing *(Proposed)*
- **`MHS-006`**: Cosign OCI signature verification when published upstream.
- Full compatibility evaluation of `OMB_BOT_BOX=1` under rootless Podman.

> [!NOTE]
> Detailed task descriptions, priorities, and acceptance criteria (`MHS-XXX`) live in [BACKLOG.md](BACKLOG.md).
