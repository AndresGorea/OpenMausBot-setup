#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"

echo "=== 1. Python Tests (static, security, release, state, render, E2E, updates) ==="
python3 -m unittest discover -s tests -v

echo "=== 2. Real KVM/QEMU UEFI Boot and Data Disk Persistence Test ==="
bash tests/test_kvm_boot.sh

echo "=== ALL TESTS COMPLETED SUCCESSFULLY ==="
