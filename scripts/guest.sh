#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/ssh-common.sh"
exec "${SSH[@]}" -t "$GUEST" "$@"
