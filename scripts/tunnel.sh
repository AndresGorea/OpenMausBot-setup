#!/usr/bin/env bash
# Host loopback SSH forward toward the guest Caddy internal TLS listener.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

exec "${SSH[@]}" -o ExitOnForwardFailure=yes -N -L "127.0.0.1:${HOST_TUNNEL_PORT}:127.0.0.1:${CLIENT_HTTPS_PORT}" "$GUEST"
