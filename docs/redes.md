> **Language / Idioma:** **English** | [Español](es/redes.md)

# Networking & Isolation Firewall

## Network Topology

```mermaid
flowchart TD
    VM["VM maus (192.168.247.10 · fixed MAC)"] -->|"virbr-maus"| Guard["nftables table inet maus_guard (priority -10)"]
    Guard -->|"Allowed: DHCP 67/68 + DNS 53 to 192.168.247.1"| HostDNS["libvirt dnsmasq on host"]
    Guard -->|"Allowed: outbound public Internet (NAT)"| WAN["Public Internet"]
    Guard -->|"DROPPED: fib daddr type local"| HostLocal["Host local and public IPs"]
    Guard -->|"DROPPED: tailscale*, wg*, tun*, docker*, virbr*"| VPN["VPN / container / other bridge interfaces"]
    Guard -->|"DROPPED: RFC1918, CGNAT, link-local, 169.254/16"| LAN["Home LAN and cloud metadata"]
    Guard -->|"DROPPED: all IPv6"| IPv6["Zero IPv6 transit"]
```

## Dedicated Table `inet maus_guard`

- **Never flushes unrelated host rules**: operates strictly inside `table inet maus_guard` (`config/maus-guard.nft`), leaving Tailscale, Docker, UFW, or custom host tables intact.
- **Anti-spoofing**: drops outbound packets on `virbr-maus` whose source IP is not strictly `VM_IP` (`192.168.247.10`).
- **Local host blocking (`fib daddr type local`)**: prevents the VM from reaching host local ports even via the host's current WAN/public IP.
- **VPN & bridge isolation**: drops forwarding toward `tailscale*`, `wg*`, `tun*`, `tap*`, `docker*`, `br-*`, `virbr*`, and `podman*`.
- **Inbound block**: `oifname "virbr-maus" ct state != { established, related } counter drop` blocks unsolicited inbound traffic to the VM.

## Fail-Closed Watchdog Recovery

1. `maus-vm.service` invokes `/usr/local/sbin/maus-vm-start`, which validates (`nft -c -f`) and loads `maus-guard.nft` **before** starting `maus-isolated` and `maus`.
2. `maus-guard-watchdog.timer` runs every 2 minutes while `maus` is running. If another tool wiped `inet maus_guard` (e.g., external `nft flush ruleset`), the watchdog immediately restores it or suspends/stops the VM.
