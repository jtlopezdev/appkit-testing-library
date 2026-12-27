# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Test silent selection round trips in Moon Rabbit's hidden terminal."""
import argparse
from pathlib import Path
import shutil
import tempfile

from check_reflow import REVISIONS, publication, replies, selections
from study import HERE, ROOT, replace, toolchain, verify


def prepare(repo, work, revision):
    # Keep the application's original selection and repaint policies.
    app = replies.prepare(repo, work, moon=revision)
    publication.isolate_host(app)
    selections.instrument_page(app)
    shutil.copy(HERE / "TrackingStudy.swift", app / "Tests")
    instrument_find(app)
    source = app / "Sources/SwiftTerm"
    view = source / "PrismTerminalView.swift"
    replace(view, "    var clipboard = NSPasteboard.general", "    var clipboard = NSPasteboard.withUniqueName()")
    replace(view, "    var findPasteboard = NSPasteboard(name: .find)",
            "    lazy var findPasteboard = NSPasteboard.withUniqueName()")
    replace(view, "    private(set) var displayedRevision:", """    var studyRange: ((NSRange) -> Void)?
    var studyRestoring: (() -> Void)?
    var studyAttempt: (() -> Void)?
    var studyRefuse = false
    var studyChange: ((Bool, Bool, Bool) -> Void)?
    private(set) var presentation: UInt64 = 0
    private(set) var displayedRevision:""")
    replace(view, "        displayedRevision = nil", "        presentation &+= 1\n        displayedRevision = nil")
    replace(view, "        textStorage?.setAttributedString(next)",
            "        studyRestoring?()\n        textStorage?.setAttributedString(next)")
    selection = source / "PrismSelection.swift"
    replace(selection, "        if !restoringSelection && displayedRevision != nil {", """        studyAttempt?()
        if studyRefuse { return }
        if !restoringSelection && displayedRevision != nil {""")
    call = "super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)"
    replace(selection, "        " + call, f"""        guard let studyChange else {{ return {call} }}
        let previous = super.selectedRanges
        let side = super.selectionAffinity
        {call}
        let installed = super.selectedRanges
        studyChange(previous.first != installed.first, previous != installed, side != super.selectionAffinity)""")
    return app


def instrument_find(app):
    replace(app / "Tests/TerminalHostedCommands.swift",
            "prepared.verify(shortcut, item:", "prepared.verify(shortcut, in: root, item:")
    controls = app / "Sources/SwiftTerm/TerminalFindControls.swift"
    # The control exposes its cell through AX. Keep the original field
    # and its own editor. Intervene only as the cell returns a range.
    replace(controls, "private final class FindSearchCell: NSSearchFieldCell {",
            """final class FindSearchCell: NSSearchFieldCell {
    var studyRange: ((NSRange) -> Void)?
    override func accessibilitySelectedTextRange() -> NSRange {
        let result = super.accessibilitySelectedTextRange()
        studyRange?(result)
        return result
    }""")


MODES = ("control", "attempts", "primary", "ranges", "installed", "restored")
# Expected native observations after each intervention. The first item is
# the script's destination, including the two refused/no-op requests.
EVENTS = {
    "stable": "", "same": "Au", "refused": "Au", "notified": "Bu,Au",
    "first": "Bu,Au", "second": "Bu,Au", "wrapped": "Bu,Au", "emoji": "Ku,Au",
    "decomposed": "Du,Au", "multiple": "Mu,Au", "separator": "Su,Au", "secondary": "Xu,Au",
    "affinity": "Ad,Au", "seam": "Wu,Lu", "repaint": "Bu,Au", "stays": "Bu",
}
UNCHANGED = {"stable", "same", "refused"}
SILENT = set(EVENTS) - UNCHANGED - {"notified", "stays"}


def expected(mode):
    if mode not in MODES:
        raise ValueError(mode)
    rows = []
    for name, events in EVENTS.items():
        attempts = len(events.split(",")) if events else 0
        reports = attempts
        if mode in ("control", "restored") or (mode != "attempts" and name in UNCHANGED):
            reports = 0
        if (mode == "primary" and name == "secondary") or (mode in ("primary", "ranges") and name == "affinity"):
            reports = 0
        result = "stale" if reports or name in ("notified", "stays") else "ok"
        # Moon Rabbit retires the saved reference on a different range,
        # except while restoring. That policy ignores changes of affinity.
        retained = name in UNCHANGED or name in ("affinity", "repaint")
        phase = {"first": 1, "second": 2}.get(name, 3)
        notices = 2 if name == "notified" else 0
        trace = events + ",return" if events else "return"
        rows.append(f"ATL tracking {mode} {name} {result} at={phase} attempts={attempts} reports={reports}"
                    f" notices={notices} reference={str(retained).lower()} events={trace}")
    return rows


EDGE_MODES = ("control", "changes", "writes", "restored")


def edges(mode):
    if mode not in EDGE_MODES:
        raise ValueError(mode)
    rows = []
    for name, writes in (("idle", 0), ("same", 1), ("round", 2), ("side", 2),
                         ("other", 0), ("forward", 0), ("forwardSame", 1)):
        reports = writes if mode == "writes" or (mode == "changes" and writes == 2) else 0
        result = "stale" if reports else "ok"
        # A keyboard selection anchored to the right collapses on Shift-Right.
        # Compare the next input as well, independently of the read verdict.
        effect = "collapse insert" if name in ("idle", "other") else "extend replace"
        rows.append(f"ATL findEdge {mode} {name} {result} writes={writes} reports={reports} {effect}")
    return rows


def check(log, summary, nodes):
    warnings = replies.completed_case(summary, nodes, method="TrackingStudy/scenarios()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected phase in tracking study")
    rows = [row for mode in EDGE_MODES for row in edges(mode)]
    rows.extend(row for mode in MODES for row in expected(mode))
    return len(verify(log, rows)), warnings


def compare(repo, work, revision):
    before, tools = replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = prepare(repo, work, revision)
    suite = "TrackingStudy"
    _, summary, nodes = replies.execute(work, app, suite, suite)
    count, warnings = check((work / f"{suite}.log").read_text(), summary, nodes)
    if before != replies.inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print(f"VERIFIED  {count} observations, {len(SILENT)} silent returns per terminal configuration, "
          f"runtime warnings {warnings if warnings is not None else 'unavailable'}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=("8525606", "6e3bd24"), default="8525606")
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-tracking.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, REVISIONS[args.revision])
