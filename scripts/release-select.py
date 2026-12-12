#!/usr/bin/env python3
"""Select the highest eligible stable OpenMausBot release respecting cooldown."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import sys

SEMVER_RE = re.compile(r"v(\d+)\.(\d+)\.(\d+)")


def parse_version(tag: str | None) -> tuple[int, int, int] | None:
    """Parse a semantic version tuple ``(major, minor, patch)`` from ``vX.Y.Z``.

    Args:
        tag: Release tag string (may be ``None`` or contain surrounding whitespace).

    Returns:
        Comparable numeric tuple or ``None`` if the tag does not strictly match ``vX.Y.Z``.
    """
    m = SEMVER_RE.fullmatch((tag or "").strip())
    return (int(m.group(1)), int(m.group(2)), int(m.group(3))) if m else None


def select(
    releases: list[dict],
    current: str,
    now: dt.datetime,
    cooldown_hours: int = 48,
    fast_track_tag: str | None = None,
) -> str:
    """Choose the highest stable semver tag newer than ``current`` respecting cooldown.

    Excludes drafts, pre-releases, non-semver tags, and downgrades. Supports
    bypassing the cooldown window for a specific verified security tag via
    ``fast_track_tag``.

    Args:
        releases: List of release objects from the GitHub Releases API.
        current: Currently installed release tag (``vX.Y.Z``).
        now: Reference UTC timestamp used to evaluate ``cooldown_hours``.
        cooldown_hours: Minimum hours since ``published_at`` before accepting a release.
        fast_track_tag: Optional release tag allowed to bypass the cooldown window.

    Returns:
        Selected tag name (e.g. ``"v0.1.205"``) or an empty string if no update applies.

    Raises:
        ValueError: If ``current`` does not match strict ``vX.Y.Z`` format.
    """
    old = parse_version(current)
    if old is None:
        raise ValueError("Current version is not a vX.Y.Z semver tag; manual intervention required")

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
    """Read a GitHub Releases JSON list from ``stdin`` and print the selected tag."""
    parser = argparse.ArgumentParser(description="OpenMausBot release selector")
    parser.add_argument("current", help="Current tag (e.g. v0.1.201)")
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
