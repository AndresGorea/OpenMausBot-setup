#!/usr/bin/env bash
# Servicio en anfitrión: reenvía 127.0.0.1:HOST_TUNNEL_PORT -> VM 127.0.0.1:8080 (para Tailscale Serve).
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

exec "${SSH[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:${HOST_TUNNEL_PORT}:127.0.0.1:8080" "$GUEST"
