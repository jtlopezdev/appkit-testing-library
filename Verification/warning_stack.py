# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
"""Local XCResult diagnostics. Run on the collecting Mac before releasing the runner."""

import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path


def output(*args, data=None):
    return subprocess.check_output(args, input=data, stderr=subprocess.DEVNULL, timeout=120)


def fields(node, key):
    if isinstance(node, list):
        for child in node:
            yield from fields(child, key)
    if isinstance(node, dict):
        for name, child in node.items():
            if name == key:
                yield child
            else:
                yield from fields(child, key)


def stack(frames):
    addresses = [item["addressString"]["_value"] for item in frames]
    if not all(re.fullmatch("[0-9]{1,20}", address) for address in addresses):
        return "symbols=unavailable"
    helper = Path(__file__).with_name("WarningStack.swift")
    data = ("\n".join(addresses) + "\n").encode()
    values = output("xcrun", "swift", str(helper), data=data).split()
    flags = ("condition-lock", "data-detectors", "spell-checker", "pending-text-checking", "resign")
    if len(values) != 6 or any(v not in (b"true", b"false") for v in values[1:]):
        return "symbols=unavailable"
    resolved = int(values[0])
    if not 0 <= resolved <= len(frames):
        return "symbols=unavailable"
    return f"resolved={resolved} " + " ".join(
        f"{name}={int(v == b'true')}" for name, v in zip(flags, values[1:]))


def inspect(directory):
    def get(ref=None):
        args = ["xcrun", "xcresulttool", "get", "object", "--legacy", "--format", "json",
                "--path", str(directory / "visible.xcresult")]
        if ref is not None:
            args += ["--id", ref["id"]["_value"]]
        return json.loads(output(*args))

    action, = get()["actions"]["_values"]
    tests = get(action["actionResult"]["testsRef"])
    ref, = fields(tests, "summaryRef")
    case = get(ref)
    if case["_type"]["_name"] != "ActionTestSummary" or case["identifier"]["_value"] not in (
            "VisibleDriver/testDesktopInput()", "VisibleDriver/testVisibleObservations()"):
        raise ValueError()
    test = "probe" if case["identifier"]["_value"].endswith("/testDesktopInput()") else "full"
    counts = list(fields([tests, case], "runtimeWarningCount"))
    dedicated = "unavailable"
    if len(counts) == 1 and counts[0].get("_type", {}).get("_name") == "Int":
        value = counts[0].get("_value", "")
        if re.fullmatch("[0-9]{1,8}", value):
            dedicated = str(int(value))
    array = case.get("warningSummaries", {})
    typed = array.get("_type", {}).get("_name") == "Array"
    values = array.get("_values") if typed else None
    size = len(values) if isinstance(values, list) else "unavailable"
    print(f"LAB STACK case={test} runtime-count={dedicated} typed-case-array={int(typed)} case-entries={size}")
    if not isinstance(values, list) or not values:
        return
    try:
        cfg, = json.loads((directory / "summary.json").read_bytes())["devicesAndConfigurations"]
        device = cfg["device"]
        local = (device["platform"] == "macOS" and device["architecture"] == os.uname().machine
                 and device["osBuildNumber"] == output("sw_vers", "-buildVersion").decode().strip())
    except Exception:
        local = False
    for issue in values:
        message = issue["message"]["_value"]
        digest = hashlib.sha256(message.encode()).hexdigest()
        category = "priority-inversion" if "priority inversions" in message else "unclassified"
        frames = issue.get("sourceCodeContext", {}).get("callStack", {}).get("_values")
        count = len(frames) if isinstance(frames, list) else "unavailable"
        details = "symbols=unavailable"
        if local and isinstance(frames, list) and frames:
            try:
                details = stack(frames)
            except Exception:
                pass
        print(f"LAB STACK case={test} category={category} sha256={digest} frames={count} {details}")


if __name__ == "__main__":
    try:
        inspect(Path(sys.argv[1]))
    except Exception:
        print("LAB STACK case=unavailable")
