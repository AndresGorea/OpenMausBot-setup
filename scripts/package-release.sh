#!/usr/bin/env bash
# Empaquetado limpio y reproducible de Maus Home Server para distribución.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

VERSION=${1:-v2.0.0}
[[ $VERSION =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][a-zA-Z0-9]+)?$ ]] || {
  echo "Versión inválida: $VERSION" >&2
  exit 2
}

command -v git >/dev/null 2>&1 || { echo 'Falta git' >&2; exit 1; }
command -v zip >/dev/null 2>&1 || { echo 'Falta zip' >&2; exit 1; }

# Auditar secretos/PII en el árbol antes de empaquetar.
python3 "$ROOT/tests/test_static_security.py" --audit-only

mkdir -p "$ROOT/dist"
OUT_ZIP="$ROOT/dist/maus-homeserver-${VERSION}.zip"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

# Empaquetar únicamente archivos trackeados por Git (nunca .state, caches, discos ni claves).
git archive --format=tar --prefix="maus-homeserver/" HEAD | tar -xf - -C "$TMP_DIR"
(
  cd "$TMP_DIR"
  find maus-homeserver -exec touch -d '2026-01-01T00:00:00Z' {} +
  zip -X -r -q "$OUT_ZIP" maus-homeserver
)

sha256sum "$OUT_ZIP" > "${OUT_ZIP}.sha256"
printf 'Paquete limpio generado: %s\n' "$OUT_ZIP"
cat "${OUT_ZIP}.sha256"
