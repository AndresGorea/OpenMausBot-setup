#!/usr/bin/env python3
"""Gestión atómica del estado de instalación y del manifiesto persistente."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import pathlib
import tempfile

PHASES = [
    "preflight",
    "packages",
    "ssh_key",
    "image",
    "disks",
    "seed",
    "firewall",
    "network",
    "vm_define",
    "vm_boot",
    "guest_bootstrap",
    "guest_maintenance",
    "backup_init",
    "access_setup",
    "complete",
]


def utc_now() -> str:
    """Devuelve la marca temporal UTC actual en formato ISO-8601 compacto (``Z``)."""
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def read_json(path: pathlib.Path, default: dict) -> dict:
    """Lee un archivo JSON o devuelve una copia superficial de ``default`` si no existe."""
    if not path.exists():
        return dict(default)
    return json.loads(path.read_text(encoding="utf-8"))


def write_json_atomic(path: pathlib.Path, data: dict, mode: int = 0o644) -> None:
    """Escribe un objeto JSON de forma atómica usando ``mkstemp`` en el mismo directorio y ``os.replace``.

    Args:
        path: Ruta destino final.
        data: Estructura serializable a JSON.
        mode: Permisos POSIX finales tras crear el archivo temporal.
    """
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=str(path.parent), prefix=f".{path.name}.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, indent=2, sort_keys=True)
            fh.write("\n")
        os.chmod(tmp_name, mode)
        os.replace(tmp_name, path)
    except Exception:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def default_state() -> dict:
    """Estructura inicial de ``state.json`` para instalación reanudable."""
    return {
        "schema_version": 2,
        "completed_phases": [],
        "current_phase": None,
        "last_error": None,
        "updated_at": None,
    }


def default_manifest() -> dict:
    """Estructura inicial de ``manifest.json`` usada para inventario y desinstalación."""
    return {
        "schema_version": 2,
        "project": "maus-homeserver",
        "version": "2.0.0",
        "installed_at": None,
        "updated_at": None,
        "vm_name": "maus",
        "vm_net_name": "maus-isolated",
        "vm_bridge": "virbr-maus",
        "vm_subnet": "192.168.247.0/24",
        "vm_ip": "192.168.247.10",
        "nft_table": "inet maus_guard",
        "system_disk": "",
        "data_disk": "",
        "backup_repo": "",
        "access_mode": "ssh",
        "encryption_profile": "standard",
        "installed_packages": [],
        "preexisting_packages": [],
        "units": [],
        "paths": [],
    }


def cmd_phase_done(args: argparse.Namespace) -> int:
    """Marca ``args.phase`` como completada y limpia ``last_error`` en ``state.json``."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_state())
    completed = list(data.get("completed_phases") or [])
    if args.phase not in completed:
        completed.append(args.phase)
    data["completed_phases"] = completed
    data["current_phase"] = args.phase
    data["last_error"] = None
    data["updated_at"] = utc_now()
    write_json_atomic(path, data, mode=0o600)
    return 0


def cmd_phase_start(args: argparse.Namespace) -> int:
    """Registra ``args.phase`` como fase en curso en ``state.json``."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_state())
    data["current_phase"] = args.phase
    data["updated_at"] = utc_now()
    write_json_atomic(path, data, mode=0o600)
    return 0


def cmd_phase_fail(args: argparse.Namespace) -> int:
    """Registra fallo y mensaje diagnóstico asociado a ``args.phase`` en ``state.json``."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_state())
    data["current_phase"] = args.phase
    data["last_error"] = args.error
    data["updated_at"] = utc_now()
    write_json_atomic(path, data, mode=0o600)
    return 0


def cmd_phase_check(args: argparse.Namespace) -> int:
    """Devuelve código ``0`` si ``args.phase`` ya consta en ``completed_phases``, ``1`` en caso contrario."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_state())
    return 0 if args.phase in (data.get("completed_phases") or []) else 1


def cmd_manifest_update(args: argparse.Namespace) -> int:
    """Actualiza campos escalares (``--set``) o listas sin duplicados (``--add-unique``) en ``manifest.json``."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_manifest())
    if not data.get("installed_at"):
        data["installed_at"] = utc_now()
    data["updated_at"] = utc_now()
    for item in args.set or []:
        if "=" not in item:
            raise ValueError(f"Parámetro --set inválido: {item}")
        k, v = item.split("=", 1)
        data[k] = v
    for item in args.add_unique or []:
        if "=" not in item:
            raise ValueError(f"Parámetro --add-unique inválido: {item}")
        k, v = item.split("=", 1)
        cur = list(data.get(k) or [])
        if v and v not in cur:
            cur.append(v)
        data[k] = cur
    write_json_atomic(path, data, mode=0o644)
    return 0


def cmd_manifest_get(args: argparse.Namespace) -> int:
    """Imprime un campo escalar o los elementos de una lista del manifiesto."""
    path = pathlib.Path(args.file)
    if not path.exists():
        return 1
    data = read_json(path, default_manifest())
    val = data.get(args.key)
    if isinstance(val, list):
        for item in val:
            print(item)
    elif val is not None:
        print(val)
    return 0


def build_parser() -> argparse.ArgumentParser:
    """Construye el analizador de subcomandos para estado y manifiesto."""
    p = argparse.ArgumentParser(description="Gestor de estado y manifiesto de Maus Home Server")
    sub = p.add_subparsers(dest="cmd", required=True)

    for name in ("phase-done", "phase-start", "phase-check"):
        sp = sub.add_parser(name)
        sp.add_argument("--file", required=True)
        sp.add_argument("--phase", required=True, choices=PHASES)

    sf = sub.add_parser("phase-fail")
    sf.add_argument("--file", required=True)
    sf.add_argument("--phase", required=True, choices=PHASES)
    sf.add_argument("--error", required=True)

    sm = sub.add_parser("manifest-update")
    sm.add_argument("--file", required=True)
    sm.add_argument("--set", action="append")
    sm.add_argument("--add-unique", action="append")

    sg = sub.add_parser("manifest-get")
    sg.add_argument("--file", required=True)
    sg.add_argument("--key", required=True)
    return p


def main() -> int:
    """Punto de entrada CLI del gestor atómico de estado y manifiesto."""
    args = build_parser().parse_args()
    dispatch = {
        "phase-done": cmd_phase_done,
        "phase-start": cmd_phase_start,
        "phase-fail": cmd_phase_fail,
        "phase-check": cmd_phase_check,
        "manifest-update": cmd_manifest_update,
        "manifest-get": cmd_manifest_get,
    }
    return dispatch[args.cmd](args)


if __name__ == "__main__":
    raise SystemExit(main())
