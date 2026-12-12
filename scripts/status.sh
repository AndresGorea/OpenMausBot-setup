#!/usr/bin/env bash
# Print host, firewall, backup, and guest status summary.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

printf '=== Host ===\n'
free -h
df -h "$MAUS_IMAGES_DIR" "$MAUS_LIB_DIR" 2>/dev/null || true
maus_as_root virsh -c qemu:///system dominfo "$VM_NAME" 2>/dev/null || echo "VM '$VM_NAME' is not defined"
maus_as_root systemctl is-active maus-vm.service maus-guard-watchdog.timer maus-backup.timer 2>/dev/null || true

printf '\n=== Firewall inet maus_guard ===\n'
maus_as_root nft list table inet maus_guard 2>/dev/null || echo 'WARNING: table inet maus_guard missing'

if [[ -f "${MAUS_LIB_DIR}/last-backup.json" ]]; then
  printf '\n=== Last Backup ===\n'
  cat "${MAUS_LIB_DIR}/last-backup.json"
fi

printf '\n=== Guest (%s) ===\n' "$VM_IP"
if "${SSH[@]}" -o BatchMode=yes "$GUEST" true 2>/dev/null; then
  "${SSH[@]}" "$GUEST" '
    set -euo pipefail
    free -h
    swapon --show || true
    df -h / /var/lib/maus-data 2>/dev/null || true
    echo "--- LUKS & Data Disk ---"
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT /dev/disk/by-id/virtio-MAUS_DATA 2>/dev/null || true
    echo "--- Rootless Podman ---"
    cd /
    sudo runuser -u omb -- env -C /home/omb XDG_RUNTIME_DIR=/run/user/$(id -u omb) podman ps
    sudo runuser -u omb -- env -C /home/omb XDG_RUNTIME_DIR=/run/user/$(id -u omb) podman stats --no-stream
    echo "--- OpenMausBot Health & Image ---"
    curl -fsS --max-time 4 http://127.0.0.1:8799/api/health || echo "HEALTH FAILED"
    echo
    sed -n "s/^OMB_IMAGE=//p" /var/lib/maus-data/.env 2>/dev/null || true
    echo "--- Caddy & CA Certificate ---"
    systemctl is-active caddy || true
    if sudo test -f /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt; then
      sudo openssl x509 -in /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt -noout -enddate -fingerprint -sha256
    fi
    echo "--- Reboot Pending / Timers ---"
    if [[ -f /var/run/reboot-required ]]; then echo "NOTICE: guest reboot required for OS patches"; else echo "No guest reboot required"; fi
    systemctl list-timers --all --no-pager maus-update.timer apt-daily-upgrade.timer || true
  '
else
  echo "No SSH connection to guest ($GUEST)."
fi
