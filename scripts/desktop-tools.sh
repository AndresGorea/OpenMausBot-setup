#!/usr/bin/env bash
# Run INSIDE the private desktop terminal as cua, not on VM host or physical host.
set -euo pipefail
[[ $(id -un) == cua && -d /home/cua/workspace ]] || { echo 'Ejecutar solo en el escritorio privado cua.'; exit 1; }
sudo apt-get update
sudo apt-get install -y --no-install-recommends thunar mousepad libreoffice-writer libreoffice-calc libreoffice-impress evince ristretto ffmpeg imagemagick poppler-utils tesseract-ocr tesseract-ocr-spa python3 python3-venv git curl wget jq sqlite3 htop zip unzip p7zip-full
# Reuse managed browser; don't install a second browser by default.
for browser in chromium google-chrome google-chrome-stable; do command -v "$browser" && break; done || echo 'Comprueba navegador integrado de la imagen; no se ha instalado otro.'
