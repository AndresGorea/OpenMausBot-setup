# ADR-0003: Physical Separation of `system.qcow2` and LUKS2-Encrypted `data.qcow2`

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

Prototype v1 resized a single QCOW2 disk for both the OS and OpenMausBot state, making OS replacement or recovery risky and mixing ephemeral system files with sensitive conversations and keys.

## Decision

1. Separate storage into two thin QCOW2 images:
   - `system.qcow2` (`30 GiB` default): Debian 13 OS, packages, Podman, and Caddy.
   - `data.qcow2` (`50 GiB` default, `serial=MAUS_DATA`): LUKS2 encrypted (`aes-xts-plain64`, 512-bit, `argon2id`), `ext4` labeled `MAUS_DATA` mounted at `/var/lib/maus-data`.
2. Support two encryption profiles:
   - `standard`: keyfile `/etc/maus-keys/data.key` (`0400`) inside the guest for unattended boots, protecting offline `.qcow2` copies.
   - `strict`: manual passphrase entered via `mausctl unlock` after each reboot.
3. Enforce fail-closed guards: `guest-bootstrap.sh` never reformats existing LUKS2 / `MAUS_DATA` volumes, and `openmausbot.container` enforces `ExecStartPre=/usr/bin/test -f /var/lib/maus-data/.maus-data-mounted`.
4. Provide ephemeral encrypted swap (`/swap-maus`) keyed from `/dev/urandom` on each boot.

## Alternatives Considered

- **Single full-disk encrypted VM image**: complicates replacing `system.qcow2` cleanly.
- **`virtiofs` host folder sharing**: violates strict host↔VM filesystem isolation.

## Consequences

- `system.qcow2` can be replaced from scratch while preserving `data.qcow2` intact (verified in `tests/test_kvm_boot.sh`).
- Under `standard`, losing `/etc/maus-keys/data.key` prevents unlocking `data.qcow2`, reinforcing regular `mausctl backup` runs.

## References

- [docs/almacenamiento.md](../almacenamiento.md) · [docs/cifrado.md](../cifrado.md) · [scripts/guest-bootstrap.sh](../../scripts/guest-bootstrap.sh)
