# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Challenge a production menu in Moon Rabbit's hidden test host."""
import argparse
import fcntl
import json
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

from compare_tests import cases_in
from study import ROOT, export, replace, toolchain, warning_count


MOON = "ce3458193d2973bae1d9171f036e5d45c276e1c0"
TERM = "2766371d5a3c10fb83bae99da2843ff48fb5ca59"
SUITE = "TerminalHostedAccessibilityTests"
MISSING = 'Caught error: No match for AXTextField (AXSearchField) named "Find in Terminal".'
FAILURES = {SUITE + "/" + method for method in (
    "hostedFindDismissalRestoresTheOriginalSplitPane()", "hostedFindFeedbackInNarrowSplit()",
    "hostedReturnToLiveAfterDismissingFind()")}
METHODS = {
    "hostedCopyActivityDecisions()": [],
    "hostedClipboardDenialsPreserveTheBoardAndShellInput()": [],
    "hostedSwitchAndClosePanes()": [],
    "hostedFindDismissalRestoresTheOriginalSplitPane()": [],
    "hostedCopyAtTheMargin(literal:)": ["false", "true"],
    "hostedReturnToLiveAfterDismissingFind()": [],
    "hostedCloseDecision()": [],
    "hostedFileDestination(long:)": ["false", "true"],
    "hostedActivityExport()": [],
    "hostedActivityRequest(_:)": ['"Clear Events"', '"Done"', '"Pause Recording"', '"Resume Recording"'],
    "hostedPickerFiltersAndDismisses(accept:)": ["false", "true"],
    "pickerRefreshKeepsTheVisibleCellAndUpdatesItsAccessibleTitle()": [],
    "aTitleThatStopsMatchingLosesSelectionEvenIfItImmediatelyReturns()": [],
    "pickerPresentsTheLatestTitleWhenAnOffscreenRowScrollsIntoView()": [],
    "replacingAPaneWithAnIdenticalLabelDoesNotTransferSelection()": [],
    "hostedKeptSelectionWrap()": [],
    "hostedKeptSearchAndCopy()": [],
    "hostedFindFeedbackInNarrowSplit()": [],
    "hostedMarginRoutesTypingToTheHitPane()": [],
}


def check_results(detected, code, summary, nodes):
    failures = FAILURES if detected else set()
    total = len(METHODS)
    expected = dict(result="Failed" if failures else "Passed", passedTests=total - len(failures),
                    failedTests=len(failures), totalTestCount=total, skippedTests=0, expectedFailures=0)
    if code != (65 if failures else 0) or any(summary.get(k) != v for k, v in expected.items()):
        raise ValueError("Unexpected Xcode completion or failure count")
    if "testFailures" in summary:
        failed = sorted(f.get("testIdentifierString", "") for f in summary["testFailures"])
        if failed != sorted(failures):
            raise ValueError("Xcode reported different failed tests")
    cases = list(cases_in(nodes))
    by_id = {case["nodeIdentifier"]: case for case in cases}
    if len(cases) != total or len(by_id) != total:
        raise ValueError("Missing or duplicate hosted test")
    for name, labels in METHODS.items():
        key = SUITE + "/" + name
        case = by_id.get(key, {})
        children = case.get("children", [])
        if case.get("result") != ("Failed" if key in failures else "Passed"):
            raise ValueError(f"Unexpected result for {name}")
        if key in failures:
            if (len(children) != 1 or children[0]["nodeType"] != "Failure Message"
                    or children[0]["name"].partition("\n")[0] != MISSING):
                raise ValueError(f"Unexpected failure in {name}")
        elif (any(c["nodeType"] != "Arguments" or c["result"] != "Passed" for c in children)
              or sorted(c["name"] for c in children) != sorted(labels)):
            raise ValueError(f"Unexpected arguments or issues in {name}")
    return warning_count(summary)


def prepare(repo, work, *, moon=MOON):
    app = work / "consumer"
    export(repo, moon, app)
    scheme = app / "MoonRabbit.xcodeproj/xcshareddata/xcschemes/MoonRabbit.xcscheme"
    if 'key="MOON_RABBIT_TEST_HOST" value="1" isEnabled="YES"' not in scheme.read_text():
        raise ValueError("Missing the hidden test host")
    if (app / "Config/SwiftTermRevision").read_text().strip() != TERM:
        raise ValueError("Unexpected SwiftTerm revision")
    term = Path(".build/Dependencies/SwiftTerm")
    export(repo / term, TERM, app / term)
    cache = repo / ".build/SourcePackages"
    packages = work / "packages"
    shutil.copytree(cache, packages, symlinks=True)
    state = packages / "workspace-state.json"
    if state.is_file() and not state.is_symlink():
        state.write_text(state.read_text().replace(str(cache), str(packages)).replace(str(repo), str(app)))
    replace(app / "MoonRabbit.xcodeproj/project.pbxproj", '''isa = XCRemoteSwiftPackageReference;
            repositoryURL = "https://github.com/jtlopezdev/appkit-testing-library.git";
            requirement = {kind = upToNextMinorVersion; minimumVersion = 0.8.0; };'''.replace("    ", "\t"),
            f'isa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = "{ROOT}";')
    return app


def execute(work, app, label, suite, detected=False):
    bundle = work / f"{label}.xcresult"
    cmd = ["xcodebuild", "test", "-project", "MoonRabbit.xcodeproj", "-scheme", "MoonRabbit",
           "-configuration", "Debug", "-destination", f"platform=macOS,arch={platform.machine()}",
           "-derivedDataPath", work / "data", "-clonedSourcePackagesDirPath", work / "packages",
           "-skipPackageUpdates", "-disableAutomaticPackageResolution", "-parallel-testing-enabled", "NO",
           "-enableCodeCoverage", "NO", "ONLY_ACTIVE_ARCH=YES", "CODE_SIGN_IDENTITY=-", "CODE_SIGN_STYLE=Manual",
           "INFOPLIST_KEY_LSUIElement=YES", "-only-testing:MoonRabbitTests/" + suite, "-resultBundlePath", bundle]
    # Different exports still launch a host with the same bundle identifier.
    # Xcode's parallel-testing flag only coordinates tests in one invocation.
    with (ROOT / ".build/moon-rabbit-host.lock").open("a") as lock, (work / f"{label}.log").open("w") as log:
        fcntl.flock(lock, fcntl.LOCK_EX)
        code = subprocess.run(cmd, cwd=app, stdout=log, stderr=subprocess.STDOUT).returncode
    if code != (65 if detected else 0):
        raise ValueError(f"Unexpected Xcode exit {code}. Inspect {label}.log")

    def read(kind):
        return json.loads(subprocess.check_output(
            ["xcrun", "xcresulttool", "get", "test-results", kind, "--path", bundle]))
    return code, read("summary"), read("tests")["testNodes"]


def run(work, app, label, detected=False):
    warnings = check_results(detected, *execute(work, app, label, SUITE, detected))
    print(f"{label}  {len(METHODS)} completed, {len(FAILURES) if detected else 0} expected Find failures, "
          f"runtime warnings {warnings if warnings is not None else 'unavailable'}", flush=True)


def inputs():
    sources = [ROOT / "Package.swift", *(ROOT / "Sources/AppKitTesting").rglob("*.swift")]
    return {path: path.read_bytes() for path in sources}


def compare(repo, work):
    before, tools = inputs(), toolchain()
    print(tools, flush=True)
    app = prepare(repo, work)
    helper = app / "Tests/TerminalHostedCommands.swift"
    router = app / "Sources/TerminalMainMenu.swift"
    original, leaf = router.read_text(), helper.read_text()
    run(work, app, "leaf")
    replace(helper, "prepared.verify(shortcut, item:", "prepared.verify(shortcut, in: root, item:")
    root = helper.read_text()
    run(work, app, "root")
    key = "let key = event.charactersIgnoringModifiers"
    replace(router, key, key + '\n        if key == "f" && modifiers == .command { return true }')
    run(work, app, "intercepted-root", detected=True)
    helper.write_text(leaf)
    run(work, app, "intercepted-leaf")
    router.write_text(original)
    helper.write_text(root)
    run(work, app, "restored-root")
    if before != inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print("VERIFIED  One intercepted shortcut. The detached root caught it and the submenu missed it.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    checkout = parser.parse_args().checkout.resolve()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-shortcuts.", dir=directory))
    print(folder, flush=True)
    compare(checkout, folder)
