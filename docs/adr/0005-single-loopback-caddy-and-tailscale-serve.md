# ADR-0005: Single Loopback Caddy Proxy Inside the VM for SSH Tunnel and Tailscale Serve

- **Status**: Accepted
- **Date**: 2026-12-12

## Context

Binding OpenMausBot on `0.0.0.0:8799` or host LAN interfaces would bypass privacy requirements and risk treating remote requests as unauthenticated loopback sessions. The deployment needs TLS encryption, unbuffered WebSockets/SSE, default-blocked webhooks, and support for both SSH tunnels and host **Tailscale Serve**.

Live testing on Debian 13 also uncovered two Caddy behaviors: writing `http://127.0.0.1:8080` restricted matching to `Host: 127.0.0.1` (returning empty `200 OK` responses to Tailscale Serve's `Host: <TAILSCALE_FQDN>`), and `admin off` makes `systemctl reload caddy` fail on `:2019`.

## Decision

1. Run a **single** Caddy instance bound strictly to loopback inside the VM (`bind 127.0.0.1`) with `admin off` and two endpoints:
   - `https://localhost:8443` (`tls internal` TLS 1.2/1.3) for SSH tunnel mode (`tunnel.sh` / `connect.sh`).
   - `:8080` + `bind 127.0.0.1` + `@allowed_host host <TAILSCALE_FQDN>` when `ACCESS_MODE=tailscale` (returning `421 Misdirected Request` for any other `Host`), reachable via `maus-tunnel.service` on host `127.0.0.1:18799` fronted by `tailscale serve --bg http://127.0.0.1:18799`.
2. Always inject `X-Forwarded-Proto: https` and disable buffering (`flush_interval -1`) and upstream `Accept-Encoding`.
3. Return `404` on `/hooks/*` unless `ENABLE_WEBHOOKS=1`, and never enable Tailscale Funnel.
4. Always use `systemctl restart caddy` after `caddy validate`.

## Alternatives Considered

- **Dual Caddy proxies (host + guest)**: duplicates TLS/header state and widens host attack surface.
- **`iptables` DNAT forwarding into the VM**: bypasses explicit loopback-only socket boundaries.

## Consequences

- Zero HTTP/HTTPS ports exposed on host LAN interfaces.
- Tailscale Serve provides trusted TLS certificates within the private tailnet without relaxing VM network isolation.

## References

- [templates/Caddyfile.tmpl](../../templates/Caddyfile.tmpl) · [scripts/lib/render.py](../../scripts/lib/render.py) · [scripts/tailscale-setup.sh](../../scripts/tailscale-setup.sh)
