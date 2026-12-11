#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/ssh-common.sh"
# Run on host; endpoint remains loopback. Keep foreground connection open.
exec "${SSH[@]}" -o ExitOnForwardFailure=yes -N -L 127.0.0.1:18799:127.0.0.1:8080 "$GUEST"
