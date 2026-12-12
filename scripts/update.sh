#!/usr/bin/env bash
# Manage OpenMausBot release updates inside the guest VM.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

case "${1:-now}" in
  now)
    exec "${SSH[@]}" "$GUEST" 'sudo systemctl start maus-update.service'
    ;;
  check)
    exec "${SSH[@]}" "$GUEST" 'cd / && sudo runuser -u omb -- env -C /home/omb /usr/local/libexec/maus-homeserver/guest-update.sh --check'
    ;;
  rollback)
    exec "${SSH[@]}" "$GUEST" 'cd / && sudo runuser -u omb -- env -C /home/omb /usr/local/libexec/maus-homeserver/guest-update.sh --rollback'
    ;;
  logs)
    exec "${SSH[@]}" "$GUEST" 'sudo journalctl -u maus-update.service -n 100 --no-pager'
    ;;
  pause)
    exec "${SSH[@]}" "$GUEST" 'sudo systemctl disable --now maus-update.timer'
    ;;
  enable)
    exec "${SSH[@]}" "$GUEST" 'sudo systemctl enable --now maus-update.timer'
    ;;
  *)
    echo 'Usage: scripts/update.sh [now|check|rollback|logs|pause|enable]' >&2
    exit 2
    ;;
esac
