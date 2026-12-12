> **Language / Idioma:** **English** | [Español](es/restauracion.md)

# Restore and Disaster Recovery

## 1. Restoring Data from Restic (`mausctl restore`)

1. List snapshots and verify repository integrity:
   ```bash
   mausctl backup --list
   mausctl backup --verify
   ```
2. Dry-run verification for a specific snapshot:
   ```bash
   /usr/local/libexec/maus-homeserver/restore.sh --snapshot latest --check
   ```
3. Restore (automatically preserves current data at `/var/lib/maus-data/pre-restore-<timestamp>` before swapping):
   ```bash
   mausctl restore --snapshot latest
   ```

## 2. Reinstalling the VM While Preserving `data.qcow2`

If `system.qcow2` must be rebuilt cleanly:

1. Uninstall keeping persistent data and backups:
   ```bash
   ./uninstall.sh --keep-data
   ```
2. Reinstall with `./install.sh --apply` (using the same `ENCRYPTION_PROFILE` — and restoring `/etc/maus-keys/data.key` if `standard`).
3. The installer detects existing `data.qcow2`, **never reformats it**, attaches `virtio-MAUS_DATA`, and mounts existing conversations, bots, and workspaces intact.

## 3. Recovering From an Interrupted OpenMausBot Update

`guest-update.sh` rolls back automatically on health-check failures. If a power loss left `/var/lib/maus-data/.maus-maintenance/in-progress`:

```bash
mausctl update logs
mausctl update rollback
```
