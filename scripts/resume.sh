#!/usr/bin/env bash
# Reanudación idempotente de las fases finales de instalación (arranque UEFI, SSH,
# guest-bootstrap, guest-maintenance, inicialización Restic y modo de acceso HTTPS).
# Uso: scripts/resume.sh [--non-interactive] [--force-guest] [--config RUTA]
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
      [[ $# -ge 2 ]] || maus_die "--config requiere una ruta"
      MAUS_CONFIG_OVERRIDE=$2
      maus_init_config "$MAUS_CONFIG_OVERRIDE"
      shift 2
      ;;
    *) maus_die "Uso: $0 [--non-interactive] [--force-guest] [--config RUTA]" ;;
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

# --- Fase vm_boot: verificar firewall, servicio VM, consola y SSH ---
phase_start vm_boot
maus_info "Verificando firewall inet maus_guard y servicio maus-vm.service..."
maus_as_root nft list table inet maus_guard >/dev/null || maus_die "Tabla nftables inet maus_guard no está activa. Ejecuta sudo systemctl start maus-vm.service."
if ! maus_as_root systemctl is-active --quiet maus-vm.service; then
  maus_as_root systemctl start maus-vm.service
fi

maus_info "Esperando arranque de VM '$VM_NAME' y disponibilidad SSH en $VM_IP..."
ssh_ready=0
for i in $(seq 1 60); do
  if "${SSH[@]}" -o BatchMode=yes "$GUEST" true 2>/dev/null; then
    ssh_ready=1
    break
  fi
  if (( i % 6 == 0 )); then
    vm_state=$(maus_as_root virsh -c qemu:///system domstate "$VM_NAME" 2>/dev/null || echo "desconocido")
    lease=$(maus_as_root virsh -c qemu:///system net-dhcp-leases "$VM_NET_NAME" 2>/dev/null | grep -F "$VM_IP" || true)
    maus_info "Progreso arranque (${i}/60): estado=$vm_state dhcp=${lease:-pendiente}"
  fi
  sleep 5
done

if [[ $ssh_ready != 1 ]]; then
  vm_state=$(maus_as_root virsh -c qemu:///system domstate "$VM_NAME" 2>/dev/null || echo "desconocido")
  maus_err "No se pudo conectar por SSH a $GUEST tras 300s (estado VM: $vm_state)."
  if maus_as_root test -f "${MAUS_LOG_DIR}/vm-console.log"; then
    maus_err "Últimas 40 líneas de consola serie (${MAUS_LOG_DIR}/vm-console.log):"
    maus_as_root tail -n 40 "${MAUS_LOG_DIR}/vm-console.log" >&2 || true
  fi
  phase_fail vm_boot "SSH de la VM no disponible"
  exit 1
fi

maus_info "Esperando finalización de cloud-init en el invitado..."
"${SSH[@]}" "$GUEST" 'sudo cloud-init status --wait' >/dev/null
"${SSH[@]}" "$GUEST" 'test -e /dev/disk/by-id/virtio-MAUS_DATA' || {
  phase_fail vm_boot "Disco virtio-MAUS_DATA no detectado en el invitado"
  maus_die "El disco persistente virtio-MAUS_DATA no aparece dentro del invitado."
}
phase_done vm_boot

# --- Fase guest_bootstrap ---
if [[ $FORCE_GUEST == 1 ]] || ! phase_is_done guest_bootstrap; then
  phase_start guest_bootstrap
  maus_info "Subiendo scripts de aprovisionamiento al invitado..."
  "${SSH[@]}" "$GUEST" 'sudo install -d -m 0755 -o root -g root /usr/local/libexec/maus-homeserver /etc/maus-homeserver'
  for file in guest-bootstrap.sh guest-maintenance.sh guest-update.sh release-select.py unlock-data.sh desktop-tools.sh; do
    "${SSH[@]}" "$GUEST" "sudo install -m 0755 /dev/stdin /usr/local/libexec/maus-homeserver/$file" < "$SCRIPT_DIR/$file"
  done
  "${SSH[@]}" "$GUEST" "sudo install -m 0644 /dev/stdin /etc/maus-homeserver/maus-homeserver.conf" < "$MAUS_CONF_FILE"

  # Renderizar Caddyfile en anfitrión y copiarlo al invitado de forma atómica.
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

  # Perfil strict: pasar frase de paso por stdin seguro si aplica.
  if [[ $ENCRYPTION_PROFILE == strict ]]; then
    passphrase=""
    if [[ -n ${MAUS_LUKS_PASSPHRASE_FILE:-} && -f ${MAUS_LUKS_PASSPHRASE_FILE} ]]; then
      passphrase=$(cat -- "$MAUS_LUKS_PASSPHRASE_FILE")
    elif [[ $NON_INTERACTIVE == 0 && -t 0 ]]; then
      read -r -s -p "Introduce frase de paso LUKS2 para el disco de datos (perfil strict): " passphrase
      printf '\n' >&2
    else
      phase_fail guest_bootstrap "Perfil strict requiere frase de paso interactiva o MAUS_LUKS_PASSPHRASE_FILE"
      maus_die "Perfil strict requiere frase de paso interactiva o MAUS_LUKS_PASSPHRASE_FILE."
    fi
    [[ ${#passphrase} -ge 12 ]] || maus_die "La frase de paso LUKS2 debe tener al menos 12 caracteres."
    printf '%s' "$passphrase" | "${SSH[@]}" "$GUEST" 'sudo env MAUS_PASSPHRASE_STDIN=1 /usr/local/libexec/maus-homeserver/guest-bootstrap.sh'
    unset passphrase
  else
    "${SSH[@]}" "$GUEST" 'sudo /usr/local/libexec/maus-homeserver/guest-bootstrap.sh'
  fi
  phase_done guest_bootstrap
fi

# --- Fase guest_maintenance ---
if [[ $FORCE_GUEST == 1 ]] || ! phase_is_done guest_maintenance; then
  phase_start guest_maintenance
  maus_info "Configurando Caddy HTTPS, actualizaciones de seguridad Debian y actualizador semanal..."
  "${SSH[@]}" "$GUEST" 'sudo /usr/local/libexec/maus-homeserver/guest-maintenance.sh'
  phase_done guest_maintenance
fi

# --- Fase backup_init ---
if [[ $BACKUP_ENABLED == 1 ]] && ! phase_is_done backup_init; then
  phase_start backup_init
  maus_info "Inicializando repositorio cifrado de copias de seguridad (Restic)..."
  bash "$SCRIPT_DIR/backup.sh" --init
  if [[ -z $MAUS_ROOT_PREFIX ]]; then
    maus_as_root systemctl enable --now maus-backup.timer
  fi
  phase_done backup_init
elif [[ $BACKUP_ENABLED == 0 ]]; then
  phase_done backup_init
fi

# --- Fase access_setup ---
if ! phase_is_done access_setup; then
  phase_start access_setup
  if [[ $ACCESS_MODE == tailscale ]]; then
    maus_info "Configurando acceso privado Tailscale Serve..."
    bash "$SCRIPT_DIR/tailscale-setup.sh" --apply
  fi
  phase_done access_setup
fi

phase_done complete

printf '\n=== Instalación de Maus Home Server completada ===\n'
printf 'VM:                  %s (%s, %s MiB RAM, %s vCPU)\n' "$VM_NAME" "$VM_IP" "$VM_MEMORY_MIB" "$VM_VCPUS"
printf 'Perfil de cifrado:   %s\n' "$ENCRYPTION_PROFILE"
printf 'Modo de acceso:      %s\n' "$ACCESS_MODE"
if [[ $ACCESS_MODE == tailscale ]]; then
  printf 'URL HTTPS privada:   https://%s\n' "$TAILSCALE_FQDN"
else
  printf 'URL HTTPS local:     https://localhost:%s (mediante túnel SSH)\n' "$CLIENT_HTTPS_PORT"
  printf 'Comando túnel:       ./scripts/connect.sh usuario@servidor\n'
  printf 'Exportar CA pública: ssh usuario@servidor "~/maus-homeserver/scripts/cert.sh" > maus-ca.crt\n'
fi
printf 'Backups automáticos: %s (%s)\n' "$([[ $BACKUP_ENABLED == 1 ]] && echo habilitados || echo deshabilitados)" "$BACKUP_REPO"
printf 'Actualizaciones:     %s (%s, espera %sh)\n' "$([[ $AUTO_UPDATE_ENABLED == 1 ]] && echo habilitadas || echo deshabilitadas)" "$UPDATE_CALENDAR" "$UPDATE_COOLDOWN_HOURS"
printf '\nPróximos pasos recomendados:\n'
printf '  1. Verificar estado y aislamiento: mausctl doctor\n'
printf '  2. Generar código de emparejamiento: mausctl pair\n'
printf '  3. Configurar motor IA dentro de la VM (ver README.md)\n'
