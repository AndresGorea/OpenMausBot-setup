import datetime as dt
import importlib.util
import pathlib
import unittest

p = pathlib.Path(__file__).resolve().parents[1] / "scripts/release-select.py"
spec = importlib.util.spec_from_file_location("release_select", p)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

now = dt.datetime(2026, 12, 11, 12, tzinfo=dt.timezone.utc)


def r(tag, age=72, **kwargs):
    return {"tag_name": tag, "published_at": (now - dt.timedelta(hours=age)).isoformat(), **kwargs}


class ReleaseTests(unittest.TestCase):
    def test_select_respects_cooldown_and_excludes_prerelease_draft(self):
        releases = [
            r("v0.1.99"),
            r("v0.1.100"),
            r("v0.1.101", age=10),
            r("v0.1.102", prerelease=True),
            r("v0.1.103", draft=True),
        ]
        self.assertEqual(m.select(releases, "v0.1.98", now), "v0.1.100")

    def test_no_downgrade(self):
        self.assertEqual(m.select([r("v0.1.99")], "v0.1.100", now), "")

    def test_invalid_current_tag_raises(self):
        with self.assertRaises(ValueError):
            m.select([], "main", now)

    def test_48h_boundary(self):
        self.assertEqual(m.select([r("v0.1.201", age=48)], "v0.1.200", now), "v0.1.201")
        self.assertEqual(m.select([r("v0.1.201", age=47)], "v0.1.200", now), "")

    def test_security_fast_track_bypasses_cooldown(self):
        self.assertEqual(
            m.select([r("v0.1.202", age=1)], "v0.1.201", now, cooldown_hours=48, fast_track_tag="v0.1.202"),
            "v0.1.202",
        )


if __name__ == "__main__":
    unittest.main()
