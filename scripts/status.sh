#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/ssh-common.sh"
free -h
sudo virsh -c qemu:///system dominfo maus
sudo nft list table inet maus_guard
"${SSH[@]}" "$GUEST" 'free -h; df -h /; sudo runuser -u omb -- env XDG_RUNTIME_DIR=/run/user/$(id -u omb) podman ps; sudo runuser -u omb -- env XDG_RUNTIME_DIR=/run/user/$(id -u omb) podman stats --no-stream; curl -fsS http://127.0.0.1:8799/api/health'
