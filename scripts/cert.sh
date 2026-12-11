#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/ssh-common.sh"
# Export PUBLIC CA certificate only; do not export the private key.
exec "${SSH[@]}" "$GUEST" 'sudo cat /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt'
