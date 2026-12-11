#!/usr/bin/env bash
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
    *) maus_die "Uso: $0 [--init | --now | --verify | --list]" ;;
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

ensure_restic_repo() {
  command -v restic >/dev/null 2>&1 || maus_die "Falta 'restic' en el anfitrión."
  maus_validate_abs_path "$BACKUP_REPO" BACKUP_REPO
  maus_as_root install -d -m 0700 "$(dirname -- "$BACKUP_REPO")"
  if [[ ! -f $PASS_FILE ]]; then
    (umask 0177; openssl rand -base64 36 > "$PASS_FILE")
    chmod 0600 "$PASS_FILE"
  fi
  export RESTIC_REPOSITORY="$BACKUP_REPO"
  export RESTIC_PASSWORD_FILE="$PASS_FILE"
  if ! restic snapshots >/dev/null 2>&1; then
    maus_info "Inicializando repositorio Restic cifrado en $BACKUP_REPO..."
    restic init
    chmod 0700 "$BACKUP_REPO" 2>/dev/null || true
  fi
}

write_status() {
  local status=$1 msg=$2 snap=${3:-}
  python3 - "$LAST_STATUS_FILE" "$status" "$msg" "$snap" "$BACKUP_REPO" <<'PY'
import datetime as dt, json, os, pathlib, sys, tempfile
p = pathlib.Path(sys.argv[1])
data = {
    "timestamp": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "status": sys.argv[2],
    "message": sys.argv[3],
    "snapshot": sys.argv[4],
    "repo": sys.argv[5],
}
p.parent.mkdir(parents=True, exist_ok=True)
fd, tmp = tempfile.mkstemp(dir=str(p.parent), prefix=".last-backup.")
with os.fdopen(fd, "w", encoding="utf-8") as fh:
    json.dump(data, fh, indent=2)
    fh.write("\n")
os.chmod(tmp, 0o600)
os.replace(tmp, p)
PY
}

ensure_restic_repo

case "$ACTION" in
  init)
    maus_info "Repositorio Restic listo en $BACKUP_REPO (contraseña en $PASS_FILE)."
    exit 0
    ;;
  list)
    restic snapshots
    exit 0
    ;;
  verify)
    restic check --read-data-subset=5%
    exit 0
    ;;
esac

# Verificar espacio disponible en el destino antes de iniciar backup.
repo_parent=$(dirname -- "$BACKUP_REPO")
avail_mb=$(df -Pm "$repo_parent" | awk 'END{print $4}')
if (( avail_mb < 4096 )); then
  write_status error "Espacio insuficiente en $repo_parent (${avail_mb} MiB)"
  maus_die "Espacio insuficiente para backup en $repo_parent (${avail_mb} MiB < 4096 MiB)."
fi

# Verificar que la VM y su disco de datos están montados y no hay actualización activa.
"${SSH[@]}" "$GUEST" 'test -f /var/lib/maus-data/.maus-data-mounted' || {
  write_status error "Disco de datos no montado en invitado"
  maus_die "El disco de datos no está montado en el invitado; backup cancelado."
}
if "${SSH[@]}" "$GUEST" 'test -e /var/lib/maus-data/.maus-maintenance/in-progress'; then
  write_status deferred "Actualización OpenMausBot en curso"
  maus_warn "Actualización OpenMausBot en curso en la VM; backup aplazado."
  exit 0
fi

stopped_for_quiesce=0
cleanup_quiesce() {
  if [[ $stopped_for_quiesce == 1 ]]; then
    "${SSH[@]}" "$GUEST" 'sudo runuser -u omb -- env HOME=/home/omb XDG_RUNTIME_DIR=/run/user/$(id -u omb) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u omb)/bus systemctl --user start openmausbot.service' >/dev/null 2>&1 || true
  fi
}
trap cleanup_quiesce EXIT

if [[ $BACKUP_CONSISTENCY == quiesce ]]; then
  maus_info "Deteniendo brevemente openmausbot para copia consistente..."
  "${SSH[@]}" "$GUEST" 'sudo runuser -u omb -- env HOME=/home/omb XDG_RUNTIME_DIR=/run/user/$(id -u omb) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u omb)/bus systemctl --user stop openmausbot.service'
  stopped_for_quiesce=1
fi

maus_info "Transmitiendo datos cifrados por SSH hacia Restic..."
"${SSH[@]}" "$GUEST" "sudo tar -cf - -C /var/lib/maus-data ${EXCLUDES[*]} openmausbot" \
  | restic backup --stdin --stdin-filename openmausbot-data.tar --tag maus-homeserver

cleanup_quiesce
stopped_for_quiesce=0

maus_info "Aplicando política de retención (d=$BACKUP_KEEP_DAILY, w=$BACKUP_KEEP_WEEKLY, m=$BACKUP_KEEP_MONTHLY)..."
restic forget \
  --keep-daily "$BACKUP_KEEP_DAILY" \
  --keep-weekly "$BACKUP_KEEP_WEEKLY" \
  --keep-monthly "$BACKUP_KEEP_MONTHLY" \
  --prune >/dev/null

maus_info "Verificando integridad parcial del repositorio..."
restic check --read-data-subset=5% >/dev/null

latest_id=$(restic snapshots --latest 1 --json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d[0]["short_id"] if d else "")' 2>/dev/null || true)
write_status ok "Backup cifrado y verificado correctamente" "$latest_id"
printf 'Backup completado (snapshot %s).\n' "${latest_id:-ok}"
