#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

issues=0
ok() { printf '[OK]   %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*"; }
fail() { printf '[FAIL] %s\n' "$*"; issues=$((issues + 1)); }

printf '=== Diagnóstico Maus Home Server (doctor) ===\n'

# 1. KVM y servicio VM
if [[ -c ${MAUS_KVM_DEVICE:-/dev/kvm} ]]; then ok "/dev/kvm disponible"; else fail "/dev/kvm no disponible (activa virtualización en BIOS/UEFI)"; fi

vm_state=$(maus_as_root virsh -c qemu:///system domstate "$VM_NAME" 2>/dev/null || echo "missing")
if [[ $vm_state == running ]]; then
  ok "VM '$VM_NAME' en ejecución"
else
  fail "VM '$VM_NAME' en estado '$vm_state' -> Ejecuta: mausctl start"
fi

# 2. Firewall fail-closed
if maus_as_root nft list table inet maus_guard >/dev/null 2>&1; then
  ok "Tabla firewall inet maus_guard activa"
else
  fail "Tabla inet maus_guard ausente -> Ejecuta: sudo systemctl restart maus-vm.service"
fi

if maus_as_root systemctl is-active --quiet maus-guard-watchdog.timer; then
  ok "Watchdog de firewall activo"
else
  warn "maus-guard-watchdog.timer inactivo -> Ejecuta: sudo systemctl enable --now maus-guard-watchdog.timer"
fi

# 3. Espacio en disco anfitrión
avail_host_mb=$(df -Pm "$MAUS_IMAGES_DIR" 2>/dev/null | awk 'END{print $4}' || echo 0)
if (( avail_host_mb >= 10240 )); then
  ok "Espacio libre en anfitrión: ${avail_host_mb} MiB"
else
  warn "Poco espacio libre en $MAUS_IMAGES_DIR (${avail_host_mb} MiB)"
fi

# 4. Último backup
if [[ $BACKUP_ENABLED == 1 ]]; then
  if [[ -f "${MAUS_LIB_DIR}/last-backup.json" ]]; then
    bk_status=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "${MAUS_LIB_DIR}/last-backup.json" 2>/dev/null || true)
    if [[ $bk_status == ok ]]; then
      ok "Último backup correcto"
    else
      warn "Último backup en estado '$bk_status' -> Ejecuta: mausctl backup"
    fi
  else
    warn "No hay registro de backup todavía -> Ejecuta: mausctl backup"
  fi
fi

# 5. Invitado
if "${SSH[@]}" -o BatchMode=yes "$GUEST" true 2>/dev/null; then
  ok "SSH de administración operativo hacia $VM_IP"
  if "${SSH[@]}" "$GUEST" 'test -f /var/lib/maus-data/.maus-data-mounted' 2>/dev/null; then
    ok "Disco de datos montado en /var/lib/maus-data"
  else
    fail "Disco de datos NO montado (si usas perfil strict: ejecuta mausctl unlock)"
  fi
  if "${SSH[@]}" "$GUEST" 'curl -fsS --max-time 4 http://127.0.0.1:8799/api/health | grep -q openmausbot' 2>/dev/null; then
    ok "OpenMausBot responde en /api/health"
  else
    fail "OpenMausBot no responde -> Revisa: mausctl guest sudo runuser -u omb -- journalctl --user -u openmausbot -n 50"
  fi
  if "${SSH[@]}" "$GUEST" 'systemctl is-active --quiet caddy' 2>/dev/null; then
    ok "Proxy Caddy TLS activo"
  else
    fail "Caddy inactivo -> Ejecuta: mausctl guest sudo systemctl restart caddy"
  fi
  if "${SSH[@]}" "$GUEST" 'test ! -e /var/lib/maus-data/.maus-maintenance/in-progress' 2>/dev/null; then
    ok "Sin actualizaciones interrumpidas"
  else
    fail "Actualización previa interrumpida -> Ejecuta: mausctl update rollback"
  fi
  if "${SSH[@]}" "$GUEST" 'test -f /var/run/reboot-required' 2>/dev/null; then
    warn "El invitado Debian requiere reinicio por parches de seguridad -> Ejecuta: mausctl restart"
  fi
else
  fail "Sin conexión SSH al invitado -> Revisa: tail -n 50 ${MAUS_LOG_DIR}/vm-console.log"
fi

printf '\nResumen doctor: %d problema(s) crítico(s).\n' "$issues"
exit $(( issues > 0 ? 1 : 0 ))
