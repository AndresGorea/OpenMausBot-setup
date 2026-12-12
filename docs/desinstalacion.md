> **Language / Idioma:** **English** | [Español](es/desinstalacion.md)

# Safe and Complete Uninstallation

## Available Modes (`uninstall.sh` or `mausctl uninstall`)

| Mode | Removed | Preserved |
|---|---|---|
| `--plan` | Nothing (dry run) | Entire system |
| `--keep-data` *(default)* | Project `systemd` units/timers, `maus` VM (`--nvram`), `maus-isolated` network, `inet maus_guard` table, `/usr/local/` scripts, caches, `system.qcow2` | `data.qcow2`, Restic `BACKUP_REPO`, Tailscale, SSH, host firewall rules, preexisting packages |
| `--purge-data` | Everything above **plus** `data.qcow2`, `BACKUP_REPO`, admin SSH keys, logs, and `/etc/maus-homeserver` | Tailscale, SSH, unrelated host firewall rules and libvirt resources |

## Recommended Usage

```bash
# 1. Dry-run first
./uninstall.sh --plan

# 2. Uninstall while keeping persistent data and backups (default)
./uninstall.sh --keep-data

# 3. Irreversible full wipe (asks for DELETE_DATA or --confirm-purge)
./uninstall.sh --purge-data
```

## Optional APT Package Removal (`--remove-packages`)

When `--remove-packages` is specified, the uninstaller reads `installed_packages` from `/etc/maus-homeserver/manifest.json`, protects core system packages (`openssh-client`, `openssh-server`, `tailscale`, `nftables`, `curl`, `python3`, `ca-certificates`), verifies zero reverse dependencies via `apt-cache rdepends --installed`, and dry-runs `apt-get --simulate remove` before removing anything. It never runs blind `apt-get autoremove`.
