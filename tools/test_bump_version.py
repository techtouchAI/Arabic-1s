"""Regression tests for `tools/bump_version.py` (runs without Flutter)."""
from __future__ import annotations

import re
import unittest
from pathlib import Path

import bump_version

ROOT = Path(__file__).resolve().parent.parent


class BumpVersionTest(unittest.TestCase):
    def test_pubspec_has_a_parseable_version(self) -> None:
        major, minor, patch, build = bump_version.read_version()
        self.assertGreaterEqual(major, 1)
        self.assertGreater(build, 0, "the Android versionCode must never be zero")

    def test_app_info_fallback_matches_pubspec(self) -> None:
        major, minor, patch, build = bump_version.read_version()
        info = (ROOT / "lib/core/app_info.dart").read_text(encoding="utf-8")
        version = re.search(r"APP_VERSION', defaultValue: '([^']*)'", info)
        number = re.search(r"APP_BUILD', defaultValue: (\d+)", info)
        self.assertIsNotNone(version)
        self.assertIsNotNone(number)
        self.assertEqual(version.group(1), f"{major}.{minor}.{patch}")
        self.assertEqual(int(number.group(1)), build)

    def test_next_version_keeps_the_build_number_growing(self) -> None:
        self.assertEqual(bump_version.next_version((1, 0, 0, 1), "patch"), (1, 0, 1, 2))
        self.assertEqual(bump_version.next_version((1, 0, 1, 2), "minor"), (1, 1, 0, 3))
        self.assertEqual(bump_version.next_version((1, 1, 0, 3), "major"), (2, 0, 0, 4))
        # Re-publishing the same version only raises the versionCode.
        self.assertEqual(bump_version.next_version((1, 0, 0, 7), "build"), (1, 0, 0, 8))

    def test_parse_set(self) -> None:
        self.assertEqual(bump_version.parse_set("1.2.0", 5), (1, 2, 0, 5))
        self.assertEqual(bump_version.parse_set("1.2.0+9", 5), (1, 2, 0, 9))
        with self.assertRaises(SystemExit):
            bump_version.parse_set("1.2", 5)


if __name__ == "__main__":
    unittest.main()
