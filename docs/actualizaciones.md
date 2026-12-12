> **Language / Idioma:** **English** | [Español](es/actualizaciones.md)

# Automatic Updates

## 1. OpenMausBot (`maus-update.timer`)

- **Schedule**: weekly (`Sun *-*-* 04:00:00` + 15 min random delay), executed as unprivileged user `omb`.
- **Release Selection (`scripts/release-select.py`)**:
  - Evaluates only stable `vX.Y.Z` tags (excludes drafts, pre-releases, and downgrades).
  - Enforces a **48-hour cooldown** after publication (`UPDATE_COOLDOWN_HOURS=48`, bypassable only via `--security-tag vX.Y.Z`).
  - Pulls official digest-pinned `ghcr.io/milind-soni/openmausbot@sha256:...` images (never `git pull` or source builds).
- **Safety Guards & Rollback**:
  - `flock` lock, `in-progress` guard, defers if `apt-get`/`unattended-upgrade` is active, defers if any private desktop (`com.openmausbot.local-vm=1`) is running, verifies free RAM (`>= 768 MiB`) and disk (`>= 2*data + 4 GiB`), and **blocks** any candidate image configuring `User=root` or UID `0`.
  - Takes a local consistent SQLite + `tar` snapshot before updating `.env` and Quadlet unit; rolls back automatically if `/api/health` fails twice.

## 2. Guest OS and Physical Host Updates

- **Debian 13 Guest**: `unattended-upgrades` applies security patches automatically with `Automatic-Reboot "false"`. `mausctl status` and `mausctl doctor` warn when `/var/run/reboot-required` exists so you can reboot cleanly via `mausctl restart`.
- **Physical Host**: this project does **not** alter host-wide automatic update policies to avoid disrupting other host services; apply host Debian updates per your regular schedule.
