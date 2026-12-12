#!/usr/bin/env bash
# Restauración verificada desde repositorio Restic cifrado hacia /var/lib/maus-data en la VM.
# Detiene OpenMausBot antes de extraer, conserva copia previa local por seguridad y valida salud.
# Uso: mausctl restore [--snapshot ID|latest] [--check] [--yes]
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

SNAPSHOT=latest
AUTO_YES=0
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --snapshot) SNAPSHOT=${2:?}; shift 2 ;;
    --yes) AUTO_YES=1; shift ;;
    --check) DRY_RUN=1; shift ;;
    *) maus_die "Uso: $0 [--snapshot ID|latest] [--check] [--yes]" ;;
  esac
done

[[ $SNAPSHOT =~ ^[a-zA-Z0-9]+$ ]] || maus_die "Identificador de snapshot inválido: $SNAPSHOT"
maus_validate_config

PASS_FILE="${MAUS_LIB_DIR}/restic-password"
maus_as_root test -f "$PASS_FILE" || maus_die "Falta contraseña del repositorio Restic en $PASS_FILE"
command -v restic >/dev/null 2>&1 || maus_die "Falta 'restic' en el anfitrión."

run_restic() {
  maus_as_root env RESTIC_REPOSITORY="$BACKUP_REPO" RESTIC_PASSWORD_FILE="$PASS_FILE" restic "$@"
}

run_restic snapshots "$SNAPSHOT" >/dev/null
run_restic check --read-data-subset=10% >/dev/null

if [[ $DRY_RUN == 1 ]]; then
  maus_info "Verificación de snapshot '$SNAPSHOT' correcta (sin restaurar)."
  exit 0
fi

if [[ $AUTO_YES != 1 && -t 0 ]]; then
  read -r -p "¿Restaurar snapshot '$SNAPSHOT' en la VM '$VM_NAME'? Los datos actuales se conservarán en pre-restore-*. Escribe RESTAURAR: " ans
  [[ $ans == RESTAURAR ]] || maus_die "Restauración cancelada."
elif [[ $AUTO_YES != 1 ]]; then
  maus_die "Usa --yes en modo no interactivo."
fi

"${SSH[@]}" "$GUEST" 'test -f /var/lib/maus-data/.maus-data-mounted' || maus_die "El disco de datos no está montado en la VM."

stamp=$(date -u +%Y%m%dT%H%M%SZ)
maus_info "Deteniendo openmausbot y apartando datos actuales a pre-restore-$stamp..."
"${SSH[@]}" "$GUEST" "cd / && sudo runuser -u omb -- env -C /home/omb HOME=/home/omb XDG_RUNTIME_DIR=/run/user/\$(id -u omb) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u omb)/bus systemctl --user stop openmausbot.service"
"${SSH[@]}" "$GUEST" "sudo mkdir -p /var/lib/maus-data/restore-stage-$stamp && sudo mv /var/lib/maus-data/openmausbot /var/lib/maus-data/pre-restore-$stamp"

maus_info "Extrayendo snapshot '$SNAPSHOT'..."
if ! run_restic dump "$SNAPSHOT" /openmausbot-data.tar \
  | "${SSH[@]}" "$GUEST" "sudo tar -xf - -C /var/lib/maus-data/restore-stage-$stamp && sudo mv /var/lib/maus-data/restore-stage-$stamp/openmausbot /var/lib/maus-data/openmausbot && sudo rmdir /var/lib/maus-data/restore-stage-$stamp && sudo chown -R omb:omb /var/lib/maus-data/openmausbot"; then
  maus_err "Error durante la extracción; devolviendo datos previos..."
  "${SSH[@]}" "$GUEST" "sudo rm -rf /var/lib/maus-data/openmausbot /var/lib/maus-data/restore-stage-$stamp && sudo mv /var/lib/maus-data/pre-restore-$stamp /var/lib/maus-data/openmausbot" || true
  exit 1
fi

"${SSH[@]}" "$GUEST" "cd / && sudo runuser -u omb -- env -C /home/omb HOME=/home/omb XDG_RUNTIME_DIR=/run/user/\$(id -u omb) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u omb)/bus systemctl --user start openmausbot.service"

for _ in $(seq 1 24); do
  if "${SSH[@]}" "$GUEST" 'curl -fsS --max-time 4 http://127.0.0.1:8799/api/health | grep -q openmausbot' 2>/dev/null; then
    printf 'Restauración completada y servicio saludable. Copia previa conservada en /var/lib/maus-data/pre-restore-%s.\n' "$stamp"
    exit 0
  fi
  sleep 5
done

maus_die "Datos restaurados pero OpenMausBot no respondió a /api/health."
