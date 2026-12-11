#!/usr/bin/env python3
"""Select a newer published non-prerelease semver after a 48h delay."""
import datetime as dt
import json
import re
import sys

def version(tag):
    m = re.fullmatch(r'v(\d+)\.(\d+)\.(\d+)', tag or '')
    return tuple(map(int, m.groups())) if m else None

def select(releases, current, now):
    old = version(current)
    if old is None:
        raise ValueError('Checkout sin tag de release; intervención necesaria')
    candidates = []
    for r in releases:
        tag = r.get('tag_name', '')
        v = version(tag)
        if r.get('draft') or r.get('prerelease') or v is None or v <= old or not r.get('published_at'):
            continue
        published = dt.datetime.fromisoformat(r['published_at'].replace('Z', '+00:00'))
        if now - published >= dt.timedelta(hours=48):
            candidates.append((v, tag))
    return max(candidates)[1] if candidates else ''

if __name__ == '__main__':
    print(select(json.load(sys.stdin), sys.argv[1], dt.datetime.now(dt.timezone.utc)))
