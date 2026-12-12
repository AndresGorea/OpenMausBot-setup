> **Language / Idioma:** **English** | [Español](es/https.md)

# Private HTTPS Access and Caddy Reverse Proxy

OpenMausBot treats direct loopback connections as unauthenticated local owner sessions, while requests forwarded with `X-Forwarded-For` and `X-Forwarded-Proto` require pairing.

Maus Home Server deploys **one single Caddy reverse proxy inside the VM** (`/etc/caddy/Caddyfile`, listening on `127.0.0.1:8443` for SSH tunnels and additionally `:8080` bound to `127.0.0.1` for Tailscale Serve), ensuring:

1. **Mandatory TLS 1.2 / 1.3** on the client-facing SSH tunnel endpoint (`127.0.0.1:8443`).
2. **Mandatory pairing**: Caddy injects `X-Forwarded-Proto: https` and preserves `X-Forwarded-For` so remote sessions always require a pairing code.
3. **Unbuffered WebSockets & SSE**: `flush_interval -1` and `header_up -Accept-Encoding` keep chat streaming and remote desktop views responsive without exposing direct noVNC ports.
4. **Webhooks disabled by default**: `/hooks/*` returns `404` unless `ENABLE_WEBHOOKS=1`.

## SSH Tunnel + Private CA Flow

```mermaid
sequenceDiagram
    participant C as Client (Browser)
    participant H as Host (127.0.0.1:18799)
    participant V as Guest Caddy (127.0.0.1:8443 TLS)
    participant O as OpenMausBot (127.0.0.1:8799)

    C->>H: ssh -L 127.0.0.1:8443:127.0.0.1:18799
    H->>V: ssh -L 127.0.0.1:18799:127.0.0.1:8443
    C->>V: HTTPS GET / (verified via maus-ca.crt)
    V->>O: HTTP + X-Forwarded-For + X-Forwarded-Proto: https
    O-->>C: Pairing screen / authenticated session
```

### Trusting the Private Caddy CA

- Export only the public CA certificate:
  `ssh user@server.example '/usr/local/libexec/maus-homeserver/cert.sh' > maus-ca.crt`
- Compare its SHA-256 fingerprint on console:
  `mausctl guest sudo openssl x509 -in /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt -noout -fingerprint -sha256`
- Import `maus-ca.crt` into a dedicated browser profile or system trust store; never bypass TLS verification.
- The CA private key stays strictly inside `/var/lib/caddy` inside the VM and is never exported or tracked in Git.
