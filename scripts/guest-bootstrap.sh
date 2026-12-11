#!/usr/bin/env bash
set -euo pipefail
[[ $EUID == 0 && $(hostname -s) == maus ]] || { echo 'Solo dentro del invitado maus'; exit 1; }
. /etc/os-release
[[ $ID == debian && $VERSION_ID == 13 && $(uname -m) == x86_64 ]]
ALLOW=${1:-0}
apt-get update
apt-get install -y --no-install-recommends podman podman-compose uidmap slirp4netns passt fuse-overlayfs dbus-user-session libpam-systemd git curl ca-certificates python3 openssh-server qemu-guest-agent caddy unattended-upgrades
if [[ ! -e /swap-maus ]]; then
  (umask 077; dd if=/dev/zero of=/swap-maus bs=1M count=2048 status=none)
  chmod 600 /swap-maus; mkswap /swap-maus
fi
grep -q '^/swap-maus ' /etc/fstab || echo '/swap-maus none swap sw 0 0' >> /etc/fstab
swapon --show=NAME --noheadings | grep -Fxq /swap-maus || swapon /swap-maus
if ! id omb >/dev/null 2>&1; then useradd -m -s /bin/bash omb; fi
# dedicated service account: never grant sudo or access to admin keys.
! id -nG omb | tr ' ' '\n' | grep -Fxq sudo
for f in /etc/subuid /etc/subgid; do grep -q '^omb:' "$f" || { echo "Falta rango omb en $f; asignar rango no solapado manualmente."; exit 1; }; done
loginctl enable-linger omb
uid=$(id -u omb)
systemctl start "user@$uid.service"
U=(runuser -u omb -- env HOME=/home/omb XDG_RUNTIME_DIR=/run/user/$uid DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus)
"${U[@]}" systemctl --user enable --now podman.socket
"${U[@]}" podman info --format '{{.Host.Security.Rootless}}' | grep -Fx true
pv=$(podman --version | awk '{print $NF}'); cv=$(dpkg-query -W -f='${Version}' podman-compose)
printf 'Podman %s; podman-compose %s (referencia oficial 5.8.3 / 1.6.0)\n' "$pv" "$cv"
if [[ $ALLOW != 1 ]] && { ! dpkg --compare-versions "$pv" ge 5.8.3 || ! dpkg --compare-versions "$cv" ge 1.6.0; }; then
  echo 'VM preparada. Versiones inferiores a la referencia: no se compila sin aceptar prueba. En el host: ./scripts/resume.sh --allow-untested-podman'; exit 3
fi
"${U[@]}" bash -s <<'USER_SCRIPT'
set -euo pipefail
umask 077
cd "$HOME"
if [[ ! -d OpenMausBot/.git ]]; then git clone --branch v0.1.201 --single-branch https://github.com/milind-soni/OpenMausBot.git; fi
cd OpenMausBot
git rev-parse HEAD | tee "$HOME/omb-commit.txt"
# Existing checkout remains at its installed revision; updater is installed separately.
cd deploy/podman
sh setup.sh
python3 - <<'ENV_PY'
import pathlib
p=pathlib.Path('.env')
lines=p.read_text().splitlines()
values={'OMB_PUBLIC_URL':'https://localhost:8443','OMB_HTTPS_HOST':'localhost'}
p.write_text('\n'.join([x for x in lines if x.split('=',1)[0] not in values]+[f'{k}={v}' for k,v in values.items()])+'\n')
ENV_PY
mkdir -p "$HOME/openmausbot/data/.openmausbot"
python3 - <<'PY'
import json,pathlib
p=pathlib.Path.home()/'openmausbot/data/.openmausbot/config.json'
if not p.exists(): p.write_text(json.dumps({'localVm':{'mode':'per-bot','maxInstances':1,'memoryGb':2,'cpus':2}},indent=2)+'\n')
else: print('Configuración existente conservada; comprobar límites antes de crear escritorio.')
PY
export PODMAN_COMPOSE_PROVIDER=podman-compose
podman compose --env-file .env -f compose.yaml config >/dev/null
# Official full build; no model engine or credentials preconfigured.
podman compose --env-file .env -f compose.yaml up -d --build
mkdir -p "$HOME/.config/systemd/user"
cat > "$HOME/.config/systemd/user/maus-stack.service" <<'UNIT'
[Unit]
Description=OpenMausBot Podman stack
Requires=podman.socket
After=podman.socket
[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=%h/OpenMausBot/deploy/podman
Environment=PODMAN_COMPOSE_PROVIDER=podman-compose
ExecStart=/usr/bin/podman compose --env-file .env -f compose.yaml up -d --no-build
[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
systemctl --user enable --now maus-stack.service
for i in {1..30}; do if curl -fsS http://127.0.0.1:8799/api/health | grep -q openmausbot && curl -fsS http://127.0.0.1:8080/ >/dev/null; then echo 'Servidor y proxy responden.'; exit 0; fi; sleep 5; done
echo 'No se confirmó la salud. Revisa podman logs y docs.'; exit 1
USER_SCRIPT
