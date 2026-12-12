#!/usr/bin/env bash
# Instalador principal, idempotente y reanudable de Maus Home Server (anfitrión Debian 13).
#
# Propósito:
#   Ejecuta preflight, instala dependencias en el anfitrión, copia scripts/plantillas a FHS,
#   descarga y verifica por SHA-512 la imagen Debian 13, crea discos system/data separados,
#   genera cloud-init UEFI, carga nftables inet maus_guard y delega el arranque/aprovisionamiento
#   en scripts/resume.sh.
#
# Restricciones:
#   - No ejecutar directamente como root en producción (usa sudo internamente para mantener
#     propiedad segura del estado del usuario administrador).
#   - Soporta MAUS_ROOT_PREFIX para pruebas aisladas sin modificar el sistema real.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "$SCRIPT_DIR/scripts/lib/common.sh"
# shellcheck source=scripts/lib/config.sh
source "$SCRIPT_DIR/scripts/lib/config.sh"

MODE=""
EXPLICIT_CFG=""
PROFILE_OVERRIDE=""
ACCESS_OVERRIDE=""
TS_FQDN_OVERRIDE=""
NON_INTERACTIVE=0

usage() {
  cat <<'USAGE'
Uso: ./install.sh [--check | --plan | --apply] [opciones]

Modos:
  --check                  Comprueba requisitos del servidor sin modificar nada.
  --plan                   Muestra el plan de recursos y acciones sin modificar nada.
  --apply                  Ejecuta o reanuda la instalación idempotente.

Opciones:
  --config RUTA            Archivo de configuración personalizado.
  --profile standard|strict
                           Perfil de cifrado LUKS2 para el disco de datos.
  --access ssh|tailscale   Modo de acceso privado HTTPS.
  --tailscale-fqdn HOST    Nombre MagicDNS completo si --access tailscale.
  --non-interactive        No solicitar confirmaciones interactivas.
  -h, --help               Mostrar esta ayuda.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --check|--plan|--apply)
      [[ -z $MODE ]] || maus_die "Especifica solo un modo (--check, --plan o --apply)."
      MODE=${1#--}
      shift
      ;;
    --config)
      [[ $# -ge 2 ]] || maus_die "--config requiere una ruta"
      EXPLICIT_CFG=$2
      shift 2
      ;;
    --profile)
      [[ $# -ge 2 ]] || maus_die "--profile requiere standard o strict"
      PROFILE_OVERRIDE=$2
      shift 2
      ;;
    --access)
      [[ $# -ge 2 ]] || maus_die "--access requiere ssh o tailscale"
      ACCESS_OVERRIDE=$2
      shift 2
      ;;
    --tailscale-fqdn)
      [[ $# -ge 2 ]] || maus_die "--tailscale-fqdn requiere un hostname"
      TS_FQDN_OVERRIDE=$2
      shift 2
      ;;
    --non-interactive)
      NON_INTERACTIVE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
done

[[ -n $MODE ]] || { usage >&2; exit 2; }
if [[ -z $MAUS_ROOT_PREFIX && $EUID == 0 ]]; then
  maus_die "Ejecuta ./install.sh como usuario normal con sudo, no directamente como root."
fi

maus_init_config "$EXPLICIT_CFG"
[[ -z $PROFILE_OVERRIDE ]] || ENCRYPTION_PROFILE=$PROFILE_OVERRIDE
[[ -z $ACCESS_OVERRIDE ]] || ACCESS_MODE=$ACCESS_OVERRIDE
[[ -z $TS_FQDN_OVERRIDE ]] || TAILSCALE_FQDN=$TS_FQDN_OVERRIDE
maus_validate_config

if [[ $MODE == check ]]; then
  if [[ -n $EXPLICIT_CFG ]]; then
    exec bash "$SCRIPT_DIR/scripts/preflight.sh" --config "$EXPLICIT_CFG"
  fi
  exec bash "$SCRIPT_DIR/scripts/preflight.sh"
fi

if [[ $MODE == plan ]]; then
  printf '=== Plan de instalación (simulación, sin cambios) ===\n'
  printf 'VM:               %s (UEFI OVMF, Q35, %s MiB RAM, %s vCPU)\n' "$VM_NAME" "$VM_MEMORY_MIB" "$VM_VCPUS"
  printf 'Disco sistema:    %s/system.qcow2 (%s GiB dinámicos)\n' "$MAUS_IMAGES_DIR" "$VM_SYSTEM_DISK_GB"
  printf 'Disco datos:      %s/data.qcow2 (%s GiB dinámicos, LUKS2 perfil %s)\n' "$MAUS_IMAGES_DIR" "$VM_DATA_DISK_GB" "$ENCRYPTION_PROFILE"
  printf 'Red aislada:      %s (%s -> %s en %s)\n' "$VM_NET_NAME" "$VM_SUBNET" "$VM_IP" "$VM_BRIDGE"
  printf 'Firewall:         tabla nftables dedicada inet maus_guard + watchdog\n'
  printf 'Imagen Debian:    %s/%s/%s\n' "$DEBIAN_IMAGE_BASE_URL" "$DEBIAN_IMAGE_VERSION" "$DEBIAN_IMAGE_NAME"
  printf 'OpenMausBot:      %s (tag inicial %s, digest fijado, Podman rootless Quadlet)\n' "$OMB_IMAGE_REPO" "$OMB_INITIAL_TAG"
  printf 'Acceso HTTPS:     %s\n' "$ACCESS_MODE"
  printf 'Backups Restic:   %s -> %s\n' "$([[ $BACKUP_ENABLED == 1 ]] && echo sí || echo no)" "$BACKUP_REPO"
  printf 'Rutas FHS host:   %s | %s | %s | %s\n' "$MAUS_ETC_DIR" "$MAUS_LIB_DIR" "$MAUS_CACHE_DIR" "$MAUS_LOG_DIR"
  printf '\nEjecutando comprobación previa (solo lectura):\n'
  if [[ -n $EXPLICIT_CFG ]]; then
    bash "$SCRIPT_DIR/scripts/preflight.sh" --config "$EXPLICIT_CFG"
  else
    bash "$SCRIPT_DIR/scripts/preflight.sh"
  fi
  exit 0
fi

# --- Modo --apply ---
if [[ -z $MAUS_ROOT_PREFIX ]]; then
  sudo -v
fi

maus_ensure_host_dirs
maus_acquire_lock "$MAUS_LOCK_FILE"

STATE_PY="$SCRIPT_DIR/scripts/lib/state.py"
RENDER_PY="$SCRIPT_DIR/scripts/lib/render.py"

on_interrupt() {
  maus_warn "Instalación interrumpida. Puedes reanudar en cualquier momento con: ./install.sh --apply"
  exit 130
}
trap on_interrupt INT TERM

phase_done() { python3 "$STATE_PY" phase-done --file "$MAUS_STATE_FILE" --phase "$1"; }
phase_start() { python3 "$STATE_PY" phase-start --file "$MAUS_STATE_FILE" --phase "$1"; }
phase_fail() { python3 "$STATE_PY" phase-fail --file "$MAUS_STATE_FILE" --phase "$1" --error "$2"; }
phase_is_done() { python3 "$STATE_PY" phase-check --file "$MAUS_STATE_FILE" --phase "$1" >/dev/null 2>&1; }
manifest_update() { maus_as_root python3 "$STATE_PY" manifest-update --file "$MAUS_MANIFEST_FILE" "$@"; }

# 1. Instalar archivos de runtime fuera del checkout Git para independencia total.
maus_info "Instalando scripts, plantillas y configuraciones en rutas del sistema..."
maus_as_root install -d -m 0755 "$MAUS_LIBEXEC_DIR/lib" "$MAUS_LIBEXEC_DIR/templates" "$MAUS_SBIN_DIR" "$MAUS_BIN_DIR" "$MAUS_SYSTEMD_DIR"
for f in "$SCRIPT_DIR"/scripts/*.sh "$SCRIPT_DIR"/scripts/*.py; do
  [[ -f $f ]] || continue
  maus_as_root install -m 0755 "$f" "$MAUS_LIBEXEC_DIR/$(basename -- "$f")"
done
for f in "$SCRIPT_DIR"/scripts/lib/*; do
  [[ -f $f ]] || continue
  maus_as_root install -m 0755 "$f" "$MAUS_LIBEXEC_DIR/lib/$(basename -- "$f")"
done
for f in "$SCRIPT_DIR"/templates/*; do
  [[ -f $f ]] || continue
  maus_as_root install -m 0644 "$f" "$MAUS_LIBEXEC_DIR/templates/$(basename -- "$f")"
done
maus_as_root install -m 0755 "$SCRIPT_DIR/uninstall.sh" "$MAUS_LIBEXEC_DIR/uninstall.sh"
maus_as_root install -m 0755 "$SCRIPT_DIR/scripts/vm-start" "$MAUS_SBIN_DIR/maus-vm-start"
maus_as_root install -m 0755 "$SCRIPT_DIR/scripts/vm-stop" "$MAUS_SBIN_DIR/maus-vm-stop"
maus_as_root install -m 0755 "$SCRIPT_DIR/scripts/guard-watchdog.sh" "$MAUS_SBIN_DIR/maus-guard-watchdog"
maus_as_root install -m 0755 "$SCRIPT_DIR/scripts/mausctl" "$MAUS_BIN_DIR/mausctl"

maus_write_effective_config "$MAUS_CONF_FILE"

manifest_update \
  --set "vm_name=$VM_NAME" \
  --set "vm_net_name=$VM_NET_NAME" \
  --set "vm_bridge=$VM_BRIDGE" \
  --set "vm_subnet=$VM_SUBNET" \
  --set "vm_ip=$VM_IP" \
  --set "system_disk=$MAUS_IMAGES_DIR/system.qcow2" \
  --set "data_disk=$MAUS_IMAGES_DIR/data.qcow2" \
  --set "backup_repo=$BACKUP_REPO" \
  --set "access_mode=$ACCESS_MODE" \
  --set "encryption_profile=$ENCRYPTION_PROFILE" \
  --add-unique "paths=$MAUS_ETC_DIR" \
  --add-unique "paths=$MAUS_LIB_DIR" \
  --add-unique "paths=$MAUS_CACHE_DIR" \
  --add-unique "paths=$MAUS_LOG_DIR" \
  --add-unique "paths=$MAUS_IMAGES_DIR" \
  --add-unique "paths=$MAUS_LIBEXEC_DIR"

# 2. Preflight
phase_start preflight
bash "$SCRIPT_DIR/scripts/preflight.sh" --config "$MAUS_CONF_FILE" || {
  phase_fail preflight "Fallo en comprobación previa del anfitrión"
  exit 1
}
phase_done preflight

# 3. Paquetes del anfitrión (registrando preexistentes vs nuevos)
if ! phase_is_done packages; then
  phase_start packages
  REQUIRED_PKGS=(
    qemu-system-x86 qemu-utils ovmf libvirt-daemon-system libvirt-clients
    virtinst cloud-image-utils nftables curl ca-certificates openssh-client
    python3 restic jq
  )
  missing_pkgs=()
  for pkg in "${REQUIRED_PKGS[@]}"; do
    if command -v dpkg-query >/dev/null 2>&1 && dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed'; then
      manifest_update --add-unique "preexisting_packages=$pkg"
    else
      missing_pkgs+=("$pkg")
    fi
  done
  if (( ${#missing_pkgs[@]} > 0 )); then
    maus_info "Instalando dependencias faltantes del anfitrión: ${missing_pkgs[*]}"
    maus_as_root apt-get update
    maus_as_root apt-get install -y --no-install-recommends "${missing_pkgs[@]}"
    for pkg in "${missing_pkgs[@]}"; do
      manifest_update --add-unique "installed_packages=$pkg"
    done
  fi
  # Rechequeo de rutas por si libvirt activó su red default.
  bash "$SCRIPT_DIR/scripts/preflight.sh" --config "$MAUS_CONF_FILE"
  maus_as_root test -c "${MAUS_KVM_DEVICE:-/dev/kvm}"
  phase_done packages
fi

# 4. Clave SSH de administración (fuera del repo Git)
if ! phase_is_done ssh_key; then
  phase_start ssh_key
  if [[ ! -f $MAUS_SSH_KEY ]]; then
    umask 077
    ssh-keygen -q -t ed25519 -N '' -C maus-guest-admin -f "$MAUS_SSH_KEY"
  fi
  chmod 0600 "$MAUS_SSH_KEY"
  chmod 0644 "${MAUS_SSH_KEY}.pub"
  phase_done ssh_key
fi

# 5. Descarga y verificación de imagen Debian 13 fijada
img_name="$DEBIAN_IMAGE_NAME"
if [[ $DEBIAN_IMAGE_VERSION != latest && $img_name != *"-${DEBIAN_IMAGE_VERSION}.qcow2" ]]; then
  img_name="${img_name%.qcow2}-${DEBIAN_IMAGE_VERSION}.qcow2"
fi
cached_img="$MAUS_CACHE_DIR/${img_name}"
if ! phase_is_done image || [[ ! -s $cached_img ]]; then
  phase_start image
  img_url="${DEBIAN_IMAGE_BASE_URL}/${DEBIAN_IMAGE_VERSION}/${img_name}"
  sums_url="${DEBIAN_IMAGE_BASE_URL}/${DEBIAN_IMAGE_VERSION}/SHA512SUMS"
  maus_info "Descargando imagen Debian 13 ($DEBIAN_IMAGE_VERSION: $img_name)..."
  curl --fail --location --proto '=https' --retry 3 "$img_url" -o "${cached_img}.part"
  curl --fail --location --proto '=https' --retry 3 "$sums_url" -o "$MAUS_CACHE_DIR/SHA512SUMS"
  python3 - "$cached_img" "$img_name" "$MAUS_CACHE_DIR/SHA512SUMS" "$DEBIAN_IMAGE_SHA512" <<'PY'
import hashlib, pathlib, sys
part = pathlib.Path(sys.argv[1] + ".part")
img_name = sys.argv[2]
sums_file = pathlib.Path(sys.argv[3])
pinned = sys.argv[4].strip().lower()
entries = [
    x.split()[0].lower()
    for x in sums_file.read_text(encoding="utf-8").splitlines()
    if len(x.split()) == 2 and x.split()[1].lstrip("*").removeprefix("./") == img_name
]
assert len(entries) == 1, f"No hay entrada única SHA512SUMS para {img_name}"
with part.open("rb") as fh:
    actual = hashlib.file_digest(fh, "sha512").hexdigest().lower()
assert actual == entries[0], f"SHA512 no coincide con SHA512SUMS: {actual} != {entries[0]}"
if pinned:
    assert actual == pinned, f"SHA512 no coincide con hash fijado: {actual} != {pinned}"
part.rename(pathlib.Path(sys.argv[1]))
print("SHA512 verificado:", actual)
PY
  phase_done image
fi

# 6. Discos virtuales independientes (system.qcow2 + data.qcow2 preservado)
sys_disk="$MAUS_IMAGES_DIR/system.qcow2"
data_disk="$MAUS_IMAGES_DIR/data.qcow2"
if ! phase_is_done disks || ! maus_as_root test -f "$sys_disk" || ! maus_as_root test -f "$data_disk"; then
  phase_start disks
  if ! maus_as_root test -f "$sys_disk"; then
    maus_info "Creando disco de sistema $sys_disk (${VM_SYSTEM_DISK_GB} GiB)..."
    maus_as_root install -m 0600 "$cached_img" "$sys_disk"
    maus_as_root qemu-img resize "$sys_disk" "${VM_SYSTEM_DISK_GB}G"
  else
    maus_info "Conservando disco de sistema existente: $sys_disk"
  fi
  if ! maus_as_root test -f "$data_disk"; then
    maus_info "Creando disco persistente de datos $data_disk (${VM_DATA_DISK_GB} GiB)..."
    tmp_data=$(mktemp -u "$MAUS_CACHE_DIR/data.XXXXXX.qcow2")
    qemu-img create -f qcow2 "$tmp_data" "${VM_DATA_DISK_GB}G" >/dev/null
    maus_as_root install -m 0600 "$tmp_data" "$data_disk"
    rm -f "$tmp_data"
  else
    maus_info "Disco de datos existente detectado y preservado intacto: $data_disk"
  fi
  phase_done disks
fi

# 7. Semilla cloud-init (NoCloud con network-config explícito)
seed_iso="$MAUS_IMAGES_DIR/seed.iso"
if ! phase_is_done seed || ! maus_as_root test -f "$seed_iso"; then
  phase_start seed
  seed_dir=$(mktemp -d)
  python3 "$RENDER_PY" cloud-init \
    --out-dir "$seed_dir" \
    --hostname "$VM_NAME" \
    --ssh-pub-key-file "${MAUS_SSH_KEY}.pub" \
    --mac "$VM_MAC" \
    --instance-id "maus-homeserver-$(date -u +%Y%m%d%H%M%S)"
  tmp_seed=$(mktemp -u "$MAUS_CACHE_DIR/seed.XXXXXX.iso")
  if command -v cloud-localds >/dev/null 2>&1; then
    cloud-localds --network-config="$seed_dir/network-config" "$tmp_seed" "$seed_dir/user-data" "$seed_dir/meta-data"
  elif command -v genisoimage >/dev/null 2>&1; then
    genisoimage -quiet -output "$tmp_seed" -volid cidata -joliet -rock "$seed_dir/user-data" "$seed_dir/meta-data" "$seed_dir/network-config"
  elif command -v xorriso >/dev/null 2>&1; then
    xorriso -as genisoimage -quiet -output "$tmp_seed" -volid cidata -joliet -rock "$seed_dir/user-data" "$seed_dir/meta-data" "$seed_dir/network-config"
  else
    rm -rf "$seed_dir"
    maus_die "Falta cloud-localds, genisoimage o xorriso para generar seed.iso"
  fi
  maus_as_root install -m 0644 "$tmp_seed" "$seed_iso"
  rm -rf "$seed_dir" "$tmp_seed"
  phase_done seed
fi

# 8. Firewall dedicado y unidades systemd del anfitrión
if ! phase_is_done firewall; then
  phase_start firewall
  tmp_nft=$(mktemp)
  python3 "$RENDER_PY" template \
    --template "$SCRIPT_DIR/templates/maus-guard.nft.tmpl" \
    --out "$tmp_nft" \
    --var "VM_BRIDGE=$VM_BRIDGE" \
    --var "VM_IP=$VM_IP" \
    --var "VM_GATEWAY=$VM_GATEWAY"
  maus_as_root install -m 0644 "$tmp_nft" "$MAUS_ETC_DIR/maus-guard.nft"
  rm -f "$tmp_nft"
  maus_as_root nft -c -f "$MAUS_ETC_DIR/maus-guard.nft"
  maus_as_root nft -f "$MAUS_ETC_DIR/maus-guard.nft"

  for unit in maus-vm.service maus-guard-watchdog.service maus-guard-watchdog.timer maus-backup.service maus-tunnel.service; do
    maus_as_root install -m 0644 "$SCRIPT_DIR/config/$unit" "$MAUS_SYSTEMD_DIR/$unit"
    manifest_update --add-unique "units=$unit"
  done
  tmp_btimer=$(mktemp)
  python3 "$RENDER_PY" template \
    --template "$SCRIPT_DIR/templates/maus-backup.timer.tmpl" \
    --out "$tmp_btimer" \
    --var "BACKUP_CALENDAR=$BACKUP_CALENDAR"
  maus_as_root install -m 0644 "$tmp_btimer" "$MAUS_SYSTEMD_DIR/maus-backup.timer"
  rm -f "$tmp_btimer"
  manifest_update --add-unique "units=maus-backup.timer"

  if [[ -z $MAUS_ROOT_PREFIX ]]; then
    maus_as_root systemctl daemon-reload
  fi
  phase_done firewall
fi

# 9. Red virtual aislada
V=(virsh -c qemu:///system)
if ! phase_is_done network; then
  phase_start network
  tmp_net=$(mktemp)
  python3 "$RENDER_PY" template \
    --template "$SCRIPT_DIR/templates/network.xml.tmpl" \
    --out "$tmp_net" \
    --var "VM_NET_NAME=$VM_NET_NAME" \
    --var "VM_BRIDGE=$VM_BRIDGE" \
    --var "VM_GATEWAY=$VM_GATEWAY" \
    --var "VM_DHCP_START=$VM_DHCP_START" \
    --var "VM_DHCP_END=$VM_DHCP_END" \
    --var "VM_MAC=$VM_MAC" \
    --var "VM_NAME=$VM_NAME" \
    --var "VM_IP=$VM_IP"
  maus_as_root install -m 0644 "$tmp_net" "$MAUS_ETC_DIR/network.xml"
  rm -f "$tmp_net"

  if ! maus_as_root "${V[@]}" net-info "$VM_NET_NAME" >/dev/null 2>&1; then
    maus_as_root "${V[@]}" net-define "$MAUS_ETC_DIR/network.xml"
  fi
  if ! maus_as_root "${V[@]}" net-list --name | grep -Fxq "$VM_NET_NAME"; then
    maus_as_root "${V[@]}" net-start "$VM_NET_NAME"
  fi
  phase_done network
fi

# 10. Definición y arranque UEFI (OVMF) de la máquina virtual
if ! phase_is_done vm_define; then
  phase_start vm_define
  if ! maus_as_root "${V[@]}" dominfo "$VM_NAME" >/dev/null 2>&1; then
    os_variant=debian12
    if command -v osinfo-query >/dev/null 2>&1 && osinfo-query os short-id=debian13 >/dev/null 2>&1; then
      os_variant=debian13
    fi
    # --boot uefi + --machine q35 evita el bucle infinito en GRUB de SeaBIOS + -vga none
    # reproducido en Debian 13 genericcloud; --cpu host-passthrough conserva KVM rápido.
    maus_info "Creando VM '$VM_NAME' con firmware UEFI (OVMF), Q35 y disco de datos persistente..."
    maus_as_root virt-install \
      --connect qemu:///system \
      --name "$VM_NAME" \
      --virt-type kvm \
      --machine q35 \
      --boot uefi \
      --memory "$VM_MEMORY_MIB" \
      --vcpus "$VM_VCPUS" \
      --cpu host-passthrough \
      --osinfo "$os_variant" \
      --import \
      --disk "path=$sys_disk,format=qcow2,bus=virtio" \
      --disk "path=$data_disk,format=qcow2,bus=virtio,serial=MAUS_DATA" \
      --disk "path=$seed_iso,bus=virtio,format=raw,readonly=on" \
      --network "network=$VM_NET_NAME,model=virtio,mac=$VM_MAC" \
      --graphics none \
      --serial "pty,log.file=${MAUS_LOG_DIR}/vm-console.log,log.append=on" \
      --console pty,target_type=serial \
      --channel unix,target.type=virtio,target.name=org.qemu.guest_agent.0 \
      --noautoconsole
  fi

  if [[ -z $MAUS_ROOT_PREFIX ]]; then
    maus_as_root systemctl enable --now maus-vm.service
    maus_as_root systemctl enable --now maus-guard-watchdog.timer
  fi
  phase_done vm_define
fi

# 11. Continuar con arranque, aprovisionamiento del invitado, mantenimiento y backup
resume_args=()
[[ $NON_INTERACTIVE == 1 ]] && resume_args+=(--non-interactive)
resume_args+=(--config "$MAUS_CONF_FILE")
exec bash "$MAUS_LIBEXEC_DIR/resume.sh" "${resume_args[@]}"
