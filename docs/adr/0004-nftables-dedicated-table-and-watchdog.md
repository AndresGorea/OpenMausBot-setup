# ADR-0004: Dedicated `nftables` Table `inet maus_guard` and Fail-Closed Watchdog

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

The physical Debian 13 host often runs Docker, Tailscale, SSH, and Wi-Fi LAN services simultaneously. VM isolation rules must never flush or break unrelated host rules (`nft flush ruleset`), yet must prevent any compromised VM process from reaching the LAN, host services, or VPN/container interfaces.

## Decision

1. Own exclusively `table inet maus_guard` (`add table` + `flush table inet maus_guard`), syntax-checked with `nft -c -f` before loading.
2. Evaluate `host_input` and `transit` at priority `-10`:
   - Permit only DHCPv4 (`67/68`) and DNS (`53`) to the virtual gateway plus outbound public Internet traffic from `VM_IP`.
   - Drop all IPv6, source-IP spoofing (`ip saddr != VM_IP`), local host addresses (`fib daddr type local`), forwarding to `tailscale*`, `wg*`, `tun*`, `tap*`, `docker*`, `br-*`, `virbr*`, `podman*`, and RFC1918/CGNAT/loopback/link-local/cloud metadata (`169.254.0.0/16`)/documentation/multicast ranges.
3. Load the table **before** `virsh net-start` and `virsh start` in `scripts/vm-start`.
4. Run `maus-guard-watchdog.timer` every 2 minutes to restore the table if missing or immediately suspend/destroy the VM (fail-closed).

## Alternatives Considered

- **Libvirt `nwfilter` only**: lacks concise `fib daddr type local` and host egress interface drops across bridged routing.
- **UFW / legacy `iptables`**: mixes rules into shared host chains instead of an atomic dedicated table.

## Consequences

- Host Docker/Tailscale/SSH remain untouched while `sudo nft list table inet maus_guard` stays cleanly auditable.
- Expected side effect: `openmausbot pair` inside the VM sees `Reach ✗` for tailnet/LAN URLs because the VM itself is isolated from them.

## References

- [templates/maus-guard.nft.tmpl](../../templates/maus-guard.nft.tmpl) · [scripts/vm-start](../../scripts/vm-start) · [scripts/guard-watchdog.sh](../../scripts/guard-watchdog.sh)
