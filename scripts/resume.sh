#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/ssh-common.sh"
ALLOW=0
if [[ ${1:-} == --allow-untested-podman ]]; then ALLOW=1; shift; fi
[[ $# == 0 ]] || exit 2
sudo nft list table inet maus_guard >/dev/null
sudo systemctl is-active --quiet maus-vm.service
for i in {1..60}; do
  if "${SSH[@]}" -o BatchMode=yes "$GUEST" true 2>/dev/null; then break; fi
  if [[ $i == 60 ]]; then echo 'SSH invitado no disponible. Revisa sudo virsh console maus y el firewall; no lo desactives.'; exit 1; fi
  sleep 5
done
"${SSH[@]}" "$GUEST" 'sudo cloud-init status --wait'
"${SSH[@]}" "$GUEST" 'sudo bash -s -- '"$ALLOW" < "$ROOT/scripts/guest-bootstrap.sh"

# Install root-owned maintenance files via the existing SSH admin channel.
"${SSH[@]}" "$GUEST" 'sudo install -d -m 0755 /usr/local/libexec/maus-homeserver'
for file in guest-maintenance.sh guest-update.sh release-select.py; do
  "${SSH[@]}" "$GUEST" "sudo install -m 0755 /dev/stdin /usr/local/libexec/maus-homeserver/$file" < "$ROOT/scripts/$file"
done
"${SSH[@]}" "$GUEST" 'sudo /usr/local/libexec/maus-homeserver/guest-maintenance.sh'
