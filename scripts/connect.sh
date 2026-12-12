#!/usr/bin/env bash
# Script auxiliar para ejecutar desde el ordenador cliente (NO dentro del anfitrión).
# Abre un túnel SSH encadenado hacia el proxy Caddy TLS interno de la VM.
# Uso: ./scripts/connect.sh usuario@servidor.example [ruta-remota] [puerto-local] [puerto-tunel-host]
set -euo pipefail

host=${1:?Indica usuario@servidor}
repo=${2:-}
local_port=${3:-8443}
remote_port=${4:-18799}
[[ $host != -* && $host =~ ^[a-zA-Z0-9._@-]+$ ]] || { echo 'Destino SSH inválido.' >&2; exit 2; }
[[ $local_port =~ ^[0-9]+$ && $remote_port =~ ^[0-9]+$ ]] || { echo 'Puerto inválido.' >&2; exit 2; }

if [[ -n $repo ]]; then
  [[ $repo =~ ^[a-zA-Z0-9._/-]+$ && $repo != -* ]] || { echo 'Ruta remota inválida.' >&2; exit 2; }
  remote_cmd="bash ~/${repo}/scripts/tunnel.sh"
else
  # Preferir la instalación FHS del sistema y mantener respaldo en checkout si existe.
  remote_cmd="if [ -x /usr/local/libexec/maus-homeserver/tunnel.sh ]; then exec /usr/local/libexec/maus-homeserver/tunnel.sh; else exec bash ~/maus-homeserver/scripts/tunnel.sh; fi"
fi

exec ssh -o ExitOnForwardFailure=yes -L "127.0.0.1:${local_port}:127.0.0.1:${remote_port}" "$host" "$remote_cmd"
