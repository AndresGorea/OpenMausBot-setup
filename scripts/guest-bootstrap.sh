#!/usr/bin/env bash
# Guest provisioning script executed as root inside the Debian 13 KVM VM (maus).
# Sets up ephemeral encrypted swap, LUKS2 data disk (/var/lib/maus-data), unprivileged
# user `omb` (no sudo), rootless Podman socket, verified podman-remote v5.8.3, pinned
# OpenMausBot OCI digest, initial config.json/server.env, and validated Quadlet unit.
set -euo pipefail
[[ $EUID == 0 && $(hostname -s) == maus ]] || { echo 'Must be run as root inside the maus guest.' >&2; exit 1; }
cd /
# shellcheck source=/dev/null
. /etc/os-release
[[ $ID == debian && $VERSION_ID == 13 && $(uname -m) == x86_64 ]] || { echo 'Debian 13 x86_64 is required inside the guest.' >&2; exit 1; }

CONF=/etc/maus-homeserver/maus-homeserver.conf
[[ -f $CONF ]] || { echo "Missing $CONF inside the guest." >&2; exit 1; }

read_cfg() {
  local key=$1 def=${2:-} val
  val=$(sed -n "s/^${key}=//p" "$CONF" | tail -n 1 || true)
  val="${val%\"}"
  val="${val#\"}"
  printf '%s' "${val:-$def}"
}

VM_SWAP_MIB=$(read_cfg VM_SWAP_MIB 2048)
ENCRYPTION_PROFILE=$(read_cfg ENCRYPTION_PROFILE standard)
ACCESS_MODE=$(read_cfg ACCESS_MODE ssh)
TAILSCALE_FQDN=$(read_cfg TAILSCALE_FQDN "")
CLIENT_HTTPS_PORT=$(read_cfg CLIENT_HTTPS_PORT 8443)
OMB_IMAGE_REPO=$(read_cfg OMB_IMAGE_REPO ghcr.io/milind-soni/openmausbot)
OMB_INITIAL_TAG=$(read_cfg OMB_INITIAL_TAG v0.1.201)
OMB_OFF_THE_GRID=$(read_cfg OMB_OFF_THE_GRID 1)
OMB_CONTAINER_MEMORY_MAX=$(read_cfg OMB_CONTAINER_MEMORY_MAX 3072M)
OMB_CONTAINER_TASKS_MAX=$(read_cfg OMB_CONTAINER_TASKS_MAX 1024)
DESKTOP_MEMORY_GB=$(read_cfg DESKTOP_MEMORY_GB 2)
DESKTOP_CPUS=$(read_cfg DESKTOP_CPUS 2)
DESKTOP_MAX_INSTANCES=$(read_cfg DESKTOP_MAX_INSTANCES 1)
DESKTOP_IDLE_TIMEOUT_MIN=$(read_cfg DESKTOP_IDLE_TIMEOUT_MIN 60)

DATA_DEV=/dev/disk/by-id/virtio-MAUS_DATA
DATA_MOUNT=/var/lib/maus-data
PODMAN_REMOTE_URL=https://github.com/podman-container-tools/podman/releases/download/v5.8.3/podman-remote-static-linux_amd64.tar.gz
PODMAN_REMOTE_SHA256=8431e989a1383e4dc2582a178538b3a686160e15db9f5f2de2501a61dbf91c62

[[ -e $DATA_DEV ]] || { echo "CRITICAL FAILURE: missing data disk $DATA_DEV." >&2; exit 1; }

PASSPHRASE=""
if [[ ${MAUS_PASSPHRASE_STDIN:-0} == 1 ]]; then
  PASSPHRASE=$(cat)
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
# Debian 13 split systemd-cryptsetup-generator out of systemd into systemd-cryptsetup;
# with --no-install-recommends it must be listed explicitly or /etc/crypttab is ignored on boot.
apt-get install -y --no-install-recommends \
  podman uidmap slirp4netns passt fuse-overlayfs dbus-user-session libpam-systemd \
  cryptsetup systemd-cryptsetup curl ca-certificates python3 jq sqlite3 qemu-guest-agent \
  caddy unattended-upgrades openssl tar gzip

# 1. Ephemeral encrypted swap (random key per boot).
if (( VM_SWAP_MIB > 0 )); then
  if [[ ! -e /swap-maus ]]; then
    (umask 077; dd if=/dev/zero of=/swap-maus bs=1M count="$VM_SWAP_MIB" status=none)
    chmod 0600 /swap-maus
  fi
  if ! grep -q '^swap-maus ' /etc/crypttab 2>/dev/null; then
    echo 'swap-maus /swap-maus /dev/urandom swap,cipher=aes-xts-plain64,size=512' >> /etc/crypttab
  fi
  if ! grep -q '^/dev/mapper/swap-maus ' /etc/fstab; then
    echo '/dev/mapper/swap-maus none swap sw 0 0' >> /etc/fstab
  fi
  # swapon --show=NAME prints the resolved device path (/dev/dm-X), not the /dev/mapper symlink.
  swap_real=$(readlink -f /dev/mapper/swap-maus 2>/dev/null || echo /dev/mapper/swap-maus)
  if ! swapon --show=NAME --noheadings | grep -Fxq -e /dev/mapper/swap-maus -e "$swap_real"; then
    if [[ ! -e /dev/mapper/swap-maus ]]; then
      cryptsetup open --type plain --cipher aes-xts-plain64 --key-size 512 --key-file /dev/urandom /swap-maus swap-maus
      mkswap /dev/mapper/swap-maus >/dev/null
    fi
    swapon /dev/mapper/swap-maus
  fi
fi

# 2. Separate LUKS2 data disk (never reformats an existing project volume).
dev_type=$(blkid -o value -s TYPE "$DATA_DEV" 2>/dev/null || true)
dev_label=$(blkid -o value -s LABEL "$DATA_DEV" 2>/dev/null || true)
mkdir -p "$DATA_MOUNT"

if [[ -z $dev_type ]]; then
  echo "Initializing new data disk with LUKS2 ($ENCRYPTION_PROFILE profile)..."
  if [[ $ENCRYPTION_PROFILE == standard ]]; then
    install -d -m 0700 /etc/maus-keys
    if [[ ! -f /etc/maus-keys/data.key ]]; then
      (umask 0377; head -c 64 /dev/urandom > /etc/maus-keys/data.key)
      chmod 0400 /etc/maus-keys/data.key
    fi
    cryptsetup luksFormat --type luks2 --cipher aes-xts-plain64 --key-size 512 --pbkdf argon2id \
      --batch-mode --key-file /etc/maus-keys/data.key "$DATA_DEV"
    cryptsetup open --key-file /etc/maus-keys/data.key "$DATA_DEV" maus-data
  else
    [[ -n $PASSPHRASE ]] || { echo 'strict profile requires passphrase via stdin.' >&2; exit 1; }
    printf '%s' "$PASSPHRASE" | cryptsetup luksFormat --type luks2 --cipher aes-xts-plain64 --key-size 512 --pbkdf argon2id \
      --batch-mode --key-file - "$DATA_DEV"
    printf '%s' "$PASSPHRASE" | cryptsetup open --key-file - "$DATA_DEV" maus-data
  fi
  mkfs.ext4 -q -L MAUS_DATA /dev/mapper/maus-data
  dev_type=crypto_LUKS
fi

MOUNT_SRC=""
if [[ $dev_type == crypto_LUKS ]]; then
  luks_uuid=$(blkid -o value -s UUID "$DATA_DEV")
  if [[ ! -e /dev/mapper/maus-data ]]; then
    if [[ $ENCRYPTION_PROFILE == standard && -f /etc/maus-keys/data.key ]]; then
      cryptsetup open --key-file /etc/maus-keys/data.key "$DATA_DEV" maus-data
    elif [[ -n $PASSPHRASE ]]; then
      printf '%s' "$PASSPHRASE" | cryptsetup open --key-file - "$DATA_DEV" maus-data
    else
      echo 'Data disk is encrypted (strict) and locked. Run mausctl unlock after boot.' >&2
      exit 1
    fi
  fi
  inner_type=$(blkid -o value -s TYPE /dev/mapper/maus-data 2>/dev/null || true)
  inner_label=$(blkid -o value -s LABEL /dev/mapper/maus-data 2>/dev/null || true)
  [[ $inner_type == ext4 && $inner_label == MAUS_DATA ]] || {
    echo "Decrypted volume does not contain ext4 labeled MAUS_DATA ($inner_type/$inner_label)." >&2
    exit 1
  }
  if ! grep -q '^maus-data ' /etc/crypttab 2>/dev/null; then
    if [[ $ENCRYPTION_PROFILE == standard ]]; then
      echo "maus-data UUID=$luks_uuid /etc/maus-keys/data.key luks,discard" >> /etc/crypttab
    else
      echo "maus-data UUID=$luks_uuid none luks,noauto,discard" >> /etc/crypttab
    fi
  fi
  MOUNT_SRC=/dev/mapper/maus-data
elif [[ $dev_type == ext4 && $dev_label == MAUS_DATA ]]; then
  MOUNT_SRC=$DATA_DEV
else
  echo "SECURITY FAILURE: $DATA_DEV contains an unexpected format ($dev_type/$dev_label). Leaving untouched." >&2
  exit 1
fi

unset PASSPHRASE

if ! grep -q " $DATA_MOUNT " /etc/fstab; then
  if [[ $ENCRYPTION_PROFILE == strict && $dev_type == crypto_LUKS ]]; then
    echo "$MOUNT_SRC $DATA_MOUNT ext4 defaults,noatime,noauto,nofail 0 2" >> /etc/fstab
  else
    echo "$MOUNT_SRC $DATA_MOUNT ext4 defaults,noatime,x-systemd.requires=systemd-cryptsetup@maus\\x2ddata.service 0 2" >> /etc/fstab
  fi
fi

if ! mountpoint -q "$DATA_MOUNT"; then
  mount "$MOUNT_SRC" "$DATA_MOUNT"
fi
touch "$DATA_MOUNT/.maus-data-mounted"
chmod 0644 "$DATA_MOUNT/.maus-data-mounted"

# 3. Unprivileged user `omb` (no sudo) and rootless Podman >= 4.9.
if ! id omb >/dev/null 2>&1; then
  useradd -m -s /bin/bash omb
fi
if id -nG omb | tr ' ' '\n' | grep -Fxq sudo; then
  echo 'SECURITY FAILURE: user omb must never belong to the sudo group.' >&2
  exit 1
fi
for f in /etc/subuid /etc/subgid; do
  grep -q '^omb:' "$f" || { echo "Missing subuid/subgid range for omb in $f" >&2; exit 1; }
done

install -d -m 0700 -o omb -g omb "$DATA_MOUNT/openmausbot" "$DATA_MOUNT/openmausbot/.openmausbot"
install -d -m 0755 -o root -g root "$DATA_MOUNT/bin"

loginctl enable-linger omb
uid=$(id -u omb)
systemctl start "user@$uid.service"

U=(runuser -u omb -- env -C /home/omb HOME=/home/omb "XDG_RUNTIME_DIR=/run/user/$uid" "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus")
"${U[@]}" systemctl --user enable --now podman.socket
"${U[@]}" podman info --format '{{.Host.Security.Rootless}}' | grep -Fxq true

podman_ver=$(podman version --format '{{.Client.Version}}' 2>/dev/null || podman --version | awk '{print $NF}')
dpkg --compare-versions "$podman_ver" ge 4.9 || { echo "Podman >= 4.9 is required (found: $podman_ver)." >&2; exit 1; }

# 4. SHA-256 verified podman-remote static client for Local VM desktops.
CLIENT_BIN="$DATA_MOUNT/bin/podman-remote"
if [[ ! -x $CLIENT_BIN ]]; then
  tmp_tgz=$(mktemp)
  curl --fail --location --proto '=https' --retry 3 "$PODMAN_REMOTE_URL" -o "$tmp_tgz"
  printf '%s  %s\n' "$PODMAN_REMOTE_SHA256" "$tmp_tgz" | sha256sum -c -
  tar -xzf "$tmp_tgz" -O bin/podman-remote-static-linux_amd64 > "${CLIENT_BIN}.tmp"
  chmod 0755 "${CLIENT_BIN}.tmp"
  mv "${CLIENT_BIN}.tmp" "$CLIENT_BIN"
  rm -f "$tmp_tgz"
fi

# 5. Official OpenMausBot image selection pinned by immutable digest (@sha256:...).
ENV_PIN_FILE="$DATA_MOUNT/.env"
SERVER_ENV_FILE="$DATA_MOUNT/server.env"
UNIT_DIR="/home/omb/.config/containers/systemd"
UNIT_FILE="$UNIT_DIR/openmausbot.container"

IMAGE_REF=""
if [[ -f $ENV_PIN_FILE ]]; then
  IMAGE_REF=$(sed -n 's/^OMB_IMAGE=//p' "$ENV_PIN_FILE" | tail -n 1 || true)
fi

if [[ -z $IMAGE_REF ]]; then
  stable_body=$(mktemp)
  code=$(curl -sS --max-time 20 -o "$stable_body" -w '%{http_code}' https://raw.githubusercontent.com/milind-soni/OpenMausBot/channels/stable.json || true)
  if [[ $code == 200 ]]; then
    cand=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d.get("image",""))' "$stable_body" 2>/dev/null || true)
    if [[ $cand =~ ^${OMB_IMAGE_REPO}@sha256:[0-9a-f]{64}$ ]]; then
      IMAGE_REF=$cand
    fi
  fi
  rm -f "$stable_body"
  [[ -n $IMAGE_REF ]] || IMAGE_REF="${OMB_IMAGE_REPO}:${OMB_INITIAL_TAG}"
fi

"${U[@]}" podman pull -q "$IMAGE_REF" >/dev/null
if [[ $IMAGE_REF != *@sha256:* ]]; then
  digest=$("${U[@]}" podman image inspect -f '{{range .RepoDigests}}{{println .}}{{end}}' "$IMAGE_REF" | grep -E "^${OMB_IMAGE_REPO}@sha256:[0-9a-f]{64}$" | head -n 1 || true)
  [[ -n $digest ]] || { echo "Failed to resolve immutable digest for $IMAGE_REF" >&2; exit 1; }
  IMAGE_REF=$digest
fi

RUN_UID=$("${U[@]}" podman run --rm --network none --entrypoint id "$IMAGE_REF" -u)
RUN_GID=$("${U[@]}" podman run --rm --network none --entrypoint id "$IMAGE_REF" -g)

# 6. Initial config.json (only created if absent, preserving existing user preferences).
CFG_JSON="$DATA_MOUNT/openmausbot/.openmausbot/config.json"
if [[ ! -f $CFG_JSON ]]; then
  python3 - "$CFG_JSON" "$DESKTOP_MAX_INSTANCES" "$DESKTOP_MEMORY_GB" "$DESKTOP_CPUS" "$DESKTOP_IDLE_TIMEOUT_MIN" "$OMB_OFF_THE_GRID" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
cfg = {
    "localVm": {
        "mode": "per-bot",
        "maxInstances": int(sys.argv[2]),
        "memoryGb": int(sys.argv[3]),
        "cpus": int(sys.argv[4]),
        "idleTimeoutMinutes": int(sys.argv[5]),
    },
    "privacy": {
        "offTheGrid": sys.argv[6] == "1"
    },
}
p.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
PY
  chown omb:omb "$CFG_JSON"
  chmod 0600 "$CFG_JSON"
fi

if [[ $ACCESS_MODE == tailscale && -n $TAILSCALE_FQDN ]]; then
  PUBLIC_URL="https://${TAILSCALE_FQDN}"
else
  PUBLIC_URL="https://localhost:${CLIENT_HTTPS_PORT}"
fi

if [[ ! -f $SERVER_ENV_FILE ]]; then
  cat > "$SERVER_ENV_FILE" <<EOF
OMB_PORT=8799
OMB_WEBHOOK_PORT=8800
OMB_SERVER_NAME=mausbot-homeserver
OMB_PUBLIC_URL=$PUBLIC_URL
OMB_WEBHOOK_PUBLIC_URL=$PUBLIC_URL
OMB_OFF_THE_GRID=$OMB_OFF_THE_GRID
OMB_CLI_PREFIX=podman exec -it openmausbot openmausbot
EOF
  chown omb:omb "$SERVER_ENV_FILE"
  chmod 0600 "$SERVER_ENV_FILE"
fi

printf 'OMB_IMAGE=%s\n' "$IMAGE_REF" > "$ENV_PIN_FILE"
chown omb:omb "$ENV_PIN_FILE"
chmod 0600 "$ENV_PIN_FILE"

"${U[@]}" mkdir -p "$UNIT_DIR"
printf '%s\n' "$UNIT_FILE" > "$DATA_MOUNT/podman.unit"
chown omb:omb "$DATA_MOUNT/podman.unit"
chmod 0600 "$DATA_MOUNT/podman.unit"

cat > "$UNIT_FILE" <<UNIT
[Unit]
Description=OpenMausBot server (rootless Podman Quadlet)
RequiresMountsFor=$DATA_MOUNT
Wants=podman.socket
After=podman.socket

[Container]
ContainerName=openmausbot
Image=$IMAGE_REF
Network=host
UserNS=keep-id:uid=$RUN_UID,gid=$RUN_GID
Volume=$DATA_MOUNT/openmausbot:/data
Volume=/run/user/$uid/podman:/run/omb-podman
Volume=$CLIENT_BIN:/usr/local/bin/podman:ro
EnvironmentFile=$SERVER_ENV_FILE
Environment=CONTAINER_HOST=unix:///run/omb-podman/podman.sock
Environment=OMB_LOCAL_VM_PATH_MAP=/data:$DATA_MOUNT/openmausbot
ShmSize=512m
HealthCmd=curl -sf --max-time 4 http://127.0.0.1:8799/api/health | grep -q openmausbot
HealthInterval=30s
HealthTimeout=5s
HealthRetries=3
HealthStartPeriod=120s
HealthOnFailure=kill

[Service]
ExecStartPre=/usr/bin/test -f $DATA_MOUNT/.maus-data-mounted
MemoryMax=$OMB_CONTAINER_MEMORY_MAX
TasksMax=$OMB_CONTAINER_TASKS_MAX
Restart=on-failure
RestartPreventExitStatus=78
RestartSec=5
TimeoutStartSec=300
TimeoutStopSec=70

[Install]
WantedBy=default.target
UNIT
chown omb:omb "$UNIT_FILE"
chmod 0644 "$UNIT_FILE"

QUADLET_BIN=""
for cand in /usr/libexec/podman/quadlet /usr/lib/podman/quadlet; do
  if [[ -x $cand ]]; then QUADLET_BIN=$cand; break; fi
done
[[ -n $QUADLET_BIN ]] || { echo 'Missing Podman quadlet binary.' >&2; exit 1; }
dry=$("${U[@]}" env QUADLET_UNIT_DIRS="$UNIT_DIR" "$QUADLET_BIN" -dryrun -user 2>&1 || true)
[[ $dry == *"---openmausbot.service---"* ]] || { echo "Invalid Quadlet unit: $dry" >&2; exit 1; }

"${U[@]}" systemctl --user daemon-reload
# Podman Quadlet units are automatically wired into default.target.wants by the
# generator; calling `systemctl enable` fails with "transient or generated".
"${U[@]}" systemctl --user restart openmausbot.service

for _ in $(seq 1 48); do
  if curl -fsS --max-time 3 http://127.0.0.1:8799/api/health | grep -q openmausbot; then
    echo "OpenMausBot running inside guest ($IMAGE_REF)."
    exit 0
  fi
  sleep 5
done

echo 'OpenMausBot did not respond on /api/health within 240s. Check journalctl --user -u openmausbot.' >&2
exit 1
