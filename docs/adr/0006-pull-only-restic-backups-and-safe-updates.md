# ADR-0006: Host Pull-Only Restic Backups and Cooldown/Rollback Release Updater

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

Granting the VM write credentials to its own backup store (push model) would let a compromised guest encrypt or wipe historical snapshots. Meanwhile, blind auto-updates on an 8 GiB server can interrupt active desktop sessions or leave OpenMausBot broken or running as `root`.

## Decision

1. **Pull-only Restic backups (`scripts/backup.sh`, `maus-backup.timer`)**:
   - Only the host stores `/var/lib/maus-homeserver/restic-password` and invokes `restic`.
   - Host streams `/var/lib/maus-data/openmausbot` over SSH `tar` (with optional `quiesce` stop/start), POSIX single-quoting every `--exclude` pattern so spaces (`Code Cache`) remain intact.
   - Enforces retention pruning (7 daily, 4 weekly, 3 monthly) and 5% partial data integrity checks.
2. **Guarded updater (`scripts/guest-update.sh`, `scripts/release-select.py`, `maus-update.timer`)**:
   - Selects only stable `vX.Y.Z` tags past `UPDATE_COOLDOWN_HOURS=48` (unless explicitly overridden via `--security-tag`).
   - Defers whenever `com.openmausbot.local-vm=1` desktop containers are running.
   - Blocks any candidate image whose effective `User` is `root` / `0`.
   - Takes a local consistent SQLite + tar snapshot prior to updating the Quadlet digest, automatically rolling back image, `.env`, and data if `/api/health` fails.

## Alternatives Considered

- **In-VM backup agent pushing to SMB/SFTP**: exposes backup credentials inside the less trusted guest tier.
- **Floating `:latest` container tag**: loses deterministic digest pinning and clean rollback.

## Consequences

- Guest compromises cannot tamper with or decrypt host backup history.
- Users are still advised to copy `BACKUP_REPO` off-host to protect against single-NVMe hardware failure.

## References

- [scripts/backup.sh](../../scripts/backup.sh) · [scripts/restore.sh](../../scripts/restore.sh) · [scripts/guest-update.sh](../../scripts/guest-update.sh)
