#!/usr/bin/env bash
# Fail-closed firewall watchdog: while the VM is running, verify table inet maus_guard
# exists; if missing, immediately restore it or suspend/destroy the VM.
set -euo pipefail
export LC_ALL=C

ETC_DIR=${MAUS_ROOT_PREFIX:-}/etc/maus-homeserver
CONF_FILE="$ETC_DIR/maus-homeserver.conf"
NFT_FILE="$ETC_DIR/maus-guard.nft"
VM_NAME=maus
VIRSH_BIN=/usr/bin/virsh
NFT_BIN=/usr/sbin/nft
if [[ -n ${MAUS_ROOT_PREFIX:-} ]]; then
  VIRSH_BIN=$(command -v virsh)
  NFT_BIN=$(command -v nft)
fi

if [[ -f $CONF_FILE ]]; then
  val=$(sed -n 's/^VM_NAME=//p' "$CONF_FILE" | tail -n 1 || true)
  [[ -z $val ]] || VM_NAME=$val
fi

V=("$VIRSH_BIN" -c qemu:///system)
state=$("${V[@]}" domstate "$VM_NAME" 2>/dev/null || echo "missing")
[[ $state == "running" ]] || exit 0

if "$NFT_BIN" list table inet maus_guard >/dev/null 2>&1; then
  exit 0
fi

echo "ALERT: table inet maus_guard missing while VM $VM_NAME is running. Restoring..." >&2
if [[ -f $NFT_FILE ]] && "$NFT_BIN" -f "$NFT_FILE" && "$NFT_BIN" list table inet maus_guard >/dev/null 2>&1; then
  echo "Table inet maus_guard restored successfully." >&2
  exit 0
fi

echo "CRITICAL ERROR: unable to restore inet maus_guard; suspending/stopping VM $VM_NAME (fail-closed)." >&2
"${V[@]}" suspend "$VM_NAME" >/dev/null 2>&1 || "${V[@]}" destroy "$VM_NAME" >/dev/null 2>&1 || true
exit 1
