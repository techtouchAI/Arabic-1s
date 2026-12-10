#!/usr/bin/env python3
"""Bump the application version in one step.

`pubspec.yaml` is the single source of truth for the version. This tool edits
it (and the `AppInfo` fallback in `lib/core/app_info.dart` so a plain
`flutter run` shows the same number), then optionally commits and tags the
release.

Usage (run from the repository root):

    python3 tools/bump_version.py                      # 1.0.0+1 -> 1.0.1+2
    python3 tools/bump_version.py --patch              # same as above
    python3 tools/bump_version.py --minor              # 1.0.1 -> 1.1.0
    python3 tools/bump_version.py --major              # 1.1.0 -> 2.0.0
    python3 tools/bump_version.py --set 1.2.0          # explicit version
    python3 tools/bump_version.py --commit --tag       # commit + tag bayan-v…
    python3 tools/bump_version.py --revoke-tag         # 1.0.0+1 -> 1.0.0+2

Rules
-----
* `version: X.Y.Z+B` — the base `X.Y.Z` is what the user sees («١.٠.١»),
  `B` is the Android `versionCode` and **must increase on every release**,
  otherwise Android refuses to install the new APK over the old one.
* A code change without a version bump keeps the same number; that is why the
  bump is a separate, explicit step (see `test/app_version_test.dart`).
* Pushing the tag `bayan-vX.Y.Z` runs `.github/workflows/release.yml`, which
  builds the APK and the Windows package and publishes them on the release
  page the app links to.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PUBSPEC = ROOT / "pubspec.yaml"
APP_INFO = ROOT / "lib" / "core" / "app_info.dart"

# Matches `version: 1.0.0+1` and keeps the trailing comment, if any.
PUBSPEC_VERSION = re.compile(r"^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$", re.MULTILINE)


def read_version() -> tuple[int, int, int, int]:
    match = PUBSPEC_VERSION.search(PUBSPEC.read_text(encoding="utf-8"))
    if not match:
        raise SystemExit(f"could not find a `version: X.Y.Z+B` line in {PUBSPEC}")
    return tuple(int(part) for part in match.groups())  # type: ignore[return-value]


def write_version(version: tuple[int, int, int, int]) -> str:
    major, minor, patch, build = version
    text = PUBSPEC.read_text(encoding="utf-8")
    text = PUBSPEC_VERSION.sub(f"version: {major}.{minor}.{patch}+{build}", text, count=1)
    PUBSPEC.write_text(text, encoding="utf-8")

    # Keep the compile-time fallback used by `flutter run` in sync.
    info = APP_INFO.read_text(encoding="utf-8")
    info = re.sub(
        r"(APP_VERSION', defaultValue: ')[^']*(')",
        rf"\g<1>{major}.{minor}.{patch}\g<2>",
        info,
        count=1,
    )
    info = re.sub(
        r"(APP_BUILD', defaultValue: )\d+",
        rf"\g<1>{build}",
        info,
        count=1,
    )
    info = re.sub(
        r"(APP_VERSION_TAG', defaultValue: ')[^']*(')",
        rf"\g<1>bayan-v{major}.{minor}.{patch}\g<2>",
        info,
        count=1,
    )
    APP_INFO.write_text(info, encoding="utf-8")
    return f"{major}.{minor}.{patch}+{build}"


def next_version(current: tuple[int, int, int, int], mode: str) -> tuple[int, int, int, int]:
    major, minor, patch, build = current
    if mode == "build":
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


def _fail(message: str) -> None:
    """Exit with a clear Arabic/English message instead of a traceback."""
    print(f"bump_version: {message}", file=sys.stderr)
    raise SystemExit(1)


def read_app_info_tag() -> str:
    match = re.search(
        r"APP_VERSION_TAG', defaultValue: '([^']*)'",
        APP_INFO.read_text(encoding="utf-8"),
    )
    return match.group(1) if match else ""


def git(*args: str) -> None:
    subprocess.run(["git", *args], cwd=ROOT, check=True)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--revoke-tag", action="store_const", dest="mode", const="build",
                       help="keep X.Y.Z, only raise the build number (1.0.0+1 -> 1.0.0+2)")
    group.add_argument("--patch", action="store_const", dest="mode", const="patch", help="X.Y.Z+1 (default)")
    group.add_argument("--minor", action="store_const", dest="mode", const="minor", help="X.Y+1.0")
    group.add_argument("--major", action="store_const", dest="mode", const="major", help="X+1.0.0")
    group.add_argument("--set", metavar="X.Y.Z", help="set an explicit version")
    parser.add_argument("--commit", action="store_true", help="git commit the version files")
    parser.add_argument("--tag", action="store_true", help="create the bayan-vX.Y.Z tag")
    parser.add_argument("--push", action="store_true", help="push the commit and the tag")
    parser.add_argument("--dry-run", action="store_true", help="print the new version only")
    parser.add_argument("--check", action="store_true", help="print the current version and exit")
    args = parser.parse_args(argv)

    current = read_version()
    if args.check:
        print(f"{current[0]}.{current[1]}.{current[2]}+{current[3]}")
        return 0
    if args.set:
        new = parse_set(args.set, current[3] + 1)
    else:
        new = next_version(current, args.mode or "patch")

    if new < current:
        raise SystemExit(f"refusing to go backwards: {current} -> {new}")
    if new[3] <= current[3]:
        raise SystemExit("the build number (the part after '+') must increase")
    # Keeping app_info.dart in sync is mandatory, never optional.
    existing_tag = read_app_info_tag()
    if args.tag and existing_tag == f"bayan-v{current[0]}.{current[1]}.{current[2]}":
        _fail(
            f"the tag {existing_tag} already exists for this version. "
            "Use --revoke-tag (bumps only the build number) or --minor/--major."
        )

    label = f"{new[0]}.{new[1]}.{new[2]}+{new[3]}"
    tag = f"bayan-v{new[0]}.{new[1]}.{new[2]}"

    if args.dry_run:
        print(label)
        return 0

    print(f"version: {current[0]}.{current[1]}.{current[2]}+{current[3]} -> {label}")
    print(write_version(new))

    if args.commit or args.tag:
        git("add", str(PUBSPEC), str(APP_INFO))
        git("commit", "-m", f"chore(release): {label}")
    if args.tag:
        git("tag", "-a", tag, "-m", f"بَيَان {new[0]}.{new[1]}.{new[2]}")
        print(f"tagged {tag}")
    if args.push:
        git("push", "origin", "HEAD")
        if args.tag:
            git("push", "origin", tag)
    return 0


if __name__ == "__main__":
    sys.exit(main())
