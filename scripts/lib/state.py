#!/usr/bin/env python3
"""Atomic management of installation state and persistent deployment manifest."""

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
    """Return the current UTC timestamp in compact ISO-8601 format (``Z``)."""
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def read_json(path: pathlib.Path, default: dict) -> dict:
    """Read a JSON file or return a shallow copy of ``default`` if missing."""
    if not path.exists():
        return dict(default)
    return json.loads(path.read_text(encoding="utf-8"))


def write_json_atomic(path: pathlib.Path, data: dict, mode: int = 0o644) -> None:
    """Atomically write a JSON object using ``mkstemp`` in the target directory and ``os.replace``.

    Args:
        path: Final destination file path.
        data: JSON-serializable mapping.
        mode: POSIX permissions applied before replacing the target file.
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
    """Return the initial ``state.json`` structure for resumable installation."""
    return {
        "schema_version": 2,
        "completed_phases": [],
        "current_phase": None,
        "last_error": None,
        "updated_at": None,
    }


def default_manifest() -> dict:
    """Return the initial ``manifest.json`` structure used for inventory and uninstall."""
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
    """Mark ``args.phase`` as completed and clear ``last_error`` in ``state.json``."""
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
    """Record ``args.phase`` as the currently active phase in ``state.json``."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_state())
    data["current_phase"] = args.phase
    data["updated_at"] = utc_now()
    write_json_atomic(path, data, mode=0o600)
    return 0


def cmd_phase_fail(args: argparse.Namespace) -> int:
    """Record a failure and diagnostic message for ``args.phase`` in ``state.json``."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_state())
    data["current_phase"] = args.phase
    data["last_error"] = args.error
    data["updated_at"] = utc_now()
    write_json_atomic(path, data, mode=0o600)
    return 0


def cmd_phase_check(args: argparse.Namespace) -> int:
    """Return ``0`` if ``args.phase`` is present in ``completed_phases``, else ``1``."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_state())
    return 0 if args.phase in (data.get("completed_phases") or []) else 1


def cmd_manifest_update(args: argparse.Namespace) -> int:
    """Update scalar fields (``--set``) or deduplicated list fields (``--add-unique``) in ``manifest.json``."""
    path = pathlib.Path(args.file)
    data = read_json(path, default_manifest())
    if not data.get("installed_at"):
        data["installed_at"] = utc_now()
    data["updated_at"] = utc_now()
    for item in args.set or []:
        if "=" not in item:
            raise ValueError(f"Invalid --set parameter: {item}")
        k, v = item.split("=", 1)
        data[k] = v
    for item in args.add_unique or []:
        if "=" not in item:
            raise ValueError(f"Invalid --add-unique parameter: {item}")
        k, v = item.split("=", 1)
        cur = list(data.get(k) or [])
        if v and v not in cur:
            cur.append(v)
        data[k] = cur
    write_json_atomic(path, data, mode=0o644)
    return 0


def cmd_manifest_get(args: argparse.Namespace) -> int:
    """Print a scalar field or each element of a list field from the manifest."""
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
    """Build the CLI subcommand parser for state and manifest operations."""
    p = argparse.ArgumentParser(description="Maus Home Server state and manifest manager")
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
    """CLI entry point for the atomic state and manifest manager."""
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
