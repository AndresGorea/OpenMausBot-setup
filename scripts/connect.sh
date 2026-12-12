#!/usr/bin/env bash
# Client-side SSH tunnel helper (run on your client machine, NOT on the host server).
# Opens a chained SSH port forward to Caddy internal TLS inside the isolated VM.
# Usage: ./scripts/connect.sh user@server.example [remote-repo-dir] [local-port] [host-tunnel-port]
set -euo pipefail

host=${1:?Specify user@server}
repo=${2:-}
local_port=${3:-8443}
remote_port=${4:-18799}
[[ $host != -* && $host =~ ^[a-zA-Z0-9._@-]+$ ]] || { echo 'Invalid SSH destination.' >&2; exit 2; }
[[ $local_port =~ ^[0-9]+$ && $remote_port =~ ^[0-9]+$ ]] || { echo 'Invalid port number.' >&2; exit 2; }

if [[ -n $repo ]]; then
  [[ $repo =~ ^[a-zA-Z0-9._/-]+$ && $repo != -* ]] || { echo 'Invalid remote repository path.' >&2; exit 2; }
  remote_cmd="bash ~/${repo}/scripts/tunnel.sh"
else
  # Prefer the system FHS installation with fallback to ~/maus-homeserver checkout.
  remote_cmd="if [ -x /usr/local/libexec/maus-homeserver/tunnel.sh ]; then exec /usr/local/libexec/maus-homeserver/tunnel.sh; else exec bash ~/maus-homeserver/scripts/tunnel.sh; fi"
fi

exec ssh -o ExitOnForwardFailure=yes -L "127.0.0.1:${local_port}:127.0.0.1:${remote_port}" "$host" "$remote_cmd"
