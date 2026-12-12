#!/usr/bin/env bash
# Open an interactive admin shell or run a single command inside the guest VM.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"
exec "${SSH[@]}" -t "$GUEST" "$@"
