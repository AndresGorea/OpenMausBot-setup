#!/usr/bin/env bash
set -euo pipefail
# Run from your client computer, NOT the Debian server.
# Usage: ./scripts/connect.sh andres@192.168.1.50 [remote-repo-path]
host=${1:?Indica usuario@servidor}
repo=${2:-maus-homeserver}
[[ $repo =~ ^[a-zA-Z0-9._/-]+$ && $repo != -* ]] || exit 2
exec ssh -o ExitOnForwardFailure=yes -L 127.0.0.1:8443:127.0.0.1:18799 "$host" "bash ~/$repo/scripts/tunnel.sh"
