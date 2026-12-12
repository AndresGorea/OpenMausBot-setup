#!/usr/bin/env bash
# Idempotent resume handler for final installation phases (UEFI boot, SSH, cloud-init,
# guest-bootstrap, guest-maintenance, Restic repository init, and HTTPS access mode).
# Usage: scripts/resume.sh [--non-interactive] [--force-guest] [--config PATH]
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

NON_INTERACTIVE=0
FORCE_GUEST=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --force-guest) FORCE_GUEST=1; shift ;;
    --config)
      [[ $# -ge 2 ]] || maus_die "--config requires a path"
      MAUS_CONFIG_OVERRIDE=$2
      maus_init_config "$MAUS_CONFIG_OVERRIDE"
      shift 2
      ;;
    *) maus_die "Usage: $0 [--non-interactive] [--force-guest] [--config PATH]" ;;
  esac
done

maus_validate_config
maus_ensure_host_dirs

STATE_PY="$SCRIPT_DIR/lib/state.py"
RENDER_PY="$SCRIPT_DIR/lib/render.py"

phase_done() { python3 "$STATE_PY" phase-done --file "$MAUS_STATE_FILE" --phase "$1"; }
phase_start() { python3 "$STATE_PY" phase-start --file "$MAUS_STATE_FILE" --phase "$1"; }
phase_fail() { python3 "$STATE_PY" phase-fail --file "$MAUS_STATE_FILE" --phase "$1" --error "$2"; }
phase_is_done() { python3 "$STATE_PY" phase-check --file "$MAUS_STATE_FILE" --phase "$1" >/dev/null 2>&1; }

# --- Phase vm_boot: verify firewall, VM service, serial console, and SSH ---
phase_start vm_boot
maus_info "Verifying firewall inet maus_guard and maus-vm.service..."
maus_as_root nft list table inet maus_guard >/dev/null || maus_die "nftables table inet maus_guard is inactive. Run sudo systemctl start maus-vm.service."
if ! maus_as_root systemctl is-active --quiet maus-vm.service; then
  maus_as_root systemctl start maus-vm.service
fi

maus_info "Waiting for VM '$VM_NAME' boot and SSH availability at $VM_IP..."
ssh_ready=0
for i in $(seq 1 60); do
  if "${SSH[@]}" -o BatchMode=yes "$GUEST" true 2>/dev/null; then
    ssh_ready=1
    break
  fi
  if (( i % 6 == 0 )); then
    vm_state=$(maus_as_root virsh -c qemu:///system domstate "$VM_NAME" 2>/dev/null || echo "unknown")
    lease=$(maus_as_root virsh -c qemu:///system net-dhcp-leases "$VM_NET_NAME" 2>/dev/null | grep -F "$VM_IP" || true)
    maus_info "Boot progress (${i}/60): state=$vm_state dhcp=${lease:-pending}"
  fi
  sleep 5
done

if [[ $ssh_ready != 1 ]]; then
  vm_state=$(maus_as_root virsh -c qemu:///system domstate "$VM_NAME" 2>/dev/null || echo "unknown")
  maus_err "Unable to connect via SSH to $GUEST after 300s (VM state: $vm_state)."
  if maus_as_root test -f "${MAUS_LOG_DIR}/vm-console.log"; then
    maus_err "Last 40 lines of serial console (${MAUS_LOG_DIR}/vm-console.log):"
    maus_as_root tail -n 40 "${MAUS_LOG_DIR}/vm-console.log" >&2 || true
  fi
  phase_fail vm_boot "VM SSH unavailable"
  exit 1
fi

maus_info "Waiting for cloud-init completion inside the guest..."
"${SSH[@]}" "$GUEST" 'sudo cloud-init status --wait' >/dev/null
"${SSH[@]}" "$GUEST" 'test -e /dev/disk/by-id/virtio-MAUS_DATA' || {
  phase_fail vm_boot "virtio-MAUS_DATA disk not found inside guest"
  maus_die "Persistent disk virtio-MAUS_DATA did not appear inside the guest."
}
phase_done vm_boot

# --- Phase guest_bootstrap ---
if [[ $FORCE_GUEST == 1 ]] || ! phase_is_done guest_bootstrap; then
  phase_start guest_bootstrap
  maus_info "Uploading provisioning scripts to guest..."
  "${SSH[@]}" "$GUEST" 'sudo install -d -m 0755 -o root -g root /usr/local/libexec/maus-homeserver /etc/maus-homeserver'
  for file in guest-bootstrap.sh guest-maintenance.sh guest-update.sh release-select.py unlock-data.sh desktop-tools.sh; do
    "${SSH[@]}" "$GUEST" "sudo install -m 0755 /dev/stdin /usr/local/libexec/maus-homeserver/$file" < "$SCRIPT_DIR/$file"
  done
  "${SSH[@]}" "$GUEST" "sudo install -m 0644 /dev/stdin /etc/maus-homeserver/maus-homeserver.conf" < "$MAUS_CONF_FILE"

  # Render Caddyfile on the host and install it atomically inside the guest.
  tmp_caddy=$(mktemp)
  python3 "$RENDER_PY" caddyfile \
    --template "$MAUS_CODE_DIR/templates/Caddyfile.tmpl" \
    --out "$tmp_caddy" \
    --port "$CLIENT_HTTPS_PORT" \
    --webhooks "$ENABLE_WEBHOOKS" \
    --access-mode "$ACCESS_MODE" \
    --tailscale-fqdn "$TAILSCALE_FQDN"
  "${SSH[@]}" "$GUEST" "sudo install -m 0644 /dev/stdin /etc/maus-homeserver/Caddyfile" < "$tmp_caddy"
  rm -f "$tmp_caddy"

  # Strict profile: pass LUKS2 passphrase securely via stdin when applicable.
  if [[ $ENCRYPTION_PROFILE == strict ]]; then
    passphrase=""
    if [[ -n ${MAUS_LUKS_PASSPHRASE_FILE:-} && -f ${MAUS_LUKS_PASSPHRASE_FILE} ]]; then
      passphrase=$(cat -- "$MAUS_LUKS_PASSPHRASE_FILE")
    elif [[ $NON_INTERACTIVE == 0 && -t 0 ]]; then
      read -r -s -p "Enter LUKS2 passphrase for data disk (strict profile): " passphrase
      printf '\n' >&2
    else
      phase_fail guest_bootstrap "strict profile requires an interactive passphrase or MAUS_LUKS_PASSPHRASE_FILE"
      maus_die "strict profile requires an interactive passphrase or MAUS_LUKS_PASSPHRASE_FILE."
    fi
    [[ ${#passphrase} -ge 12 ]] || maus_die "LUKS2 passphrase must be at least 12 characters."
    printf '%s' "$passphrase" | "${SSH[@]}" "$GUEST" 'sudo env MAUS_PASSPHRASE_STDIN=1 /usr/local/libexec/maus-homeserver/guest-bootstrap.sh'
    unset passphrase
  else
    "${SSH[@]}" "$GUEST" 'sudo /usr/local/libexec/maus-homeserver/guest-bootstrap.sh'
  fi
  phase_done guest_bootstrap
fi

# --- Phase guest_maintenance ---
if [[ $FORCE_GUEST == 1 ]] || ! phase_is_done guest_maintenance; then
  phase_start guest_maintenance
  maus_info "Configuring Caddy HTTPS, Debian security updates, and weekly updater..."
  "${SSH[@]}" "$GUEST" 'sudo /usr/local/libexec/maus-homeserver/guest-maintenance.sh'
  phase_done guest_maintenance
fi

# --- Phase backup_init ---
if [[ $BACKUP_ENABLED == 1 ]] && ! phase_is_done backup_init; then
  phase_start backup_init
  maus_info "Initializing encrypted Restic backup repository..."
  bash "$SCRIPT_DIR/backup.sh" --init
  if [[ -z $MAUS_ROOT_PREFIX ]]; then
    maus_as_root systemctl enable --now maus-backup.timer
  fi
  phase_done backup_init
elif [[ $BACKUP_ENABLED == 0 ]]; then
  phase_done backup_init
fi

# --- Phase access_setup ---
if ! phase_is_done access_setup; then
  phase_start access_setup
  if [[ $ACCESS_MODE == tailscale ]]; then
    maus_info "Configuring private Tailscale Serve access..."
    bash "$SCRIPT_DIR/tailscale-setup.sh" --apply
  fi
  phase_done access_setup
fi

phase_done complete

printf '\n=== Maus Home Server Installation Completed ===\n'
printf 'VM:                  %s (%s, %s MiB RAM, %s vCPU)\n' "$VM_NAME" "$VM_IP" "$VM_MEMORY_MIB" "$VM_VCPUS"
printf 'Encryption profile:  %s\n' "$ENCRYPTION_PROFILE"
printf 'Access mode:         %s\n' "$ACCESS_MODE"
if [[ $ACCESS_MODE == tailscale ]]; then
  printf 'Private HTTPS URL:   https://%s\n' "$TAILSCALE_FQDN"
else
  printf 'Local HTTPS URL:     https://localhost:%s (via SSH tunnel)\n' "$CLIENT_HTTPS_PORT"
  printf 'Tunnel command:      ./scripts/connect.sh user@server.example\n'
  printf 'Export public CA:    ssh user@server.example "/usr/local/libexec/maus-homeserver/cert.sh" > maus-ca.crt\n'
fi
printf 'Automatic backups:   %s (%s)\n' "$([[ $BACKUP_ENABLED == 1 ]] && echo enabled || echo disabled)" "$BACKUP_REPO"
printf 'Automatic updates:   %s (%s, %sh cooldown)\n' "$([[ $AUTO_UPDATE_ENABLED == 1 ]] && echo enabled || echo disabled)" "$UPDATE_CALENDAR" "$UPDATE_COOLDOWN_HOURS"
printf '\nRecommended next steps:\n'
printf '  1. Verify health and isolation: mausctl doctor\n'
printf '  2. Generate pairing code:       mausctl pair\n'
printf '  3. Configure an AI provider inside the UI (see README.md)\n'
