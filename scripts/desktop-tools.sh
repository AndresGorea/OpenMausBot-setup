#!/usr/bin/env bash
# Ejecutar DENTRO del contenedor de escritorio privado como usuario cua.
set -euo pipefail

[[ $(id -un) == cua && -d /home/cua/workspace ]] || {
  echo 'Ejecutar únicamente dentro del escritorio privado como usuario cua.' >&2
  exit 1
}

PROFILE=${1:-${DESKTOP_PROFILE:-recommended}}
PKGS_BASIC=(thunar mousepad git curl wget jq sqlite3 zip unzip p7zip-full htop)
PKGS_OFFICE=(libreoffice-writer libreoffice-calc libreoffice-impress evince ristretto poppler-utils)
PKGS_DEV=(python3 python3-venv python3-pip build-essential ripgrep)
PKGS_MULTIMEDIA=(ffmpeg imagemagick tesseract-ocr tesseract-ocr-spa tesseract-ocr-eng)

SELECTED=()
case "$PROFILE" in
  basic) SELECTED=("${PKGS_BASIC[@]}") ;;
  office) SELECTED=("${PKGS_BASIC[@]}" "${PKGS_OFFICE[@]}") ;;
  dev) SELECTED=("${PKGS_BASIC[@]}" "${PKGS_DEV[@]}") ;;
  multimedia) SELECTED=("${PKGS_BASIC[@]}" "${PKGS_MULTIMEDIA[@]}") ;;
  recommended) SELECTED=("${PKGS_BASIC[@]}" "${PKGS_OFFICE[@]}" "${PKGS_MULTIMEDIA[@]}") ;;
  *)
    echo "Perfil inválido: $PROFILE (usa basic|office|dev|multimedia|recommended)" >&2
    exit 2
    ;;
esac

missing=()
for pkg in "${SELECTED[@]}"; do
  if ! dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed'; then
    missing+=("$pkg")
  fi
done

if (( ${#missing[@]} > 0 )); then
  sudo apt-get update
  sudo apt-get install -y --no-install-recommends "${missing[@]}"
else
  echo "Todas las herramientas del perfil '$PROFILE' ya están instaladas."
fi

# Reutilizar navegador oficial sin duplicarlo innecesariamente.
for browser in chromium google-chrome google-chrome-stable firefox; do
  if command -v "$browser" >/dev/null 2>&1; then
    echo "Navegador disponible: $browser"
    break
  fi
done

# Persistir perfil y ayudante de reaplicación en el workspace durable.
printf '%s\n' "$PROFILE" > /home/cua/workspace/.maus-desktop-profile
mkdir -p /home/cua/workspace/bin
cat > /home/cua/workspace/bin/reapply-desktop-tools.sh <<'REAPPLY'
#!/usr/bin/env bash
set -euo pipefail
profile=$(cat /home/cua/workspace/.maus-desktop-profile 2>/dev/null || echo recommended)
echo "Para reinstalar el perfil '$profile' tras recrear el escritorio, ejecuta desde el anfitrión:"
echo "  mausctl desktop-tools <NOMBRE_CONTENEDOR> $profile"
REAPPLY
chmod 0755 /home/cua/workspace/bin/reapply-desktop-tools.sh
