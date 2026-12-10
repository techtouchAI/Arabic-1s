"""Unit tests for `tools/bump_version.py` (runs without Flutter)."""
from __future__ import annotations

import unittest

import bump_version

PUBSPEC = bump_version.PUBSPEC


class BumpVersionTest(unittest.TestCase):
    def setUp(self) -> None:
        self.original = PUBSPEC.read_text(encoding="utf-8")

    def tearDown(self) -> None:
        PUBSPEC.write_text(self.original, encoding="utf-8")

    def test_next_version_keeps_the_build_number_growing(self) -> None:
        self.assertEqual(bump_version.next_version((1, 0, 0, 1), "patch"), (1, 0, 1, 2))
        self.assertEqual(bump_version.next_version((1, 0, 1, 2), "minor"), (1, 1, 0, 3))
        self.assertEqual(bump_version.next_version((1, 1, 0, 3), "major"), (2, 0, 0, 4))
        self.assertEqual(bump_version.next_version((1, 0, 0, 7), "build"), (1, 0, 0, 8))

    def test_parse_set(self) -> None:
        self.assertEqual(bump_version.parse_set("1.2.0", 5), (1, 2, 0, 5))
        self.assertEqual(bump_version.parse_set("1.2.0+9", 5), (1, 2, 0, 9))
        with self.assertRaises(SystemExit):
            bump_version.parse_set("1.2", 5)

    def test_write_and_read_round_trip(self) -> None:
        bump_version.write_version((2, 3, 4, 17))
        self.assertEqual(bump_version.read_version(), (2, 3, 4, 17))
        self.assertIn("version: 2.3.4+17", PUBSPEC.read_text(encoding="utf-8"))
        # A single rewrite must never duplicate the line.
        self.assertEqual(
            PUBSPEC.read_text(encoding="utf-8").count("version:"), 1
        )

    def test_main_patch_from_the_real_file(self) -> None:
        current = bump_version.read_version()
        self.assertEqual(bump_version.main([]), 0)
        expected = (current[0], current[1], current[2] + 1, current[3] + 1)
        self.assertEqual(bump_version.read_version(), expected)

    def test_check_does_not_modify_the_file(self) -> None:
        self.assertEqual(bump_version.main(["--check"]), 0)
        self.assertEqual(PUBSPEC.read_text(encoding="utf-8"), self.original)


if __name__ == "__main__":
    unittest.main()
