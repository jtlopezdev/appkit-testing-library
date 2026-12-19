# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
"""Exercise the checked-in preconditions with macOS Bash and harmless fixtures."""

import json
import os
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

    def test_only_successful_main_pushes_can_publish(self):
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        caller = WORKFLOW.split("\n  release:\n", 1)[1]
        self.assertIn("needs: check", caller)
        self.assertIn("github.event_name == 'push' && github.ref == 'refs/heads/main'", caller)
        self.assertIn("uses: ./.github/workflows/release.yml", caller)
        self.assertIn("github.event_name == 'push' || inputs.compare", WORKFLOW)
        self.assertIn("workflow_call:", workflow)
        self.assertIn("labeled, unlabeled", workflow)
        self.assertIn("pull-requests: read", caller)
        self.assertIn("pull-requests: read", workflow.split("  validate:")[0])
        plan = workflow.split("  validate:")[0]
        self.assertRegex(plan, r"release-drafter/release-drafter@[0-9a-f]{40}")
        self.assertIn("dry-run: true", plan)
        self.assertIn("commitish: ${{ github.sha }}", plan)
        self.assertIn("steps.drafter.outputs.resolved_version", plan)
        self.assertIn("steps.drafter.outputs.body", plan)
        self.assertNotIn("write", plan)
        self.assertIn("queue: max", workflow)
        self.assertNotIn("workflow_run:", workflow)
        self.assertNotIn("pull_request_target", workflow)
        self.assertNotIn("workflow_dispatch", workflow)
        self.assertIn("swift package diagnose-api-breaking-changes", workflow)
        publish = workflow.split("\n  publish:\n", 1)[1]
        self.assertIn("needs: [plan, validate]", publish)
        self.assertIn("github.event_name == 'push' && github.ref == 'refs/heads/main'", publish)
        self.assertIn("needs.validate.result == 'success'", publish)
        self.assertEqual(workflow.count("contents: write"), 1)
        self.assertNotIn("checkout@", publish)
        self.assertIn("actions/download-artifact@", publish)
        self.assertIn("artifact-ids: ${{ needs.validate.outputs.artifact", publish)
        self.assertIn("digest-mismatch: error", publish)
        self.assertIn("steps.upload.outputs.artifact-id", workflow)
        uploaded = between(workflow, "          path: |", "          if-no-files-found:")
        self.assertEqual(uploaded.strip().splitlines(), [
            "${{ runner.temp }}/paired/" + name for name in ("report.json", "report.sha256", "report.defects.md")
        ])
        self.assertIn('comparison-revision.sh "$GITHUB_SHA"', workflow)

    def test_documentation_deploys_only_tagged_archives_after_release(self):
        build = between(WORKFLOW, "\n  reference:\n", "\n  pages:\n")
        deploy = WORKFLOW.split("\n  pages:\n", 1)[1]
        self.assertIn("needs: release", build)
        self.assertIn("github.event_name == 'push' && github.ref == 'refs/heads/main'", build)
        self.assertIn("fetch-depth: 0", build)
        self.assertIn("persist-credentials: false", build)
        self.assertNotIn("ref: main", build)
        self.assertIn("run: ./Verification/docs-site.sh --releases", build)
        self.assertIn("path: .build/docs-site/appkit-testing-library", build)
        self.assertNotIn("write", build)
        self.assertIn("needs: reference", deploy)
        self.assertNotIn("checkout@", deploy)
        self.assertIn("pages: write", deploy)
        self.assertIn("id-token: write", deploy)
        self.assertRegex(build, r"actions/upload-pages-artifact@[0-9a-f]{40}")
        self.assertRegex(deploy, r"actions/deploy-pages@[0-9a-f]{40}")

    def test_an_older_pages_build_cannot_replace_newer_release_docs(self):
        self.assertIn("run: make docs-site", WORKFLOW)
        pages = WORKFLOW.split("\n  pages:\n", 1)[1]
        self.assertIn("queue: max", pages)
        self.assertIn("if: steps.current.outputs.publish == 'true'", pages)
        guard = between(pages, "id: current", "      - id: deploy").split("run: |\n", 1)[1]
        commands = 'gh() { echo "$LATEST"; return "$STATUS"; }\n' + dedent(guard)
        for latest, status, publish in [("0.5.0", "0", True), ("0.6.0", "0", False), ("0.5.0", "1", False)]:
            output = self.root / "outputs"
            output.write_text("")
            self.run_guard(commands, status == "0", GITHUB_REPOSITORY="org/repo", GITHUB_OUTPUT=str(output),
                           LATEST=latest, STATUS=status, BUILT="0.5.0")
            self.assertEqual("publish=true" in output.read_text(), publish)

    def test_release_decision(self):
        # Run the checked-in shell against local Git history, supplying the
        # outputs of GitHub and Release Drafter without network access.
        workflow = (ROOT / ".github/workflows/release.yml").read_text()
        base = between(workflow, "id: base", "\n      - name: Resolve").split("run: |\n", 1)[1]
        decision = between(workflow, "id: version", "\n  validate:").split("run: |\n", 1)[1]
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1", GITHUB_EVENT_PATH="event.json",
                   GITHUB_OUTPUT="outputs", GITHUB_STEP_SUMMARY="summary", OPTIONS="Release options")

        def git(*args):
            return subprocess.check_output(["git", *args], cwd=self.root, env=env, text=True,
                                           stderr=subprocess.PIPE).strip()

        def commit(path, contents="change"):
            file = self.root / path
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text(contents)
            git("add", path)
            git("commit", "-qm", "Ordinary merge")

        def check(expected="", *, resolved="0.3.10", latest="0.3.9", changes="#42", error=False,
                  labels=None, notes=False, compatible=False):
            output = self.root / "outputs"
            output.write_text("")
            pr = {"labels": [{"name": name} for name in (labels or [])]}
            (self.root / "event.json").write_text(json.dumps({"pull_request": pr}))
            gh = 'gh() { [[ "$*" == "release view --json tagName --jq .tagName" ]] || return 1; echo "$LATEST"; }\n'
            settings = dict(env, LATEST=latest, PREVIOUS=latest, VERSION=resolved, CHANGES=changes,
                            GITHUB_EVENT_NAME="push" if labels is None else "pull_request",
                            PR_BASE="" if labels is None else git("rev-parse", "HEAD^"))
            for script in (gh + dedent(base), dedent(decision)):
                result = subprocess.run(["/bin/bash", "-eo", "pipefail", "-c", script],
                                        cwd=self.root, env=settings, capture_output=True, text=True)
                fields = dict(row.split("=", 1) for row in output.read_text().splitlines())
                if result.returncode or not fields.get("base"):
                    break
                settings["BASE"] = fields["base"]
            self.assertEqual(result.returncode != 0, error, result.stderr)
            self.assertEqual(fields.get("version", ""), expected)
            self.assertEqual(fields.get("compatible") == "true", compatible)
            if expected:
                self.assertEqual(fields["previous"], latest)
                self.assertEqual(fields["base"], git("rev-parse", latest))
                self.assertEqual(fields.get("notes") == "true", notes)

        git("init", "-qb", "main")
        git("config", "user.name", "Example")
        git("config", "user.email", "test@example.org")
        commit("Sources/AppKitTesting/Button.swift", "original")
        git("tag", "0.3.9")
        check()
        commit("Examples/Tags/Package.swift")
        commit(".github/workflows/release.yml")
        commit("Tests/Example.swift")
        check()
        commit("Sources/AppKitTesting/Button.swift")
        check(labels=[], compatible=True)
        check(labels=["bug", "release:patch"], compatible=True)
        check(labels=["release:minor"])
        check(labels=["release:major"])
        check(labels=["release:none"])
        check(labels=["release:minor", "release:none"], error=True)
        check(labels=["release:typo"], error=True)
        check(changes="")  # Drafter excluded every merged PR.
        check("0.3.10", compatible=True)
        check("0.4.0", resolved="0.4.0")
        check("1.0.0", resolved="1.0.0")
        commit("Migration.md")  # A later green push includes earlier package changes.
        check("0.4.0", resolved="0.4.0", changes="#41\n#42")
        check(labels=[])  # Preview only the PR's own tree change.
        for latest in ("", "0.3.8", "v0.3.9", "0.3.09", "0.3.9\nversion=bad"):
            check(latest=latest, error=True)
        for invalid in ("", "0.3.9", "0.2.0", "v0.4.0", "0.03.10", "1.0.0\nversion=bad"):
            check(resolved=invalid, error=True)
        commit("Sources/AppKitTesting/Button.swift", "original")
        check()  # Reverted.
        git("rm", "-q", "Sources/AppKitTesting/Button.swift")
        git("commit", "-qm", "Deletion")
        check("0.3.10", compatible=True)
        commit("Releases/0.3.10.md")
        check("0.3.10", notes=True, compatible=True)
        check(resolved="0.4.0", error=True)
        git("tag", "0.3.10")
        check(error=True)  # Tagged but publication is incomplete.
        commit("Package@swift-6.2.swift")
        check(latest="0.3.10", resolved="0.3.11", error=True)
        check("1.0.0", latest="0.3.10", resolved="1.0.0")
        git("tag", "1.0.0")
        commit("Sources/Next.swift")
        check("1.1.0", latest="1.0.0", resolved="1.1.0", compatible=True)
        check("2.0.0", latest="1.0.0", resolved="2.0.0")
        git("checkout", "-q", "0.3.9")
        check(latest="1.0.0")  # Old run finishes after publication.
        commit("Sources/New.swift")
        check(latest="1.0.0", error=True)  # Unrelated branch.

    def test_release_notes_distinguish_comparisons_from_replay(self):
        for path in (ROOT / "Releases").glob("[0-9]*.md"):
            notes = path.read_text()
            for heading in ("Fresh comparisons", "Replay", "Defects", "Visible coverage", "Differences"):
                with self.subTest(release=path.stem, section=heading):
                    self.assertRegex(notes, rf"(?m)^- \*\*{heading}\*\* \S")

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

    def test_diagnostics_require_a_failing_exit_and_seven_attachments(self):
        script = (ROOT / "Verification/test-diagnostics.sh").read_text()
        check = between(script, 'files=("$out"/attachments/*)\n', "for heading in")
        for runner, required in [("swift test --package-path", "1"), ("xcodebuild test", "65")]:
            self.assertIn(runner, script)
            result = script.split(runner, 1)[1].split("|| code=$?\n", 1)[1].splitlines()[0]
            for code in ("0", "1", "2", "65"):
                self.run_guard(result, code == required, code=code)
        for count in range(9):
            self.run_guard(f"files=({'x ' * count})\n" + check, count == 7)

    def test_diagnostics_require_specific_issues_and_completed_run(self):
        script = (ROOT / "Verification/test-diagnostics.sh").read_text()
        guard = script.split('test "$code" = 1\nfi\n')[1]
        missing = "Expected missing field to be focused (missing)."
        unfocused = "Expected field to be unfocused (condition was false)."
        common = "Actual focus: AXSearchField #1\nRecent attempts: focus, typePrintableASCII\n"
        row = "AXSearchField #1 enabled=true focused=true editable=true frame=(0,0) visible=(0,0)\n"
        first = missing + "\n" + common + row
        second = unfocused + "\n" + common + "Target: " + row + row
        third = ("Expected status to fit (condition was false).\n" + common + row
                 + "Target: AXStaticText #2\navailable=(16.0, 28.0) estimate=exceedsAvailableSpace truncated=unknown\n")
        fourth = "Expected status callback to succeed (observation threw).\n" + common + row + "Target: stale\n"
        fifth = ("Expected status is current (stale).\n" + common + row
                 + "Target: stale\navailable=(16.0, 28.0)\n")
        sixth = "Expected callback is available (observation threw).\n" + common + row
        seventh = "Expected document has focus (condition was false).\n" + common + row + "Target: AXTextArea #2\n"
        attachments = [first, second, third, fourth, fifth, sixth, seventh]
        issues = [f"Test probeFailure() recorded an issue at Probe.swift:{line}:18: Issue recorded\n" + report
                  for line, report in zip((20, 21, 30, 37, 51, 55, 62), attachments)]
        log = "".join(issues) + "PROBE completed\nTest run with 1 test in 0 suites failed after 0.1 seconds with 7 issues.\n"
        reports = self.root / "attachments"
        reports.mkdir()
        for case, output, files in [
            ("good", log, attachments),
            ("reordered files", log, attachments[::-1]),
            ("stopped early", log.split("Test run")[0], attachments),
            ("extra failure", log.replace("7 issues", "8 issues"), attachments),
            ("unrelated line", log.replace("recorded an issue at Probe.swift:21", "see Probe.swift:21"), attachments),
            ("two headings in one report", log, [first + second, common + row, *attachments[2:]]),
            ("private value", log, [first, second + "sensitive-name", *attachments[2:]]),
            ("remeasured label", log, [first, second, third.replace("16.0", "128.0"), *attachments[3:]]),
            ("missing estimate", log, [first, second, third.replace("estimate=", ""), *attachments[3:]]),
            ("private error", log, [*attachments[:3], fourth + "sensitive-error", *attachments[4:]]),
            ("missing stale target", log, [*attachments[:3], fourth.replace("Target: stale", ""), *attachments[4:]]),
            ("lost layout", log, [*attachments[:4], fifth.replace("16.0", "128.0"), sixth, seventh]),
            ("wrong target", log, [*attachments[:6], seventh.replace("AXTextArea", "AXSearchField")]),
            ("wrong caller", log.replace("Probe.swift:62", "ExpectUI.swift:62"), attachments),
        ]:
            with self.subTest(case=case):
                (self.root / "log").write_text(output)
                for index, contents in enumerate(files):
                    (reports / f"{index}.txt").write_text(contents)
                result = self.run_guard(guard, case in ("good", "reordered files"), out=str(self.root))
                if case in ("private value", "private error"):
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
        for folder in ("paired", "published"):
            (self.root / folder).mkdir()
        commands = """
cmp() { /usr/bin/cmp "$@"; }
gh() {
    echo "$@" >> calls
    case "$*" in
        "release view --repo org/lib "*) echo "${LATEST:-0.3.0}" ;;
        "release view 0.3.1 --repo org/lib "*) echo "${PUBLISHED:-0.3.1}" ;;
        "api repos/org/lib/git/ref/tags/0.3.0 "*) echo "${CURRENT:-$BASE}" ;;
        "api repos/org/lib/git/ref/tags/0.3.1 "*) echo "${TARGET:-$GITHUB_SHA}" ;;
        "api --method POST repos/org/lib/git/refs "*) return "$TAG_RC" ;;
        "api repos/org/lib/contents/Releases/"*) echo "Release notes" ;;
        "release create "*) return "${CREATE_RC:-0}" ;;
        "release download "*)
            echo "${DOWNLOADED:-report}" > published/report.json
            echo original > published/report.sha256
            echo "${DETECTIONS:-table}" > published/report.defects.md ;;
        *) return 1 ;;
    esac
}
""" + publish
        sha = "a" * 40
        fresh = dict(GITHUB_RUN_ID="42", GITHUB_REPOSITORY="org/lib",
                     GITHUB_SERVER_URL="https://example.org", GITHUB_SHA=sha, VERSION="0.3.1",
                     PREVIOUS="0.3.0", BASE="b" * 40, REVIEWED="false", FRESH="measured", TAG_RC="0")
        calls = self.root / "calls"
        notes = self.root / "notes.md"
        (self.root / "paired/report.json").write_text("report\n")
        (self.root / "paired/report.sha256").write_text("original\n")
        (self.root / "paired/report.defects.md").write_text("table\n")

        def run(allowed, **changes):
            calls.write_text("")
            self.run_guard(commands, allowed, **{**fresh, **changes})
            return calls.read_text()

        create = "api --method POST repos/org/lib/git/refs"
        for reviewed in ("true", "false"):
            steps = run(True, REVIEWED=reviewed)
            body = notes.read_text()
            self.assertIn("**Fresh comparisons** measured", body)
            self.assertIn("./Verification/replay.sh --report", body)
            self.assertIn(sha, body)
            self.assertIn("https://example.org/org/lib/actions/runs/42", body)
            for label in ("Fresh comparisons", "Replay", "Defects", "Visible coverage", "Differences"):
                self.assertIn(f"**{label}**", body)
            if reviewed == "true":
                self.assertIn(f"Releases/0.3.1.md?ref={sha}", steps)
                self.assertIn("Release notes", body)
            else:
                self.assertNotIn("contents/Releases", steps)
            self.assertLess(steps.index(create), steps.index("release create"))
            self.assertIn(f"ref=refs/tags/0.3.1 -f sha={sha}", steps)
            self.assertIn("release create 0.3.1 --repo org/lib --verify-tag", steps)
            self.assertIn("--generate-notes --notes-start-tag 0.3.0", steps)
            self.assertIn("paired/report.json paired/report.sha256 paired/report.defects.md", steps)
            self.assertIn("/releases/download/0.3.1/report.defects.md", body)
            self.assertIn("release download 0.3.1", steps)
            self.assertEqual(steps.count(create), 1)
        for key, value in dict(FRESH="", LATEST="0.4.0", CURRENT="other").items():
            steps = run(False, **{key: value})
            self.assertNotIn(create, steps)
            self.assertNotIn("release create", steps)
        for key, value in dict(TAG_RC="1", TARGET="unrelated").items():
            steps = run(False, **{key: value})
            self.assertIn(create, steps)
            self.assertNotIn("release create", steps)
        for key, value in dict(CREATE_RC="1", DOWNLOADED="changed", DETECTIONS="changed", PUBLISHED="draft").items():
            steps = run(False, **{key: value})
            self.assertEqual(steps.count(create), 1)
            self.assertEqual(steps.count("release create"), 1)
        (self.root / "paired/report.sha256").write_text("")
        self.assertNotIn(create, run(False))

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
