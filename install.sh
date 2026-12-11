#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
[[ $EUID != 0 ]] || { echo 'Ejecuta como usuario normal con sudo, no como root.'; exit 1; }
case "${1:-}" in
  --check) exec bash scripts/preflight.sh;;
  --apply) ;;
  *) echo 'Uso: ./install.sh --check | --apply [--allow-untested-podman]'; exit 2;;
esac
shift
ALLOW=0
if [[ ${1:-} == --allow-untested-podman ]]; then ALLOW=1; shift; fi
[[ $# == 0 ]] || exit 2
bash scripts/preflight.sh
sudo -v
# Refuse existing objects. No overwriting of other virtual machines or networks.
V=(sudo virsh -c qemu:///system)
if command -v virsh >/dev/null; then
  if "${V[@]}" dominfo maus >/dev/null 2>&1 || "${V[@]}" net-info maus-isolated >/dev/null 2>&1; then echo 'Ya existe maus o maus-isolated. Usa scripts/resume.sh o consulta recuperación.'; exit 1; fi
fi
for path in /var/lib/libvirt/images/maus /etc/maus-homeserver /etc/systemd/system/maus-vm.service /usr/local/sbin/maus-vm-start; do
  if sudo test -e "$path"; then echo "Ya existe $path; no se sobrescribe."; exit 1; fi
done
sudo apt-get update
sudo apt-get install -y --no-install-recommends qemu-system-x86 qemu-utils libvirt-daemon-system libvirt-clients virtinst cloud-image-utils nftables curl ca-certificates openssh-client python3 git
# Package installation can activate libvirt's default network; recheck routes.
bash scripts/preflight.sh
sudo virt-host-validate qemu || echo 'Revisa advertencias de virt-host-validate; KVM sigue siendo obligatorio.'
sudo test -c /dev/kvm
if sudo nft list table inet maus_guard >/dev/null 2>&1; then echo 'La tabla maus_guard ya existe.'; exit 1; fi
if "${V[@]}" dominfo maus >/dev/null 2>&1 || "${V[@]}" net-info maus-isolated >/dev/null 2>&1; then echo 'Nombre de VM/red ocupado.'; exit 1; fi
umask 077
mkdir -p .state
[[ -f .state/guest_ed25519 ]] || ssh-keygen -q -t ed25519 -N '' -C maus-guest-admin -f .state/guest_ed25519
# HTTPS plus SHA512 manifest from Debian. Optional independently verified pinned hash.
BASE=https://cloud.debian.org/images/cloud/trixie/latest
IMAGE=debian-13-genericcloud-amd64.qcow2
curl --fail --location --proto '=https' --retry 3 "$BASE/$IMAGE" -o ".state/$IMAGE.part"
curl --fail --location --proto '=https' --retry 3 "$BASE/SHA512SUMS" -o .state/SHA512SUMS
python3 - "$IMAGE" <<'PY'
import hashlib,pathlib,os,sys
n=sys.argv[1]; p=pathlib.Path('.state')
entries=[x.split()[0] for x in (p/'SHA512SUMS').read_text().splitlines() if len(x.split())==2 and x.split()[1].lstrip('*').removeprefix('./')==n]
assert len(entries)==1, 'No hay checksum único de la imagen'
with (p/(n+'.part')).open('rb') as f: actual=hashlib.file_digest(f,'sha512').hexdigest()
assert actual==entries[0].lower(), 'Checksum incorrecto'
assert not os.getenv('DEBIAN_IMAGE_SHA512') or actual==os.environ['DEBIAN_IMAGE_SHA512'].lower(), 'Hash fijado incorrecto'
(p/(n+'.part')).rename(p/n)
print('SHA512:',actual)
PY
python3 - <<'PY'
import pathlib,json
p=pathlib.Path('.state'); key=(p/'guest_ed25519.pub').read_text().strip()
data={'hostname':'maus','manage_etc_hosts':True,'disable_root':True,'ssh_pwauth':False,'users':[{'name':'mausadmin','groups':['sudo'],'shell':'/bin/bash','sudo':'ALL=(ALL) NOPASSWD:ALL','lock_passwd':True,'ssh_authorized_keys':[key]}],'growpart':{'mode':'auto','devices':['/']},'resize_rootfs':True}
(p/'user-data').write_text('#cloud-config\n'+json.dumps(data,indent=2)+'\n'); (p/'meta-data').write_text('instance-id: maus-homeserver-v1\nlocal-hostname: maus\n')
PY
cloud-localds .state/seed.iso .state/user-data .state/meta-data
sudo install -d -m 0755 /var/lib/libvirt/images/maus
sudo install -m 0600 ".state/$IMAGE" /var/lib/libvirt/images/maus/system.qcow2
sudo qemu-img resize /var/lib/libvirt/images/maus/system.qcow2 50G
sudo install -m 0644 .state/seed.iso /var/lib/libvirt/images/maus/seed.iso
sudo install -d -m 0755 /etc/maus-homeserver
sudo install -m 0644 config/maus-guard.nft /etc/maus-homeserver/maus-guard.nft
sudo install -m 0755 scripts/vm-start /usr/local/sbin/maus-vm-start
sudo install -m 0644 config/maus-vm.service /etc/systemd/system/maus-vm.service
sudo nft -c -f /etc/maus-homeserver/maus-guard.nft
sudo nft -f /etc/maus-homeserver/maus-guard.nft
"${V[@]}" net-define config/network.xml
"${V[@]}" net-start maus-isolated
# No bridge to LAN, graphics listener, USB or host directory.
sudo virt-install --connect qemu:///system --name maus --virt-type kvm --memory 3584 --vcpus 2 --cpu host-model --osinfo debian12 --import --disk path=/var/lib/libvirt/images/maus/system.qcow2,format=qcow2,bus=virtio --disk path=/var/lib/libvirt/images/maus/seed.iso,device=cdrom,readonly=on --network network=maus-isolated,model=virtio,mac=52:54:00:ab:47:10 --graphics none --noautoconsole
sudo systemctl daemon-reload
sudo systemctl enable --now maus-vm.service
# Remove staging copy; preserve audit metadata and key.
rm -f ".state/$IMAGE" .state/seed.iso
if [[ $ALLOW == 1 ]]; then exec bash scripts/resume.sh --allow-untested-podman; else exec bash scripts/resume.sh; fi
