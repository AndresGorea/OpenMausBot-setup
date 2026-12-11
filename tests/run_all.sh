#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

echo "=== 1. Pruebas Python (estáticas, seguridad, release, estado, render, E2E, updates) ==="
python3 -m unittest discover -s tests -v

echo "=== 2. Prueba real KVM/QEMU UEFI y persistencia de disco de datos ==="
bash tests/test_kvm_boot.sh

echo "=== TODAS LAS PRUEBAS COMPLETADAS CON ÉXITO ==="
