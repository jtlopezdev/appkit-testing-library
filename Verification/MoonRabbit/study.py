# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Build disposable Moon Rabbit fixtures. Never modify either upstream checkout."""
import argparse
from datetime import datetime, timezone
import json
import platform
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
MOON = "ed298969d024472bd5d96c7489b1a10971e6b637"
TERM = "d76445324c31204a069326727129bf02ff3647c0"


def replace(path, old, new):
    source = path.read_text()
    if source.count(old) != 1:
        raise ValueError(f"Expected one match for {old!r} in {path}")
    path.write_text(source.replace(old, new))


def export(repo, revision, destination):
    destination.mkdir(parents=True)
    archive = subprocess.check_output(["git", "-C", repo, "archive", revision])
    subprocess.run(["tar", "-xf", "-", "-C", destination], input=archive, check=True)


def prepare(repo, work):
    app = work / "consumer"
    export(repo, MOON, app)
    term = Path(".build/Dependencies/SwiftTerm")
    export(repo / term, TERM, app / term)
    shutil.copytree(repo / ".build/SourcePackages", work / "packages", symlinks=True)
    project = app / "MoonRabbit.xcodeproj/project.pbxproj"
    replace(project, '''isa = XCRemoteSwiftPackageReference;
            repositoryURL = "https://github.com/jtlopezdev/appkit-testing-library.git";
            requirement = {kind = upToNextMinorVersion; minimumVersion = 0.1.0; };'''.replace("    ", "\t"),
            f'isa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = "{ROOT}";')
    source = app / "Sources"
    find = source / "SwiftTerm/TerminalFindControls.swift"
    find.write_text(find.read_text() + '''
@MainActor enum Study {
    static var fault = ProcessInfo.processInfo.environment["ATL_FAULT"] ?? "control"
}
''')
    replace(find, 'field.cell?.setAccessibilityLabel("Find in Terminal")',
            'if Study.fault != "name" { field.cell?.setAccessibilityLabel("Find in Terminal") }')
    replace(find, 'announce(window, message)', '''announce(window, message)
            if Study.fault == "duplicate" { announce(window, message) }''')
    guard = 'guard feedback.stringValue != message else { return }'
    replace(find, guard, '''if Study.fault == "selection", !message.isEmpty {
            field.currentEditor()?.selectedRange = NSRange(location: 0, length: 0)
        }
        ''' + guard)
    replace(source / "TerminalPanePickerCell.swift", "let availability =", '''
        if Study.fault == "picker", pane.status == .resultReady {
            state?.widthAnchor.constraint(equalToConstant: 24).isActive = true
        }
        let availability =''')
    replace(source / "TerminalTabBadge.swift", "self.content = content\n        applyContent(theme)",
            '''if Study.fault == "badge" { return }
        self.content = content
        applyContent(theme)''')
    replace(source / "TerminalMainMenu.swift", '.showFindPanel, key: "f"',
            '.showFindPanel, key: Study.fault == "shortcut" ? "" : "f"')
    terminal = app / term / "Sources/SwiftTerm/Mac/MacTerminalView.swift"
    replace(terminal, "var findPasteboard = NSPasteboard(name: .find)",
            "var findPasteboard = NSPasteboard.withUniqueName()")
    replace(terminal, '''window?.makeFirstResponder(self)
        window?.invalidateCursorRects(for: self)
    }

    private func handleFindBarSearchChanged''', '''if ProcessInfo.processInfo.environment["ATL_FAULT"] == "focus" {
            func neighbor(_ view: NSView) -> TerminalView? {
                if let pane = view as? TerminalView, pane !== self { return pane }
                return view.subviews.lazy.compactMap(neighbor).first
            }
            window?.makeFirstResponder(window?.contentView.flatMap(neighbor))
        } else {
            window?.makeFirstResponder(self)
        }
        window?.invalidateCursorRects(for: self)
    }

    private func handleFindBarSearchChanged''')
    # Exercise an update on an installed tab accessory, even on initial creation.
    replace(source / "TerminalWindow.swift", "content.map { TerminalTabBadge($0, theme: theme) }",
            '''content.map { next in
                let initial = TerminalTabBadge(.resultReady, theme: theme)
                initial.update(next, theme: theme)
                return initial
            }''')
    replace(source / "TerminalWindow.swift", "    NSAccessibility.post(",
            '''    if message == "No matches", let path = ProcessInfo.processInfo.environment["ATL_LOG"] {
        let url = URL(fileURLWithPath: path)
        let previous = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (previous + "request\\n").write(to: url, atomically: true, encoding: .utf8)
    }
    NSAccessibility.post(''')
    fixture = app / "UITests/TerminalAccessibilityFixture.swift"
    replace(fixture, "clipboardName: String? = nil, existingExport: URL? = nil",
            'clipboardName: String? = nil, existingExport: URL? = nil, fault: String = "control", log: URL? = nil')
    replace(fixture, "        app.launch()", '''        app.launchEnvironment["ATL_FAULT"] = fault
        app.launchEnvironment["ATL_LOG"] = log?.path
        app.launch()''')
    for directory, driver in [("Tests", "Hidden"), ("UITests", "Visible")]:
        shutil.copy(HERE / (driver + ".swift"), app / directory / ("Study" + driver + ".swift"))


def completed(summary):
    if (summary.get("result") != "Passed"
            or any(summary.get(key) != 1 for key in ("passedTests", "totalTestCount"))
            or any(summary.get(key) != 0 for key in ("skippedTests", "failedTests", "expectedFailures"))):
        raise ValueError("Expected exactly one completed test with no skips or failures")
    return warning_count(summary)


def warning_count(summary):
    if "runtimeWarnings" not in summary:
        return None
    if not isinstance(summary["runtimeWarnings"], list):
        raise ValueError("Unrecognized Xcode warning result")
    return len(summary["runtimeWarnings"])


def run(work, visible):
    scheme = "MoonRabbitAccessibility" if visible else "MoonRabbit"
    result = work / (scheme + ".xcresult")
    target = "MoonRabbitUITests/TerminalAccessibilityAuditTests/testStudy" if visible else "MoonRabbitTests/StudyHidden"
    cmd = ["xcodebuild", "test", "-project", "MoonRabbit.xcodeproj", "-scheme", scheme,
           "-derivedDataPath", work / "data", "-clonedSourcePackagesDirPath", work / "packages",
           "-skipPackageUpdates", "-destination", f"platform=macOS,arch={platform.machine()}", "ONLY_ACTIVE_ARCH=YES",
           "-parallel-testing-enabled", "NO", "-only-testing:" + target, "-resultBundlePath", result]
    path = work / (scheme + ".log")
    with path.open("w") as log:
        subprocess.run(cmd, cwd=work / "consumer", stdout=log, stderr=subprocess.STDOUT, check=True)
    summary = subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", result])
    return verify(path.read_text(), VISIBLE if visible else HIDDEN), completed(json.loads(summary))


# The driver prints raw results only. Keep the oracle here so two equally
# broken paths cannot pass by agreeing with each other.
HIDDEN = """ATL hidden control 11111
ATL hidden name 01111
ATL hidden duplicate 10111
ATL hidden selection 11011
ATL hidden picker 11101
ATL hidden badge 11110
ATL hidden shortcut 11111
ATL hidden focus 11111""".splitlines()
VISIBLE = """ATL visible find control 11111
ATL visible find name 10111
ATL visible find duplicate 11011
ATL visible find selection 11101
ATL visible find shortcut 0----
ATL visible find focus 11110
ATL visible picker control 1
ATL visible picker picker 0
ATL visible badge control 1
ATL visible badge badge 0""".splitlines()


def verify(log, expected):
    actual = [line for line in log.splitlines() if line.startswith("ATL ")]
    if actual != expected or log.splitlines().count("** TEST SUCCEEDED **") != 1:
        raise ValueError(f"Missing completion or unexpected observations: {actual!r}")
    return actual


def revision():
    return subprocess.check_output(["./Verification/comparison-revision.sh"], cwd=ROOT, text=True).strip()


def toolchain():
    def read(*command):
        return subprocess.check_output(command, text=True).strip()
    return dict(architecture=platform.machine(),
                macOS=read("sw_vers", "-productVersion"), build=read("sw_vers", "-buildVersion"),
                xcode=read("xcodebuild", "-version"), swift=read("xcrun", "swiftc", "--version").splitlines()[0])


def environment():
    return dict(revision=revision(), moonRabbit=MOON, swiftTerm=TERM, **toolchain())


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--visible", action="store_true")
    args = parser.parse_args()
    folder = ROOT / ".build"
    folder.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="moon.", dir=folder))
    print(work, flush=True)
    before = environment()
    prepare(args.checkout.resolve(), work)
    observations, count = run(work, False)
    warnings = {"hidden": count}
    print("VERIFIED  Moon Rabbit hidden control and seven variants.", flush=True)
    if args.visible:
        if environment() != before:
            raise ValueError("Environment changed before XCUITest")
        visible_rows, warnings["visible"] = run(work, True)
        observations += visible_rows
    if environment() != before:
        raise ValueError("Environment changed during study")
    report = dict(before, date=datetime.now(timezone.utc).isoformat(timespec="seconds"),
                  runtimeWarningCount=warnings, observations=observations)
    (work / "study.json").write_text(json.dumps(report, indent=2) + "\n")
    if args.visible:
        print("VERIFIED  Both caught 5, visible only 2, hidden only 0, neither 0.")
