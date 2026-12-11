#!/usr/bin/env bash
# Parámetros comunes SSH hacia la máquina virtual administrada.

LIB_COMMON_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$LIB_COMMON_DIR/lib/common.sh"
# shellcheck source=lib/config.sh
source "$LIB_COMMON_DIR/lib/config.sh"

maus_init_config "${MAUS_CONFIG_OVERRIDE:-}"

SSH=(
  ssh
  -i "$MAUS_SSH_KEY"
  -o IdentitiesOnly=yes
  -o StrictHostKeyChecking=accept-new
  -o UserKnownHostsFile="$MAUS_KNOWN_HOSTS"
  -o ConnectTimeout=5
  -o ServerAliveInterval=15
  -o ServerAliveCountMax=3
)
GUEST="mausadmin@${VM_IP}"
