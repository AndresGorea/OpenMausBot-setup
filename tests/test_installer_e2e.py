import hashlib
import json
import os
import pathlib
import stat
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def make_exec(path: pathlib.Path, body: str) -> None:
    path.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + body, encoding="utf-8")
    path.chmod(0o755)


class InstallerE2ETests(unittest.TestCase):
    def _setup_sandbox(self, tmp: str):
        base = pathlib.Path(tmp)
        prefix = base / "rootfs"
        mock_bin = base / "mockbin"
        mock_bin.mkdir(parents=True)
        (prefix / "var/lib").mkdir(parents=True)

        os_rel = base / "os-release"
        os_rel.write_text('ID=debian\nPRETTY_NAME="Debian GNU/Linux 13 (trixie)"\n', encoding="utf-8")
        meminfo = base / "meminfo"
        meminfo.write_text("MemTotal:        8000000 kB\nMemAvailable:    6500000 kB\n", encoding="utf-8")
        kvm = base / "kvm"
        kvm.write_text("mock", encoding="utf-8")

        # Crear imagen fake + SHA512SUMS para curl mock.
        fake_img_src = base / "fake-debian.qcow2"
        fake_img_src.write_bytes(b"QCOW2_FAKE_IMAGE_CONTENT_FOR_E2E")
        sha = hashlib.sha512(fake_img_src.read_bytes()).hexdigest()
        fake_sums = base / "SHA512SUMS"
        fake_sums.write_text(f"{sha}  debian-13-genericcloud-amd64-20261209-2687.qcow2\n", encoding="utf-8")

        conf = base / "test.conf"
        conf.write_text(
            f"DEBIAN_IMAGE_SHA512={sha}\n"
            f"MIN_HOST_AVAIL_MEM_MIB=4096\n"
            f"MIN_HOST_FREE_DISK_GB=1\n"
            f"VM_SYSTEM_DISK_GB=15\n"
            f"VM_DATA_DISK_GB=10\n",
            encoding="utf-8",
        )

        # Mocks aislados
        make_exec(mock_bin / "nproc", "echo 4\n")
        make_exec(mock_bin / "sudo", '"$@"\n')
        make_exec(mock_bin / "df", "echo 'Filesystem 1M-blocks Used Available Use% Mounted on'; echo '/dev/nvme0 200000 10000 190000 5% /var/lib'\n")
        make_exec(mock_bin / "lscpu", "echo 'CPU(s): 4'\n")
        make_exec(mock_bin / "ip", 'if [[ ${1:-} == -j ]]; then echo \'[{"dst":"192.0.2.0/24","dev":"wlan0"}]\'; else echo "default via 192.0.2.1 dev wlan0"; fi\n')
        make_exec(mock_bin / "dpkg-query", "if [[ ${*: -1} == curl || ${*: -1} == python3 ]]; then echo 'install ok installed'; exit 0; fi; exit 1\n")
        make_exec(mock_bin / "apt-get", 'echo "MOCK_APT:$*" >> "'"$MOCK_LOG"'"\n'.replace("$MOCK_LOG", str(base / "mock.log")))
        make_exec(mock_bin / "apt-cache", "exit 0\n")
        make_exec(
            mock_bin / "curl",
            f'out=""; prev=""; for a in "$@"; do if [[ $prev == -o ]]; then out=$a; fi; prev=$a; done; '
            f'if [[ $* == *SHA512SUMS* ]]; then cp "{fake_sums}" "$out"; else cp "{fake_img_src}" "$out"; fi\n',
        )
        make_exec(
            mock_bin / "qemu-img",
            'if [[ $1 == create ]]; then printf "DATA_QCOW2_CREATED" > "$4"; fi; '
            f'echo "MOCK_QEMU_IMG:$*" >> "{base}/mock.log"\n',
        )
        make_exec(mock_bin / "genisoimage", 'out=""; prev=""; for a in "$@"; do if [[ $prev == -o || $prev == -output ]]; then out=$a; fi; prev=$a; done; echo "ISO" > "$out"\n')
        make_exec(mock_bin / "nft", f'echo "MOCK_NFT:$*" >> "{base}/mock.log"\n')
        make_exec(mock_bin / "systemctl", f'echo "MOCK_SYSCTL:$*" >> "{base}/mock.log"\n')
        make_exec(mock_bin / "restic", f'echo "MOCK_RESTIC:$*" >> "{base}/mock.log"\n')
        make_exec(
            mock_bin / "virsh",
            f'state_dir="{base}/virsh-state"; mkdir -p "$state_dir"; '
            'while [[ ${1:-} == -c ]]; do shift 2; done; '
            'case "${1:-}" in '
            'dominfo) [[ -f "$state_dir/vm-$2" ]] || exit 1 ;; '
            'domstate) [[ -f "$state_dir/vm-$2" ]] && echo running || echo missing ;; '
            'net-info) [[ -f "$state_dir/net-$2" ]] || exit 1 ;; '
            'net-define) touch "$state_dir/net-maus-isolated" ;; '
            'net-start|net-list) touch "$state_dir/net-maus-isolated"; echo maus-isolated ;; '
            'net-dhcp-leases) echo "192.168.247.10" ;; '
            'destroy|shutdown) rm -f "$state_dir/vm-$2" ;; '
            'undefine) rm -f "$state_dir/vm-$2" ;; '
            'net-destroy|net-undefine) rm -f "$state_dir/net-$2" ;; '
            'esac\n',
        )
        make_exec(
            mock_bin / "virt-install",
            f'mkdir -p "{base}/virsh-state"; touch "{base}/virsh-state/vm-maus"; '
            f'echo "MOCK_VIRT_INSTALL:$*" >> "{base}/mock.log"\n',
        )
        make_exec(
            mock_bin / "ssh",
            f'echo "MOCK_SSH:$*" >> "{base}/mock.log"\n'
            r'if [[ $* == *"id -u"* ]]; then echo 1001; fi' + "\n",
        )

        env = os.environ.copy()
        env.update(
            {
                "PATH": f"{mock_bin}:{env['PATH']}",
                "MAUS_ROOT_PREFIX": str(prefix),
                "MAUS_OS_RELEASE_FILE": str(os_rel),
                "MAUS_PROC_MEMINFO": str(meminfo),
                "MAUS_KVM_DEVICE": str(kvm),
                "MAUS_DISK_CHECK_DIR": str(prefix / "var/lib"),
            }
        )
        # Simular /dev/kvm como dispositivo de caracteres usando un wrapper test? Wait: `test -c` exige char device real!
        # Si /dev/kvm real existe en este host usamos /dev/kvm; si no (p.ej. GitHub Actions runner), lo saltamos limpiamente.
        if pathlib.Path("/dev/kvm").exists():
            env["MAUS_KVM_DEVICE"] = "/dev/kvm"
        return base, prefix, conf, env

    def test_plan_apply_idempotent_and_uninstall_keep_and_purge(self):
        if not pathlib.Path("/dev/kvm").exists():
            self.skipTest("/dev/kvm no disponible para test -c en preflight")
        with tempfile.TemporaryDirectory() as tmp:
            base, prefix, conf, env = self._setup_sandbox(tmp)

            # 1. --plan no muta el sistema
            plan_res = subprocess.run(
                [str(ROOT / "install.sh"), "--plan", "--config", str(conf)],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(plan_res.returncode, 0, plan_res.stderr)
            self.assertFalse((prefix / "etc/maus-homeserver/manifest.json").exists())

            # 2. --apply completo en sandbox
            apply_res = subprocess.run(
                [str(ROOT / "install.sh"), "--apply", "--non-interactive", "--config", str(conf)],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(apply_res.returncode, 0, apply_res.stdout + "\n" + apply_res.stderr)
            data_disk = prefix / "var/lib/libvirt/images/maus/data.qcow2"
            self.assertTrue(data_disk.exists())
            # Escribir marcador en data.qcow2 para comprobar preservación en reejecución y --keep-data.
            data_disk.write_bytes(b"SENTINEL_PERSONAL_DATA")

            virt_log = (base / "mock.log").read_text(encoding="utf-8")
            self.assertIn("--boot uefi", virt_log)
            self.assertIn("serial=MAUS_DATA", virt_log)
            self.assertNotIn("flush ruleset", virt_log)

            # 3. Reejecución idempotente: no debe recrear data.qcow2
            re_res = subprocess.run(
                [str(ROOT / "install.sh"), "--apply", "--non-interactive", "--config", str(conf)],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(re_res.returncode, 0, re_res.stderr)
            self.assertEqual(data_disk.read_bytes(), b"SENTINEL_PERSONAL_DATA")

            # 4. Uninstall --keep-data conserva data.qcow2
            un_keep = subprocess.run(
                [str(ROOT / "uninstall.sh"), "--keep-data", "--yes"],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(un_keep.returncode, 0, un_keep.stderr)
            self.assertTrue(data_disk.exists())
            self.assertFalse((prefix / "var/lib/libvirt/images/maus/system.qcow2").exists())

            # 5. Reinstalar tras desinstalar preserva data.qcow2 intacto
            reinstall = subprocess.run(
                [str(ROOT / "install.sh"), "--apply", "--non-interactive", "--config", str(conf)],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(reinstall.returncode, 0, reinstall.stderr)
            self.assertEqual(data_disk.read_bytes(), b"SENTINEL_PERSONAL_DATA")

            # 6. --purge-data sin --confirm-purge debe fallar en modo no interactivo
            purge_fail = subprocess.run(
                [str(ROOT / "uninstall.sh"), "--purge-data"],
                env=env,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(purge_fail.returncode, 0)
            self.assertTrue(data_disk.exists())

            # 7. --purge-data --confirm-purge elimina todo limpiamente e idempotente al repetir
            purge_ok = subprocess.run(
                [str(ROOT / "uninstall.sh"), "--purge-data", "--confirm-purge"],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(purge_ok.returncode, 0, purge_ok.stderr)
            self.assertFalse(data_disk.exists())
            purge_again = subprocess.run(
                [str(ROOT / "uninstall.sh"), "--purge-data", "--confirm-purge"],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(purge_again.returncode, 0, purge_again.stderr)

    def test_preflight_failures_self_reuse_resume_and_remove_packages(self):
        if not pathlib.Path("/dev/kvm").exists():
            self.skipTest("/dev/kvm no disponible para test -c en preflight")
        with tempfile.TemporaryDirectory() as tmp:
            base, prefix, conf, env = self._setup_sandbox(tmp)

            # (a) Baja RAM -> fallo en preflight
            (base / "meminfo").write_text("MemTotal: 4000000 kB\nMemAvailable: 2048000 kB\n", encoding="utf-8")
            low_ram = subprocess.run([str(ROOT / "install.sh"), "--check", "--config", str(conf)], env=env, capture_output=True, text=True)
            self.assertNotEqual(low_ram.returncode, 0)
            (base / "meminfo").write_text("MemTotal: 8000000 kB\nMemAvailable: 6500000 kB\n", encoding="utf-8")

            # (b) Poco disco -> fallo en preflight
            make_exec(base / "mockbin/df", "echo 'Filesystem 1M-blocks Used Available'; echo '/dev/nvme0 50000 45000 5000'\n")
            low_disk = subprocess.run([str(ROOT / "install.sh"), "--check", "--config", str(conf)], env=env, capture_output=True, text=True)
            self.assertNotEqual(low_disk.returncode, 0)
            make_exec(base / "mockbin/df", "echo 'Filesystem 1M-blocks Used Available'; echo '/dev/nvme0 200000 10000 190000'\n")

            # (c) Ruta externa en conflicto con 192.168.247.0/24 -> fallo
            make_exec(base / "mockbin/ip", 'if [[ ${1:-} == -j ]]; then echo \'[{"dst":"192.168.247.0/24","dev":"tun9"}]\'; else echo "default"; fi\n')
            bad_route = subprocess.run([str(ROOT / "install.sh"), "--check", "--config", str(conf)], env=env, capture_output=True, text=True)
            self.assertNotEqual(bad_route.returncode, 0)

            # (d) Ruta propia virbr-maus declarada en manifest.json -> OK (reutilizable)
            (prefix / "etc/maus-homeserver").mkdir(parents=True, exist_ok=True)
            (prefix / "etc/maus-homeserver/manifest.json").write_text(
                json.dumps({"vm_bridge": "virbr-maus", "vm_net_name": "maus-isolated", "vm_name": "maus"}),
                encoding="utf-8",
            )
            make_exec(base / "mockbin/ip", 'if [[ ${1:-} == -j ]]; then echo \'[{"dst":"192.168.247.0/24","dev":"virbr-maus"}]\'; else echo "default"; fi\n')
            own_route = subprocess.run([str(ROOT / "install.sh"), "--check", "--config", str(conf)], env=env, capture_output=True, text=True)
            self.assertEqual(own_route.returncode, 0, own_route.stdout + own_route.stderr)
            self.assertIn("subred propia reutilizable", own_route.stdout)

            # (e) Reanudación desde estado parcial tras interrupción + preservación de data.qcow2
            (prefix / "etc/maus-homeserver/manifest.json").unlink()
            make_exec(base / "mockbin/ip", 'if [[ ${1:-} == -j ]]; then echo \'[{"dst":"192.0.2.0/24","dev":"wlan0"}]\'; else echo "default"; fi\n')
            data_disk = prefix / "var/lib/libvirt/images/maus/data.qcow2"
            data_disk.parent.mkdir(parents=True, exist_ok=True)
            data_disk.write_bytes(b"RESUME_SENTINEL")
            (prefix / "var/lib/libvirt/images/maus/system.qcow2").write_bytes(b"SYS")
            (prefix / "var/lib/maus-homeserver").mkdir(parents=True, exist_ok=True)
            (prefix / "var/lib/maus-homeserver/state.json").write_text(
                json.dumps({"schema_version": 2, "completed_phases": ["preflight", "packages", "ssh_key", "image", "disks"], "current_phase": "seed"}),
                encoding="utf-8",
            )
            # Crear clave y cached image mínimos para fases ya marcadas como completadas
            (prefix / "var/lib/maus-homeserver/ssh").mkdir(parents=True, exist_ok=True)
            (prefix / "var/lib/maus-homeserver/ssh/guest_ed25519").write_text("k", encoding="utf-8")
            (prefix / "var/lib/maus-homeserver/ssh/guest_ed25519.pub").write_text("ssh-ed25519 AAAA test\n", encoding="utf-8")
            (prefix / "var/cache/maus-homeserver").mkdir(parents=True, exist_ok=True)
            (prefix / "var/cache/maus-homeserver/debian-13-genericcloud-amd64-20261209-2687.qcow2").write_bytes(b"IMG")

            res = subprocess.run([str(ROOT / "install.sh"), "--apply", "--non-interactive", "--config", str(conf)], env=env, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertEqual(data_disk.read_bytes(), b"RESUME_SENTINEL")

            # (f) --remove-packages solo retira paquetes nuevos sin tocar curl/python3
            subprocess.run(
                [
                    "python3",
                    str(ROOT / "scripts/lib/state.py"),
                    "manifest-update",
                    "--file",
                    str(prefix / "etc/maus-homeserver/manifest.json"),
                    "--add-unique",
                    "installed_packages=ovmf",
                    "--add-unique",
                    "installed_packages=restic",
                    "--add-unique",
                    "installed_packages=curl",
                ],
                check=True,
            )
            un_pkg = subprocess.run(
                [str(ROOT / "uninstall.sh"), "--keep-data", "--remove-packages", "--yes"],
                env=env,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
            )
            self.assertEqual(un_pkg.returncode, 0, un_pkg.stderr)
            apt_log = (base / "mock.log").read_text(encoding="utf-8")
            self.assertIn("MOCK_APT:remove -y", apt_log)
            remove_lines = [l for l in apt_log.splitlines() if l.startswith("MOCK_APT:remove -y")]
            self.assertTrue(remove_lines)
            self.assertNotIn("curl", remove_lines[-1])
            self.assertNotIn("python3", remove_lines[-1])


if __name__ == "__main__":
    unittest.main()
