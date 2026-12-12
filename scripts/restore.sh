#!/usr/bin/env bash
# Verified restore from encrypted Restic repository into /var/lib/maus-data inside the VM.
# Stops OpenMausBot before extraction, preserves the previous data directory, and verifies health.
# Usage: mausctl restore [--snapshot ID|latest] [--check] [--yes]
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

SNAPSHOT=latest
AUTO_YES=0
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --snapshot) SNAPSHOT=${2:?}; shift 2 ;;
    --yes) AUTO_YES=1; shift ;;
    --check) DRY_RUN=1; shift ;;
    *) maus_die "Usage: $0 [--snapshot ID|latest] [--check] [--yes]" ;;
  esac
done

[[ $SNAPSHOT =~ ^[a-zA-Z0-9]+$ ]] || maus_die "Invalid snapshot ID: $SNAPSHOT"
maus_validate_config

PASS_FILE="${MAUS_LIB_DIR}/restic-password"
maus_as_root test -f "$PASS_FILE" || maus_die "Missing Restic repository password at $PASS_FILE"
command -v restic >/dev/null 2>&1 || maus_die "Missing 'restic' on host."

run_restic() {
  maus_as_root env RESTIC_REPOSITORY="$BACKUP_REPO" RESTIC_PASSWORD_FILE="$PASS_FILE" restic "$@"
}

run_restic snapshots "$SNAPSHOT" >/dev/null
run_restic check --read-data-subset=10% >/dev/null

if [[ $DRY_RUN == 1 ]]; then
  maus_info "Snapshot '$SNAPSHOT' verified successfully (dry run, no restore performed)."
  exit 0
fi

if [[ $AUTO_YES != 1 && -t 0 ]]; then
  read -r -p "Restore snapshot '$SNAPSHOT' onto VM '$VM_NAME' (previous data kept in pre-restore)? [y/N] " ans
  [[ $ans =~ ^[yYsS]$ ]] || maus_die "Restore canceled."
elif [[ $AUTO_YES != 1 ]]; then
  maus_die "Non-interactive mode requires --yes."
fi

"${SSH[@]}" "$GUEST" 'test -f /var/lib/maus-data/.maus-data-mounted' || maus_die "Data disk not mounted inside guest."

stamp=$(date -u +%Y%m%dT%H%M%SZ)
maus_info "Stopping openmausbot and moving current data to pre-restore-$stamp..."
"${SSH[@]}" "$GUEST" "cd / && sudo runuser -u omb -- env -C /home/omb HOME=/home/omb XDG_RUNTIME_DIR=/run/user/\$(id -u omb) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u omb)/bus systemctl --user stop openmausbot.service"
"${SSH[@]}" "$GUEST" "sudo mkdir -p /var/lib/maus-data/restore-stage-$stamp && sudo mv /var/lib/maus-data/openmausbot /var/lib/maus-data/pre-restore-$stamp"

maus_info "Extracting snapshot '$SNAPSHOT'..."
if ! run_restic dump "$SNAPSHOT" /openmausbot-data.tar \
  | "${SSH[@]}" "$GUEST" "sudo tar -xf - -C /var/lib/maus-data/restore-stage-$stamp && sudo mv /var/lib/maus-data/restore-stage-$stamp/openmausbot /var/lib/maus-data/openmausbot && sudo rmdir /var/lib/maus-data/restore-stage-$stamp && sudo chown -R omb:omb /var/lib/maus-data/openmausbot"; then
  maus_err "Error during extraction; restoring previous data directory..."
  "${SSH[@]}" "$GUEST" "sudo rm -rf /var/lib/maus-data/openmausbot /var/lib/maus-data/restore-stage-$stamp && sudo mv /var/lib/maus-data/pre-restore-$stamp /var/lib/maus-data/openmausbot" || true
  exit 1
fi

"${SSH[@]}" "$GUEST" "cd / && sudo runuser -u omb -- env -C /home/omb HOME=/home/omb XDG_RUNTIME_DIR=/run/user/\$(id -u omb) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u omb)/bus systemctl --user start openmausbot.service"

for _ in $(seq 1 24); do
  if "${SSH[@]}" "$GUEST" 'curl -fsS --max-time 4 http://127.0.0.1:8799/api/health | grep -q openmausbot' 2>/dev/null; then
    printf 'Restore completed and service healthy. Previous data kept at /var/lib/maus-data/pre-restore-%s.\n' "$stamp"
    exit 0
  fi
  sleep 5
done

maus_die "Data restored, but OpenMausBot did not respond to /api/health."
