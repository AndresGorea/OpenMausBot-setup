#!/usr/bin/env bash
# Install a desktop utility profile inside a running `cua` desktop container.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

CONTAINER=${1:?Usage: $0 DESKTOP_CONTAINER_NAME [basic|office|dev|multimedia|recommended]}
PROFILE=${2:-$DESKTOP_PROFILE}

[[ $CONTAINER =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || maus_die "Invalid container name: $CONTAINER"
case "$PROFILE" in
  basic|office|dev|multimedia|recommended) ;;
  *) maus_die "Invalid tools profile: $PROFILE" ;;
esac

exec "${SSH[@]}" "$GUEST" "cd / && sudo runuser -u omb -- env -C /home/omb XDG_RUNTIME_DIR=/run/user/\$(id -u omb) podman exec -i --user cua '$CONTAINER' bash -s -- '$PROFILE'" < "$SCRIPT_DIR/desktop-tools.sh"
