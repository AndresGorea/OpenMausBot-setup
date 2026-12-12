#!/usr/bin/env bash
# Utilidades comunes de Maus Home Server: rutas FHS, validación, bloqueos,
# escrituras atómicas y registro sanitizado.

if [[ -n ${MAUS_COMMON_LOADED:-} ]]; then
  return 0
fi
MAUS_COMMON_LOADED=1
export LC_ALL=C

# Detectar carpeta de código instalada (/usr/local/libexec/maus-homeserver) o checkout origen.
maus_resolve_code_dir() {
  local lib_parent
  lib_parent=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
  if [[ -d "$lib_parent/templates" ]]; then
    printf '%s' "$lib_parent"
  else
    cd -- "$lib_parent/.." && pwd
  fi
}

MAUS_CODE_DIR=${MAUS_CODE_DIR:-$(maus_resolve_code_dir)}
MAUS_ROOT_PREFIX=${MAUS_ROOT_PREFIX:-}

# Rutas FHS oficiales del proyecto (fuera del checkout Git).
MAUS_ETC_DIR="${MAUS_ROOT_PREFIX}/etc/maus-homeserver"
MAUS_LIB_DIR="${MAUS_ROOT_PREFIX}/var/lib/maus-homeserver"
MAUS_CACHE_DIR="${MAUS_ROOT_PREFIX}/var/cache/maus-homeserver"
MAUS_LOG_DIR="${MAUS_ROOT_PREFIX}/var/log/maus-homeserver"
MAUS_IMAGES_DIR="${MAUS_ROOT_PREFIX}/var/lib/libvirt/images/maus"
MAUS_LIBEXEC_DIR="${MAUS_ROOT_PREFIX}/usr/local/libexec/maus-homeserver"
MAUS_SBIN_DIR="${MAUS_ROOT_PREFIX}/usr/local/sbin"
MAUS_BIN_DIR="${MAUS_ROOT_PREFIX}/usr/local/bin"
MAUS_SYSTEMD_DIR="${MAUS_ROOT_PREFIX}/etc/systemd/system"

MAUS_SSH_DIR="${MAUS_LIB_DIR}/ssh"
MAUS_SSH_KEY="${MAUS_SSH_DIR}/guest_ed25519"
MAUS_KNOWN_HOSTS="${MAUS_SSH_DIR}/known_hosts"
MAUS_STATE_FILE="${MAUS_LIB_DIR}/state.json"
MAUS_MANIFEST_FILE="${MAUS_ETC_DIR}/manifest.json"
MAUS_CONF_FILE="${MAUS_ETC_DIR}/maus-homeserver.conf"
MAUS_LOG_FILE="${MAUS_LOG_DIR}/maus-homeserver.log"
MAUS_LOCK_FILE="${MAUS_LIB_DIR}/maus-homeserver.lock"

export MAUS_CODE_DIR MAUS_ROOT_PREFIX MAUS_ETC_DIR MAUS_LIB_DIR MAUS_CACHE_DIR \
  MAUS_LOG_DIR MAUS_IMAGES_DIR MAUS_LIBEXEC_DIR MAUS_SBIN_DIR MAUS_BIN_DIR \
  MAUS_SYSTEMD_DIR MAUS_SSH_DIR MAUS_SSH_KEY MAUS_KNOWN_HOSTS MAUS_STATE_FILE \
  MAUS_MANIFEST_FILE MAUS_CONF_FILE MAUS_LOG_FILE MAUS_LOCK_FILE

maus_as_root() {
  if [[ -n $MAUS_ROOT_PREFIX ]]; then
    "$@"
  elif [[ $EUID == 0 ]]; then
    "$@"
  else
    sudo "$@"
  fi
}

maus_redact() {
  sed -E \
    -e 's/(ghp_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|sk-[A-Za-z0-9_-]+|xai-[A-Za-z0-9_-]+)/[REDACTADO]/g' \
    -e 's/(password|passwd|token|secret|api[_-]?key)=([^[:space:]]+)/\1=[REDACTADO]/Ig'
}

maus_log() {
  local level=$1
  shift
  local msg
  msg=$(printf '%s' "$*" | maus_redact)
  local ts
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  printf '[%s] [%s] %s\n' "$ts" "$level" "$msg" >&2
  if [[ -d $MAUS_LOG_DIR && -w $MAUS_LOG_DIR ]]; then
    printf '[%s] [%s] %s\n' "$ts" "$level" "$msg" >> "$MAUS_LOG_FILE" 2>/dev/null || true
  fi
}

maus_info() { maus_log INFO "$*"; }
maus_warn() { maus_log WARN "$*"; }
maus_err() { maus_log ERROR "$*"; }

maus_die() {
  maus_err "$*"
  exit 1
}

maus_validate_ident() {
  local val=$1
  local label=${2:-identificador}
  [[ $val =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]{0,62}$ ]] || maus_die "Valor inválido para $label: $val"
}

maus_validate_abs_path() {
  local val=$1
  local label=${2:-ruta}
  [[ $val == /* && $val != *".."* && $val =~ ^[a-zA-Z0-9/._-]+$ ]] || maus_die "Ruta absoluta inválida para $label: $val"
}

maus_validate_port() {
  local val=$1
  local label=${2:-puerto}
  [[ $val =~ ^[0-9]+$ ]] && (( val >= 1024 && val <= 65535 )) || maus_die "Puerto inválido (1024-65535) para $label: $val"
}

maus_acquire_lock() {
  local lock_path=${1:-$MAUS_LOCK_FILE}
  local lock_dir
  lock_dir=$(dirname -- "$lock_path")
  if [[ ! -d $lock_dir ]]; then
    maus_as_root install -d -m 0755 "$lock_dir"
  fi
  exec 9>"$lock_path"
  if ! flock -n 9; then
    maus_die "Ya hay otra operación de Maus Home Server en ejecución (bloqueo en $lock_path)."
  fi
}

maus_atomic_write() {
  local target=$1
  local mode=${2:-0644}
  local dir tmp
  dir=$(dirname -- "$target")
  maus_as_root install -d -m 0755 "$dir"
  tmp=$(mktemp)
  cat > "$tmp"
  chmod "$mode" "$tmp"
  maus_as_root install -m "$mode" "$tmp" "$target"
  rm -f "$tmp"
}

maus_ensure_host_dirs() {
  maus_as_root install -d -m 0755 "$MAUS_ETC_DIR" "$MAUS_CACHE_DIR" "$MAUS_LOG_DIR" "$MAUS_IMAGES_DIR" "$MAUS_LIBEXEC_DIR"
  maus_as_root install -d -m 0700 "$MAUS_LIB_DIR" "$MAUS_SSH_DIR"
  if [[ -z $MAUS_ROOT_PREFIX && $EUID != 0 ]]; then
    sudo chown "$(id -un):$(id -gn)" "$MAUS_LIB_DIR" "$MAUS_LOG_DIR" "$MAUS_CACHE_DIR" 2>/dev/null || true
    sudo chown -R "$(id -un):$(id -gn)" "$MAUS_SSH_DIR" "$MAUS_CACHE_DIR" 2>/dev/null || true
    sudo chmod 0700 "$MAUS_LIB_DIR" "$MAUS_SSH_DIR"
  fi
}
