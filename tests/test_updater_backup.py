import json
import os
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def make_exec(path: pathlib.Path, body: str) -> None:
    path.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + body, encoding="utf-8")
    path.chmod(0o755)


class UpdaterAndBackupTests(unittest.TestCase):
    def test_updater_rollback_active_desktop_and_root_guard(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = pathlib.Path(tmp)
            mock_bin = base / "bin"
            mock_bin.mkdir()
            data_root = base / "data-root"
            app_data = data_root / "openmausbot"
            app_data.mkdir(parents=True)
            (app_data / "chat.txt").write_text("original-conversation", encoding="utf-8")
            (data_root / ".maus-data-mounted").write_text("", encoding="utf-8")

            old_digest = "ghcr.io/milind-soni/openmausbot@sha256:" + ("a" * 64)
            new_digest = "ghcr.io/milind-soni/openmausbot@sha256:" + ("b" * 64)
            root_digest = "ghcr.io/milind-soni/openmausbot@sha256:" + ("c" * 64)

            env_file = data_root / ".env"
            env_file.write_text(f"OMB_IMAGE={old_digest}\n", encoding="utf-8")
            unit_file = base / "openmausbot.container"
            unit_file.write_text(f"[Container]\nImage={old_digest}\n", encoding="utf-8")
            conf_file = base / "maus.conf"
            conf_file.write_text("OMB_IMAGE_REPO=ghcr.io/milind-soni/openmausbot\nUPDATE_COOLDOWN_HOURS=48\n", encoding="utf-8")

            mode_file = base / "test-mode"
            mode_file.write_text("healthy", encoding="utf-8")
            rel_json = base / "releases.json"
            rel_json.write_text(
                json.dumps([{"tag_name": "v0.1.202", "published_at": "2020-01-01T00:00:00Z", "draft": False, "prerelease": False}]),
                encoding="utf-8",
            )

            # Mocks para usuario omb (usamos id wrapper para evitar exigir usuario real omb)
            make_exec(mock_bin / "id", 'if [[ ${1:-} == -un ]]; then echo omb; else /usr/bin/id "$@"; fi\n')
            make_exec(mock_bin / "pgrep", "exit 1\n")
            make_exec(mock_bin / "df", "echo 'Filesystem 1M-blocks Used Available Use% Mounted on'; echo '/dev/vda 50000 1000 49000 2% /var/lib/maus-data'\n")
            make_exec(
                mock_bin / "curl",
                f'if [[ $* == *releases* ]]; then cat "{rel_json}"; '
                'elif [[ $* == */api/health* ]]; then '
                f'm=$(cat "{mode_file}"); img=$(sed -n "s/^OMB_IMAGE=//p" "{env_file}"); '
                'if [[ $m == fail_new && $img == *bbbb* ]]; then exit 1; fi; '
                'echo "{\\"ok\\":true,\\"name\\":\\"openmausbot\\"}"; '
                'fi\n',
            )
            make_exec(mock_bin / "systemctl", "exit 0\n")
            make_exec(
                mock_bin / "podman",
                f'm=$(cat "{mode_file}"); '
                'case "${1:-}" in '
                'ps) if [[ $m == active_desktop ]]; then echo \'[{"Names":["cua-1"],"Labels":{"com.openmausbot.local-vm":"1"}}]\'; else echo \'[{"Names":["openmausbot"],"Labels":{}}]\'; fi ;; '
                'pull) exit 0 ;; '
                'image) '
                '  if [[ $* == *RepoDigests* ]]; then '
                f'    if [[ $m == root_user ]]; then echo "{root_digest}"; else echo "{new_digest}"; fi; '
                '  elif [[ $* == *Config.User* ]]; then '
                '    if [[ $m == root_user ]]; then echo "0"; else echo "maus"; fi; '
                '  else echo "v0.1.201"; fi ;; '
                'esac\n',
            )

            env = os.environ.copy()
            env.update(
                {
                    "PATH": f"{mock_bin}:{env['PATH']}",
                    "HOME": str(base),
                    "MAUS_DATA_ROOT": str(data_root),
                    "MAUS_CONF_FILE": str(conf_file),
                    "MAUS_QUADLET_UNIT": str(unit_file),
                    "MAUS_RELEASE_SELECT": str(ROOT / "scripts/release-select.py"),
                    "OMB_RELEASES_URL": "https://api.github.com/repos/milind-soni/OpenMausBot/releases",
                    "MAUS_HEALTH_RETRIES": "2",
                    "MAUS_HEALTH_INTERVAL": "0",
                    "MAUS_HEALTH_SETTLE": "0",
                }
            )
            updater = str(ROOT / "scripts/guest-update.sh")

            # 1. Escritorio activo aplaza actualización
            mode_file.write_text("active_desktop", encoding="utf-8")
            r1 = subprocess.run([updater], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertIn("aplazada", r1.stdout)

            # 2. Imagen que cambia User a root (0) es rechazada antes de detener servicio
            mode_file.write_text("root_user", encoding="utf-8")
            r2 = subprocess.run([updater], env=env, capture_output=True, text=True)
            self.assertNotEqual(r2.returncode, 0)
            self.assertIn("BLOQUEADO", r2.stderr)
            # Limpiar marca failed-v0.1.202 para probar rollback
            (data_root / ".maus-maintenance/failed-v0.1.202").unlink()

            # 3. Nueva versión falla health -> rollback automático restaura old_digest y datos
            mode_file.write_text("fail_new", encoding="utf-8")
            r3 = subprocess.run([updater], env=env, capture_output=True, text=True)
            self.assertNotEqual(r3.returncode, 0)
            self.assertIn("restaurada y saludable", r3.stdout)
            self.assertIn(old_digest, env_file.read_text(encoding="utf-8"))
            self.assertIn(old_digest, unit_file.read_text(encoding="utf-8"))
            self.assertEqual((app_data / "chat.txt").read_text(encoding="utf-8"), "original-conversation")

    def test_backup_and_restore_cycle_with_guards(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = pathlib.Path(tmp)
            prefix = base / "rootfs"
            mock_bin = base / "bin"
            mock_bin.mkdir()
            (prefix / "etc/maus-homeserver").mkdir(parents=True)
            (prefix / "var/lib/maus-homeserver/ssh").mkdir(parents=True)
            (prefix / "var/lib/maus-homeserver/ssh/guest_ed25519").write_text("dummy", encoding="utf-8")

            repo = prefix / "var/lib/maus-homeserver/backups/restic"
            conf = prefix / "etc/maus-homeserver/maus-homeserver.conf"
            conf.write_text(f"BACKUP_REPO={repo}\nBACKUP_CONSISTENCY=quiesce\n", encoding="utf-8")

            guest_root = base / "guest-data"
            (guest_root / "openmausbot").mkdir(parents=True)
            (guest_root / "openmausbot/state.db").write_text("SQLITE_STATE_V1", encoding="utf-8")
            (guest_root / ".maus-data-mounted").write_text("", encoding="utf-8")

            restic_store = base / "restic-store"
            restic_store.mkdir()

            make_exec(mock_bin / "df", "echo 'Filesystem 1M-blocks Used Available'; echo '/dev/nvme0 50000 1000 49000'\n")
            make_exec(
                mock_bin / "restic",
                f'case "${{1:-}}" in '
                f'init) touch "{restic_store}/initialized" ;; '
                f'snapshots) [[ -f "{restic_store}/initialized" ]] || exit 1; '
                f'  if [[ $* == *--json* ]]; then echo \'[{{"short_id":"abc12345"}}]\'; else echo "abc12345"; fi ;; '
                f'backup) cat > "{restic_store}/openmausbot-data.tar" ;; '
                f'dump) cat "{restic_store}/openmausbot-data.tar" ;; '
                f'forget|check) exit 0 ;; '
                f'esac\n',
            )
            make_exec(
                mock_bin / "ssh",
                'cmd="${@: -1}"\n'
                'if [[ $cmd == *"test -f /var/lib/maus-data/.maus-data-mounted"* ]]; then '
                f'  test -f "{guest_root}/.maus-data-mounted"; exit $?; fi\n'
                'if [[ $cmd == *"test -e /var/lib/maus-data/.maus-maintenance/in-progress"* ]]; then exit 1; fi\n'
                'if [[ $cmd == *"tar -cf -"* ]]; then '
                f'  tar -cf - -C "{guest_root}" openmausbot; exit $?; fi\n'
                'if [[ $cmd == *"tar -xf -"* ]]; then '
                f'  mkdir -p "{guest_root}/restore-stage"; '
                f'  tar -xf - -C "{guest_root}/restore-stage"; '
                f'  mv "{guest_root}/restore-stage/openmausbot" "{guest_root}/openmausbot"; '
                f'  rmdir "{guest_root}/restore-stage"; exit 0; fi\n'
                'if [[ $cmd == *"mv /var/lib/maus-data/openmausbot"* ]]; then '
                f'  mv "{guest_root}/openmausbot" "{guest_root}/pre-restore-snap"; exit 0; fi\n'
                'if [[ $cmd == */api/health* ]]; then echo \'{"ok":true,"name":"openmausbot"}\'; exit 0; fi\n'
                'exit 0\n',
            )

            env = os.environ.copy()
            env.update({"PATH": f"{mock_bin}:{env['PATH']}", "MAUS_ROOT_PREFIX": str(prefix)})

            # 1. --init genera restic-password 0600
            r_init = subprocess.run([str(ROOT / "scripts/backup.sh"), "--init"], env=env, capture_output=True, text=True)
            self.assertEqual(r_init.returncode, 0, r_init.stderr)
            pass_file = prefix / "var/lib/maus-homeserver/restic-password"
            self.assertTrue(pass_file.exists())
            self.assertEqual(pass_file.stat().st_mode & 0o777, 0o600)

            # 2. Falta disco -> rechazo seguro
            make_exec(mock_bin / "df", "echo 'Filesystem 1M-blocks Used Available'; echo '/dev/nvme0 50000 49000 1000'\n")
            r_low = subprocess.run([str(ROOT / "scripts/backup.sh"), "--now"], env=env, capture_output=True, text=True)
            self.assertNotEqual(r_low.returncode, 0)
            make_exec(mock_bin / "df", "echo 'Filesystem 1M-blocks Used Available'; echo '/dev/nvme0 50000 1000 49000'\n")

            # 3. Backup completo + registro last-backup.json
            r_bk = subprocess.run([str(ROOT / "scripts/backup.sh"), "--now"], env=env, capture_output=True, text=True)
            self.assertEqual(r_bk.returncode, 0, r_bk.stderr)
            self.assertTrue((restic_store / "openmausbot-data.tar").exists())
            last_bk = json.loads((prefix / "var/lib/maus-homeserver/last-backup.json").read_text(encoding="utf-8"))
            self.assertEqual(last_bk["status"], "ok")
            self.assertEqual(last_bk["snapshot"], "abc12345")

            # 4. Modificar datos y restaurar desde Restic
            (guest_root / "openmausbot/state.db").write_text("CORRUPTED", encoding="utf-8")
            r_res = subprocess.run([str(ROOT / "scripts/restore.sh"), "--snapshot", "abc12345", "--yes"], env=env, capture_output=True, text=True)
            self.assertEqual(r_res.returncode, 0, r_res.stdout + r_res.stderr)
            self.assertEqual((guest_root / "openmausbot/state.db").read_text(encoding="utf-8"), "SQLITE_STATE_V1")
            self.assertEqual((guest_root / "pre-restore-snap/state.db").read_text(encoding="utf-8"), "CORRUPTED")


if __name__ == "__main__":
    unittest.main()
