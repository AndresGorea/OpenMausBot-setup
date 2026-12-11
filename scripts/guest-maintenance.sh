#!/usr/bin/env bash
set -euo pipefail
[[ $EUID == 0 && $(hostname -s) == maus ]]
# Only this dedicated guest is modified. Caddy holds its private CA as its own user.
cat > /etc/caddy/Caddyfile <<'CADDY'
{
    admin off
    auto_https disable_redirects
    skip_install_trust
}
https://localhost:8443 {
    bind 127.0.0.1
    tls internal
    encode zstd gzip
    header {
        -Server
        X-Content-Type-Options nosniff
        Referrer-Policy no-referrer
    }
    handle /hooks/* {
        reverse_proxy 127.0.0.1:8800
    }
    handle {
        reverse_proxy 127.0.0.1:8799 {
            flush_interval -1
        }
    }
}
CADDY
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl enable caddy
systemctl restart caddy
CA=/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt
for i in {1..15}; do [[ -s $CA ]] && break; sleep 2; done
curl --fail --silent --show-error --cacert "$CA" https://localhost:8443/api/health | grep -q openmausbot
# Security updates only (Debian's default allowed origins); do not reboot automatically.
cat > /etc/apt/apt.conf.d/52maus-periodic <<'APT'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
Unattended-Upgrade::Automatic-Reboot "false";
APT
systemctl enable --now apt-daily.timer apt-daily-upgrade.timer
cat > /etc/systemd/system/maus-update.service <<'UNIT'
[Unit]
Description=OpenMausBot release maintenance (unprivileged)
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
User=omb
Environment=HOME=/home/omb
ExecStart=/usr/local/libexec/maus-homeserver/guest-update.sh
Nice=15
IOSchedulingClass=idle
TimeoutStartSec=3h
UMask=0077
UNIT
# NoNewPrivileges prevents setuid newuidmap/newgidmap, required by rootless Podman.
# User isolation is provided by omb + the VM; do not break its rootless runtime.
cat > /etc/systemd/system/maus-update.timer <<'UNIT'
[Unit]
Description=Weekly OpenMausBot update check
[Timer]
OnCalendar=Sun *-*-* 04:00:00
RandomizedDelaySec=15min
Persistent=false
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now maus-update.timer
printf '\nHTTPS comprobado dentro del invitado. Actualizaciones semanales activadas.\n'
