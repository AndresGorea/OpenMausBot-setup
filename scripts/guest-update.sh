#!/usr/bin/env bash
# Actualizador automático con digest fijado, guardia de seguridad de imagen y rollback completo.
set -euo pipefail

[[ $(id -un) == omb ]] || { echo 'Debe ejecutarse como usuario omb.' >&2; exit 1; }
export HOME=${HOME:-/home/omb}
cd "$HOME"
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
export DBUS_SESSION_BUS_ADDRESS=${DBUS_SESSION_BUS_ADDRESS:-unix:path=$XDG_RUNTIME_DIR/bus}

DATA_ROOT=${MAUS_DATA_ROOT:-/var/lib/maus-data}
CONF_FILE=${MAUS_CONF_FILE:-/etc/maus-homeserver/maus-homeserver.conf}
STATE_DIR=${MAUS_UPDATE_STATE:-$DATA_ROOT/.maus-maintenance}
APP_DATA="$DATA_ROOT/openmausbot"
ENV_FILE="$DATA_ROOT/.env"
UNIT_FILE=${MAUS_QUADLET_UNIT:-$HOME/.config/containers/systemd/openmausbot.container}
RELEASE_SELECT=${MAUS_RELEASE_SELECT:-/usr/local/libexec/maus-homeserver/release-select.py}
RELEASES_URL=${OMB_RELEASES_URL:-https://api.github.com/repos/milind-soni/OpenMausBot/releases?per_page=30}

MODE=apply
SECURITY_TAG=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --check) MODE=check; shift ;;
    --rollback) MODE=rollback; shift ;;
    --security-tag) SECURITY_TAG=${2:?}; shift 2 ;;
    *) echo "Uso: $0 [--check | --rollback | --security-tag TAG]" >&2; exit 2 ;;
  esac
done

read_cfg() {
  local key=$1 def=${2:-} val=""
  if [[ -f $CONF_FILE ]]; then
    val=$(sed -n "s/^${key}=//p" "$CONF_FILE" | tail -n 1 || true)
    val="${val%\"}"
    val="${val#\"}"
  fi
  printf '%s' "${val:-$def}"
}

OMB_IMAGE_REPO=$(read_cfg OMB_IMAGE_REPO ghcr.io/milind-soni/openmausbot)
COOLDOWN_HOURS=$(read_cfg UPDATE_COOLDOWN_HOURS 48)

umask 077
mkdir -p "$STATE_DIR"
exec 9>"$STATE_DIR/lock"
flock -n 9 || { echo 'Otra actualización ya está en curso.'; exit 0; }

HEALTH_RETRIES=${MAUS_HEALTH_RETRIES:-24}
HEALTH_INTERVAL=${MAUS_HEALTH_INTERVAL:-5}
HEALTH_SETTLE=${MAUS_HEALTH_SETTLE:-3}

health() {
  for _ in $(seq 1 "$HEALTH_RETRIES"); do
    if curl -fsS --max-time 5 http://127.0.0.1:8799/api/health | grep -q openmausbot; then
      sleep "$HEALTH_SETTLE"
      if curl -fsS --max-time 5 http://127.0.0.1:8799/api/health | grep -q openmausbot; then
        return 0
      fi
    fi
    sleep "$HEALTH_INTERVAL"
  done
  return 1
}

idle_desktops() {
  # Aplaza si hay escritorios privados activos o contenedores distintos a openmausbot.
  podman ps --format json | python3 -c '
import json, sys
items = json.load(sys.stdin)
for c in items:
    names = c.get("Names") or []
    labels = c.get("Labels") or {}
    if labels.get("com.openmausbot.local-vm") == "1" or "openmausbot" not in names:
        sys.exit(1)
sys.exit(0)
'
}

snapshot_data() {
  local dest_dir=$1
  # Si existen bases SQLite, crear copia consistente adicional antes de empaquetar.
  if command -v sqlite3 >/dev/null 2>&1; then
    mkdir -p "$dest_dir/sqlite-check"
    while IFS= read -r -d '' db; do
      rel="${db#$APP_DATA/}"
      mkdir -p "$dest_dir/sqlite-check/$(dirname -- "$rel")"
      sqlite3 "$db" ".backup '$dest_dir/sqlite-check/$rel'"
    done < <(find "$APP_DATA" -type f \( -name '*.db' -o -name '*.sqlite' -o -name '*.sqlite3' \) -print0)
  fi
  tar -cf "$dest_dir/data.tar" -C "$DATA_ROOT" openmausbot
  tar -tf "$dest_dir/data.tar" >/dev/null
}

restore_from_backup() {
  local backup_dir=$1
  local stamp=$2
  systemctl --user stop openmausbot.service || true
  local restore_tmp="$STATE_DIR/restore-$stamp"
  mkdir -p "$restore_tmp"
  tar -xf "$backup_dir/data.tar" -C "$restore_tmp"
  mv "$APP_DATA" "$STATE_DIR/failed-data-$stamp"
  mv "$restore_tmp/openmausbot" "$APP_DATA"
  rm -rf "$restore_tmp"
  cp "$backup_dir/env" "$ENV_FILE"
  cp "$backup_dir/unit" "$UNIT_FILE"
  systemctl --user daemon-reload
  systemctl --user start openmausbot.service
}

if [[ $MODE == rollback ]]; then
  [[ -f $STATE_DIR/last-backup ]] || { echo 'No hay copia previa registrada para rollback.' >&2; exit 1; }
  last_bk=$(cat "$STATE_DIR/last-backup")
  [[ -d $last_bk && -f $last_bk/data.tar ]] || { echo "Backup inválido: $last_bk" >&2; exit 1; }
  restore_from_backup "$last_bk" "$(date -u +%Y%m%dT%H%M%SZ)"
  health || { echo 'Rollback aplicado pero la salud no respondió.' >&2; exit 1; }
  rm -f "$STATE_DIR/in-progress"
  echo "Rollback completado desde $last_bk."
  exit 0
fi

if [[ -e $STATE_DIR/in-progress ]]; then
  echo 'Actualización previa interrumpida detectada. Ejecuta rollback o revisa logs.' >&2
  exit 1
fi

[[ -f $DATA_ROOT/.maus-data-mounted ]] || { echo 'El disco de datos no está montado.' >&2; exit 1; }
[[ -f $ENV_FILE && -f $UNIT_FILE ]] || { echo 'Faltan .env o unidad Quadlet.' >&2; exit 1; }

# Evitar colisión con apt/unattended-upgrades en curso.
if pgrep -x unattended-upgrade >/dev/null 2>&1 || pgrep -x apt-get >/dev/null 2>&1; then
  echo 'Actualización del sistema operativo en curso; aplazado.'
  exit 0
fi

current_img=$(sed -n 's/^OMB_IMAGE=//p' "$ENV_FILE" | tail -n 1 || true)
[[ -n $current_img ]] || { echo 'No hay imagen actual fijada en .env.' >&2; exit 1; }
current_ver=$(podman image inspect -f '{{index .Config.Labels "org.opencontainers.image.version"}}' "$current_img" 2>/dev/null | sed -n 's/^v\{0,1\}\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$/v\1/p' | head -n 1 || true)
[[ -n $current_ver ]] || current_ver=$(read_cfg OMB_INITIAL_TAG v0.1.201)

candidate=$(curl --fail --silent --show-error --max-time 30 --retry 2 "$RELEASES_URL" \
  | python3 "$RELEASE_SELECT" "$current_ver" --cooldown-hours "$COOLDOWN_HOURS" --fast-track "$SECURITY_TAG")

if [[ -z $candidate ]]; then
  echo "Sin nueva versión elegible (actual: $current_ver)."
  exit 0
fi

if [[ $MODE == check ]]; then
  echo "Actualización disponible: $current_ver -> $candidate"
  exit 0
fi

if [[ -e $STATE_DIR/failed-$candidate ]]; then
  echo "Versión $candidate marcada como fallida anteriormente; omitida."
  exit 0
fi

if ! idle_desktops; then
  echo 'Escritorio privado o contenedor activo detectado; actualización aplazada.'
  exit 0
fi

need_mb=$(du -sm "$APP_DATA" | awk '{print $1}')
free_mb=$(df -Pm "$DATA_ROOT" | awk 'END{print $4}')
if (( free_mb < 2 * need_mb + 4096 )); then
  echo "Espacio libre insuficiente (${free_mb} MiB < $((2 * need_mb + 4096)) MiB); aplazado."
  exit 1
fi

avail_mem=$(awk '/MemAvailable:/{print int($2/1024)}' /proc/meminfo)
if (( avail_mem < 768 )); then
  echo "Memoria disponible baja (${avail_mem} MiB); actualización aplazada."
  exit 0
fi

# Descargar y fijar digest ANTES de detener el servicio activo.
cand_ref="${OMB_IMAGE_REPO}:${candidate}"
podman pull -q "$cand_ref" >/dev/null
new_digest=$(podman image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$cand_ref" | grep -E "^${OMB_IMAGE_REPO}@sha256:[0-9a-f]{64}$" | head -n 1 || true)
[[ -n $new_digest ]] || { echo "No se obtuvo digest para $cand_ref" >&2; exit 1; }

# Guardia de seguridad de cadena de suministro: rechazar cambio silencioso a usuario root.
new_user=$(podman image inspect -f '{{.Config.User}}' "$new_digest" 2>/dev/null || true)
if [[ -z $new_user || $new_user == 0 || $new_user == root || $new_user == 0:* ]]; then
  touch "$STATE_DIR/failed-$candidate"
  echo "BLOQUEADO: la imagen $candidate configura usuario privilegiado ('$new_user')." >&2
  exit 1
fi

stamp=$(date -u +%Y%m%dT%H%M%SZ)
backup_dir="$STATE_DIR/backup-$stamp"
mkdir -p "$backup_dir"
cp "$ENV_FILE" "$backup_dir/env"
cp "$UNIT_FILE" "$backup_dir/unit"
printf '%s\n%s\n%s\n' "$current_ver" "$current_img" "$new_digest" > "$backup_dir/revisions"
printf '%s\n' "$backup_dir" > "$STATE_DIR/in-progress"

phase=stopping
rollback_on_err() {
  local rc=$?
  trap - ERR
  set +e
  echo "Error en fase $phase; ejecutando rollback automático a $current_ver..." >&2
  touch "$STATE_DIR/failed-$candidate"
  if [[ $phase == switched ]]; then
    restore_from_backup "$backup_dir" "$stamp" || {
      echo "ERROR CRÍTICO: rollback fallido; revisa $backup_dir" >&2
      exit 2
    }
  else
    systemctl --user start openmausbot.service || true
  fi
  if health; then
    rm -f "$STATE_DIR/in-progress"
    echo "Versión anterior ($current_ver) restaurada y saludable."
  else
    echo "Recuperación no verificada tras rollback." >&2
    exit 2
  fi
  exit "$rc"
}
trap rollback_on_err ERR

systemctl --user stop openmausbot.service
idle_desktops

phase=backup
snapshot_data "$backup_dir"

phase=switched
printf 'OMB_IMAGE=%s\n' "$new_digest" > "$ENV_FILE"
sed "s|^Image=.*|Image=$new_digest|" "$UNIT_FILE" > "${UNIT_FILE}.tmp"
mv "${UNIT_FILE}.tmp" "$UNIT_FILE"
systemctl --user daemon-reload
systemctl --user start openmausbot.service
health

trap - ERR
printf '%s\n' "$backup_dir" > "$STATE_DIR/last-backup"
rm -f "$STATE_DIR/in-progress"
find "$STATE_DIR" -maxdepth 1 -type d -name 'backup-*' ! -path "$backup_dir" -mtime +14 -exec rm -rf -- {} +
echo "Actualizado correctamente: $current_ver -> $candidate ($new_digest)."
