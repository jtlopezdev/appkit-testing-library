# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Separate native shortcut matching, menu dispatch and Export requests in a hidden host."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import tempfile

import check_replies as replies
from study import HERE, ROOT, replace, toolchain, verify


# key code / independent modifier bits / characters / charactersIgnoringModifiers
EVENTS = {"plain": "1/16/115/115", "recorded": "1/18/115/83", "upper": "1/18/83/83",
          "shiftOnly": "1/18/115/115", "keyOnly": "1/16/115/83"}
EVIDENCE = {"": "32336a8a072022621f17b7bacc2054a7eeaa40f3", "f70d386": "f70d386066e11f8c44c74c2c32d086a100c01e2d"}


def check_events(report, revision):
    # These are paired BUTTON observations. The last three events deliberately
    # depart from them. None establishes installed menu routing.
    groups = [group for group in report["proof"]["baselines"] if group["workflow"] == "shortcuts"]
    if report["revision"] != revision or len(groups) != 1:
        raise ValueError("Missing or ambiguous paired shortcuts")
    for key, event in (("save.event", "plain"), ("copy.event", "recorded")):
        values = [entry["value"] for entry in groups[0]["checks"] if entry["key"] == key]
        if values != [EVENTS[event]]:
            raise ValueError(f"Unexpected paired event {key}")


def calibration():
    files = {}
    for folder, revision in EVIDENCE.items():
        paths = list((ROOT / "Verification/Evidence" / folder).glob("*.json"))
        if len(paths) != 6:
            raise ValueError("Expected six recorded pairs per revision. Run make compatibility.")
        for path in paths:
            files[path] = path.read_bytes()
            manifest = path.with_suffix(".sha256").read_text().splitlines()
            if not manifest or manifest[0] != hashlib.sha256(files[path]).hexdigest() + "  -":
                raise ValueError("The saved event report differs from its manifest")
            check_events(json.loads(files[path]), revision)
    return files


def expected():
    dispatch = "handled=true dispatch=WD requests=1"
    refusal = "handled=false dispatch=- requests=0"
    consumed = "handled=true dispatch=- requests=0"
    lower = [dispatch, refusal, refusal, dispatch, refusal]
    upper = [refusal, dispatch, dispatch, refusal, dispatch]
    rows = []
    for spelling, outcomes in (("original", lower), ("upper", upper), ("implicit", upper), ("restored", lower)):
        for route in ("root", "file"):
            for event, outcome in zip(EVENTS, outcomes):
                rows.append(f"ATL key {spelling} {route} {event} {EVENTS[event]} {outcome}")
    for spelling, outcomes in (("original", [consumed, refusal]), ("upper", [refusal, consumed])):
        for event, outcome in zip(("plain", "recorded"), outcomes):
            rows.append(f"ATL key {spelling} gated {event} {EVENTS[event]} {outcome}")
    return rows + [
        "ATL competing native true-WD offers=1 saves=0 requests=1",
        "ATL competing collision invalidBinding offers=0 saves=0 requests=0",
        "ATL competing plain verified offers=1 saves=1 requests=0",
        "ATL competing shifted verified offers=1 saves=0 requests=1",
        "ATL competing badEvent invalidEvent offers=0 saves=0 requests=0",
        "ATL competing restored invalidBinding offers=0 saves=0 requests=0",
    ]


def instrument(app):
    menu = app / "Sources/TerminalMainMenu.swift"
    replace(menu, "private final class TerminalMainMenu: NSMenu {",
            "final class TerminalMainMenu: NSMenu {\n    private(set) var studyOffers = 0")
    offer = "    override func performKeyEquivalent(with event: NSEvent) -> Bool {"
    replace(menu, offer, offer + "\n        studyOffers += 1")
    shutil.copy(HERE / "ExportKeyStudy.swift", app / "Tests")


def check(log, summary, nodes):
    warnings = replies.completed_case(summary, nodes, method="ExportKeyStudy/bindings()")
    return len(verify(log, expected())), warnings


def compare(repo, work, revision):
    before, tools, pairs = replies.inputs(), toolchain(), calibration()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = replies.prepare(repo, work, moon=revision)
    replies.install(app, False)
    instrument(app)
    _, summary, nodes = replies.execute(work, app, "bindings", "ExportKeyStudy")
    count, warnings = check((work / "bindings.log").read_text(), summary, nodes)
    if before != replies.inputs() or tools != toolchain() or pairs != calibration():
        raise ValueError("Package sources, event evidence or toolchain changed during the study")
    print(f"VERIFIED  {count} detached menu cases against two event signatures from {len(pairs)} paired "
          f"reports and three perturbations. Runtime warnings {warnings if warnings is not None else 'unavailable'}.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=replies.REVISIONS, default=replies.LATEST[:7])
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-keys.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, replies.REVISIONS[args.revision])
