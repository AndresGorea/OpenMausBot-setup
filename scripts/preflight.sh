#!/usr/bin/env bash
# Comprobación previa de solo lectura del anfitrión físico Debian 13.
# Verifica SO, x86_64, /dev/kvm, CPU, RAM disponible, disco libre y ausencia de
# colisiones de rutas IPv4, reconociendo como reutilizable la propia red del proyecto.
# Admite overrides MAUS_OS_RELEASE_FILE, MAUS_PROC_MEMINFO, MAUS_KVM_DEVICE y
# MAUS_DISK_CHECK_DIR para pruebas unitarias/E2E sin privilegios.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/config.sh
source "$SCRIPT_DIR/lib/config.sh"

EXPLICIT_CFG=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --config)
      [[ $# -ge 2 ]] || maus_die "--config requiere una ruta"
      EXPLICIT_CFG=$2
      shift 2
      ;;
    *) maus_die "Argumento no reconocido en preflight: $1" ;;
  esac
done

maus_init_config "$EXPLICIT_CFG"
maus_validate_config

fail=0
check() {
  if "$@"; then
    printf 'OK: %s\n' "$*"
  else
    printf 'FALLO: %s\n' "$*" >&2
    fail=1
  fi
}

OS_RELEASE_FILE=${MAUS_OS_RELEASE_FILE:-/etc/os-release}
PROC_MEMINFO=${MAUS_PROC_MEMINFO:-/proc/meminfo}
KVM_DEV=${MAUS_KVM_DEVICE:-/dev/kvm}
DISK_CHECK_DIR=${MAUS_DISK_CHECK_DIR:-${MAUS_ROOT_PREFIX}/var/lib}
[[ -d $DISK_CHECK_DIR ]] || DISK_CHECK_DIR=/var/lib

# shellcheck disable=SC1090
. "$OS_RELEASE_FILE"
printf 'Sistema: %s\n' "${PRETTY_NAME:-desconocido}"
check test "${ID:-}" = debian
check test "$(uname -m)" = x86_64
check test -c "$KVM_DEV"
check test "$(nproc)" -ge 2

own_vm=""
own_bridge=""
own_net=""
if [[ -f $MAUS_MANIFEST_FILE ]]; then
  own_vm=$(python3 "$SCRIPT_DIR/lib/state.py" manifest-get --file "$MAUS_MANIFEST_FILE" --key vm_name 2>/dev/null || true)
  own_bridge=$(python3 "$SCRIPT_DIR/lib/state.py" manifest-get --file "$MAUS_MANIFEST_FILE" --key vm_bridge 2>/dev/null || true)
  own_net=$(python3 "$SCRIPT_DIR/lib/state.py" manifest-get --file "$MAUS_MANIFEST_FILE" --key vm_net_name 2>/dev/null || true)
fi

avail_mem_mib=$(awk '/MemAvailable:/{print int($2/1024)}' "$PROC_MEMINFO")
own_vm_running=0
if [[ $own_vm == "$VM_NAME" ]] && command -v virsh >/dev/null 2>&1; then
  vm_cur_state=$(maus_as_root virsh -c qemu:///system domstate "$VM_NAME" 2>/dev/null || true)
  if [[ $vm_cur_state == "running" ]]; then
    own_vm_running=1
  fi
fi
# Si nuestra propia VM ya está ejecutándose, su RAM ya fue descontada de MemAvailable.
if [[ $own_vm_running == 1 ]]; then
  printf 'OK: VM propia '\''%s'\'' ya en ejecución (RAM ya asignada; MemAvailable=%s MiB)\n' "$VM_NAME" "$avail_mem_mib"
else
  check test "$avail_mem_mib" -ge "$MIN_HOST_AVAIL_MEM_MIB"
fi

required_disk_mib=$(( (VM_SYSTEM_DISK_GB + VM_DATA_DISK_GB + 10) * 1024 ))
avail_disk_mib=$(df -Pm "$DISK_CHECK_DIR" | awk 'END{print $4}')
check test "$avail_disk_mib" -ge "$required_disk_mib"

check command -v sudo
check command -v python3
check command -v ip

printf '\nCPU y RAM:\n'
lscpu 2>/dev/null | grep -E 'Model name|Virtualization|CPU\(s\)' || true
free -h 2>/dev/null || true

printf '\nDiscos (%s):\n' "$DISK_CHECK_DIR"
df -h "$DISK_CHECK_DIR"

printf '\nComprobación de rutas IPv4 para %s:\n' "$VM_SUBNET"
ip -4 route || true

if ! ip -j -4 route show table all | python3 -c '
import ipaddress, json, sys

target = ipaddress.IPv4Network(sys.argv[1], strict=False)
cfg_bridge = sys.argv[2]
manifest_bridge = sys.argv[3]
routes = json.load(sys.stdin)

conflicts = []
reusable = []
for r in routes:
    dst = r.get("dst")
    if dst in (None, "default"):
        continue
    net = ipaddress.IPv4Network(dst, strict=False)
    if net.overlaps(target):
        dev = r.get("dev", "")
        if dev and dev in (cfg_bridge, manifest_bridge) and manifest_bridge:
            reusable.append(f"{dst} en {dev}")
        else:
            dev_name = dev if dev else "?"
            conflicts.append(f"{dst} (dev={dev_name})")

if reusable and not conflicts:
    print("OK: subred propia reutilizable detectada:", ", ".join(reusable))
    sys.exit(0)
if conflicts:
    print("FALLO: rutas externas en conflicto con", target, "->", ", ".join(conflicts), file=sys.stderr)
    sys.exit(1)
print("OK: sin conflictos de rutas para", target)
' "$VM_SUBNET" "$VM_BRIDGE" "$own_bridge"; then
  fail=1
fi

# Comprobar colisión de VM o red ajena si virsh está presente.
if command -v virsh >/dev/null 2>&1; then
  if maus_as_root virsh -c qemu:///system dominfo "$VM_NAME" >/dev/null 2>&1; then
    if [[ $own_vm == "$VM_NAME" ]]; then
      printf 'OK: VM propia existente detectada (%s, se reutilizará de forma segura)\n' "$VM_NAME"
    else
      printf 'FALLO: ya existe una VM llamada %s sin manifiesto de Maus Home Server.\n' "$VM_NAME" >&2
      fail=1
    fi
  fi
  if maus_as_root virsh -c qemu:///system net-info "$VM_NET_NAME" >/dev/null 2>&1; then
    if [[ $own_net == "$VM_NET_NAME" ]]; then
      printf 'OK: red virtual propia existente detectada (%s)\n' "$VM_NET_NAME"
    else
      printf 'FALLO: ya existe una red virtual llamada %s sin manifiesto de Maus Home Server.\n' "$VM_NET_NAME" >&2
      fail=1
    fi
  fi
fi

printf '\nPreflight finalizado (sin modificar el sistema).\n'
exit "$fail"
