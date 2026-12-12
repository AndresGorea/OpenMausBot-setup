#!/usr/bin/env bash
# Configura o desactiva Tailscale Serve en el anfitrión (HTTPS privado hacia túnel loopback
# :18799 -> Caddy :8080 en la VM) sin habilitar Funnel ni abrir puertos en LAN.
# Uso: mausctl tailscale [apply | status | off]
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
    *) maus_die "Uso: $0 [--apply | --status | --off]" ;;
  esac
done

command -v tailscale >/dev/null 2>&1 || maus_die "Tailscale no está instalado en el anfitrión."

if [[ $ACTION == status ]]; then
  tailscale status --json | python3 -c '
import json, sys
s = json.load(sys.stdin)
self_node = s.get("Self") or {}
print("Estado:", s.get("BackendState"))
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
  printf 'Tailscale Serve desactivado para Maus Home Server.\n'
  exit 0
fi

# Validar requisitos sin habilitar Funnel ni modificar rutas/ACL.
ts_info=$(tailscale status --json)
printf '%s' "$ts_info" | python3 -c '
import json, sys
want = sys.argv[1].rstrip(".")
s = json.load(sys.stdin)
if s.get("BackendState") != "Running":
    raise SystemExit("Tailscale no está conectado (BackendState != Running).")
self_dns = ((s.get("Self") or {}).get("DNSName") or "").rstrip(".")
if self_dns and want != self_dns:
    raise SystemExit(f"TAILSCALE_FQDN ({want}) no coincide con el nodo actual ({self_dns}).")
cert_domains = [d.rstrip(".") for d in (s.get("CertDomains") or [])]
if want not in cert_domains:
    raise SystemExit(
        "Certificados HTTPS deshabilitados en esta tailnet. Actívalos en "
        "https://login.tailscale.com/admin/dns antes de usar Tailscale Serve."
    )
' "$TAILSCALE_FQDN"

if [[ -z $MAUS_ROOT_PREFIX ]]; then
  maus_as_root systemctl enable --now maus-tunnel.service
fi
maus_as_root tailscale serve --bg --https=443 "http://127.0.0.1:${HOST_TUNNEL_PORT}"
maus_as_root touch "${MAUS_LIB_DIR}/tailscale-serve.configured"

printf 'Tailscale Serve configurado: https://%s -> http://127.0.0.1:%s\n' "$TAILSCALE_FQDN" "$HOST_TUNNEL_PORT"
printf 'AVISO DE PRIVACIDAD: los certificados TLS públicos de Tailscale se registran en logs públicos de Certificate Transparency (CT), exponiendo el nombre del nodo (%s) aunque la red siga siendo privada.\n' "$TAILSCALE_FQDN"
