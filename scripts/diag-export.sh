#!/usr/bin/env bash
# Exporta un paquete diagnóstico sanitizado (.tar.gz con modo 0600) sin secretos,
# IPs, correos, nombres *.ts.net ni contenido de conversaciones de OpenMausBot.
# Uso: mausctl diag-export [ruta-salida.tar.gz]
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=ssh-common.sh
source "$SCRIPT_DIR/ssh-common.sh"

OUT_FILE=${1:-/tmp/maus-diag-$(date -u +%Y%m%dT%H%M%SZ).tar.gz}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Redacta secretos (maus_redact) además de correos, IPs IPv4 y nombres MagicDNS *.ts.net.
redact_stream() {
  maus_redact | sed -E \
    -e 's/([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})/[EMAIL_REDACTADO]/g' \
    -e 's/([a-zA-Z0-9-]+\.)+ts\.net/[TAILNET_REDACTADO]/g' \
    -e 's/([0-9]{1,3}\.){3}[0-9]{1,3}/[IP_REDACTADA]/g'
}

bash "$SCRIPT_DIR/doctor.sh" 2>&1 | redact_stream > "$WORK/doctor.txt" || true
if [[ -f $MAUS_CONF_FILE ]]; then
  redact_stream < "$MAUS_CONF_FILE" > "$WORK/config.redacted.conf"
fi
if [[ -f $MAUS_MANIFEST_FILE ]]; then
  cp "$MAUS_MANIFEST_FILE" "$WORK/manifest.json"
fi
if maus_as_root test -f "${MAUS_LOG_DIR}/vm-console.log"; then
  maus_as_root tail -n 200 "${MAUS_LOG_DIR}/vm-console.log" | redact_stream > "$WORK/vm-console.tail.log"
fi
if [[ -f "${MAUS_LOG_DIR}/maus-homeserver.log" ]]; then
  tail -n 200 "${MAUS_LOG_DIR}/maus-homeserver.log" | redact_stream > "$WORK/host-installer.tail.log"
fi
if "${SSH[@]}" -o BatchMode=yes "$GUEST" true 2>/dev/null; then
  "${SSH[@]}" "$GUEST" 'sudo journalctl -u caddy -u maus-update -n 100 --no-pager' 2>&1 | redact_stream > "$WORK/guest-services.log" || true
fi

tar -czf "$OUT_FILE" -C "$WORK" .
chmod 0600 "$OUT_FILE"
printf 'Diagnóstico sanitizado exportado en: %s\n' "$OUT_FILE"
