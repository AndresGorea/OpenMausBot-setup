> **Language / Idioma:** **English** | [Español](es/modelo-amenazas.md)

# Threat Model

## Protected Assets

1. Physical host services (SSH, Tailscale, other host workloads, administrator files).
2. Home LAN devices (router, NAS, cameras, printers, personal workstations).
3. Conversations, workspace files, AI provider credentials, and browser sessions inside OpenMausBot.

## What Each Layer Protects (and Honest Boundaries)

| Threat | Real Protection | Limitations & Residual Risk |
|---|---|---|
| **Compromised bot or web prompt injection** | Unprivileged rootless container (no `sudo`) + KVM VM boundary + `inet maus_guard` | Outbound public Internet is allowed; could reach internal services if publicly proxied or exposed via router hairpin NAT |
| **VM scanning/probing host, LAN, or VPN** | `host_input` drop, `fib daddr type local`, RFC1918/CGNAT/link-local drops, VPN/bridge `oifname` drops | Guest DNS resolves through virtual gateway (`192.168.247.1:53`), using the host's configured upstream resolver |
| **Traffic interception on Wi-Fi / LAN / Internet** | SSH tunnel + Caddy TLS 1.2/1.3 (or Tailscale WireGuard + HTTPS) + pairing | **Not anonymity**: does not hide connection timing, volume, or server public IP from ISP, AI APIs, or visited websites |
| **Physical theft or offline copy of `data.qcow2`** | LUKS2 encryption (`standard` or `strict`) + ephemeral encrypted swap | Under `standard` (keyfile on `system.qcow2`), an attacker with both disks or host `root` can decrypt data; `strict` remains locked after power off |
| **Third-party telemetry** | `OMB_OFF_THE_GRID=1` inside OpenMausBot | Selected external AI providers still receive prompts and attachments you or bots send |
| **Data loss from failed upgrade or accidental delete** | Automatic image/env/data rollback + pull-only encrypted Restic backups on host | Backups stored on the same physical NVMe do not survive total NVMe hardware failure: replicate `BACKUP_REPO` off-host |

## DNS & Privacy Notes

- The VM resolves DNS via the virtual gateway (`192.168.247.1`), so the host resolver sees domains queried by OpenMausBot.
- Tailscale HTTPS certificates publish the node's MagicDNS FQDN (`*.ts.net`) to public **Certificate Transparency (CT)** logs; pick a neutral Tailscale machine name if desired.
