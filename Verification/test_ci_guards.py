# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
"""Exercise the checked-in preconditions with macOS Bash and harmless fixtures."""

import hashlib
import re
import subprocess
import tempfile
import unittest
from pathlib import Path
from textwrap import dedent


ROOT = Path(__file__).resolve().parent.parent
WORKFLOW = (ROOT / ".github/workflows/macos.yml").read_text()


def between(text, before, after):
    if before not in text or after not in text.split(before, 1)[1]:
        raise AssertionError("The tested shell block moved. Check the fixture boundaries.")
    return dedent(text.split(before, 1)[1].split(after, 1)[0])


class Guards(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)

    def run_guard(self, commands, allowed, **fixture):
        # A subsequent successful command exposes ignored failures even if
        # the rejected guard would otherwise be the last command in a step.
        # Only the utilities needed by the guards are available. Never run
        # the workflow, invoke Xcode or access a real app or Git checkout.
        helpers = 'grep() { /usr/bin/grep "$@"; }\nsed() { /usr/bin/sed "$@"; }\n'
        result = subprocess.run(
            ["/bin/bash", "--noprofile", "--norc", "-e", "-o", "pipefail", "-c",
             helpers + commands + "\necho continued"],
            cwd=self.root, env={"PATH": str(self.root), **fixture}, text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, allowed, result.stderr)
        self.assertEqual("continued" in result.stdout.splitlines(), allowed)
        return result

    def test_release_requires_main_and_a_numeric_version_with_notes(self):
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        guard = between(workflow, "run: |\n", "\n      - name:")
        notes = self.root / "Releases"
        notes.mkdir()
        for version in ["0.1.0", "10.2.30", "v0.1.0", "0.1", "0.01.0", "1.2.3-beta", "0.1.0+build"]:
            (notes / f"{version}.md").write_text("Release notes")
            self.run_guard(guard, version in ("0.1.0", "10.2.30"), VERSION=version, GITHUB_REF="refs/heads/main")
        self.run_guard(guard, False, VERSION="0.1.0", GITHUB_REF="refs/heads/topic")
        self.run_guard(guard, False, VERSION="0.1.1", GITHUB_REF="refs/heads/main")

    def test_release_notes_distinguish_comparisons_from_replay(self):
        for path in (ROOT / "Releases").glob("[0-9]*.md"):
            notes = path.read_text()
            for heading in ("Fresh comparisons", "Replay", "Defects", "Visible coverage", "Differences"):
                with self.subTest(release=path.stem, section=heading):
                    self.assertRegex(notes, rf"(?m)^- \*\*{heading}\*\* \S")

    def test_release_reuses_the_main_push_for_the_exact_commit(self):
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        self.assertNotIn("uses: ./.github/workflows/macos.yml", workflow)
        self.assertIn("  publish:\n    needs: validate", workflow)
        gate = between(workflow, "id: push", "      - name: Measure the release commit").split("run: |\n", 1)[1]
        commands = """
gh() {
    runs="repos/org/lib/actions/workflows/macos.yml/runs"
    [[ "$1" == api && "$2" == "$runs?branch=main&event=push&head_sha=tested&per_page=1" ]] || return 1
    if [[ "$REPLY_KIND" == error ]]; then return 1; fi
    if [[ -n "$INITIAL" && ! -f waited ]]; then
        echo "tested main push url $INITIAL"
    else
        echo "$FINAL"
    fi
}
sleep() {
    [[ ! -f waited ]] || exit 1
    echo yes > waited
}
""" + dedent(gate)
        success = "tested main push url completed success"
        for kind, initial, result, allowed in [
            ("passed", "", success, True),
            ("error", "", success, False),
            ("missing", "", "", False),
            ("wrong commit", "", "old main push url completed success", False),
            ("other branch", "", "tested topic push url completed success", False),
            ("manual", "", "tested main workflow_dispatch url completed success", False),
            ("pull request", "", "tested main pull_request url completed success", False),
            ("failed", "", "tested main push url completed failure", False),
            ("cancelled", "queued", "tested main push url completed cancelled", False),
            ("waiting", "in_progress", success, True),
        ]:
            with self.subTest(kind=kind):
                waited = self.root / "waited"
                waited.unlink(missing_ok=True)
                self.run_guard(commands, allowed, GITHUB_REPOSITORY="org/lib", GITHUB_SHA="tested",
                               INITIAL=initial, FINAL=result, REPLY_KIND=kind, GITHUB_OUTPUT="output")
                self.assertEqual(waited.exists(), bool(initial))

    def test_quiet_ci_rejects_a_failed_diagnostic_probe(self):
        step = between(WORKFLOW, "- name: Verify redacted Swift Testing reports\n", "\n      - name:")
        self.assertNotIn("if:", step)
        commands = """
make() { test "$*" = diagnostics || return 1; echo marker; return "$STATUS"; }
tee() { /usr/bin/tee "$@"; }
""" + dedent(step.split("run: |\n", 1)[1])
        for status in ("1", "0"):
            self.run_guard(commands, status == "0", STATUS=status, RUNNER_TEMP=str(self.root))
            self.assertEqual((self.root / "diagnostics.log").read_text(), "marker\n")

    def test_diagnostics_require_a_failing_exit_and_two_attachments(self):
        script = (ROOT / "Verification/test-diagnostics.sh").read_text()
        check = between(script, 'files=("$out"/attachments/*)\n', "for heading in")
        for runner, required in [("swift test --package-path", "1"), ("xcodebuild test", "65")]:
            self.assertIn(runner, script)
            result = script.split(runner, 1)[1].split("|| code=$?\n", 1)[1].splitlines()[0]
            for code in ("0", "1", "2", "65"):
                self.run_guard(result, code == required, code=code)
        for count in range(4):
            self.run_guard(f"files=({'x ' * count})\n" + check, count == 2)

    def test_diagnostics_require_both_specific_issues_and_completed_run(self):
        script = (ROOT / "Verification/test-diagnostics.sh").read_text()
        guard = script.split('test "$code" = 1\nfi\n')[1]
        missing = "Expected missing field to be focused (missing)."
        unfocused = "Expected field to be unfocused (condition was false)."
        common = "Actual focus: AXSearchField #1\nRecent attempts: focus, typePrintableASCII\n"
        row = "AXSearchField #1 enabled=true focused=true editable=true frame=(0,0) visible=(0,0)\n"
        first = missing + "\n" + common + row
        second = unfocused + "\n" + common + "Target: " + row + row
        issues = ["Test probeFailure() recorded an issue at Probe.swift:13:18: Issue recorded\n" + first,
                  "Test probeFailure() recorded an issue at Probe.swift:14:18: Issue recorded\n" + second]
        log = "".join(issues) + "PROBE completed\nTest run with 1 test in 0 suites failed after 0.1 seconds with 2 issues.\n"
        reports = self.root / "attachments"
        reports.mkdir()
        for case, output, a, b in [
            ("good", log, first, second),
            ("reordered files", log, second, first),
            ("stopped early", log.split("Test run")[0], first, second),
            ("extra failure", log.replace("2 issues", "3 issues"), first, second),
            ("unrelated source line", log.replace("recorded an issue at Probe.swift:14", "see Probe.swift:14"), first, second),
            ("two headings in one report", log, first + second, common + row),
            ("private value", log, first, second + "sensitive-name"),
        ]:
            with self.subTest(case=case):
                (self.root / "log").write_text(output)
                (reports / "a.txt").write_text(a)
                (reports / "b.txt").write_text(b)
                result = self.run_guard(guard, case in ("good", "reordered files"), out=str(self.root))
                if case == "private value":
                    self.assertIn("private fixture data", result.stderr)
                    self.assertNotIn("sensitive-", result.stdout + result.stderr)

    def test_one_release_asset_requires_review_and_a_single_json_path(self):
        script = (ROOT / "Verification/replay.sh").read_text()
        parse = between(script, 'cd "$(dirname "$0")/.."\n', 'mkdir -p .build/replays')
        verify = """
test "$review" = 1
test "${#reports[@]}" = 1
test "${reports[0]}" = 'saved run.json'
"""
        for args, allowed in [("--report 'saved run.json'", True), ("--report", False),
                              ("--report 'saved run.txt'", False),
                              ("--report 'saved run.json' extra.json", False)]:
            with self.subTest(args=args):
                self.run_guard("set -u\nset -- " + args + "\n" + parse + verify, allowed)

    def test_release_rejects_duplicate_and_empty_reports(self):
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        guard = between(workflow, '          reports=(', '          report="')
        commands = 'reports=(' + guard
        report = self.root / ".build/comparisons/run.a/report.json"
        report.parent.mkdir(parents=True)
        self.run_guard(commands, False)
        report.touch()
        self.run_guard(commands, False)
        report.write_text("{}")
        self.run_guard(commands, True)
        extra = report.parent.with_name("run.b")
        extra.mkdir()
        (extra / report.name).write_text("{}")
        self.run_guard(commands, False)

    def test_release_publishes_only_after_creating_the_tested_tag(self):
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        publish = dedent(workflow.split("  publish:\n", 1)[1].split("run: |\n", 1)[1])
        (self.root / "paired").mkdir()
        commands = """
shasum() { /usr/bin/shasum "$@"; }
gh() {
    echo "$@" >> calls
    case "$*" in
        "api --method POST "*) return "$TAG_RC" ;;
        "api "*) echo "Release notes" ;;
        "run download 42 --repo org/lib --name paired-42-1 --dir paired")
            echo report > paired/report.json
            echo "${MANIFEST:-original}" > paired/report.sha256 ;;
        "release create "*) return 0 ;;
        *) return 1 ;;
    esac
}
""" + publish
        digest = hashlib.sha256("".join(
            f"{hashlib.sha256(value).hexdigest()}  report.{ext}\n"
            for ext, value in [("json", b"report\n"), ("sha256", b"original\n")]
        ).encode()).hexdigest()
        fresh = dict(GITHUB_RUN_ID="42", ARTIFACT="paired-42-1", DIGEST=digest,
                     GITHUB_REPOSITORY="org/lib", GITHUB_SHA="tested", VERSION="0.1.0",
                     REPLAY="url", REQUESTED="true", FRESH="measured")
        for tag_rc in ("0", "1"):
            calls = self.root / "calls"
            calls.write_text("")
            self.run_guard(commands, tag_rc == "0", TAG_RC=tag_rc, **fresh)
            self.assertIn("**Fresh comparisons** measured", (self.root / "notes.md").read_text())
            self.assertIn("./Verification/replay.sh --report", (self.root / "notes.md").read_text())
            steps = calls.read_text().splitlines()
            self.assertIn("Releases/0.1.0.md?ref=tested", steps[0])
            self.assertIn("run download 42", steps[1])
            self.assertIn("ref=refs/tags/0.1.0 -f sha=tested", steps[2])
            if tag_rc == "0":
                self.assertIn("release create 0.1.0 --repo org/lib --verify-tag", steps[3])
                self.assertIn("paired/report.json paired/report.sha256", steps[3])
            else:
                self.assertEqual(len(steps), 3)

        calls.write_text("")
        for key, value in dict(FRESH="", DIGEST="", MANIFEST="changed", REPLAY="", ARTIFACT="other").items():
            self.run_guard(commands, False, TAG_RC="0", **{**fresh, key: value})
            self.assertNotIn("POST", calls.read_text())
        calls.write_text("")
        self.run_guard(commands, True, GITHUB_REPOSITORY="org/lib", GITHUB_SHA="tested",
                       VERSION="0.1.0", TAG_RC="0", REPLAY="url", REQUESTED="false", FRESH="")
        self.assertIn("No foreground comparison requested", (self.root / "notes.md").read_text())
        self.assertNotIn("./Verification/replay.sh --report", (self.root / "notes.md").read_text())
        self.assertNotIn("paired/", calls.read_text())

    def test_runner(self):
        guards = between(WORKFLOW, 'cat "$RUNNER_TEMP/environment.txt"\n', "\n      - name:")
        guards = guards.replace("${{ matrix.os }}", "27")
        guards = re.sub(r"\$\{\{ matrix.os == 27 && '([^']+)' \|\| '[^']+' \}\}", r"\1", guards)
        self.assertNotIn("${{", guards)
        commands = """
git() { echo "$REV"; return "${GIT_RC:-0}"; }
uname() { echo "$ARCH"; return "${ARCH_RC:-0}"; }
sw_vers() { echo "$OS"; return "${OS_RC:-0}"; }
xcodebuild() { printf 'Xcode %s\\nBuild version %s\\n' "$VERSION" "$BUILD"; return "${XCODE_RC:-0}"; }
""" + guards
        good = dict(REV="chosen", ARCH="arm64", OS="27.0.1", VERSION="27.2", BUILD="27B52",
                    EXPECTED_ARCH="arm64", GITHUB_SHA="chosen", XCODE_BUILD="27B52",
                    RUNNER_TEMP=str(self.root), FOREGROUND="true")
        info = self.root / "environment.txt"
        info.write_text("en_US LTR\ncom.apple.keylayout.US\n")
        self.run_guard(commands, True, **good)
        for key, value in dict(REV="other", ARCH="x86_64", OS="26.6.2", VERSION="27.1", BUILD="wrong").items():
            with self.subTest(changed=key):
                self.run_guard(commands, False, **{**good, key: value})
        for key in ("GIT_RC", "ARCH_RC", "OS_RC", "XCODE_RC"):
            with self.subTest(failed=key):
                self.run_guard(commands, False, **{**good, key: "1"})
        for line in info.read_text().splitlines():
            with self.subTest(missing=line):
                info.write_text(line + "\n")
                self.run_guard(commands, False, **good)
                self.run_guard(commands, True, **{**good, "FOREGROUND": "false"})

    def test_sanitizer_runner(self):
        workflow = (ROOT / ".github/workflows/sanitizers.yml").read_text()
        guards = between(workflow, './Verification/comparison-revision.sh "$GITHUB_SHA"\n', 'swift --version')
        commands = """
uname() { echo "$ARCH"; return "${ARCH_RC:-0}"; }
sw_vers() { echo "$OS"; return "${OS_RC:-0}"; }
xcodebuild() {
    [[ "$DEVELOPER_DIR" == "/Applications/Xcode_$VERSION.app/Contents/Developer" ]] || return 1
    printf 'Xcode %s\\nBuild version %s\\n' "$VERSION" "$BUILD"
    return "${XCODE_RC:-0}"
}
""" + guards
        for target, version, build in [("15", "26.3", "17C529"), ("26", "26.6", "17F113"), ("27", "27.2", "27B52")]:
            with self.subTest(target=target):
                good = dict(TARGET=target, OS=target + ".1", ARCH="arm64", VERSION=version, BUILD=build)
                self.run_guard(commands, True, **good)
                for key, value in dict(TARGET="other", OS="14.1", ARCH="x86_64", VERSION="26.1",
                                       BUILD="wrong", ARCH_RC="1", OS_RC="1", XCODE_RC="1").items():
                    with self.subTest(changed=key):
                        self.run_guard(commands, False, **{**good, key: value})

    def test_artifact(self):
        guards = between(WORKFLOW, 'make compare 2>&1 | tee "$RUNNER_TEMP/compare.log"', './Verification/visible-inputs.sh')
        commands = 'plutil() { echo "$REV"; return "${READ_RC:-0}"; }\n' + guards[guards.index('reports=('):]
        report = self.root / ".build/comparisons/run.a/report.json"
        report.parent.mkdir(parents=True)
        for name, body, manifest, revision, copies in [
            ("good", "{}", "digest", "chosen", 1),
            ("failed extraction", "{}", "digest", "chosen", 1),
            ("empty report", "", "digest", "chosen", 1),
            ("empty manifest", "{}", "", "chosen", 1),
            ("other revision", "{}", "digest", "other", 1),
            ("duplicate", "{}", "digest", "chosen", 2),
        ]:
            with self.subTest(case=name):
                report.write_text(body)
                report.with_suffix(".sha256").write_text(manifest)
                if copies == 2:
                    extra = report.parent.with_name("run.b")
                    extra.mkdir()
                    (extra / report.name).write_text(body)
                self.run_guard(commands, name == "good", GITHUB_SHA="chosen", REV=revision,
                               READ_RC="1" if name == "failed extraction" else "0")

    def test_notebook_architecture(self):
        text = (ROOT / "Verification/Integration/run.sh").read_text()
        commands = 'uname() { echo "$ARCH"; return "${ARCH_RC:-0}"; }\n' + between(
            text, 'cd "$(dirname "$0")/../.."', "mkdir -p .build/integration")
        self.run_guard(commands, True, ARCH="arm64")
        self.run_guard(commands, False, ARCH="x86_64")
        self.run_guard(commands, False, ARCH="arm64", ARCH_RC="1")

    def test_hidden_nib(self):
        text = (ROOT / "Verification/Independent/check.sh").read_text()
        guards = between(text, 'copy="HiddenForms/$(basename "$file")"', "xcrun ibtool")
        for count in [0, 1, 2]:
            with self.subTest(windows=count):
                (self.root / "sample.xib").write_text('<window title="Test"/>\n' * count)
                self.run_guard(guards, count == 1, file="sample.xib", copy="out.xib")


if __name__ == "__main__":
    unittest.main()
