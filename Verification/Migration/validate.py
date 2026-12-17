# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
"""Check the independent UI trace after the hidden tests have distinguished every fault."""

import json
from datetime import datetime, timezone
from pathlib import Path
import platform
import re
import subprocess
import sys


# Healthy control, healthy observation and single changes detectable through the app.
SCENARIOS = {
    "complete": ("x", {"replace": "blue"}),
    "resize": ("x", {"collapse": "bluex"}),
    "healthy": ("Records|Ada||left-Saved-high", {
        "otherRow": "Records|Grace||left-Saved-high",
        "otherWindow": "Records||Ada|left-Saved-high",
        "extraDestination": "Records|Ada||left-Saved-high,right-Saved-high",
        "wrongPriority": "Records|Ada||left-Saved-low",
    }),
    "touch": ("0.0", {"overlap": "1.0"}),
    "minimum": ("124.0", {"lower": "123.0"}),
}


def compare(trace):
    rows = iter(trace)
    counts = {}
    for name, (healthy, faults) in SCENARIOS.items():
        if next(rows, None) != [name, healthy]:
            raise ValueError(f"Missing or changed healthy control: {name}")
        both = 0
        for fault, expected in faults.items():
            row = next(rows, None)
            if row == [fault, expected]:
                both += 1
            elif row != [fault, healthy]:
                raise ValueError(f"Unexpected observation: {fault}")
        counts[name] = dict(both=both, visibleOnly=0, hiddenOnly=len(faults) - both, neither=0)
    if list(rows):
        raise ValueError("Unexpected trailing observations")
    return counts


def hidden_cases(log):
    flags = ["false", "true"]
    cases = {
        "completingASearchCanReplaceTheFieldWithoutChangingItsValue(replace:)": flags,
        "focusCanSurviveAResizeThatCollapsesTheSelection(collapse:)": flags,
        "savingOneOfSeveralIdenticallyNamedControls(_:)": [
            ".healthy", ".otherRow", ".otherWindow", ".extraDestination", ".wrongPriority",
        ],
        "individuallyFittingLabelsCanOverlap(overlap:)": flags,
        "aMinimumWidthRegressionCanLeaveTheRequestedBoundaryUnchanged(tooSmall:)": flags,
    }
    completed = re.findall(r"Test (\S+) with (\d+) test cases passed after ", log)
    arguments = re.findall(r"Test case passing 1 argument \S+ → (\S+) to (\S+) started\.", log)
    if (log.count("VERIFIED  Completed 5 of 5 selected tests.") != 1
            or sorted(completed) != sorted((k, str(len(v))) for k, v in cases.items())
            or sorted(arguments) != sorted((a, k) for k, v in cases.items() for a in v)):
        raise ValueError("Require all 13 hidden controls and mutations to pass")
    return cases


def read_trace(folder):
    # Match the export to the selected test before trusting its contents.
    # A filename filter alone cannot identify the test or a failed attachment.
    case, = json.loads((folder / "manifest.json").read_text())
    item, = case.get("attachments", [])
    export, = (p for p in folder.glob("*.json") if p.name != "manifest.json")
    name = item.get("suggestedHumanReadableName", "")
    if (case.get("testIdentifier") != "MigrationTests/testMigration()"
            or item.get("isAssociatedWithFailure") is not False
            or item.get("exportedFileName") != export.name
            or not name.startswith("migration-observations")):
        raise ValueError("Expected one observation attachment from the migration UI test")
    return json.loads(export.read_text())


def validate(log, result, trace):
    cases = hidden_cases(log)
    expected = dict(result="Passed", passedTests=1, failedTests=0, totalTestCount=1,
                    skippedTests=0, expectedFailures=0)
    if result.get("testFailures", []) != [] or any(result.get(k) != v for k, v in expected.items()):
        raise ValueError("Require one completed UI test")
    warnings = result.get("runtimeWarnings")
    if "runtimeWarnings" in result and (not isinstance(warnings, list)
                                        or any(w.get("issueType") != "Runtime Warning" for w in warnings)):
        raise ValueError("Invalid runtime warnings")
    return dict(hiddenPassed=cases, visible=trace, counts=compare(trace),
                visibleRuntimeWarnings=None if warnings is None else len(warnings))


def environment(result):
    def read(*args):
        return subprocess.check_output(args, text=True).strip()
    version = read("sw_vers", "-productVersion")
    build = read("sw_vers", "-buildVersion")
    config, = result["devicesAndConfigurations"]
    totals = dict(passedTests=1, failedTests=0, skippedTests=0, expectedFailures=0)
    if any(config.get(key) != value for key, value in totals.items()):
        raise ValueError("Require one completed test on one destination")
    expected = dict(architecture=platform.machine(), platform="macOS", osVersion=version, osBuildNumber=build)
    if any(config["device"].get(key) != value for key, value in expected.items()):
        raise ValueError("The UI test ran on a different destination")
    if not 0 < result["startTime"] < result["finishTime"] <= datetime.now(timezone.utc).timestamp():
        raise ValueError("Expected a completed UI test interval")
    return dict(macOS=version, build=build, architecture=platform.machine(), xcode=read("xcodebuild", "-version"),
                swift=read("xcrun", "swiftc", "--version").splitlines()[0],
                date=datetime.fromtimestamp(result["finishTime"], timezone.utc).isoformat(timespec="seconds"))


if __name__ == "__main__":
    work = Path(sys.argv[1])
    trace = read_trace(work / "attachments")
    summary = json.loads((work / "summary.json").read_text())
    report = validate((work / "hidden.log").read_text(), summary, trace)
    report.update(environment(summary))
    (work / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print("VERIFIED  Migration comparison", report["counts"])
