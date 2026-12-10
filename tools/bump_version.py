#!/usr/bin/env python3
"""Bump the version in `pubspec.yaml` — the single source of truth.

The release workflow reads that one line, rewrites it for the build and stamps
the same numbers into the binary, so this tool only has to keep one place
correct:

    python3 tools/bump_version.py                     # 1.0.0+1 -> 1.0.1+2
    python3 tools/bump_version.py --minor             # 1.0.1+2 -> 1.1.0+3
    python3 tools/bump_version.py --major             # 1.1.0+3 -> 2.0.0+4
    python3 tools/bump_version.py --set 1.2.0         # explicit version
    python3 tools/bump_version.py --revoke-tag        # 1.0.0+1 -> 1.0.0+2
    python3 tools/bump_version.py --check             # print the current value

`--patch` is the default. The build number after `+` is the Android
`versionCode`; the workflow always raises it past the tags that already exist,
so even a forgotten bump cannot produce an APK Android refuses to install.

Publishing needs no local tooling: run **Actions → Release → Run workflow**,
type the version and tick `publish` (see docs/VERSIONING.md).
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

PUBSPEC = Path(__file__).resolve().parent.parent / "pubspec.yaml"
VERSION_LINE = re.compile(r"^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$", re.MULTILINE)


def read_version() -> tuple[int, int, int, int]:
    match = VERSION_LINE.search(PUBSPEC.read_text(encoding="utf-8"))
    if not match:
        raise SystemExit(f"no `version: X.Y.Z+B` line in {PUBSPEC}")
    return tuple(int(part) for part in match.groups())  # type: ignore[return-value]


def write_version(version: tuple[int, int, int, int]) -> None:
    major, minor, patch, build = version
    text = PUBSPEC.read_text(encoding="utf-8")
    updated, count = VERSION_LINE.subn(
        f"version: {major}.{minor}.{patch}+{build}", text, count=1
    )
    if count != 1:
        raise SystemExit("could not rewrite the version line")
    PUBSPEC.write_text(updated, encoding="utf-8")


def next_version(
    current: tuple[int, int, int, int], mode: str
) -> tuple[int, int, int, int]:
    major, minor, patch, build = current
    if mode == "build":  # re-publish the same version
        return (major, minor, patch, build + 1)
    if mode == "patch":
        return (major, minor, patch + 1, build + 1)
    if mode == "minor":
        return (major, minor + 1, 0, build + 1)
    if mode == "major":
        return (major + 1, 0, 0, build + 1)
    raise SystemExit(f"unknown bump mode: {mode}")


def parse_set(value: str, build: int) -> tuple[int, int, int, int]:
    match = re.fullmatch(r"(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?", value.strip())
    if not match:
        raise SystemExit("--set expects X.Y.Z or X.Y.Z+B")
    major, minor, patch, explicit_build = match.groups()
    return (
        int(major),
        int(minor),
        int(patch),
        int(explicit_build) if explicit_build else build,
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    group = parser.add_mutually_exclusive_group()
    group.add_argument(
        "--revoke-tag", action="store_const", dest="mode", const="build",
        help="keep X.Y.Z and raise only the build number",
    )
    group.add_argument(
        "--patch", action="store_const", dest="mode", const="patch",
        help="X.Y.Z+1 (default)",
    )
    group.add_argument(
        "--minor", action="store_const", dest="mode", const="minor",
        help="X.Y+1.0",
    )
    group.add_argument(
        "--major", action="store_const", dest="mode", const="major",
        help="X+1.0.0",
    )
    group.add_argument("--set", metavar="X.Y.Z", help="set an explicit version")
    parser.add_argument(
        "--check", action="store_true", help="print the current version and exit"
    )
    parser.add_argument(
        "--dry-run", action="store_true", help="print the next version only"
    )
    args = parser.parse_args(argv)

    current = read_version()
    if args.check:
        print("%d.%d.%d+%d" % current)
        return 0

    if args.set:
        new = parse_set(args.set, current[3] + 1)
    else:
        new = next_version(current, args.mode or "patch")

    if new < current:
        raise SystemExit(f"refusing to go backwards: {current} -> {new}")
    if new[3] <= current[3]:
        raise SystemExit("the build number after '+' must increase")

    label = "%d.%d.%d+%d" % new
    if args.dry_run:
        print(label)
        return 0

    write_version(new)
    print("version: %d.%d.%d+%d -> %s" % (*current, label))
    print(f"next: Actions → Release → Run workflow, version {new[0]}.{new[1]}.{new[2]}, publish=on")
    return 0


if __name__ == "__main__":
    sys.exit(main())
