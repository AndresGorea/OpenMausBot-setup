#!/usr/bin/env bash
# Encrypted pull-only Restic backups from the host against the isolated VM.
# The guest never holds credentials or write access to the Restic repository.
# Usage: mausctl backup [--init | --now | --verify | --list]
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

ACTION=now
while [[ $# -gt 0 ]]; do
  case "$1" in
    --init) ACTION=init; shift ;;
    --now) ACTION=now; shift ;;
    --verify) ACTION=verify; shift ;;
    --list) ACTION=list; shift ;;
    *) maus_die "Usage: $0 [--init | --now | --verify | --list]" ;;
  esac
done

maus_validate_config
maus_ensure_host_dirs

PASS_FILE="${MAUS_LIB_DIR}/restic-password"
LAST_STATUS_FILE="${MAUS_LIB_DIR}/last-backup.json"
EXCLUDES=(
  --exclude='openmausbot/**/node_modules'
  --exclude='openmausbot/**/.cache'
  --exclude='openmausbot/**/Cache'
  --exclude='openmausbot/**/Code Cache'
  --exclude='openmausbot/**/GPUCache'
  --exclude='openmausbot/**/.npm'
  --exclude='openmausbot/**/tmp'
)

run_restic() {
  maus_as_root env RESTIC_REPOSITORY="$BACKUP_REPO" RESTIC_PASSWORD_FILE="$PASS_FILE" restic "$@"
}

ensure_restic_repo() {
  command -v restic >/dev/null 2>&1 || maus_die "Missing 'restic' on host."
  maus_validate_abs_path "$BACKUP_REPO" BACKUP_REPO
  maus_as_root install -d -m 0700 "$(dirname -- "$BACKUP_REPO")"
  if ! maus_as_root test -f "$PASS_FILE"; then
    tmp_pass=$(mktemp)
    chmod 0600 "$tmp_pass"
    openssl rand -base64 36 > "$tmp_pass"
    maus_as_root install -m 0600 "$tmp_pass" "$PASS_FILE"
    rm -f "$tmp_pass"
  fi
  if ! run_restic snapshots >/dev/null 2>&1; then
    maus_info "Initializing encrypted Restic repository at $BACKUP_REPO..."
    run_restic init
    maus_as_root chmod 0700 "$BACKUP_REPO" 2>/dev/null || true
  fi
}

write_status() {
  local status=$1 msg=$2 snap=${3:-}
  local tmp_json
  tmp_json=$(mktemp)
  python3 - "$tmp_json" "$status" "$msg" "$snap" "$BACKUP_REPO" <<'PY'
import datetime as dt, json, pathlib, sys
data = {
    "timestamp": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "status": sys.argv[2],
    "message": sys.argv[3],
    "snapshot": sys.argv[4],
    "repo": sys.argv[5],
}
pathlib.Path(sys.argv[1]).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
  maus_as_root install -m 0644 "$tmp_json" "$LAST_STATUS_FILE"
  rm -f "$tmp_json"
}

ensure_restic_repo

case "$ACTION" in
  init)
    maus_info "Restic repository ready at $BACKUP_REPO (password at $PASS_FILE)."
    exit 0
    ;;
  list)
    run_restic snapshots
    exit 0
    ;;
  verify)
    run_restic check --read-data-subset=5%
    exit 0
    ;;
esac

# Verify sufficient free space at destination before running backup.
repo_parent=$(dirname -- "$BACKUP_REPO")
avail_mb=$(maus_as_root df -Pm "$repo_parent" | awk 'END{print $4}')
if (( avail_mb < 4096 )); then
  write_status error "Insufficient space in $repo_parent (${avail_mb} MiB)"
  maus_die "Insufficient backup space in $repo_parent (${avail_mb} MiB < 4096 MiB)."
fi

# Verify VM data disk is mounted and no update is currently active.
"${SSH[@]}" "$GUEST" 'test -f /var/lib/maus-data/.maus-data-mounted' || {
  write_status error "Data disk not mounted inside guest"
  maus_die "Data disk is not mounted inside guest; backup canceled."
}
if "${SSH[@]}" "$GUEST" 'test -e /var/lib/maus-data/.maus-maintenance/in-progress'; then
  write_status deferred "OpenMausBot update in progress"
  maus_warn "OpenMausBot update in progress inside VM; backup deferred."
  exit 0
fi

stopped_for_quiesce=0
cleanup_quiesce() {
  if [[ $stopped_for_quiesce == 1 ]]; then
    "${SSH[@]}" "$GUEST" 'cd / && sudo runuser -u omb -- env -C /home/omb HOME=/home/omb XDG_RUNTIME_DIR=/run/user/$(id -u omb) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u omb)/bus systemctl --user start openmausbot.service' >/dev/null 2>&1 || true
  fi
}
trap cleanup_quiesce EXIT

if [[ $BACKUP_CONSISTENCY == quiesce ]]; then
  maus_info "Briefly stopping openmausbot for consistent backup..."
  "${SSH[@]}" "$GUEST" 'cd / && sudo runuser -u omb -- env -C /home/omb HOME=/home/omb XDG_RUNTIME_DIR=/run/user/$(id -u omb) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u omb)/bus systemctl --user stop openmausbot.service'
  stopped_for_quiesce=1
fi

maus_info "Streaming encrypted data over SSH into Restic..."
# Each --exclude pattern must be POSIX single-quoted to preserve spaces (e.g. "Code Cache").
EXCLUDE_ARGS=""
for ex in "${EXCLUDES[@]}"; do
  EXCLUDE_ARGS+=" '${ex//\'/\'\\\'\'}'"
done
"${SSH[@]}" "$GUEST" "sudo tar -cf - -C /var/lib/maus-data${EXCLUDE_ARGS} openmausbot" \
  | run_restic backup --stdin --stdin-filename openmausbot-data.tar --tag maus-homeserver

cleanup_quiesce
stopped_for_quiesce=0

maus_info "Applying retention policy (d=$BACKUP_KEEP_DAILY, w=$BACKUP_KEEP_WEEKLY, m=$BACKUP_KEEP_MONTHLY)..."
run_restic forget \
  --keep-daily "$BACKUP_KEEP_DAILY" \
  --keep-weekly "$BACKUP_KEEP_WEEKLY" \
  --keep-monthly "$BACKUP_KEEP_MONTHLY" \
  --prune >/dev/null

maus_info "Verifying partial repository integrity..."
run_restic check --read-data-subset=5% >/dev/null

snap_id=$(run_restic snapshots --latest 1 --json | python3 -c 'import json,sys; s=json.load(sys.stdin); print(s[-1].get("short_id","") if s else "")' 2>/dev/null || true)
write_status ok "Encrypted backup completed and verified" "$snap_id"
printf 'Backup completed (snapshot: %s).\n' "${snap_id:-ok}"
