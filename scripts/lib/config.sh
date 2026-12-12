#!/usr/bin/env bash
# Cargador y validador seguro de configuración para Maus Home Server.
#
# Propósito:
#   Carga valores predeterminados y archivos CLAVE=VALOR sin usar `eval` ni
#   `source` directo sobre archivos editables, rechazando claves desconocidas
#   y validando tipos, rangos, subredes IPv4 y rutas antes de operar.

# Inicializa todas las variables globales de configuración con sus valores por defecto.
maus_set_default_config() {
  VM_NAME=maus
  VM_MEMORY_MIB=3584
  VM_VCPUS=2
  VM_SYSTEM_DISK_GB=30
  VM_DATA_DISK_GB=50
  VM_SWAP_MIB=2048
  MIN_HOST_AVAIL_MEM_MIB=4096
  MIN_HOST_FREE_DISK_GB=90

  VM_NET_NAME=maus-isolated
  VM_BRIDGE=virbr-maus
  VM_SUBNET=192.168.247.0/24
  VM_GATEWAY=192.168.247.1
  VM_IP=192.168.247.10
  VM_MAC=52:54:00:ab:47:10
  VM_DHCP_START=192.168.247.100
  VM_DHCP_END=192.168.247.199

  DEBIAN_IMAGE_VERSION=20261209-2687
  DEBIAN_IMAGE_NAME=debian-13-genericcloud-amd64-20261209-2687.qcow2
  DEBIAN_IMAGE_BASE_URL=https://cloud.debian.org/images/cloud/trixie
  DEBIAN_IMAGE_SHA512=5edd7292735159fc16780bd3a4316e35a3efd1cfd0bf4f8696ebb59142c764d793a4b274bbae704c7cf63b8de8dc8bff03ac8ec2c4f6e1d5e7bd0d13607afb9b

  ACCESS_MODE=ssh
  TAILSCALE_FQDN=""
  HOST_TUNNEL_PORT=18799
  CLIENT_HTTPS_PORT=8443
  ENABLE_WEBHOOKS=0

  ENCRYPTION_PROFILE=standard

  OMB_IMAGE_REPO=ghcr.io/milind-soni/openmausbot
  OMB_INITIAL_TAG=v0.1.201
  OMB_OFF_THE_GRID=1
  OMB_CONTAINER_MEMORY_MAX=3072M
  OMB_CONTAINER_TASKS_MAX=1024

  DESKTOP_PROFILE=recommended
  DESKTOP_MEMORY_GB=2
  DESKTOP_CPUS=2
  DESKTOP_MAX_INSTANCES=1
  DESKTOP_IDLE_TIMEOUT_MIN=60

  AUTO_UPDATE_ENABLED=1
  UPDATE_COOLDOWN_HOURS=48
  UPDATE_CALENDAR="Sun *-*-* 04:00:00"

  BACKUP_ENABLED=1
  BACKUP_REPO="${MAUS_LIB_DIR}/backups/restic"
  BACKUP_CALENDAR="*-*-* 03:30:00"
  BACKUP_CONSISTENCY=quiesce
  BACKUP_KEEP_DAILY=7
  BACKUP_KEEP_WEEKLY=4
  BACKUP_KEEP_MONTHLY=3
}

# Lee un archivo CLAVE=VALOR línea a línea con asignación blanca por case (sin eval).
# Termina con error si falta el archivo, la sintaxis no es CLAVE=VALOR o existe una clave desconocida.
maus_load_config_file() {
  local cfg_path=$1
  [[ -f $cfg_path ]] || maus_die "Archivo de configuración no encontrado: $cfg_path"
  local line key val
  local lineno=0
  while IFS= read -r line || [[ -n $line ]]; do
    lineno=$((lineno + 1))
    # Quitar espacios iniciales/finales y comentarios.
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z $line || $line == \#* ]] && continue
    [[ $line == *=* ]] || maus_die "Línea inválida en $cfg_path:$lineno (se esperaba CLAVE=VALOR)"
    key="${line%%=*}"
    val="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    # Quitar comillas dobles o simples envolventes si existen.
    if [[ ${#val} -ge 2 && (( $val == \"*\" ) || ( $val == \'*\' )) ]]; then
      val="${val:1:${#val}-2}"
    fi
    case "$key" in
      VM_NAME) VM_NAME=$val ;;
      VM_MEMORY_MIB) VM_MEMORY_MIB=$val ;;
      VM_VCPUS) VM_VCPUS=$val ;;
      VM_SYSTEM_DISK_GB) VM_SYSTEM_DISK_GB=$val ;;
      VM_DATA_DISK_GB) VM_DATA_DISK_GB=$val ;;
      VM_SWAP_MIB) VM_SWAP_MIB=$val ;;
      MIN_HOST_AVAIL_MEM_MIB) MIN_HOST_AVAIL_MEM_MIB=$val ;;
      MIN_HOST_FREE_DISK_GB) MIN_HOST_FREE_DISK_GB=$val ;;
      VM_NET_NAME) VM_NET_NAME=$val ;;
      VM_BRIDGE) VM_BRIDGE=$val ;;
      VM_SUBNET) VM_SUBNET=$val ;;
      VM_GATEWAY) VM_GATEWAY=$val ;;
      VM_IP) VM_IP=$val ;;
      VM_MAC) VM_MAC=$val ;;
      VM_DHCP_START) VM_DHCP_START=$val ;;
      VM_DHCP_END) VM_DHCP_END=$val ;;
      DEBIAN_IMAGE_VERSION) DEBIAN_IMAGE_VERSION=$val ;;
      DEBIAN_IMAGE_NAME) DEBIAN_IMAGE_NAME=$val ;;
      DEBIAN_IMAGE_BASE_URL) DEBIAN_IMAGE_BASE_URL=$val ;;
      DEBIAN_IMAGE_SHA512) DEBIAN_IMAGE_SHA512=$val ;;
      ACCESS_MODE) ACCESS_MODE=$val ;;
      TAILSCALE_FQDN) TAILSCALE_FQDN=$val ;;
      HOST_TUNNEL_PORT) HOST_TUNNEL_PORT=$val ;;
      CLIENT_HTTPS_PORT) CLIENT_HTTPS_PORT=$val ;;
      ENABLE_WEBHOOKS) ENABLE_WEBHOOKS=$val ;;
      ENCRYPTION_PROFILE) ENCRYPTION_PROFILE=$val ;;
      OMB_IMAGE_REPO) OMB_IMAGE_REPO=$val ;;
      OMB_INITIAL_TAG) OMB_INITIAL_TAG=$val ;;
      OMB_OFF_THE_GRID) OMB_OFF_THE_GRID=$val ;;
      OMB_CONTAINER_MEMORY_MAX) OMB_CONTAINER_MEMORY_MAX=$val ;;
      OMB_CONTAINER_TASKS_MAX) OMB_CONTAINER_TASKS_MAX=$val ;;
      DESKTOP_PROFILE) DESKTOP_PROFILE=$val ;;
      DESKTOP_MEMORY_GB) DESKTOP_MEMORY_GB=$val ;;
      DESKTOP_CPUS) DESKTOP_CPUS=$val ;;
      DESKTOP_MAX_INSTANCES) DESKTOP_MAX_INSTANCES=$val ;;
      DESKTOP_IDLE_TIMEOUT_MIN) DESKTOP_IDLE_TIMEOUT_MIN=$val ;;
      AUTO_UPDATE_ENABLED) AUTO_UPDATE_ENABLED=$val ;;
      UPDATE_COOLDOWN_HOURS) UPDATE_COOLDOWN_HOURS=$val ;;
      UPDATE_CALENDAR) UPDATE_CALENDAR=$val ;;
      BACKUP_ENABLED) BACKUP_ENABLED=$val ;;
      BACKUP_REPO) BACKUP_REPO=$val ;;
      BACKUP_CALENDAR) BACKUP_CALENDAR=$val ;;
      BACKUP_CONSISTENCY) BACKUP_CONSISTENCY=$val ;;
      BACKUP_KEEP_DAILY) BACKUP_KEEP_DAILY=$val ;;
      BACKUP_KEEP_WEEKLY) BACKUP_KEEP_WEEKLY=$val ;;
      BACKUP_KEEP_MONTHLY) BACKUP_KEEP_MONTHLY=$val ;;
      *) maus_die "Clave desconocida en configuración ($cfg_path:$lineno): $key" ;;
    esac
  done < "$cfg_path"
}

# Valida invariantes de recursos, coherencia IPv4 (/24 sin solape de gateway/VM/DHCP),
# modo de acceso, perfil LUKS2, límites de contenedor/escritorio, actualizaciones y Restic.
maus_validate_config() {
  maus_validate_ident "$VM_NAME" VM_NAME
  maus_validate_ident "$VM_NET_NAME" VM_NET_NAME
  [[ $VM_BRIDGE =~ ^[a-zA-Z0-9_-]{1,15}$ ]] || maus_die "VM_BRIDGE inválido (máx 15 caracteres): $VM_BRIDGE"
  [[ $VM_MEMORY_MIB =~ ^[0-9]+$ ]] && (( VM_MEMORY_MIB >= 2048 && VM_MEMORY_MIB <= 65536 )) || maus_die "VM_MEMORY_MIB inválido: $VM_MEMORY_MIB"
  [[ $VM_VCPUS =~ ^[0-9]+$ ]] && (( VM_VCPUS >= 1 && VM_VCPUS <= 32 )) || maus_die "VM_VCPUS inválido: $VM_VCPUS"
  [[ $VM_SYSTEM_DISK_GB =~ ^[0-9]+$ ]] && (( VM_SYSTEM_DISK_GB >= 15 && VM_SYSTEM_DISK_GB <= 500 )) || maus_die "VM_SYSTEM_DISK_GB inválido: $VM_SYSTEM_DISK_GB"
  [[ $VM_DATA_DISK_GB =~ ^[0-9]+$ ]] && (( VM_DATA_DISK_GB >= 10 && VM_DATA_DISK_GB <= 2000 )) || maus_die "VM_DATA_DISK_GB inválido: $VM_DATA_DISK_GB"
  [[ $VM_SWAP_MIB =~ ^[0-9]+$ ]] && (( VM_SWAP_MIB >= 0 && VM_SWAP_MIB <= 16384 )) || maus_die "VM_SWAP_MIB inválido: $VM_SWAP_MIB"
  [[ $MIN_HOST_AVAIL_MEM_MIB =~ ^[0-9]+$ ]] || maus_die "MIN_HOST_AVAIL_MEM_MIB inválido"
  [[ $MIN_HOST_FREE_DISK_GB =~ ^[0-9]+$ ]] || maus_die "MIN_HOST_FREE_DISK_GB inválido"

  python3 - "$VM_SUBNET" "$VM_GATEWAY" "$VM_IP" "$VM_DHCP_START" "$VM_DHCP_END" <<'PY' || maus_die "Parámetros de red IPv4 inconsistentes"
import ipaddress, sys
net = ipaddress.IPv4Network(sys.argv[1], strict=True)
gw, vm, d1, d2 = (ipaddress.IPv4Address(a) for a in sys.argv[2:6])
assert net.prefixlen == 24, "Se requiere subred /24"
for addr in (gw, vm, d1, d2):
    assert addr in net, f"{addr} fuera de {net}"
assert len({gw, vm}) == 2
assert int(d1) <= int(d2)
assert not (d1 <= vm <= d2)
assert not (d1 <= gw <= d2)
PY

  [[ $VM_MAC =~ ^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$ ]] || maus_die "VM_MAC inválida: $VM_MAC"
  [[ $DEBIAN_IMAGE_VERSION =~ ^[0-9]{8}-[0-9]+$ || $DEBIAN_IMAGE_VERSION == latest ]] || maus_die "DEBIAN_IMAGE_VERSION inválida: $DEBIAN_IMAGE_VERSION"
  [[ $DEBIAN_IMAGE_NAME =~ ^[a-zA-Z0-9._-]+\.qcow2$ ]] || maus_die "DEBIAN_IMAGE_NAME inválido: $DEBIAN_IMAGE_NAME"
  [[ $DEBIAN_IMAGE_BASE_URL =~ ^https://[a-zA-Z0-9._/-]+$ ]] || maus_die "DEBIAN_IMAGE_BASE_URL debe ser HTTPS válido: $DEBIAN_IMAGE_BASE_URL"
  if [[ -n $DEBIAN_IMAGE_SHA512 ]]; then
    [[ $DEBIAN_IMAGE_SHA512 =~ ^[0-9a-fA-F]{128}$ ]] || maus_die "DEBIAN_IMAGE_SHA512 debe tener 128 hex"
  fi

  [[ $ACCESS_MODE == ssh || $ACCESS_MODE == tailscale ]] || maus_die "ACCESS_MODE inválido: $ACCESS_MODE"
  if [[ $ACCESS_MODE == tailscale ]]; then
    [[ -n $TAILSCALE_FQDN && $TAILSCALE_FQDN =~ ^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?$ ]] || maus_die "TAILSCALE_FQDN obligatorio y válido cuando ACCESS_MODE=tailscale"
  elif [[ -n $TAILSCALE_FQDN ]]; then
    [[ $TAILSCALE_FQDN =~ ^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?$ ]] || maus_die "TAILSCALE_FQDN inválido: $TAILSCALE_FQDN"
  fi
  maus_validate_port "$HOST_TUNNEL_PORT" HOST_TUNNEL_PORT
  maus_validate_port "$CLIENT_HTTPS_PORT" CLIENT_HTTPS_PORT
  [[ $ENABLE_WEBHOOKS == 0 || $ENABLE_WEBHOOKS == 1 ]] || maus_die "ENABLE_WEBHOOKS debe ser 0 o 1"
  [[ $ENCRYPTION_PROFILE == standard || $ENCRYPTION_PROFILE == strict ]] || maus_die "ENCRYPTION_PROFILE inválido: $ENCRYPTION_PROFILE"

  [[ $OMB_IMAGE_REPO =~ ^[a-z0-9._/-]+$ ]] || maus_die "OMB_IMAGE_REPO inválido: $OMB_IMAGE_REPO"
  [[ $OMB_INITIAL_TAG =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || maus_die "OMB_INITIAL_TAG inválido: $OMB_INITIAL_TAG"
  [[ $OMB_OFF_THE_GRID == 0 || $OMB_OFF_THE_GRID == 1 ]] || maus_die "OMB_OFF_THE_GRID debe ser 0 o 1"
  [[ $OMB_CONTAINER_MEMORY_MAX =~ ^[0-9]+[MG]$ ]] || maus_die "OMB_CONTAINER_MEMORY_MAX inválido: $OMB_CONTAINER_MEMORY_MAX"
  [[ $OMB_CONTAINER_TASKS_MAX =~ ^[0-9]+$ ]] || maus_die "OMB_CONTAINER_TASKS_MAX inválido: $OMB_CONTAINER_TASKS_MAX"

  case "$DESKTOP_PROFILE" in
    basic|office|dev|multimedia|recommended) ;;
    *) maus_die "DESKTOP_PROFILE inválido: $DESKTOP_PROFILE" ;;
  esac
  [[ $DESKTOP_MEMORY_GB =~ ^[0-9]+$ ]] && (( DESKTOP_MEMORY_GB >= 2 && DESKTOP_MEMORY_GB <= 16 )) || maus_die "DESKTOP_MEMORY_GB inválido: $DESKTOP_MEMORY_GB"
  [[ $DESKTOP_CPUS =~ ^[0-9]+$ ]] && (( DESKTOP_CPUS >= 1 && DESKTOP_CPUS <= 8 )) || maus_die "DESKTOP_CPUS inválido: $DESKTOP_CPUS"
  [[ $DESKTOP_MAX_INSTANCES =~ ^[0-9]+$ ]] && (( DESKTOP_MAX_INSTANCES >= 1 && DESKTOP_MAX_INSTANCES <= 2 )) || maus_die "DESKTOP_MAX_INSTANCES inválido: $DESKTOP_MAX_INSTANCES"
  [[ $DESKTOP_IDLE_TIMEOUT_MIN =~ ^[0-9]+$ ]] && (( DESKTOP_IDLE_TIMEOUT_MIN >= 5 && DESKTOP_IDLE_TIMEOUT_MIN <= 1440 )) || maus_die "DESKTOP_IDLE_TIMEOUT_MIN inválido"

  [[ $AUTO_UPDATE_ENABLED == 0 || $AUTO_UPDATE_ENABLED == 1 ]] || maus_die "AUTO_UPDATE_ENABLED debe ser 0 o 1"
  [[ $UPDATE_COOLDOWN_HOURS =~ ^[0-9]+$ ]] || maus_die "UPDATE_COOLDOWN_HOURS inválido"
  [[ $UPDATE_CALENDAR =~ ^[a-zA-Z0-9*:[:space:]-]+$ ]] || maus_die "UPDATE_CALENDAR inválido"

  [[ $BACKUP_ENABLED == 0 || $BACKUP_ENABLED == 1 ]] || maus_die "BACKUP_ENABLED debe ser 0 o 1"
  maus_validate_abs_path "$BACKUP_REPO" BACKUP_REPO
  [[ $BACKUP_CALENDAR =~ ^[a-zA-Z0-9*:[:space:]-]+$ ]] || maus_die "BACKUP_CALENDAR inválido"
  [[ $BACKUP_CONSISTENCY == quiesce || $BACKUP_CONSISTENCY == online ]] || maus_die "BACKUP_CONSISTENCY inválido"
  [[ $BACKUP_KEEP_DAILY =~ ^[0-9]+$ && $BACKUP_KEEP_WEEKLY =~ ^[0-9]+$ && $BACKUP_KEEP_MONTHLY =~ ^[0-9]+$ ]] || maus_die "Retención de backups inválida"
}

# Persiste de forma atómica la configuración efectiva (sin secretos) en MAUS_CONF_FILE.
maus_write_effective_config() {
  local target=${1:-$MAUS_CONF_FILE}
  maus_atomic_write "$target" 0644 <<EOF
# Configuración efectiva generada por Maus Home Server (sin secretos)
VM_NAME=$VM_NAME
VM_MEMORY_MIB=$VM_MEMORY_MIB
VM_VCPUS=$VM_VCPUS
VM_SYSTEM_DISK_GB=$VM_SYSTEM_DISK_GB
VM_DATA_DISK_GB=$VM_DATA_DISK_GB
VM_SWAP_MIB=$VM_SWAP_MIB
MIN_HOST_AVAIL_MEM_MIB=$MIN_HOST_AVAIL_MEM_MIB
MIN_HOST_FREE_DISK_GB=$MIN_HOST_FREE_DISK_GB
VM_NET_NAME=$VM_NET_NAME
VM_BRIDGE=$VM_BRIDGE
VM_SUBNET=$VM_SUBNET
VM_GATEWAY=$VM_GATEWAY
VM_IP=$VM_IP
VM_MAC=$VM_MAC
VM_DHCP_START=$VM_DHCP_START
VM_DHCP_END=$VM_DHCP_END
DEBIAN_IMAGE_VERSION=$DEBIAN_IMAGE_VERSION
DEBIAN_IMAGE_NAME=$DEBIAN_IMAGE_NAME
DEBIAN_IMAGE_BASE_URL=$DEBIAN_IMAGE_BASE_URL
DEBIAN_IMAGE_SHA512=$DEBIAN_IMAGE_SHA512
ACCESS_MODE=$ACCESS_MODE
TAILSCALE_FQDN=$TAILSCALE_FQDN
HOST_TUNNEL_PORT=$HOST_TUNNEL_PORT
CLIENT_HTTPS_PORT=$CLIENT_HTTPS_PORT
ENABLE_WEBHOOKS=$ENABLE_WEBHOOKS
ENCRYPTION_PROFILE=$ENCRYPTION_PROFILE
OMB_IMAGE_REPO=$OMB_IMAGE_REPO
OMB_INITIAL_TAG=$OMB_INITIAL_TAG
OMB_OFF_THE_GRID=$OMB_OFF_THE_GRID
OMB_CONTAINER_MEMORY_MAX=$OMB_CONTAINER_MEMORY_MAX
OMB_CONTAINER_TASKS_MAX=$OMB_CONTAINER_TASKS_MAX
DESKTOP_PROFILE=$DESKTOP_PROFILE
DESKTOP_MEMORY_GB=$DESKTOP_MEMORY_GB
DESKTOP_CPUS=$DESKTOP_CPUS
DESKTOP_MAX_INSTANCES=$DESKTOP_MAX_INSTANCES
DESKTOP_IDLE_TIMEOUT_MIN=$DESKTOP_IDLE_TIMEOUT_MIN
AUTO_UPDATE_ENABLED=$AUTO_UPDATE_ENABLED
UPDATE_COOLDOWN_HOURS=$UPDATE_COOLDOWN_HOURS
UPDATE_CALENDAR="$UPDATE_CALENDAR"
BACKUP_ENABLED=$BACKUP_ENABLED
BACKUP_REPO=$BACKUP_REPO
BACKUP_CALENDAR="$BACKUP_CALENDAR"
BACKUP_CONSISTENCY=$BACKUP_CONSISTENCY
BACKUP_KEEP_DAILY=$BACKUP_KEEP_DAILY
BACKUP_KEEP_WEEKLY=$BACKUP_KEEP_WEEKLY
BACKUP_KEEP_MONTHLY=$BACKUP_KEEP_MONTHLY
EOF
}

# Inicializa valores por defecto y superpone el archivo indicado o /etc/maus-homeserver/maus-homeserver.conf.
maus_init_config() {
  local explicit_cfg=${1:-}
  maus_set_default_config
  if [[ -n $explicit_cfg ]]; then
    maus_load_config_file "$explicit_cfg"
  elif [[ -f $MAUS_CONF_FILE ]]; then
    maus_load_config_file "$MAUS_CONF_FILE"
  fi
}
