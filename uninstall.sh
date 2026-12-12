#!/usr/bin/env bash
# Manifest-driven safe uninstaller (/etc/maus-homeserver/manifest.json).
# Preserves data.qcow2 and Restic backups by default (--keep-data);
# only deletes persistent user data when --purge-data and explicit confirmation are provided.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/scripts/lib/common.sh" 2>/dev/null || source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=scripts/lib/config.sh
source "$SCRIPT_DIR/scripts/lib/config.sh" 2>/dev/null || source "$SCRIPT_DIR/lib/config.sh"

MODE=keep
SIMULATE=0
CONFIRM_PURGE=0
REMOVE_PKGS=0
AUTO_YES=0

usage() {
  cat <<'USAGE'
Usage: ./uninstall.sh [--plan | --keep-data | --purge-data] [options]

Modes:
  --plan                   Simulate which resources would be removed without modifying the system.
  --keep-data              Remove VM, network, firewall, and services while keeping data.qcow2 and backups (default).
  --purge-data             Remove EVERYTHING, including data disk and local backups (requires confirmation).

Options:
  --confirm-purge          Explicit non-interactive confirmation for --purge-data.
  --remove-packages        Simulate and remove only APT packages installed by Maus Home Server with no reverse deps.
  --yes                    Accept confirmation prompts for non-destructive steps.
  -h, --help               Show this help message.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --plan) SIMULATE=1; shift ;;
    --keep-data) MODE=keep; shift ;;
    --purge-data) MODE=purge; shift ;;
    --confirm-purge) CONFIRM_PURGE=1; shift ;;
    --remove-packages) REMOVE_PKGS=1; shift ;;
    --yes) AUTO_YES=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

if [[ -z $MAUS_ROOT_PREFIX && $EUID == 0 ]]; then
  maus_die "Run ./uninstall.sh as a normal user with sudo, not directly as root."
fi

maus_init_config ""

STATE_PY="$SCRIPT_DIR/scripts/lib/state.py"
[[ -f $STATE_PY ]] || STATE_PY="$SCRIPT_DIR/lib/state.py"

manifest_get() {
  local key=$1
  if [[ -f $MAUS_MANIFEST_FILE ]]; then
    python3 "$STATE_PY" manifest-get --file "$MAUS_MANIFEST_FILE" --key "$key" 2>/dev/null || true
  fi
}

m_vm=$(manifest_get vm_name); VM_NAME=${m_vm:-$VM_NAME}
m_net=$(manifest_get vm_net_name); VM_NET_NAME=${m_net:-$VM_NET_NAME}
m_sys=$(manifest_get system_disk); SYS_DISK=${m_sys:-$MAUS_IMAGES_DIR/system.qcow2}
m_data=$(manifest_get data_disk); DATA_DISK=${m_data:-$MAUS_IMAGES_DIR/data.qcow2}
m_repo=$(manifest_get backup_repo); BACKUP_REPO=${m_repo:-$BACKUP_REPO}
mapfile -t MANIFEST_INSTALLED_PKGS < <(manifest_get installed_packages)

UNITS=(maus-tunnel.service maus-backup.timer maus-backup.service maus-guard-watchdog.timer maus-guard-watchdog.service maus-vm.service)

if [[ $SIMULATE == 1 ]]; then
  printf '=== Uninstall Plan (dry run, no changes) ===\n'
  printf 'Mode: %s\n' "$MODE"
  printf 'systemd units to stop/remove: %s\n' "${UNITS[*]}"
  printf 'VM to stop and undefine (storage kept separate): %s\n' "$VM_NAME"
  printf 'libvirt network to stop and remove: %s\n' "$VM_NET_NAME"
  printf 'Dedicated nftables table to delete: inet maus_guard\n'
  printf 'System disk / seed ISO to remove: %s, %s/seed.iso\n' "$SYS_DISK" "$MAUS_IMAGES_DIR"
  if [[ $MODE == purge ]]; then
    printf 'WARNING (--purge-data): WILL PERMANENTLY DELETE %s and %s\n' "$DATA_DISK" "$BACKUP_REPO"
  else
    printf 'Preserved (--keep-data): %s and %s\n' "$DATA_DISK" "$BACKUP_REPO"
  fi
  exit 0
fi

if [[ $MODE == purge && $CONFIRM_PURGE != 1 ]]; then
  if [[ -t 0 && $AUTO_YES != 1 ]]; then
    printf 'WARNING: --purge-data will permanently delete:\n  - %s\n  - %s\n' "$DATA_DISK" "$BACKUP_REPO"
    read -r -p "Type DELETE_DATA exactly to confirm: " ans
    [[ $ans == "DELETE_DATA" ]] || maus_die "Uninstall canceled; data preserved."
  else
    maus_die "--purge-data requires --confirm-purge in non-interactive mode."
  fi
fi

if [[ -z $MAUS_ROOT_PREFIX ]]; then
  sudo -v
fi

maus_info "Stopping and disabling Maus Home Server systemd units..."
for u in "${UNITS[@]}"; do
  if [[ -z $MAUS_ROOT_PREFIX ]]; then
    maus_as_root systemctl disable --now "$u" >/dev/null 2>&1 || true
  fi
  maus_as_root rm -f "$MAUS_SYSTEMD_DIR/$u"
done
if [[ -z $MAUS_ROOT_PREFIX ]]; then
  maus_as_root systemctl daemon-reload || true
fi

# Disable Tailscale Serve only if configured by this project.
if maus_as_root test -f "$MAUS_LIB_DIR/tailscale-serve.configured" && command -v tailscale >/dev/null 2>&1; then
  maus_info "Removing Tailscale Serve configuration from proxy port..."
  maus_as_root tailscale serve --https=443 off >/dev/null 2>&1 || true
  maus_as_root rm -f "$MAUS_LIB_DIR/tailscale-serve.configured"
fi

V=(virsh -c qemu:///system)
if command -v virsh >/dev/null 2>&1 && maus_as_root "${V[@]}" dominfo "$VM_NAME" >/dev/null 2>&1; then
  maus_info "Shutting down VM '$VM_NAME'..."
  if [[ -x "$MAUS_SBIN_DIR/maus-vm-stop" ]]; then
    maus_as_root "$MAUS_SBIN_DIR/maus-vm-stop" --force --timeout 45 || true
  else
    maus_as_root "${V[@]}" destroy "$VM_NAME" >/dev/null 2>&1 || true
  fi
  maus_info "Undefining VM '$VM_NAME' (keeping disks untouched)..."
  maus_as_root "${V[@]}" undefine "$VM_NAME" --nvram >/dev/null 2>&1 || maus_as_root "${V[@]}" undefine "$VM_NAME" >/dev/null 2>&1 || true
fi

if command -v virsh >/dev/null 2>&1 && maus_as_root "${V[@]}" net-info "$VM_NET_NAME" >/dev/null 2>&1; then
  maus_info "Stopping and removing virtual network '$VM_NET_NAME'..."
  maus_as_root "${V[@]}" net-destroy "$VM_NET_NAME" >/dev/null 2>&1 || true
  maus_as_root "${V[@]}" net-undefine "$VM_NET_NAME" >/dev/null 2>&1 || true
fi

if command -v nft >/dev/null 2>&1 && maus_as_root nft list table inet maus_guard >/dev/null 2>&1; then
  maus_info "Deleting dedicated nftables table inet maus_guard..."
  maus_as_root nft delete table inet maus_guard >/dev/null 2>&1 || true
fi

# Validate runtime paths before removing installed binaries and caches.
for p in "$MAUS_SBIN_DIR/maus-vm-start" "$MAUS_SBIN_DIR/maus-vm-stop" "$MAUS_SBIN_DIR/maus-guard-watchdog" "$MAUS_BIN_DIR/mausctl"; do
  maus_as_root rm -f "$p"
done
maus_as_root rm -f "$SYS_DISK" "$MAUS_IMAGES_DIR/seed.iso"
maus_as_root rm -rf "$MAUS_CACHE_DIR" "$MAUS_LIBEXEC_DIR"

if [[ $MODE == purge ]]; then
  maus_info "Deleting data disk, backups, keys, state, and configuration..."
  maus_as_root rm -f "$DATA_DISK"
  maus_validate_abs_path "$BACKUP_REPO" BACKUP_REPO
  maus_as_root rm -rf "$BACKUP_REPO" "$MAUS_IMAGES_DIR" "$MAUS_LIB_DIR" "$MAUS_ETC_DIR" "$MAUS_LOG_DIR"
else
  maus_info "Preserving persistent data at $DATA_DISK and backups at $BACKUP_REPO."
  maus_as_root rm -f "$MAUS_STATE_FILE" "$MAUS_MANIFEST_FILE"
fi

if [[ $REMOVE_PKGS == 1 ]] && (( ${#MANIFEST_INSTALLED_PKGS[@]} > 0 )); then
  safe_remove=()
  for pkg in "${MANIFEST_INSTALLED_PKGS[@]}"; do
    case "$pkg" in
      openssh-client|curl|ca-certificates|python3|nftables|tailscale|openssh-server) continue ;;
    esac
    if command -v apt-cache >/dev/null 2>&1; then
      rdeps=$(apt-cache rdepends --installed "$pkg" 2>/dev/null | tail -n +3 | tr -d ' ' | grep -v '^$' || true)
      [[ -z $rdeps ]] || continue
    fi
    safe_remove+=("$pkg")
  done
  if (( ${#safe_remove[@]} > 0 )); then
    maus_info "Simulating safe removal of project-installed packages: ${safe_remove[*]}"
    if maus_as_root apt-get --simulate remove "${safe_remove[@]}" >/dev/null 2>&1; then
      maus_as_root apt-get remove -y "${safe_remove[@]}"
    else
      maus_warn "apt-get simulation detected conflicts; keeping packages for safety."
    fi
  fi
fi

printf 'Uninstall (%s) completed.\n' "$MODE"
