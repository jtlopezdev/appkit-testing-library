# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Compare two generations of hidden Moon Rabbit tests against the same released library."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tempfile

from study import ROOT, export, replace, toolchain, warning_count


RELEASE = "b76bf3c805af9829415c62b063ce4062f0f9ff37"
EARLIER = "a742d450f007f6c779cc9742d4cf3f197e8389ba"
MOON = "c6e126d2bb9e1882566f7e7d26ea17a366a7e8c2"
TERM = "ba1640d6417e5878fd41c653e4ccc60a6b375e39"
FIND = "findFeedbackKeepsTheQuerySelectedForReplacement()"
PICKER = "longPickerLabelsLeaveRoomForSplitPositionAndStatus(width:)"
BADGE = "tabBadgesRenderTheSameMarksInEveryTheme(_:)"

# Require the exact failing expressions in every affected argument, including
# repeated checks during feedback. Ignore Xcode's descriptions of actual values.
def issues(*expressions):
    return tuple("Expectation failed: " + expression for expression in expressions)


MISSING_NAME = ('Caught error: No match for AXTextField (AXSearchField) named "Find in Terminal".',)
STALE_BADGE = issues('try image.read().name == "Result Ready"', "badge.toolTip == label",
                     "badge.accessibilityLabel() == label", "image.accessibilityDescription == label",
                     "actual == expected")
MESSAGES = issues('messages == ["No matches"]') * 2
RECORDED = issues('try recorder.messages(in: host) == ["No matches"]') * 3
WINDOW = issues("window === expectedWindow")
EARLIER_SELECTION = (issues('try field.textSelection.text == "café 🐇"') * 2 +
                     issues('try search.read().value == "oo"', 'bar.searchText == "oo"'))
CONVERTED_SELECTION = (issues("selection.text == query",
                              "selection.range == NSRange(location: 0, length: query.utf16.count)") * 2 +
                       issues('try host.searchField("Find in Terminal").atLookup.value == "oo"', 'bar.searchText == "oo"'))
EXPECTED = {
    "healthy": (None, None, None),
    "name": (FIND, MISSING_NAME, MISSING_NAME),
    "duplicate": (FIND, MESSAGES, RECORDED),
    "selection": (FIND, EARLIER_SELECTION, CONVERTED_SELECTION),
    "picker": (PICKER, issues("layout.frame.width >= requiredWidth - 1"),
               issues("layout.isFullyVisible", "layout.frame.width >= layout.intrinsicWidth - 1")),
    "badge": (BADGE, STALE_BADGE, STALE_BADGE),
    "destination": (FIND, None, WINDOW + RECORDED),
    "extraDestination": (FIND, MESSAGES, WINDOW),
    "restored": (None, None, None),
}


def cases_in(nodes):
    for node in nodes:
        if node["nodeType"] == "Test Case":
            yield node
        else:
            yield from cases_in(node.get("children", []))


def check_results(change, code, summary, nodes):
    affected, earlier, converted = EXPECTED[change]
    cases = list(cases_in(nodes))
    by_id = {case["nodeIdentifier"]: case for case in cases}
    if len(cases) != 6 or len(by_id) != 6:
        raise ValueError("Expected six distinct component tests")
    failed = []
    for suite, signal in [("Earlier", earlier), ("Converted", converted)]:
        for method, count in [(FIND, 0), (PICKER, 3), (BADGE, 5)]:
            key = f"{suite}/{method}"
            case = by_id.get(key, {})
            arguments = [c for c in case.get("children", []) if c["nodeType"] == "Arguments"]
            labels = {arg["name"] for arg in arguments}
            if len(arguments) != count or len(labels) != count:
                raise ValueError(f"Missing or repeated arguments for {key}")
            if method == PICKER and labels != {"280.0", "296.0", "336.0"}:
                raise ValueError("Unexpected picker widths")
            if method == BADGE:
                themes = {match[1] for label in labels
                          if (match := re.match(r'TerminalTheme\(rawValue: "([^"]+)",', label))}
                if themes != {"jupiterClover", "marsAfterglow", "mercuryMist", "moonRabbit", "venusRibbon"}:
                    raise ValueError("Unexpected badge themes")
            expected = "Failed" if method == affected and signal else "Passed"
            for row in [case, *arguments]:
                if row.get("result") != expected:
                    raise ValueError(f"Expected {key} to be {expected} for {change}")
                found = [c["name"].splitlines()[0] for c in row.get("children", [])
                         if c["nodeType"] == "Failure Message"]
                required_issues = signal if expected == "Failed" and (not arguments or row is not case) else ()
                if sorted(found) != sorted(required_issues):
                    raise ValueError(f"Unexpected assertions in {key} for {change}")
            if case["result"] == "Failed":
                failed.append(suite)
    required = dict(result="Failed" if failed else "Passed", totalTestCount=6, skippedTests=0,
                    expectedFailures=0, failedTests=len(failed), passedTests=6 - len(failed))
    if code != (65 if failed else 0) or any(summary.get(k) != v for k, v in required.items()):
        raise ValueError(f"Unexpected Xcode completion for {change}")
    # Some Xcode versions omit the failure list. When present, its identities
    # must agree with the exact expressions checked in the test tree.
    if "testFailures" in summary:
        failures = summary["testFailures"]
        if (not isinstance(failures, list) or len(failures) != len(failed)
                or {item.get("testIdentifierString") for item in failures if isinstance(item, dict)}
                != {f"{suite}/{affected}" for suite in failed}):
            raise ValueError(f"Xcode summary and test tree disagree for {change}")
    return dict(change=change, failed=failed, runtimeWarningCount=warning_count(summary))


def effectiveness(rows):
    """Group only complete, assertion-checked outcomes. Never count controls as defects."""
    if [row["change"] for row in rows] != list(EXPECTED):
        raise ValueError("Incomplete comparison")
    totals = {"Earlier": 0, "Converted": 0}
    by_method = {f"{suite}/{method}": 0 for suite in totals for method in (FIND, PICKER, BADGE)}
    detected = {}
    for row in rows:
        change = row["change"]
        method, earlier, converted = EXPECTED[change]
        # check_results rejects a failure in any other method, an unrelated
        # expression or a missing argument. Require an observed effect too.
        required = [suite for suite, signal in zip(totals, (earlier, converted)) if signal]
        if row["failed"] != required or (method and not row["failed"]):
            raise ValueError(f"Unverified effect for {change}")
        if method:
            detected[change] = []
            for suite in row["failed"]:
                key = f"{suite}/{method}"
                detected[change].append(key)
                by_method[key] += 1
                totals[suite] += 1
    return dict(distinctDefects=len(detected), bySuite=totals, byMethod=by_method, detectedBy=detected)


def suite_source(repo, revision, suite):
    def read(name):
        return subprocess.check_output(["git", "-C", repo, "show", f"{revision}:Tests/{name}.swift"], text=True)

    # The original suite also has window journeys. Copy only the three
    # component methods and their helpers, unchanged, into separate suites.
    start = "extension TerminalWindowTests {"
    find = read("TerminalFindRecoveryTests").split(start)[1].split("    @Test\n    func narrowPanes")[0]
    picker = read("TerminalPanePickerLayoutTests").split(start)[1].rsplit("}", 1)[0]
    theme = read("TerminalThemeChromeTests")
    badge = theme[theme.index("    @Test(arguments: TerminalTheme.allCases)"):theme.index("    @Test func splitEdge")]
    bitmap = theme[theme.index("    func bitmap("):theme.index("    private func dividerColor(")]
    body = find + picker + badge + bitmap
    if body.count("@Test") != 3:
        raise ValueError(f"Expected three isolated tests in {suite}")
    return ("import AppKit\nimport AppKitTesting\nimport Testing\n@testable import MoonRabbit\n"
            f"@testable import SwiftTerm\n@MainActor @Suite(.serialized) struct {suite} {{\n" + body + "\n}\n")


def prepare(repo, work):
    app = work / "consumer"
    library = work / "appkit-testing-library"
    export(ROOT, RELEASE, library)
    export(repo, MOON, app)
    scheme = app / "MoonRabbit.xcodeproj/xcshareddata/xcschemes/MoonRabbit.xcscheme"
    if 'key="MOON_RABBIT_TEST_HOST" value="1" isEnabled="YES"' not in scheme.read_text():
        raise ValueError("Expected the Moon Rabbit test host")
    if (app / "Config/SwiftTermRevision").read_text().strip() != TERM:
        raise ValueError("Unexpected SwiftTerm revision")
    term = Path(".build/Dependencies/SwiftTerm")
    export(repo / term, TERM, app / term)
    shutil.copytree(repo / ".build/SourcePackages", work / "packages", symlinks=True)
    replace(app / "MoonRabbit.xcodeproj/project.pbxproj", '''isa = XCRemoteSwiftPackageReference;
            repositoryURL = "https://github.com/jtlopezdev/appkit-testing-library.git";
            requirement = {kind = upToNextMinorVersion; minimumVersion = 0.3.0; };'''.replace("    ", "\t"),
            f'isa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = "{library}";')
    tests = app / "Tests"
    tests.rename(work / "upstreamTests")
    tests.mkdir()
    for suite, revision in [("Earlier", EARLIER), ("Converted", MOON)]:
        (tests / f"{suite}.swift").write_text(suite_source(repo, revision, suite))
    return app


def run(work, app, change):
    result = work / f"{change}.xcresult"
    cmd = ["xcodebuild", "test", "-project", "MoonRabbit.xcodeproj", "-scheme", "MoonRabbit",
           "-derivedDataPath", work / "data", "-clonedSourcePackagesDirPath", work / "packages",
           "-skipPackageUpdates", "-destination", f"platform=macOS,arch={platform.machine()}", "ONLY_ACTIVE_ARCH=YES",
           "-parallel-testing-enabled", "NO", "-resultBundlePath", result]
    with (work / f"{change}.log").open("w") as log:
        code = subprocess.run(cmd, cwd=app, stdout=log, stderr=subprocess.STDOUT).returncode
    if code not in (0, 65):
        raise ValueError(f"Xcode stopped during {change} (exit {code}). See {change}.log")

    def read(kind):
        return json.loads(subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", kind,
                                                   "--path", result]))
    return check_results(change, code, read("summary"), read("tests")["testNodes"])


def compare(work, app):
    source = app / "Sources"
    find = source / "SwiftTerm/TerminalFindControls.swift"
    request = "announce(window, message)"
    other = '''let other = NSWindow(contentRect: .init(x: 0, y: 0, width: 240, height: 80),
                styleMask: .titled, backing: .buffered, defer: false)
            other.isReleasedWhenClosed = false
            defer { other.close() }
            announce(other, message)'''
    guard = "guard feedback.stringValue != message else { return }"
    changes = {
        "name": (find, 'field.cell?.setAccessibilityLabel("Find in Terminal")', 'field.cell?.setAccessibilityLabel("Other")'),
        "duplicate": (find, request, request + "\n            " + request),
        "selection": (find, guard, "field.currentEditor()?.selectedRange = NSRange(location: 0, length: 0)\n        " + guard),
        "picker": (source / "TerminalPanePickerCell.swift", "let availability =",
                   "state?.widthAnchor.constraint(equalToConstant: 24).isActive = true\n        let availability ="),
        "badge": (source / "TerminalTabBadge.swift", "self.content = content\n        applyContent(theme)",
                  "self.content = content"),
        "destination": (find, request, other),
        "extraDestination": (find, request, request + "\n            " + other),
    }
    yield run(work, app, "healthy")
    for name, (file, old, new) in changes.items():
        original = file.read_bytes()
        try:
            replace(file, old, new)
            observation = run(work, app, name)
        finally:
            file.write_bytes(original)
        yield observation
    yield run(work, app, "restored")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    args = parser.parse_args()
    folder = ROOT / ".build"
    folder.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="moon-tests.", dir=folder))
    print(work, flush=True)
    # Leave a separate marker on any interruption, even a toolchain or build
    # failure. Do not write a partial score or include private failure text.
    pending = work / "inconclusive.json"
    pending.write_text(json.dumps(dict(status="inconclusive", completed=[])) + "\n")
    before = toolchain()
    results = []
    for row in compare(work, prepare(args.checkout.resolve(), work)):
        results.append(row)
        pending.write_text(json.dumps(dict(status="inconclusive", completed=[r["change"] for r in results])) + "\n")
        print(f"VERIFIED  {row['change']}: six tests, {len(row['failed'])} predicted failures.", flush=True)
    if toolchain() != before:
        raise ValueError("Incomplete comparison or toolchain change")
    report = dict(revision=RELEASE, moonRabbit=MOON, earlierTests=EARLIER, swiftTerm=TERM, **before,
                  date=datetime.now(timezone.utc).isoformat(timespec="seconds"), observations=results,
                  effectiveness=effectiveness(results))
    (work / "comparison.json").write_text(json.dumps(report, indent=2) + "\n")
    pending.unlink()
