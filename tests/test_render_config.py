import json
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
RENDER_PY = ROOT / "scripts/lib/render.py"


class RenderAndConfigTests(unittest.TestCase):
    def test_caddyfile_ssh_and_tailscale_modes(self):
        with tempfile.TemporaryDirectory() as tmp:
            out_ssh = pathlib.Path(tmp) / "Caddyfile.ssh"
            subprocess.run(
                [
                    "python3",
                    str(RENDER_PY),
                    "caddyfile",
                    "--template",
                    str(ROOT / "templates/Caddyfile.tmpl"),
                    "--out",
                    str(out_ssh),
                    "--port",
                    "8443",
                    "--webhooks",
                    "0",
                    "--access-mode",
                    "ssh",
                ],
                check=True,
            )
            txt = out_ssh.read_text(encoding="utf-8")
            self.assertIn("https://localhost:8443", txt)
            self.assertIn("respond 404", txt)
            self.assertNotIn("127.0.0.1:8080", txt)
            self.assertIn("header_up X-Forwarded-Proto https", txt)

            out_ts = pathlib.Path(tmp) / "Caddyfile.ts"
            subprocess.run(
                [
                    "python3",
                    str(RENDER_PY),
                    "caddyfile",
                    "--template",
                    str(ROOT / "templates/Caddyfile.tmpl"),
                    "--out",
                    str(out_ts),
                    "--port",
                    "8443",
                    "--webhooks",
                    "1",
                    "--access-mode",
                    "tailscale",
                    "--tailscale-fqdn",
                    "node.example.ts.net",
                ],
                check=True,
            )
            txt_ts = out_ts.read_text(encoding="utf-8")
            self.assertIn("http://127.0.0.1:8080", txt_ts)
            self.assertIn("@allowed_host host node.example.ts.net", txt_ts)
            self.assertIn("reverse_proxy 127.0.0.1:8800", txt_ts)

    def test_cloud_init_render_includes_network_config(self):
        with tempfile.TemporaryDirectory() as tmp:
            pub = pathlib.Path(tmp) / "id.pub"
            pub.write_text("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKeyOnly test\n", encoding="utf-8")
            out_dir = pathlib.Path(tmp) / "ci"
            subprocess.run(
                [
                    "python3",
                    str(RENDER_PY),
                    "cloud-init",
                    "--out-dir",
                    str(out_dir),
                    "--hostname",
                    "maus",
                    "--ssh-pub-key-file",
                    str(pub),
                    "--mac",
                    "52:54:00:AB:47:10",
                ],
                check=True,
            )
            ud = (out_dir / "user-data").read_text(encoding="utf-8")
            self.assertTrue(ud.startswith("#cloud-config\n"))
            nc = json.loads((out_dir / "network-config").read_text(encoding="utf-8"))
            self.assertEqual(nc["ethernets"]["primary0"]["match"]["macaddress"], "52:54:00:ab:47:10")
            self.assertFalse(nc["ethernets"]["primary0"]["dhcp6"])

    def test_config_rejects_injection_and_bad_values(self):
        with tempfile.TemporaryDirectory() as tmp:
            bad = pathlib.Path(tmp) / "bad.conf"
            bad.write_text("VM_NAME=$(whoami)\n", encoding="utf-8")
            res = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'source "{ROOT}/scripts/lib/common.sh"; source "{ROOT}/scripts/lib/config.sh"; '
                    f'maus_init_config "{bad}"; maus_validate_config',
                ],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(res.returncode, 0)


if __name__ == "__main__":
    unittest.main()
