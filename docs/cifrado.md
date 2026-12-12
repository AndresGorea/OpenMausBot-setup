> **Language / Idioma:** **English** | [Español](es/cifrado.md)

# Data Encryption at Rest

## Encryption Stack

- **Data disk (`data.qcow2`)**: **LUKS2** (`aes-xts-plain64`, 512-bit, `argon2id`) on `/dev/disk/by-id/virtio-MAUS_DATA`.
- **Guest swap**: `/swap-maus` encrypted with `plain` mode and an ephemeral `/dev/urandom` key on every boot (`/etc/crypttab`).
- **Backups**: **Restic** repository encrypted with AES-256-CTR + Poly1305-AES using a random passphrase stored exclusively on the host at `/var/lib/maus-homeserver/restic-password` (`0600`).

## Encryption Profiles

| Profile | Mechanism | Pros | Honest Limitations |
|---|---|---|---|
| **`standard`** *(default)* | Creates `/etc/maus-keys/data.key` (`0400`) on `system.qcow2`; auto-unlocks on boot | Unattended startup after power outages or server reboots | Protects isolated offline theft/resale of `data.qcow2`, **not** theft of both `system.qcow2` + `data.qcow2` or host `root` compromise |
| **`strict`** | Passphrase-only (`noauto` in `/etc/crypttab`, no keyfile on disk) | Even copying both powered-off QCOW2 files reveals zero plaintext without the passphrase | Requires manual `mausctl unlock` after every VM boot/reboot before OpenMausBot starts |

## What Disk Encryption Does NOT Protect Against

- Does not protect against a malicious or compromised `root` user on the physical host while the VM is running and unlocked.
- Does not full-disk encrypt Debian OS files inside `system.qcow2`.

## Key Backup & Passphrase Management

- Under `standard`, back up `/etc/maus-keys/data.key` securely off-server alongside external Restic backups, or add a recovery passphrase in LUKS slot 1:
  ```bash
  mausctl guest sudo cryptsetup luksAddKey --key-file /etc/maus-keys/data.key /dev/disk/by-id/virtio-MAUS_DATA
  ```
- Under `strict`, losing your passphrase with no secondary key slot or Restic backup makes `data.qcow2` permanently unrecoverable.
