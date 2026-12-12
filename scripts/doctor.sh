#!/usr/bin/env bash
# Comprehensive host and guest health check with actionable remediation hints.
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

issues=0
ok() { printf '[OK]   %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*"; }
fail() { printf '[FAIL] %s\n' "$*"; issues=$((issues + 1)); }

printf '=== Maus Home Server Diagnostics (doctor) ===\n'

# 1. KVM and VM service
if [[ -c ${MAUS_KVM_DEVICE:-/dev/kvm} ]]; then ok "/dev/kvm available"; else fail "/dev/kvm unavailable (enable virtualization in BIOS/UEFI)"; fi

vm_state=$(maus_as_root virsh -c qemu:///system domstate "$VM_NAME" 2>/dev/null || echo "missing")
if [[ $vm_state == running ]]; then
  ok "VM '$VM_NAME' is running"
else
  fail "VM '$VM_NAME' is in state '$vm_state' -> Run: mausctl start"
fi

# 2. Fail-closed firewall
if maus_as_root nft list table inet maus_guard >/dev/null 2>&1; then
  ok "Firewall table inet maus_guard active"
else
  fail "Table inet maus_guard missing -> Run: sudo systemctl restart maus-vm.service"
fi

if maus_as_root systemctl is-active --quiet maus-guard-watchdog.timer; then
  ok "Firewall watchdog timer active"
else
  warn "maus-guard-watchdog.timer inactive -> Run: sudo systemctl enable --now maus-guard-watchdog.timer"
fi

# 3. Host disk space
avail_host_mb=$(df -Pm "$MAUS_IMAGES_DIR" 2>/dev/null | awk 'END{print $4}' || echo 0)
if (( avail_host_mb >= 10240 )); then
  ok "Free host disk space: ${avail_host_mb} MiB"
else
  warn "Low free disk space in $MAUS_IMAGES_DIR (${avail_host_mb} MiB)"
fi

# 4. Last backup
if [[ $BACKUP_ENABLED == 1 ]]; then
  if [[ -f "${MAUS_LIB_DIR}/last-backup.json" ]]; then
    bk_status=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "${MAUS_LIB_DIR}/last-backup.json" 2>/dev/null || true)
    if [[ $bk_status == ok ]]; then
      ok "Last backup succeeded"
    else
      warn "Last backup status is '$bk_status' -> Run: mausctl backup"
    fi
  else
    warn "No backup recorded yet -> Run: mausctl backup"
  fi
fi

# 5. Guest health
if "${SSH[@]}" -o BatchMode=yes "$GUEST" true 2>/dev/null; then
  ok "Admin SSH operational to $VM_IP"
  if "${SSH[@]}" "$GUEST" 'test -f /var/lib/maus-data/.maus-data-mounted' 2>/dev/null; then
    ok "Data disk mounted at /var/lib/maus-data"
  else
    fail "Data disk NOT mounted (if using strict profile, run: mausctl unlock)"
  fi
  if "${SSH[@]}" "$GUEST" 'curl -fsS --max-time 4 http://127.0.0.1:8799/api/health | grep -q openmausbot' 2>/dev/null; then
    ok "OpenMausBot responding on /api/health"
  else
    fail "OpenMausBot not responding -> Check: mausctl guest sudo runuser -u omb -- journalctl --user -u openmausbot -n 50"
  fi
  if "${SSH[@]}" "$GUEST" 'systemctl is-active --quiet caddy' 2>/dev/null; then
    ok "Caddy TLS proxy active"
  else
    fail "Caddy inactive -> Run: mausctl guest sudo systemctl restart caddy"
  fi
  if "${SSH[@]}" "$GUEST" 'test ! -e /var/lib/maus-data/.maus-maintenance/in-progress' 2>/dev/null; then
    ok "No interrupted updates"
  else
    fail "Previous interrupted update detected -> Run: mausctl update rollback"
  fi
  if "${SSH[@]}" "$GUEST" 'test -f /var/run/reboot-required' 2>/dev/null; then
    warn "Debian guest requires reboot for security patches -> Run: mausctl restart"
  fi
else
  fail "No SSH connectivity to guest -> Check: tail -n 50 ${MAUS_LOG_DIR}/vm-console.log"
fi

printf '\nDoctor summary: %d critical issue(s).\n' "$issues"
exit $(( issues > 0 ? 1 : 0 ))
