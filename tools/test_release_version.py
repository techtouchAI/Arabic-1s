#!/usr/bin/env python3
"""Regression tests for the version resolution of `.github/workflows/release.yml`.

The release workflow is the only thing that produces the published APK/ZIP and
the number the app displays, so its version logic is verified here without
Flutter or GitHub: the YAML is parsed and the embedded shell script is executed
against throw-away git repositories covering the real release scenarios.

Run: python3 -m unittest discover -s tools -p 'test_release_version.py' -v
"""
from __future__ import annotations

import os
import re
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORKFLOW = ROOT / ".github" / "workflows" / "release.yml"


def _read() -> str:
    return WORKFLOW.read_text(encoding="utf-8")


def _section(text: str, name: str) -> str:
    """The lines of one top-level job, without the following job."""
    match = re.search(
        rf"^  {name}:\n(.*?)(?=^  [a-z-]+:\n|\Z)",
        text,
        flags=re.MULTILINE | re.DOTALL,
    )
    if not match:
        raise AssertionError(f"job `{name}` not found in {WORKFLOW}")
    return match.group(1)


def _step_script(job: str, step: str) -> str:
    """The `run:` block of a named step inside a job."""
    body = _section(_read(), job)
    step_match = re.search(
        rf"      - name: {re.escape(step)}\n(.*?)(?=      - name: |\Z)",
        body,
        flags=re.DOTALL,
    )
    if not step_match:
        raise AssertionError(f"step `{step}` not found in job `{job}`")
    run_match = re.search(
        r"        run: \|\n((?:          .*\n|\n)+)",
        step_match.group(1),
    )
    if not run_match:
        raise AssertionError(f"step `{step}` has no `run: |` block")
    return textwrap.dedent(
        "\n".join(
            line[10:] if line.startswith(" " * 10) else line
            for line in run_match.group(1).splitlines()
        )
    )


def _git(repo: Path, *args: str) -> str:
    env = {
        **os.environ,
        "GIT_AUTHOR_NAME": "t",
        "GIT_AUTHOR_EMAIL": "t@example.com",
        "GIT_COMMITTER_NAME": "t",
        "GIT_COMMITTER_EMAIL": "t@example.com",
    }
    return subprocess.run(
        ["git", *args],
        cwd=repo,
        check=True,
        capture_output=True,
        text=True,
        env=env,
    ).stdout.strip()


class ReleaseWorkflowTest(unittest.TestCase):
    def setUp(self) -> None:
        self.script = _step_script("prepare", "Resolve the version")

    # --- structure -------------------------------------------------------
    def test_workflow_declares_the_version_input(self) -> None:
        text = _read()
        self.assertIn("workflow_dispatch:", text)
        self.assertRegex(text, r"inputs:\n(?:.*\n)*?      version:")
        self.assertIn("publish:", text)

    def test_every_build_is_stamped_and_checked(self) -> None:
        text = _read()
        # Both platform jobs must compile the prepared number into the binary.
        self.assertEqual(
            text.count('--dart-define=APP_VERSION="$VERSION"')
            + text.count('--dart-define=APP_VERSION="$($env:VERSION)"'),
            2,
        )
        self.assertIn("name: Stamp the version into the build", text)
        self.assertIn("name: Check the version is the one being released", text)
        # A manual run creates its own tag instead of overwriting an older
        # release under the same version.
        self.assertIn("name: Create the release tag", text)

    def test_publish_uses_the_prepared_version(self) -> None:
        text = _section(_read(), "release")
        self.assertIn("needs.prepare.outputs.tag", text)
        self.assertIn("needs.prepare.outputs.version", text)
        self.assertNotIn("cut -d'+' -f1", text)

    # --- shell behaviour -------------------------------------------------
    def _repo(self, version: str) -> Path:
        tmp = Path(tempfile.mkdtemp(prefix="bayan-release-"))
        (tmp / "pubspec.yaml").write_text(
            f"name: bayan\nversion: {version}\n", encoding="utf-8"
        )
        _git(tmp, "init", "-q")
        _git(tmp, "add", ".")
        _git(tmp, "commit", "-q", "-m", "init")
        return tmp

    def _resolve(
        self,
        repo: Path,
        *,
        ref_type: str = "branch",
        ref_name: str = "main",
        dispatch_version: str = "",
    ) -> dict[str, str]:
        output = repo / "github_output"
        output.write_text("", encoding="utf-8")
        env = {
            **os.environ,
            "GITHUB_OUTPUT": str(output),
            "GITHUB_STEP_SUMMARY": str(repo / "summary.md"),
            "GITHUB_REF_TYPE": ref_type,
            "GITHUB_REF_NAME": ref_name,
            "GITHUB_SHA": _git(repo, "rev-parse", "HEAD"),
            "DISPATCH_VERSION": dispatch_version,
        }
        subprocess.run(
            ["bash", "-euo", "pipefail", "-c", self.script],
            cwd=repo,
            check=True,
            capture_output=True,
            text=True,
            env=env,
        )
        values: dict[str, str] = {}
        for line in output.read_text(encoding="utf-8").splitlines():
            key, _, value = line.partition("=")
            values[key] = value
        return values

    def test_pubspec_version_when_no_tag_or_input(self) -> None:
        repo = self._repo("1.0.0+1")
        resolved = self._resolve(repo)
        self.assertEqual(resolved["base"], "1.0.0")
        self.assertEqual(resolved["build"], "2")
        self.assertEqual(resolved["full"], "1.0.0+2")
        self.assertEqual(resolved["tag"], "bayan-v1.0.0")
        self.assertEqual(resolved["previous_tag"], "")
        self.assertEqual(resolved["commit"], _git(repo, "rev-parse", "HEAD"))

    def test_build_number_grows_past_the_highest_tag(self) -> None:
        repo = self._repo("1.0.0+1")
        _git(repo, "tag", "bayan-v0.9.0+7")
        resolved = self._resolve(repo)
        self.assertEqual(resolved["base"], "1.0.0")
        # 7 from the tag beats 1 from pubspec.yaml, then +1.
        self.assertEqual(resolved["build"], "8")
        self.assertEqual(resolved["full"], "1.0.0+8")
        self.assertEqual(resolved["previous_tag"], "bayan-v0.9.0+7")

    def test_manual_build_with_a_new_version(self) -> None:
        resolved = self._resolve(self._repo("1.0.0+1"), dispatch_version="1.1.0")
        self.assertEqual(resolved["base"], "1.1.0")
        self.assertEqual(resolved["build"], "2")
        self.assertEqual(resolved["tag"], "bayan-v1.1.0")

    def test_tagged_release_wins_over_pubspec(self) -> None:
        resolved = self._resolve(
            self._repo("1.0.0+1"),
            ref_type="tag",
            ref_name="bayan-v1.2.3",
        )
        self.assertEqual(resolved["base"], "1.2.3")
        self.assertEqual(resolved["build"], "2")
        self.assertEqual(resolved["tag"], "bayan-v1.2.3")

    def test_rebuilding_the_same_version_still_grows_the_code(self) -> None:
        repo = self._repo("1.0.0+1")
        _git(repo, "tag", "bayan-v1.0.0+2")
        resolved = self._resolve(repo, dispatch_version="1.0.0")
        self.assertEqual(resolved["full"], "1.0.0+3")

    def test_invalid_version_is_rejected(self) -> None:
        with self.assertRaises(subprocess.CalledProcessError):
            self._resolve(self._repo("1.0.0+1"), dispatch_version="1.1")


if __name__ == "__main__":
    unittest.main()
