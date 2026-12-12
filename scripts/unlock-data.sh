#!/usr/bin/env bash
# Unlock the LUKS2 data disk (strict profile) and start OpenMausBot + Caddy inside the VM.
set -euo pipefail
[[ $EUID == 0 && $(hostname -s) == maus ]] || { echo 'Must run inside the maus guest.' >&2; exit 1; }
cd /

DATA_DEV=/dev/disk/by-id/virtio-MAUS_DATA
DATA_MOUNT=/var/lib/maus-data
[[ -e $DATA_DEV ]] || { echo "Missing $DATA_DEV" >&2; exit 1; }

if [[ ! -e /dev/mapper/maus-data ]]; then
  if [[ ${MAUS_PASSPHRASE_STDIN:-0} == 1 ]]; then
    cryptsetup open --key-file - "$DATA_DEV" maus-data
  elif [[ -f /etc/maus-keys/data.key ]]; then
    cryptsetup open --key-file /etc/maus-keys/data.key "$DATA_DEV" maus-data
  else
    cryptsetup open "$DATA_DEV" maus-data
  fi
fi

if ! mountpoint -q "$DATA_MOUNT"; then
  mount /dev/mapper/maus-data "$DATA_MOUNT"
fi
touch "$DATA_MOUNT/.maus-data-mounted"
chmod 0644 "$DATA_MOUNT/.maus-data-mounted"

uid=$(id -u omb)
systemctl start "user@$uid.service"
runuser -u omb -- env -C /home/omb HOME=/home/omb XDG_RUNTIME_DIR="/run/user/$uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
  systemctl --user restart openmausbot.service
systemctl restart caddy

for _ in $(seq 1 30); do
  if curl -fsS --max-time 3 http://127.0.0.1:8799/api/health | grep -q openmausbot; then
    echo "Storage unlocked and OpenMausBot operational."
    exit 0
  fi
  sleep 2
done

echo 'Storage mounted, but OpenMausBot did not become healthy in time.' >&2
exit 1
