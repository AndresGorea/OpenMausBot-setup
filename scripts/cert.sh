#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

# Exportar únicamente el certificado público de la CA privada (nunca la clave privada).
ca_pem=$("${SSH[@]}" "$GUEST" 'sudo cat /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt')
printf '%s\n' "$ca_pem"
printf 'Huella SHA-256 (compárala en consola del invitado): ' >&2
printf '%s\n' "$ca_pem" | openssl x509 -noout -fingerprint -sha256 >&2
