# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Summarize only the successful paired validator's output, never raw driver exports."""
import json
from pathlib import Path
import re
import sys


def is_control(row):
    expected = "healthy" if row["workflow"] == "form" else row["workflow"] + "Healthy"
    return row["fault"] == expected


def summary(report, revision):
    if (report["schema"] != 4 or report["cleanCheckout"] is not True
            or report["revision"] != revision or not re.fullmatch("[0-9a-f]{40}", revision)):
        raise ValueError("Expected a clean paired report at the release revision")
    proof = report["proof"]
    rows = proof["scenarios"]
    workflows = [row["workflow"] for row in proof["baselines"]]
    healthy = [row["workflow"] for row in rows if is_control(row)]
    faults = [row for row in rows if not is_control(row)]
    if (len(set(workflows)) != len(workflows) or workflows != healthy
            or (len(workflows), len(faults), proof["observationsPerDriver"]) != (17, 121, 5165)
            or len({(row["workflow"], row["fault"]) for row in rows}) != len(rows)
            or any(row["workflow"] not in workflows or row["compared"] <= 0
                   or bool(row["differences"]) != (not is_control(row)) for row in rows)
            or sum(row["compared"] for row in rows) != proof["observationsPerDriver"]):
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


if __name__ == "__main__":
    _, revision, path = sys.argv
    print(summary(json.loads(Path(path).read_text()), revision))
