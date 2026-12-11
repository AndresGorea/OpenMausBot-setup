#!/usr/bin/env python3
"""Selecciona la versión estable elegible de OpenMausBot respetando cooldown."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import sys

SEMVER_RE = re.compile(r"v(\d+)\.(\d+)\.(\d+)")


def parse_version(tag: str | None) -> tuple[int, int, int] | None:
    m = SEMVER_RE.fullmatch((tag or "").strip())
    return (int(m.group(1)), int(m.group(2)), int(m.group(3))) if m else None


def select(
    releases: list[dict],
    current: str,
    now: dt.datetime,
    cooldown_hours: int = 48,
    fast_track_tag: str | None = None,
) -> str:
    old = parse_version(current)
    if old is None:
        raise ValueError("Versión actual sin tag semver vX.Y.Z; intervención manual necesaria")

    candidates: list[tuple[tuple[int, int, int], str]] = []
    for rel in releases:
        tag = rel.get("tag_name", "")
        ver = parse_version(tag)
        if rel.get("draft") or rel.get("prerelease") or ver is None or ver <= old:
            continue
        published_raw = rel.get("published_at")
        if not published_raw:
            continue
        published = dt.datetime.fromisoformat(published_raw.replace("Z", "+00:00"))
        if fast_track_tag and tag == fast_track_tag:
            candidates.append((ver, tag))
            continue
        if now - published >= dt.timedelta(hours=cooldown_hours):
            candidates.append((ver, tag))

    return max(candidates)[1] if candidates else ""


def main() -> int:
    parser = argparse.ArgumentParser(description="Selector de releases OpenMausBot")
    parser.add_argument("current", help="Tag actual (p. ej. v0.1.201)")
    parser.add_argument("--cooldown-hours", type=int, default=48)
    parser.add_argument("--fast-track", default="")
    args = parser.parse_args()

    releases = json.load(sys.stdin)
    chosen = select(
        releases,
        args.current,
        dt.datetime.now(dt.timezone.utc),
        cooldown_hours=args.cooldown_hours,
        fast_track_tag=args.fast_track or None,
    )
    print(chosen)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
