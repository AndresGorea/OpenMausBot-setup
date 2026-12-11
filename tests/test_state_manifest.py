import importlib.util
import json
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
STATE_PY = ROOT / "scripts/lib/state.py"


class StateManifestTests(unittest.TestCase):
    def test_phase_lifecycle_and_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            state_file = pathlib.Path(tmp) / "state.json"
            manifest_file = pathlib.Path(tmp) / "manifest.json"

            subprocess.run(
                ["python3", str(STATE_PY), "phase-start", "--file", str(state_file), "--phase", "preflight"],
                check=True,
            )
            res = subprocess.run(
                ["python3", str(STATE_PY), "phase-check", "--file", str(state_file), "--phase", "preflight"]
            )
            self.assertEqual(res.returncode, 1)

            subprocess.run(
                ["python3", str(STATE_PY), "phase-done", "--file", str(state_file), "--phase", "preflight"],
                check=True,
            )
            res = subprocess.run(
                ["python3", str(STATE_PY), "phase-check", "--file", str(state_file), "--phase", "preflight"]
            )
            self.assertEqual(res.returncode, 0)

            subprocess.run(
                ["python3", str(STATE_PY), "phase-fail", "--file", str(state_file), "--phase", "vm_boot", "--error", "timeout"],
                check=True,
            )
            data = json.loads(state_file.read_text(encoding="utf-8"))
            self.assertEqual(data["last_error"], "timeout")
            self.assertEqual(data["completed_phases"], ["preflight"])

            subprocess.run(
                [
                    "python3",
                    str(STATE_PY),
                    "manifest-update",
                    "--file",
                    str(manifest_file),
                    "--set",
                    "vm_name=maus-test",
                    "--add-unique",
                    "installed_packages=ovmf",
                    "--add-unique",
                    "installed_packages=ovmf",
                ],
                check=True,
            )
            out = subprocess.check_output(
                ["python3", str(STATE_PY), "manifest-get", "--file", str(manifest_file), "--key", "installed_packages"],
                text=True,
            ).strip()
            self.assertEqual(out, "ovmf")


if __name__ == "__main__":
    unittest.main()
