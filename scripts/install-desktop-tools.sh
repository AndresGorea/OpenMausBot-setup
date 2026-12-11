#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/ssh-common.sh"
if [[ $# != 1 || ! $1 =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]]; then
  echo 'Uso: ./scripts/install-desktop-tools.sh NOMBRE_CONTENEDOR_ESCRITORIO (obtener en ./scripts/status.sh)'; exit 2
fi
# Explicit target; desktop-tools.sh also checks user and workspace inside container.
exec "${SSH[@]}" "$GUEST" "sudo runuser -u omb -- env XDG_RUNTIME_DIR=\$(id -u omb | sed 's|^|/run/user/|') podman exec -i --user cua '$1' bash -s" < "$ROOT/scripts/desktop-tools.sh"
