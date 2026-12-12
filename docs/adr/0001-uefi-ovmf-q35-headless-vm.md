# ADR-0001: UEFI (OVMF) Firmware and Q35 Machine for Headless Debian 13 VM

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

The initial prototype defined the Debian 13 (`debian-13-genericcloud-amd64`) VM using Legacy SeaBIOS and `--graphics none`. On real Debian 13 KVM hosts, the VM hung indefinitely after `Booting 'Debian GNU/Linux'` on the serial console, never receiving a DHCP lease or starting SSH.

Controlled 2x2 KVM testing (`tests/test_kvm_boot.sh`) reproduced the root cause: SeaBIOS paired with `-vga none` fails before loading the Linux kernel on Debian 13 cloud images regardless of HPET settings. Furthermore, relying solely on `net-dhcp-leases` without an explicit `network-config` makes boot diagnostics brittle.

## Decision

1. Always provision the VM with `--machine q35 --boot uefi` (`ovmf`), keeping `--graphics none` and serial console logging to `/var/log/maus-homeserver/vm-console.log`.
2. Inject an explicit v2 `network-config` into `seed.iso` matching the fixed `VM_MAC` address with DHCPv4 enabled and IPv6/RA disabled.
3. Retain an automated real KVM regression test in `tests/test_kvm_boot.sh` verifying both the SeaBIOS failure and UEFI success.

## Alternatives Considered

- **Virtual VGA (`-vga std` / Spice) under SeaBIOS**: unnecessary graphical attack surface on a headless server.
- **Full Debian ISO installer (`preseed`)**: slower, larger, and less reproducible than SHA-512 verified `genericcloud`.

## Consequences

- Deterministic headless Debian 13 boot (~6–15 s to SSH).
- Requires `ovmf` on the host and `--nvram` cleanup during `uninstall.sh`.

## References

- [install.sh](../../install.sh) · [scripts/lib/render.py](../../scripts/lib/render.py) · [tests/test_kvm_boot.sh](../../tests/test_kvm_boot.sh)
