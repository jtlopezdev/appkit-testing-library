# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
"""Read a full comparison's XCResult. Only an explicit summary list can certify zero."""

import json
import subprocess
import sys
import traceback
from pathlib import Path


TEST = "VisibleDriver/testVisibleObservations()"


def require(condition):
    if not condition:
        raise ValueError("Inconsistent runtime warning evidence")


def decode(data):
    def unique(pairs):
        obj = dict(pairs)
        require(len(obj) == len(pairs))
        return obj

    def invalid_constant(_):
        raise ValueError("Invalid JSON constant")

    return json.loads(data, object_pairs_hook=unique, parse_constant=invalid_constant)


def one(items):
    require(isinstance(items, list) and len(items) == 1)
    return items[0]


def warnings(nodes, *kinds):
    for kind in kinds:
        node = one(nodes)
        require(node["nodeType"] == kind and node["result"] == "Passed")
        nodes = node.get("children", [])
    if kinds[-1] == "Test Case":
        require(node["nodeIdentifier"] == TEST)
    require(isinstance(nodes, list))
    require(all(n["nodeType"] == "Runtime Warning" and n.get("children", []) == [] for n in nodes))
    return [n["name"] for n in nodes]


def action_warnings(legacy):
    entry = one(legacy["actions"]["_values"])
    action = entry["actionResult"]
    require(entry["schemeCommandName"]["_value"] == "Test" and action["status"]["_value"] == "succeeded")
    issues = action["issues"]
    if "testWarningSummaries" not in issues:
        return []
    array = issues["testWarningSummaries"]
    items = array.get("_values", [])
    require(array["_type"]["_name"] == "Array" and isinstance(items, list))
    require(all(i["_type"]["_name"] == "TestIssueSummary" and
                i["testCaseName"]["_value"] == TEST.replace("/", ".") for i in items))
    return [i["message"]["_value"] for i in items]


def warning_count(summary, read):
    require(summary["result"] == "Passed")
    for key in ("totalTestCount", "passedTests"):
        require(type(summary[key]) is int and summary[key] == 1)
    if "runtimeWarnings" in summary:
        items = summary["runtimeWarnings"]
        require(isinstance(items, list) and all(i["issueType"] == "Runtime Warning" for i in items))
        return len(items)

    # Xcode 26.3 can omit the summary list. Confirm the original bundle and
    # compare three views of the same test, never a build's warning metrics.
    require(read("test-results", "summary") == summary)
    cfg = one(summary["devicesAndConfigurations"])

    def on_destination(*args):
        record = read("test-results", *args)
        require(one(record["devices"]) == cfg["device"])
        require(one(record["testPlanConfigurations"]) == cfg["testPlanConfiguration"])
        return record

    tests = on_destination("tests")
    tree = warnings(tests["testNodes"], "Test Plan", "UI test bundle", "Test Suite", "Test Case")
    details = on_destination("test-details", "--test-id", TEST)
    require(details["testIdentifier"] == TEST and details["testResult"] == "Passed")
    runs = warnings(details["testRuns"], "Device", "Test Plan Configuration")
    # Keep messages private. Match their exact contents and multiplicities.
    require(all(isinstance(m, str) and m.strip() for m in tree + runs))
    require(len(tree) == len(set(tree)) and sorted(tree) == sorted(runs))
    action = action_warnings(read("object", "--legacy", "--format", "json"))
    require(all(isinstance(m, str) and m.strip() for m in action))
    require(sorted(tree) == sorted(action))
    return len(tree) if tree else None


def main(directory):
    stage = "summary-file"

    def read(*args):
        nonlocal stage
        stage = args[1] if args[0] == "test-results" else "legacy-action"
        data = subprocess.check_output(
            ["xcrun", "xcresulttool", "get", *args, "--path", str(directory / "visible.xcresult")],
            stderr=subprocess.DEVNULL, timeout=90)
        return decode(data)

    try:
        count = warning_count(decode((directory / "summary.json").read_bytes()), read)
    except (LookupError, TypeError, ValueError, AttributeError, OSError, subprocess.SubprocessError) as exc:
        # Never print a command, raw error, warning text or path.
        frames = traceback.extract_tb(exc.__traceback__)
        site = next(f for f in reversed(frames) if f.filename == __file__ and f.name != "require")
        reason = type(exc).__name__
        if isinstance(exc, KeyError) and isinstance(exc.args[0], str) and exc.args[0].isalpha():
            reason += " " + exc.args[0]  # All field lookups use literal keys.
        if isinstance(exc, subprocess.CalledProcessError):
            reason += f" exit {exc.returncode}"
        print(f"Runtime warning verification failed at {stage} ({site.name}:{site.lineno}, {reason}).",
              file=sys.stderr)
        return 1
    if count is not None:
        print(count)
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Supply the full comparison directory.")
    sys.exit(main(Path(sys.argv[1])))
