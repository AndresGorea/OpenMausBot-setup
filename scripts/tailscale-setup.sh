#!/usr/bin/env bash
# Configure or disable Tailscale Serve on the host (private HTTPS -> loopback tunnel
# :18799 -> Caddy :8080 inside the VM) without enabling Funnel or opening LAN ports.
# Usage: mausctl tailscale [apply | status | off]
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/config.sh
source "$SCRIPT_DIR/lib/config.sh"

maus_init_config "${MAUS_CONFIG_OVERRIDE:-}"
maus_validate_config

ACTION=status
while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) ACTION=apply; shift ;;
    --status) ACTION=status; shift ;;
    --off) ACTION=off; shift ;;
    *) maus_die "Usage: $0 [--apply | --status | --off]" ;;
  esac
done

command -v tailscale >/dev/null 2>&1 || maus_die "Tailscale is not installed on the host."

if [[ $ACTION == status ]]; then
  tailscale status --json | python3 -c '
import json, sys
s = json.load(sys.stdin)
self_node = s.get("Self") or {}
print("State:", s.get("BackendState"))
print("DNSName:", (self_node.get("DNSName") or "").rstrip("."))
print("CertDomains:", s.get("CertDomains") or [])
'
  maus_as_root tailscale serve status || true
  exit 0
fi

if [[ $ACTION == off ]]; then
  maus_as_root tailscale serve --https=443 off >/dev/null 2>&1 || true
  if [[ -z $MAUS_ROOT_PREFIX ]]; then
    maus_as_root systemctl disable --now maus-tunnel.service >/dev/null 2>&1 || true
  fi
  maus_as_root rm -f "${MAUS_LIB_DIR}/tailscale-serve.configured"
  printf 'Tailscale Serve disabled for Maus Home Server.\n'
  exit 0
fi

# Validate prerequisites without enabling Funnel or modifying routes/ACLs.
ts_info=$(tailscale status --json)
printf '%s' "$ts_info" | python3 -c '
import json, sys
want = sys.argv[1].rstrip(".")
s = json.load(sys.stdin)
if s.get("BackendState") != "Running":
    raise SystemExit("Tailscale is not connected (BackendState != Running).")
self_dns = ((s.get("Self") or {}).get("DNSName") or "").rstrip(".")
if self_dns and want != self_dns:
    raise SystemExit(f"TAILSCALE_FQDN ({want}) does not match the current node ({self_dns}).")
cert_domains = [d.rstrip(".") for d in (s.get("CertDomains") or [])]
if want not in cert_domains:
    raise SystemExit(
        "HTTPS Certificates are disabled on this tailnet. Enable them at "
        "https://login.tailscale.com/admin/dns before using Tailscale Serve."
    )
' "$TAILSCALE_FQDN"

if [[ -z $MAUS_ROOT_PREFIX ]]; then
  maus_as_root systemctl enable --now maus-tunnel.service
fi
maus_as_root tailscale serve --bg --https=443 "http://127.0.0.1:${HOST_TUNNEL_PORT}"
maus_as_root touch "${MAUS_LIB_DIR}/tailscale-serve.configured"

printf 'Tailscale Serve configured: https://%s -> http://127.0.0.1:%s\n' "$TAILSCALE_FQDN" "$HOST_TUNNEL_PORT"
printf 'PRIVACY NOTICE: Tailscale public TLS certificates are logged in public Certificate Transparency (CT) logs, exposing the node name (%s) even though the network remains private.\n' "$TAILSCALE_FQDN"
