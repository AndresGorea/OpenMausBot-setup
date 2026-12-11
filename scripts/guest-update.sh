#!/usr/bin/env bash
set -euo pipefail
[[ $(id -un) == omb && $(hostname -s) == maus ]]
export HOME=/home/omb XDG_RUNTIME_DIR=/run/user/$(id -u) PODMAN_COMPOSE_PROVIDER=podman-compose
export DBUS_SESSION_BUS_ADDRESS=unix:path="$XDG_RUNTIME_DIR/bus"
umask 077
repo=$HOME/OpenMausBot
state=$HOME/.maus-maintenance
data=$HOME/openmausbot/data
mkdir -p "$state"
exec 9>"$state/lock"
flock -n 9 || exit 0
[[ ! -e $state/in-progress ]] || { echo 'Actualización anterior interrumpida; revisar recuperación.'; exit 1; }
cd "$repo"
[[ -z $(git status --porcelain --untracked-files=no) ]] || { echo 'Checkout modificado; no actualizo.'; exit 1; }
current=$(git describe --tags --exact-match HEAD)
old=$(git rev-parse HEAD)
compose(){ (cd "$repo/deploy/podman"; podman compose --env-file .env -f compose.yaml "$@"); }
health(){
  for i in {1..36}; do
    if curl -fsS --max-time 5 http://127.0.0.1:8799/api/health | grep -q openmausbot; then
      sleep 5
      if curl -fsS --max-time 5 http://127.0.0.1:8799/api/health | grep -q openmausbot; then return 0; fi
    fi
    sleep 5
  done
  return 1
}
idle_desktops(){
  # Refuse unknown running containers, including private desktop containers.
  podman ps --format json | python3 -c 'import json,sys; p=json.load(sys.stdin); allowed={"omb","caddy"}; sys.exit(any((x.get("Labels") or {}).get("com.docker.compose.project")!="openmausbot-podman" or (x.get("Labels") or {}).get("com.docker.compose.service") not in allowed for x in p))'
}
if ! idle_desktops; then echo 'Escritorio activo o contenedor desconocido; aplazado.'; exit 0; fi
curl -fsS --max-time 10 http://127.0.0.1:8799/api/health | grep -q openmausbot
candidate=$(curl --fail --silent --show-error --max-time 30 --retry 2 'https://api.github.com/repos/milind-soni/OpenMausBot/releases?per_page=30' | /usr/local/libexec/maus-homeserver/release-select.py "$current")
[[ -n $candidate ]] || { echo 'Sin actualización elegible.'; exit 0; }
[[ ! -e $state/failed-$candidate ]] || { echo 'Versión previamente fallida; omitida.'; exit 0; }
# Protect the existing services against build + backup disk spikes.
[[ $(df -Pm "$HOME" | awk 'END{print $4}') -ge 12288 ]] || { echo 'Menos de 12 GiB libres; aplazado.'; exit 0; }
[[ $(git remote get-url origin) == https://github.com/milind-soni/OpenMausBot.git ]]
git fetch --no-tags origin "refs/tags/$candidate:refs/tags/$candidate"
new=$(git rev-parse "refs/tags/$candidate^{commit}")
stamp=$(date -u +%Y%m%dT%H%M%SZ)
work=$state/build-$stamp
backup=$state/backup-$stamp
mkdir "$backup"
cp "$repo/deploy/podman/.env" "$backup/env"
printf '%s\n%s\n' "$old" "$candidate" > "$backup/revisions"
git worktree add --detach "$work" "$new"
cleanup(){ git -C "$repo" worktree remove --force "$work" >/dev/null 2>&1 || true; }
trap cleanup EXIT
cp "$backup/env" "$work/deploy/podman/.env"
python3 - "$work/deploy/podman/.env" "$candidate" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1]); lines=p.read_text().splitlines()
p.write_text('\n'.join([x for x in lines if not x.startswith('OMB_IMAGE_TAG=')]+['OMB_IMAGE_TAG='+sys.argv[2]])+'\n')
PY
# Build isolated candidate before changing live app or data. No pull of mutable main.
if ! (cd "$work/deploy/podman"; podman compose --env-file .env -f compose.yaml build omb); then
  touch "$state/failed-$candidate"; echo 'Compilación fallida; versión anterior intacta.'; exit 1
fi
if ! idle_desktops; then echo 'Se inició un escritorio durante la compilación; aplazado.'; exit 0; fi
# Refuse backup if free space cannot accommodate a copy plus margin.
need=$(du -sm "$data" | awk '{print $1}')
free=$(df -Pm "$HOME" | awk 'END{print $4}')
(( free > 2*need+2048 )) || { echo 'Sin espacio suficiente para backup y recuperación.'; exit 1; }
printf '%s\n' "$backup" > "$state/in-progress"
phase=stopping
rollback(){
  rc=$?
  trap - ERR
  set +e
  echo "Fallo en fase $phase; intentando recuperación" >&2
  touch "$state/failed-$candidate"
  if [[ $phase == switched ]]; then
    compose stop omb caddy || exit 1
    restore=$state/restore-$stamp
    mkdir "$restore" || exit 1
    tar -xf "$backup/data.tar" -C "$restore" || exit 1
    mv "$data" "$state/failed-data-$stamp" || exit 1
    mv "$restore/data" "$data" || exit 1
    git -C "$repo" checkout --detach "$old" || exit 1
    cp "$backup/env" "$repo/deploy/podman/.env" || exit 1
  fi
  if compose up -d --no-build && health; then
    rm -f "$state/in-progress"
    echo 'Versión anterior recuperada.'
  else
    echo 'Recuperación no verificada; intervención necesaria.' >&2
  fi
  exit "$rc"
}
trap rollback ERR
compose stop omb caddy
# If a desktop was spawned during shutdown, do not copy mutable workspace.
idle_desktops
phase=backup
# GNU tar fails on unreadable or concurrently modified files; do not proceed.
tar -cf "$backup/data.tar" -C "$HOME/openmausbot" data
tar -tf "$backup/data.tar" >/dev/null
phase=switched
git checkout --detach "$new"
cp "$work/deploy/podman/.env" "$repo/deploy/podman/.env"
compose up -d --no-build
health
printf '%s\n' "$new" > "$HOME/omb-commit.txt"
rm -f "$state/in-progress"
trap - ERR
# Keep the latest successful backup, prior failed-state data and container images.
find "$state" -maxdepth 1 -type d -name 'backup-*' ! -path "$backup" -mtime +14 -exec rm -rf -- {} +
echo "Actualizado a $candidate. Comprueba interfaz, agente y escritorio."
