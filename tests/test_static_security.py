#!/usr/bin/env python3
"""Auditoría estática, validación de sintaxis y escáner de seguridad/PII."""

from __future__ import annotations

import argparse
import pathlib
import re
import shutil
import subprocess
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

SHELL_FILES = [
    ROOT / "install.sh",
    ROOT / "uninstall.sh",
    ROOT / "scripts/mausctl",
    ROOT / "scripts/vm-start",
    ROOT / "scripts/vm-stop",
    *sorted((ROOT / "scripts").glob("*.sh")),
    *sorted((ROOT / "scripts/lib").glob("*.sh")),
    *sorted((ROOT / "tests").glob("*.sh")),
]

FORBIDDEN_PII_PATTERNS = [
    (re.compile(r"\bandres\b", re.IGNORECASE), "Nombre personal del administrador"),
    (re.compile(r"192\.168\.1\.50"), "IP LAN privada personal"),
    (re.compile(r"tail3a7a5b", re.IGNORECASE), "Dominio Tailscale personal"),
    (re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----"), "Clave privada embebida"),
    (re.compile(r"(ghp_|github_pat_|sk-live-|xai-)[A-Za-z0-9_-]{10,}"), "Token API embebido"),
]

FENCE_RE = re.compile(r"```.*?```", re.DOTALL)
INLINE_CODE_RE = re.compile(r"`[^`\n]+`")
MD_LINK_RE = re.compile(r"\[[^\]]+\]\(([^)\s]+)\)")


def audit_tree() -> list[str]:
    errors: list[str] = []
    for path in ROOT.rglob("*"):
        if ".git" in path.parts or "dist" in path.parts or "__pycache__" in path.parts:
            continue
        if path.is_dir():
            continue
        rel = path.relative_to(ROOT)
        if rel.parts[0] == ".state":
            errors.append(f"Estado local prohibido en repositorio: {rel}")
            continue
        if path.suffix in {".qcow2", ".iso", ".key", ".pem", ".crt", ".zip", ".tar", ".gz", ".fd"}:
            errors.append(f"Archivo binario/secreto inesperado en repo: {rel}")
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            errors.append(f"Archivo binario inesperado: {rel}")
            continue

        # Excluir la propia definición de patrones en este test.
        if rel == pathlib.Path("tests/test_static_security.py"):
            continue

        for pat, desc in FORBIDDEN_PII_PATTERNS:
            if pat.search(text):
                errors.append(f"{desc} detectado en {rel}")

        if path.suffix == ".sh" or path in {
            ROOT / "install.sh",
            ROOT / "uninstall.sh",
            ROOT / "scripts/mausctl",
            ROOT / "scripts/vm-start",
            ROOT / "scripts/vm-stop",
        }:
            for idx, line in enumerate(text.splitlines(), 1):
                stripped = line.strip()
                if stripped.startswith("#"):
                    continue
                if re.search(r"(^|[;&|]\s*)eval\b", stripped):
                    errors.append(f"Uso de eval prohibido en {rel}:{idx}")
                if "nft flush ruleset" in stripped:
                    errors.append(f"Uso prohibido de 'nft flush ruleset' en {rel}:{idx}")

    return errors


class StaticSecurityTests(unittest.TestCase):
    def test_no_pii_secrets_or_dangerous_patterns(self) -> None:
        errors = audit_tree()
        self.assertEqual(errors, [], "\n".join(errors))

    def test_bash_syntax(self) -> None:
        for script in SHELL_FILES:
            res = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, f"bash -n falló en {script}: {res.stderr}")

    def test_shellcheck_if_installed(self) -> None:
        if not shutil.which("shellcheck"):
            self.skipTest("shellcheck no instalado en este entorno")
        for script in SHELL_FILES:
            res = subprocess.run(
                ["shellcheck", "-x", "-S", "warning", str(script)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, f"shellcheck en {script}:\n{res.stdout}\n{res.stderr}")

    def test_xml_libvirt_valid(self) -> None:
        if not shutil.which("xmllint"):
            self.skipTest("xmllint no instalado")
        res = subprocess.run(
            ["xmllint", "--noout", str(ROOT / "config/network.xml")],
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_markdown_relative_links_valid(self) -> None:
        broken: list[str] = []
        for md in sorted(ROOT.rglob("*.md")):
            if ".git" in md.parts or "dist" in md.parts:
                continue
            cleaned = INLINE_CODE_RE.sub("", FENCE_RE.sub("", md.read_text(encoding="utf-8")))
            for raw_target in MD_LINK_RE.findall(cleaned):
                if raw_target.startswith(("http://", "https://", "mailto:", "file://", "#")):
                    continue
                target_path = raw_target.split("#", 1)[0]
                if not target_path:
                    continue
                resolved = (md.parent / target_path).resolve()
                if not resolved.exists():
                    broken.append(f"{md.relative_to(ROOT)} -> {raw_target}")
        self.assertEqual(broken, [], f"Enlaces Markdown rotos:\n" + "\n".join(broken))

    def test_nftables_syntax_in_userns(self) -> None:
        if not shutil.which("nft") or not shutil.which("unshare"):
            self.skipTest("nft o unshare no instalados")
        res = subprocess.run(
            ["unshare", "-Urn", "nft", "-c", "-f", str(ROOT / "config/maus-guard.nft")],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0 and "Operation not permitted" in res.stderr:
            self.skipTest("Kernel no permite user namespaces sin privilegios aquí")
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_markdown_relative_links_valid(self) -> None:
        broken: list[str] = []
        for md in sorted(ROOT.rglob("*.md")):
            if ".git" in md.parts or "dist" in md.parts:
                continue
            cleaned = INLINE_CODE_RE.sub("", FENCE_RE.sub("", md.read_text(encoding="utf-8")))
            for raw_target in MD_LINK_RE.findall(cleaned):
                if raw_target.startswith(("http://", "https://", "mailto:", "file://", "#")):
                    continue
                target_path = raw_target.split("#", 1)[0]
                if not target_path:
                    continue
                resolved = (md.parent / target_path).resolve()
                if not resolved.exists():
                    broken.append(f"{md.relative_to(ROOT)} -> {raw_target}")
        self.assertEqual(broken, [], f"Enlaces Markdown rotos:\n" + "\n".join(broken))

    def test_systemd_units_parse(self) -> None:
        for unit in sorted((ROOT / "config").glob("*.service")):
            text = unit.read_text(encoding="utf-8")
            self.assertIn("[Unit]", text, f"Falta [Unit] en {unit}")
            self.assertIn("[Service]", text, f"Falta [Service] en {unit}")
        for unit in sorted((ROOT / "config").glob("*.timer")):
            text = unit.read_text(encoding="utf-8")
            self.assertIn("[Unit]", text, f"Falta [Unit] en {unit}")
            self.assertIn("[Timer]", text, f"Falta [Timer] en {unit}")
            self.assertIn("[Install]", text, f"Falta [Install] en {unit}")

    def test_json_examples_and_gitignore(self) -> None:
        gi = (ROOT / ".gitignore").read_text(encoding="utf-8")
        for req in (".state/", "dist/", "*.qcow2", "*.iso", "*.key", "config/maus-homeserver.conf"):
            self.assertIn(req, gi)
        # Validar que el ejemplo de config no tenga secretos ni errores de carga.
        res = subprocess.run(
            [
                "bash",
                "-c",
                f'source "{ROOT}/scripts/lib/common.sh"; source "{ROOT}/scripts/lib/config.sh"; '
                f'maus_init_config "{ROOT}/config/maus-homeserver.conf.example"; maus_validate_config',
            ],
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_markdown_relative_links_valid(self) -> None:
        broken: list[str] = []
        for md in sorted(ROOT.rglob("*.md")):
            if ".git" in md.parts or "dist" in md.parts:
                continue
            cleaned = INLINE_CODE_RE.sub("", FENCE_RE.sub("", md.read_text(encoding="utf-8")))
            for raw_target in MD_LINK_RE.findall(cleaned):
                if raw_target.startswith(("http://", "https://", "mailto:", "file://", "#")):
                    continue
                target_path = raw_target.split("#", 1)[0]
                if not target_path:
                    continue
                resolved = (md.parent / target_path).resolve()
                if not resolved.exists():
                    broken.append(f"{md.relative_to(ROOT)} -> {raw_target}")
        self.assertEqual(broken, [], f"Enlaces Markdown rotos:\n" + "\n".join(broken))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--audit-only", action="store_true")
    args, rest = parser.parse_known_args()
    if args.audit_only:
        errs = audit_tree()
        if errs:
            for e in errs:
                print("ERROR:", e, file=sys.stderr)
            raise SystemExit(1)
        print("Auditoría estática de secretos/PII/binarios limpia.")
        raise SystemExit(0)
    unittest.main(argv=[sys.argv[0], *rest])
