# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Summarize only the successful paired validator's output, never raw driver exports."""
import json
from pathlib import Path
import re
import sys


def summary(report, revision):
    if (report["schema"] != 4 or report["cleanCheckout"] is not True
            or report["revision"] != revision or not re.fullmatch("[0-9a-f]{40}", revision)):
        raise ValueError("Expected a clean paired report at the release revision")
    proof = report["proof"]
    # The paired validator checks both drivers against independent expectations.
    # Publish counts for that same corpus only. Supplementary probes and warning
    # counts vary by system and do not enter the shared defect denominator.
    reference = Path(__file__).with_name("Evidence") / "f70d386/macos-26.7.3-xcode-26.3-a.json"
    recorded = json.loads(reference.read_text())["proof"]
    if any(proof[key] != recorded[key] for key in ("baselines", "scenarios", "observationsPerDriver")):
        raise ValueError("The paired workflow cases or results changed. Review the release counts.")
    rows = proof["scenarios"]
    workflows = [row["workflow"] for row in proof["baselines"]]
    healthy = [row["workflow"] for row in rows if not row["differences"]]
    faults = [row for row in rows if row["differences"]]
    if workflows != healthy or (len(workflows), len(faults), proof["observationsPerDriver"]) != (17, 121, 5165):
        raise ValueError("Incomplete or inconsistent comparison")
    xcode = " ".join(report["xcode"].splitlines())
    warnings = report.get("runtimeWarningCount", "unknown")
    line = (f'{report["operatingSystem"]}, {report["architecture"]}, {xcode}, runtime warnings {warnings}. '
            f'{len(workflows)} workflows, {proof["observationsPerDriver"]:,} ordered observations per driver. '
            f'Injected defects in the paired workflows only — {len(faults)} both, '
            '0 visible only, 0 hidden only, 0 missed by both. Supplementary probes excluded.')
    if len(line.splitlines()) != 1:
        raise ValueError("Expected a single release summary line")
    return line


def defect_table(report, revision):
    """Project the validated paired observations without changing the paired evidence."""
    lines = [
        "# Defects by test", "", summary(report, revision), "", f"Revision `{revision}`.", "",
        "Each driver collects all scenarios in one test. The paired validator checks both traces "
        "against independent expectations. Each row identifies a distinct change from the healthy "
        "workflow and the observation keys that exposed it. Each test passes when it detects the expected changes.",
        "", "H = `ReferenceStudies.HiddenDriver.checksEveryScenarioWithoutPresentingAWindow()`  ",
        "V = `VisibleDriver.testVisibleObservations()`", "",
        "| Workflow | Defect | Changed observations | Detected by |",
        "| --- | --- | --- | --- |",
    ]
    for row in report["proof"]["scenarios"]:
        if row["differences"]:
            keys = ", ".join(f"`{item['key']}`" for item in row["differences"])
            lines.append(f"| `{row['workflow']}` | `{row['fault']}` | {keys} | H, V |")
    lines += ["", "## Inconclusive runs", "",
              "None in this completed pair. Incomplete comparisons and mismatches stop publication. "
              "See the workflow run for failed attempts. They do not enter the detection counts."]
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    _, revision, path, *output = sys.argv
    report = json.loads(Path(path).read_text())
    if output:
        destination, = output
        Path(destination).write_text(defect_table(report, revision))
    print(summary(report, revision))
