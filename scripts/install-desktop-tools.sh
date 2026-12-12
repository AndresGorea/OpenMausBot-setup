#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

CONTAINER=${1:?Uso: $0 NOMBRE_CONTENEDOR_ESCRITORIO [basic|office|dev|multimedia|recommended]}
PROFILE=${2:-$DESKTOP_PROFILE}

[[ $CONTAINER =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || maus_die "Nombre de contenedor inválido: $CONTAINER"
case "$PROFILE" in
  basic|office|dev|multimedia|recommended) ;;
  *) maus_die "Perfil de herramientas inválido: $PROFILE" ;;
esac

exec "${SSH[@]}" "$GUEST" "cd / && sudo runuser -u omb -- env -C /home/omb XDG_RUNTIME_DIR=/run/user/\$(id -u omb) podman exec -i --user cua '$CONTAINER' bash -s -- '$PROFILE'" < "$SCRIPT_DIR/desktop-tools.sh"
