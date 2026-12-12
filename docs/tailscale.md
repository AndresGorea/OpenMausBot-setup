> **Language / Idioma:** **English** | [Español](es/tailscale.md)

# Remote Access with Tailscale Serve

## Safe Design Without Exposing the VM

When `ACCESS_MODE=tailscale` is used, Tailscale is **not** installed inside the VM, and no ACLs, subnet routes, exit nodes, or **Tailscale Funnel** (public Internet) are ever enabled.

Instead:

1. The host runs a loopback SSH tunnel (`maus-tunnel.service`, forwarding host `127.0.0.1:18799` → VM `127.0.0.1:8080`).
2. `tailscale serve --bg --https=443 http://127.0.0.1:18799` terminates TLS using the host's MagicDNS certificate, accessible strictly from authorized devices on your private tailnet.
3. Guest Caddy binds `:8080` strictly on `127.0.0.1`, verifies `Host` equals `TAILSCALE_FQDN` (`421 Misdirected Request` otherwise), and injects `X-Forwarded-Proto: https`.

## Tailscale Account Requirements

1. Tailscale must be running on the physical host (`tailscale status`).
2. Both **MagicDNS** and **HTTPS Certificates** must be enabled at `https://login.tailscale.com/admin/dns`.
3. Apply or disable anytime via:

```bash
mausctl tailscale apply
mausctl tailscale status
mausctl tailscale off
```

## Privacy and Certificate Transparency (CT) Logs

Issuing Tailscale HTTPS certificates (`*.ts.net`) records the full MagicDNS hostname in public **Certificate Transparency (CT)** logs (visible via `crt.sh`), even though tailnet access remains private. Use a neutral Tailscale machine name if you prefer not to disclose host purpose.
