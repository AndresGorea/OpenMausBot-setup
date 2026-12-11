#!/usr/bin/env bash
set -euo pipefail
fail=0
check(){ if "$@"; then printf 'OK: %s\n' "$*"; else printf 'FALLO: %s\n' "$*" >&2; fail=1; fi; }
. /etc/os-release
printf 'Sistema: %s\n' "$PRETTY_NAME"
check test "$ID" = debian
check test "$(uname -m)" = x86_64
check test -c /dev/kvm
check test "$(nproc)" -ge 2
check test "$(awk '/MemAvailable:/{print int($2/1024)}' /proc/meminfo)" -ge 4096
# Worst case disk: guest may grow to 50 GiB. Keep another 10 GiB for host.
check test "$(df -Pm /var/lib | awk 'END{print $4}')" -ge 61440
check command -v sudo
printf '\nCPU y RAM:\n'; lscpu | grep -E 'Model name|Virtualization|CPU\(s\)' || true; free -h
printf '\nDiscos:\n'; df -h /var/lib
printf '\nRutas IPv4:\n'; ip -4 route
# Refuse overlaps with non-default host routes (including VPN routes).
if ! ip -j -4 route show table all | python3 -c 'import json,sys,ipaddress as i; n=i.ip_network("192.168.247.0/24"); a=[r["dst"] for r in json.load(sys.stdin) if r.get("dst") not in (None,"default") and i.ip_network(r["dst"],strict=False).overlaps(n)]; print("Rutas en conflicto:",a) if a else None; sys.exit(bool(a))'; then fail=1; fi
printf '\nNo se han cambiado paquetes ni configuraciones.\n'
exit "$fail"
