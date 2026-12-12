#!/usr/bin/env bash
# Export Caddy's public root CA certificate from the guest (never the private key).
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

ca_pem=$("${SSH[@]}" "$GUEST" 'sudo cat /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt')
printf '%s\n' "$ca_pem"
printf 'SHA-256 fingerprint (compare on guest console): ' >&2
printf '%s\n' "$ca_pem" | openssl x509 -noout -fingerprint -sha256 >&2
