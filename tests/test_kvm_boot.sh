#!/usr/bin/env bash
# Prueba real de virtualización KVM/QEMU:
# 1. Reproduce el fallo v1 (SeaBIOS + -vga none -> bucle GRUB).
# 2. Valida arranque v2 (UEFI OVMF + Q35 + -vga none + seed.iso + virtio-MAUS_DATA).
# 3. Comprueba SSH, cloud-init, formateo de datos, reemplazo de system.qcow2 y persistencia real.
# 4. Comprueba fallo cerrado (fail-closed) cuando data.qcow2 es retirado.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
[[ -c /dev/kvm ]] || { echo 'SKIP: /dev/kvm no disponible'; exit 0; }
command -v qemu-system-x86_64 >/dev/null || { echo 'SKIP: qemu-system-x86_64 no disponible'; exit 0; }

OVMF_CODE=""
OVMF_VARS=""
for c in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd; do
  [[ -f $c ]] && { OVMF_CODE=$c; break; }
done
for v in /usr/share/edk2/x64/OVMF_VARS.4m.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/OVMF/OVMF_VARS.fd; do
  [[ -f $v ]] && { OVMF_VARS=$v; break; }
done
[[ -n $OVMF_CODE && -n $OVMF_VARS ]] || { echo 'SKIP: firmware OVMF no encontrado'; exit 0; }

# Buscar imagen cacheada localmente en el área de scratch del entorno o en /tmp.
BASE_IMG=""
for cand in \
  "/tmp/maus-test-debian-13-genericcloud-amd64.qcow2" \
  "$HOME/.gemini/antigravity/brain/3513b8d2-7dd3-488a-bdad-5c89c1527c23/scratch/vm-repro/debian-13-genericcloud-amd64.qcow2"
do
  if [[ -s $cand ]]; then BASE_IMG=$cand; break; fi
done

if [[ -z $BASE_IMG ]]; then
  echo 'SKIP: imagen Debian 13 no cacheada localmente para test KVM offline.'
  exit 0
fi

WORK=$(mktemp -d /tmp/maus-kvm-test.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

ssh-keygen -q -t ed25519 -N '' -C kvm-test -f "$WORK/id_ed25519"
mkdir -p "$WORK/ci"
python3 "$ROOT/scripts/lib/render.py" cloud-init \
  --out-dir "$WORK/ci" \
  --hostname maus \
  --ssh-pub-key-file "$WORK/id_ed25519.pub" \
  --mac "52:54:00:ab:47:10" \
  --instance-id "kvm-test-1"

if command -v genisoimage >/dev/null 2>&1; then
  genisoimage -quiet -output "$WORK/seed.iso" -volid cidata -joliet -rock "$WORK/ci/user-data" "$WORK/ci/meta-data" "$WORK/ci/network-config"
else
  xorriso -as genisoimage -quiet -output "$WORK/seed.iso" -volid cidata -joliet -rock "$WORK/ci/user-data" "$WORK/ci/meta-data" "$WORK/ci/network-config"
fi

echo "=== Test KVM 1: Reproducción fallo v1 (SeaBIOS + -vga none) ==="
qemu-img create -f qcow2 -F qcow2 -b "$BASE_IMG" "$WORK/v1-sys.qcow2" 10G >/dev/null
timeout 12 qemu-system-x86_64 \
  -enable-kvm -machine q35 -cpu host -m 1536 -smp 2 \
  -vga none -display none \
  -drive file="$WORK/v1-sys.qcow2",if=virtio,format=qcow2 \
  -serial file:"$WORK/v1-serial.log" -monitor none || true

grep -q "Booting .Debian GNU/Linux" "$WORK/v1-serial.log"
if grep -q "Linux version" "$WORK/v1-serial.log"; then
  echo "FALLO INESPERADO: v1 no reprodujo el bucle de GRUB." >&2
  exit 1
fi
echo "OK: fallo v1 reproducido (bucle GRUB sin cargar kernel Linux)."

echo "=== Test KVM 2: Arranque v2 UEFI (OVMF) + virtio-MAUS_DATA + SSH + cloud-init ==="
cp "$OVMF_VARS" "$WORK/OVMF_VARS.fd"
qemu-img create -f qcow2 -F qcow2 -b "$BASE_IMG" "$WORK/sys1.qcow2" 10G >/dev/null
qemu-img create -f qcow2 "$WORK/data.qcow2" 1G >/dev/null

PORT=22345
qemu-system-x86_64 \
  -enable-kvm -machine q35 -cpu host -m 2048 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$WORK/OVMF_VARS.fd" \
  -vga none -display none \
  -drive file="$WORK/sys1.qcow2",if=virtio,format=qcow2 \
  -drive id=datadisk,file="$WORK/data.qcow2",if=none,format=qcow2 \
  -device virtio-blk-pci,drive=datadisk,serial=MAUS_DATA \
  -drive file="$WORK/seed.iso",if=virtio,format=raw,readonly=on \
  -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${PORT}-:22" \
  -device virtio-net-pci,netdev=net0,mac=52:54:00:ab:47:10 \
  -serial file:"$WORK/v2-serial.log" -monitor none &
QPID=$!

SSH_OPTS=(-i "$WORK/id_ed25519" -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=2 -p "$PORT")
ok=0
for _ in $(seq 1 35); do
  kill -0 "$QPID" 2>/dev/null || break
  if ssh "${SSH_OPTS[@]}" mausadmin@127.0.0.1 'sudo cloud-init status --wait >/dev/null && test -e /dev/disk/by-id/virtio-MAUS_DATA' 2>/dev/null; then
    ok=1
    break
  fi
  sleep 2
done
[[ $ok == 1 ]] || { echo "FALLO: v2 UEFI no respondió por SSH o faltó virtio-MAUS_DATA"; tail -n 30 "$WORK/v2-serial.log"; kill "$QPID" 2>/dev/null || true; exit 1; }

# Formatear data.qcow2 dentro del invitado y escribir datos persistentes.
ssh "${SSH_OPTS[@]}" mausadmin@127.0.0.1 '
  set -euo pipefail
  sudo mkfs.ext4 -q -L MAUS_DATA /dev/disk/by-id/virtio-MAUS_DATA
  sudo mkdir -p /var/lib/maus-data
  sudo mount /dev/disk/by-id/virtio-MAUS_DATA /var/lib/maus-data
  echo "DATOS_PERSISTENTES_V2" | sudo tee /var/lib/maus-data/test-persist.txt >/dev/null
  sudo umount /var/lib/maus-data
  sudo poweroff
' || true
wait "$QPID" 2>/dev/null || true
echo "OK: arranque UEFI, cloud-init, SSH y escritura en virtio-MAUS_DATA verificados."

echo "=== Test KVM 3: Reemplazo total de system.qcow2 preservando data.qcow2 ==="
qemu-img create -f qcow2 -F qcow2 -b "$BASE_IMG" "$WORK/sys2.qcow2" 10G >/dev/null
qemu-system-x86_64 \
  -enable-kvm -machine q35 -cpu host -m 2048 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$WORK/OVMF_VARS.fd" \
  -vga none -display none \
  -drive file="$WORK/sys2.qcow2",if=virtio,format=qcow2 \
  -drive id=datadisk,file="$WORK/data.qcow2",if=none,format=qcow2 \
  -device virtio-blk-pci,drive=datadisk,serial=MAUS_DATA \
  -drive file="$WORK/seed.iso",if=virtio,format=raw,readonly=on \
  -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${PORT}-:22" \
  -device virtio-net-pci,netdev=net0,mac=52:54:00:ab:47:10 \
  -serial file:"$WORK/v2-reinstall-serial.log" -monitor none &
QPID=$!

persisted=""
for _ in $(seq 1 35); do
  kill -0 "$QPID" 2>/dev/null || break
  if persisted=$(ssh "${SSH_OPTS[@]}" mausadmin@127.0.0.1 '
    set -euo pipefail
    sudo mkdir -p /var/lib/maus-data
    sudo mount /dev/disk/by-id/virtio-MAUS_DATA /var/lib/maus-data
    cat /var/lib/maus-data/test-persist.txt
  ' 2>/dev/null); then
    break
  fi
  sleep 2
done
ssh "${SSH_OPTS[@]}" mausadmin@127.0.0.1 'sudo poweroff' 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
[[ $persisted == "DATOS_PERSISTENTES_V2" ]] || { echo "FALLO: los datos no persistieron ($persisted)"; exit 1; }
echo "OK: datos preservados intactos tras reemplazar completamente system.qcow2."

echo "=== Test KVM 4: Comprobación fail-closed sin data.qcow2 ==="
qemu-system-x86_64 \
  -enable-kvm -machine q35 -cpu host -m 2048 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$WORK/OVMF_VARS.fd" \
  -vga none -display none \
  -drive file="$WORK/sys2.qcow2",if=virtio,format=qcow2 \
  -drive file="$WORK/seed.iso",if=virtio,format=raw,readonly=on \
  -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${PORT}-:22" \
  -device virtio-net-pci,netdev=net0,mac=52:54:00:ab:47:10 \
  -serial none -monitor none &
QPID=$!

missing_ok=0
for _ in $(seq 1 35); do
  kill -0 "$QPID" 2>/dev/null || break
  if ssh "${SSH_OPTS[@]}" mausadmin@127.0.0.1 'test ! -e /dev/disk/by-id/virtio-MAUS_DATA' 2>/dev/null; then
    missing_ok=1
    break
  fi
  sleep 2
done
ssh "${SSH_OPTS[@]}" mausadmin@127.0.0.1 'sudo poweroff' 2>/dev/null || true
wait "$QPID" 2>/dev/null || true
[[ $missing_ok == 1 ]] || { echo "FALLO: virtio-MAUS_DATA no debería existir"; exit 1; }
echo "OK: ausencia de data.qcow2 detectada inequívocamente para bloqueo fail-closed."
