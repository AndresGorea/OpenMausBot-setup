> **Language / Idioma:** **English** | [Español](es/copias-seguridad.md)

# Automatic Backups (Pull-Only Restic)

## Pull-Only Security Model

Neither OpenMausBot nor unprivileged user `omb` inside the VM holds credentials or write access to the backup repository. The physical host initiates SSH connections (`mausadmin`), briefly quiesces `openmausbot.service` (`BACKUP_CONSISTENCY=quiesce`), streams `/var/lib/maus-data/openmausbot` into encrypted `restic backup --stdin`, and runs partial repository checks.

## Default Policy and Retention

- **Schedule**: daily (`*-*-* 03:30:00` + 10 min random delay) via `maus-backup.timer`.
- **Retention**: 7 daily, 4 weekly, and 3 monthly snapshots (`--prune`).
- **Exclusions**: skips rebuildable caches (`node_modules`, `.cache`, `Cache`, `Code Cache`, `GPUCache`, `.npm`, `tmp`).
- **Verification**: executes `restic check --read-data-subset=5%` after every backup.

## Common Commands

```bash
mausctl backup              # Run encrypted backup and verify now
mausctl backup --list       # List stored Restic snapshots
mausctl backup --verify     # Verify repository integrity (5% data subset)
```

## Off-Host Replication for Disaster Recovery

By default, `BACKUP_REPO` points to `/var/lib/maus-homeserver/backups/restic` on the host disk. **If kept on the same physical NVMe as `data.qcow2`, it protects against logical corruption or bad upgrades, NOT physical NVMe failure.** Configure an external drive/NAS target or copy the Restic repository and `/var/lib/maus-homeserver/restic-password` off-host regularly.
