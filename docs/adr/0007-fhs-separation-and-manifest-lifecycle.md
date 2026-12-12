# ADR-0007: Host FHS Separation and Manifest-Driven Installer/Uninstaller Lifecycle

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

Prototype v1 kept `.state/`, SSH keys, and VM disks inside the Git checkout and relied on relative paths. That risked leaking secrets into Git, coupled runtime services to checkout location, and lacked an exact inventory for safely uninstalling on a shared server.

## Decision

1. Keep the Git repository 100% free of runtime state, keys, certs, and VM disks via `.gitignore` and `tests/test_static_security.py`.
2. Deploy code and state under standard system FHS directories (overridable via `MAUS_ROOT_PREFIX` in tests):
   - Installed code: `/usr/local/libexec/maus-homeserver/`, `/usr/local/sbin/maus-*`, `/usr/local/bin/mausctl`.
   - Config & manifest: `/etc/maus-homeserver/`.
   - State, SSH keys, backups: `/var/lib/maus-homeserver/`.
   - Cache, logs, disks: `/var/cache/maus-homeserver/`, `/var/log/maus-homeserver/`, `/var/lib/libvirt/images/maus/`.
3. Record preexisting vs. project-installed packages, systemd units, paths, and libvirt names in `/etc/maus-homeserver/manifest.json` so `uninstall.sh` removes only project resources safely.
4. Parse config via allowlisted `case` assignment without `eval` (`scripts/lib/config.sh`) and write state/manifest JSON atomically (`mkstemp` + `os.replace`).

## Alternatives Considered

- **Sourcing `.conf` / `.env` directly in Bash**: vulnerable to arbitrary command execution on malformed/edited files.
- **`apt-get autoremove` on uninstall**: unsafe on shared multi-service hosts.

## Consequences

- Installed services run independently of the Git checkout.
- Updating scripts in the Git clone requires running `./install.sh --apply` (or reinstalling scripts) to update `/usr/local/libexec/maus-homeserver/`.

## References

- [scripts/lib/common.sh](../../scripts/lib/common.sh) · [scripts/lib/config.sh](../../scripts/lib/config.sh) · [install.sh](../../install.sh) · [uninstall.sh](../../uninstall.sh)
