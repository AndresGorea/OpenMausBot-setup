#!/usr/bin/env bash
set -euo pipefail
# Ejecutar desde tu ordenador cliente (NO dentro del servidor físico).
# Uso: ./scripts/connect.sh usuario@servidor.example [ruta-remota]
host=${1:?Indica usuario@servidor}
repo=${2:-maus-homeserver}
local_port=${3:-8443}
remote_port=${4:-18799}
[[ $repo =~ ^[a-zA-Z0-9._/-]+$ && $repo != -* ]] || { echo 'Ruta remota inválida.' >&2; exit 2; }
[[ $local_port =~ ^[0-9]+$ && $remote_port =~ ^[0-9]+$ ]] || { echo 'Puerto inválido.' >&2; exit 2; }

exec ssh -o ExitOnForwardFailure=yes -L "127.0.0.1:${local_port}:127.0.0.1:${remote_port}" "$host" "bash ~/$repo/scripts/tunnel.sh"
