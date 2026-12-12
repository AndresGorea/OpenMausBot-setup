#!/usr/bin/env bash
set -euo pipefail
[[ $EUID == 0 && $(hostname -s) == maus ]] || { echo 'Solo dentro del invitado maus.' >&2; exit 1; }
cd /

CONF=/etc/maus-homeserver/maus-homeserver.conf
CADDY_SRC=/etc/maus-homeserver/Caddyfile
[[ -f $CADDY_SRC ]] || { echo "Falta $CADDY_SRC" >&2; exit 1; }

read_cfg() {
  local key=$1 def=${2:-} val
  val=$(sed -n "s/^${key}=//p" "$CONF" | tail -n 1 || true)
  val="${val%\"}"
  val="${val#\"}"
  printf '%s' "${val:-$def}"
}

CLIENT_HTTPS_PORT=$(read_cfg CLIENT_HTTPS_PORT 8443)
AUTO_UPDATE_ENABLED=$(read_cfg AUTO_UPDATE_ENABLED 1)
UPDATE_CALENDAR=$(read_cfg UPDATE_CALENDAR "Sun *-*-* 04:00:00")

# 1. Caddy único en loopback con TLS interno y headers de proxy autenticados.
# Se usa restart en lugar de reload porque Caddyfile define `admin off` (sin API :2019).
install -m 0644 "$CADDY_SRC" /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl enable caddy
systemctl restart caddy

CA=/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt
for _ in $(seq 1 20); do
  [[ -s $CA ]] && break
  sleep 1
done
[[ -s $CA ]] || { echo 'CA interna de Caddy no generada a tiempo.' >&2; exit 1; }
curl --fail --silent --show-error --cacert "$CA" "https://localhost:${CLIENT_HTTPS_PORT}/api/health" | grep -q openmausbot

# 2. Política de journald acotada (privacidad y disco).
install -d -m 0755 /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/50-maus.conf <<'JRN'
[Journal]
SystemMaxUse=200M
RuntimeMaxUse=50M
MaxRetentionSec=30day
Compress=yes
JRN
systemctl restart systemd-journald

# 3. Actualizaciones automáticas de seguridad Debian (sin reinicios inesperados).
cat > /etc/apt/apt.conf.d/52maus-periodic <<'APT'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
Unattended-Upgrade::Automatic-Reboot "false";
APT
systemctl enable --now apt-daily.timer apt-daily-upgrade.timer

# 4. Servicio/temporizador sin privilegios de actualización OpenMausBot.
cat > /etc/systemd/system/maus-update.service <<'UNIT'
[Unit]
Description=Maus Home Server OpenMausBot release maintenance
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=omb
Environment=HOME=/home/omb
ExecStart=/usr/local/libexec/maus-homeserver/guest-update.sh
Nice=15
IOSchedulingClass=idle
TimeoutStartSec=30m
UMask=0077
UNIT

cat > /etc/systemd/system/maus-update.timer <<UNIT
[Unit]
Description=Weekly OpenMausBot update check

[Timer]
OnCalendar=$UPDATE_CALENDAR
RandomizedDelaySec=15min
Persistent=true

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
if [[ $AUTO_UPDATE_ENABLED == 1 ]]; then
  systemctl enable --now maus-update.timer
else
  systemctl disable --now maus-update.timer >/dev/null 2>&1 || true
fi

printf 'Caddy TLS verificado, journald acotado y mantenimiento configurado.\n'
