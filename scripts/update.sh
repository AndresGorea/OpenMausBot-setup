#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/ssh-common.sh"
case ${1:-now} in
  now) exec "${SSH[@]}" "$GUEST" 'sudo systemctl start maus-update.service';;
  logs) exec "${SSH[@]}" "$GUEST" 'sudo journalctl -u maus-update.service -n 100 --no-pager';;
  pause) exec "${SSH[@]}" "$GUEST" 'sudo systemctl disable --now maus-update.timer';;
  enable) exec "${SSH[@]}" "$GUEST" 'sudo systemctl enable --now maus-update.timer';;
  *) echo 'Uso: scripts/update.sh [now|logs|pause|enable]'; exit 2;;
esac
