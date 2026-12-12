> **Language / Idioma:** **English** | [Español](es/escritorios.md)

# Private Desktops & Tool Profiles

## OpenMausBot Managed Desktops

OpenMausBot creates isolated XFCE desktops via rootless Podman using digest-pinned `docker.io/trycua/xfce-cua` via `podman-remote` and `OMB_LOCAL_VM_PATH_MAP`.

- Initial defaults written to `/var/lib/maus-data/openmausbot/.openmausbot/config.json`:
  - `mode: "per-bot"`, `maxInstances: 1`, `memoryGb: 2`, `cpus: 2`, `idleTimeoutMinutes: 60`.
- Uses the official container browser directly without installing redundant browsers or a second VM desktop.
- `/home/cua/workspace` and browser profiles persist inside `/var/lib/maus-data/openmausbot`.

## Utility Profiles (`desktop-tools.sh`)

Install common tools into an active desktop container directly from the host:

```bash
mausctl status                                   # Find active desktop container name
mausctl desktop-tools CONTAINER_NAME recommended
```

Available profiles:

- **`basic`**: `thunar`, `mousepad`, `git`, `curl`, `wget`, `jq`, `sqlite3`, `zip`, `unzip`, `p7zip-full`, `htop`.
- **`office`**: `basic` + `libreoffice-writer`, `libreoffice-calc`, `libreoffice-impress`, `evince`, `ristretto`, `poppler-utils`.
- **`dev`**: `basic` + `python3`, `python3-venv`, `python3-pip`, `build-essential`, `ripgrep`.
- **`multimedia`**: `basic` + `ffmpeg`, `imagemagick`, `tesseract-ocr`, `tesseract-ocr-spa`, `tesseract-ocr-eng`.
- **`recommended`** *(default)*: `basic` + `office` + `multimedia`.

## Reapplying Tools After Container Recreation

APT packages installed inside the ephemeral container rootfs do not survive container recreation (even though `/home/cua/workspace` persists):

1. `desktop-tools.sh` persists the selected profile at `/home/cua/workspace/.maus-desktop-profile` and writes `/home/cua/workspace/bin/reapply-desktop-tools.sh`.
2. After recreating a desktop, re-run `mausctl desktop-tools NEW_CONTAINER recommended` idempotently.
3. For occasional user tools, prefer `~/.local/bin` or `pip install --user` inside `/home/cua/workspace`.
