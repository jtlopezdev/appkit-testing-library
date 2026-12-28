# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Compare terminal selection across hidden controller resizes and child writes."""
import argparse
from pathlib import Path
import shutil
import tempfile

import check_selections as selections
from check_selections import publication, replies
from study import HERE, ROOT, replace, toolchain, verify


def instrument(app):
    shutil.copy(HERE / "ReflowStudy.swift", app / "Tests")


def policy(app):
    source = app / "Sources/SwiftTerm"
    shutil.copy(HERE / "ReflowPolicy.swift", source)
    view = source / "PrismTerminalView.swift"
    session = source / "PrismSession.swift"
    replace(view, "    var studyDidSelect:", """    var projection: UInt64?
    var adjustment: Int?
    var selectionTicket: UInt64 = 0
    var earlierSide = false
    var studyDidSelect:""")
    replace(view, "        composition.setAccessibilityElement(false)",
            "        installReflowLayout()\n        composition.setAccessibilityElement(false)")
    replace(session, "        let changed = live.withLock { state in", """        if ReflowMode.enabled {
            let change = live.withLock { state -> (PrismFrame, UInt64)? in
                var request = size.window
                let prior = state.revision
                guard child?.updateWindowSize(&request) != false, state.machine.resize(size) else { return nil }
                return (state.frame(), prior)
            }
            if let (frame, prior) = change, !isClosed {
                present(frame, viewportMoved: false, resizedFrom: prior)
            }
            return
        }
        let changed = live.withLock { state in""")
    replace(session, "    private func present(_ frame: PrismFrame, viewportMoved: Bool) {", """    private func present(_ frame: PrismFrame, viewportMoved: Bool, resizedFrom: UInt64? = nil) {
        let source = viewportMoved || terminal.fileSession !== self ? nil : ReflowSource(
            before: machine, after: frame.machine, shown: terminal.displayedRevision, resizedFrom: resizedFrom)""")
    replace(session, "            joins: machine.viewportJoins, revision: frame.revision)",
            "            joins: machine.viewportJoins, revision: frame.revision, source: source)")
    replace(view, "revision: UInt64? = nil, draft:", "revision: UInt64? = nil, source: ReflowSource? = nil, draft:")
    replace(view, "refresh(proposal, rewrapped: rewrapped, publish:",
            "refresh(proposal, rewrapped: rewrapped, source: source, publish:")
    replace(view, "        publish: (() -> Void)?", "        source: ReflowSource? = nil, publish: (() -> Void)?")
    replace(view, "        if installed, let storage", """        if let source, let storage, selectionDrag == .idle, !hasMarkedText(),
            textStorage === storage, sequence == presentation {
            project(source, storage: storage, next: next)
            studyStored?()
            if sequence == presentation { needsDisplay = true }
            return
        }
        if installed, let storage""")
    replace(source / "PrismSelection.swift", "        let fromFind =", """        // Only the synchronous full-replacement adjustment inside
        // NSLayoutManager.processEditing. Do not consume an observer's
        // identical end caret in willProcess, didProcess or a later edit.
        if let end = adjustment, projection == presentation, !stillSelecting, affinity == .upstream,
            ranges.count == 1, ranges[0].rangeValue == NSRange(location: end, length: 0) {
            adjustment = nil
            return
        }
        selectionTicket &+= 1
        earlierSide = false
        let fromFind =""")
    replace(view, "            if rewrapped {", """            if let source, !rewrapped { checkRetainedRows(source) }
            guard current == presentation else { return }
            if rewrapped {""")
    replace(view, "        if styling, let storage {", """        if styling, let storage {
            if let source { checkRetainedRows(source) }
            guard sequence == presentation else { return }""")


MODES = ("control", "staged", "spelling", "guarded", "restored")
REVISIONS = {**publication.REVISIONS, "8525606": "852560679a17709682670fbb37731313cb277690"}

# The three positions are the initial choice, the old coordinates as
# interpreted on the next screen, and the intended selection there before
# any will/did observers act. ! requires the *exact* former native offsets.
# The Swift reader checks their translated offsets and actual text as well.
CASES = """
widen       Bu !Bu Bu
narrow      Bu !Bu Bu
upstream    Pu !Pu Pu
downstream  Pd !Pd Fd
round       Pu !Pu Pu
reverse     Fd !Fd Pd
separator   Su !Su 0d
multiple    Mu !Mu Mu
storage     Au !Bu Bu s Bu
will        Au !Au Au w Bu
did         Au !Au Au d Bu
stored      Au !Au Au t Bu
nested      Au !Au Au w Jd
reassert    Bu !Bu Bu d Bu
flip        Bu !Bu Bu d Bd
track       Au !Au Au d Bd
atEnd       Au !Au Au w Ed
ax          Au !Au Au d Bu
plural      Au !Au Au w Mu
output      Bu Bu  Bu
other       Bu Bu  Bu
changed     Bu Bu  0d
identical   Bu Bu  0d
liveWill    Au Au  Au w Bu
liveDid     Au Au  Au d Bu
liveStored  Au Au  Au t Bu
race        Au !Bu Bu s Bu
raceChanged Au !Bu 0d s Bu
key         Bu Bu  Bu
shift       Bu !Bu Bu
quiet       Bu Bu  0d
edge        Pd !Pd Pd
rechoose    Pd !Pd Pd
preserved   Bu Ad  Ad s Ad
overwritten Au Bu  0d s Bu
notification Au !Au Au n Bu
""".strip().splitlines()


def expected(mode):
    if mode not in MODES:
        raise ValueError(mode)
    control = mode in ("control", "restored")
    automatic = control or mode == "staged"
    rows = []
    for spec in CASES:
        name, current, old, target, *change = spec.split()
        trace = [current]

        def intervene(phase):
            nonlocal current
            if change and change[0] == phase:
                current = change[1]
                if name == "nested":
                    trace.append("nBu")
                if name != "track":
                    trace.append("n" + current)
                trace.append("x" + current)
                change.clear()

        def paint(stale, chosen):
            nonlocal current
            trace.append("s" + current)
            intervene("s")
            if control:
                current = stale
            elif stale != chosen:
                current = chosen
                trace.append("n" + current)
                intervene("n")
            for phase in ("w", "d"):
                trace.append(phase + current)
                intervene(phase)
            if automatic:
                trace.append("nEd")
                current = "Ed"
                intervene("n")
            trace.append("t" + current)
            intervene("t")
            if control:
                current = "0d"
                trace.append("n0d")

        if name == "quiet":
            if mode == "guarded":
                current = "0d"
                trace.append("n0d")
        else:
            if mode == "spelling" and name in ("identical", "raceChanged"):
                target = "Bu"
            paint(old, target)
        if name in ("round", "reverse", "edge", "rechoose", "race", "raceChanged"):
            trace.append("m" + current)
            if name == "rechoose":
                current = "Pd"
                trace.append("rPd")
            if name.startswith("race"):
                paint(current, "Bu" if name == "race" and not automatic else "0d")
            else:
                side = dict(round="Pu", reverse="Fd", edge="Pd" if mode == "guarded" else "Fd",
                            rechoose="Fd")[name]
                paint("0d" if current == "0d" else "!" + current, "0d" if current == "Ed" else side)
        if change:
            raise ValueError(f"Missing intervention in {name}")
        rows.append(f"ATL reflow {mode} {name} {current} events={','.join(trace)}")
    return rows


def check(log, summary, nodes):
    warnings = replies.completed_case(summary, nodes, method="ReflowStudy/scenarios()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected phase in reflow study")
    return len(verify(log, [row for mode in MODES for row in expected(mode)])), warnings


def compare(repo, work, revision):
    before, tools = replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = publication.prepare(repo, work, revision)
    publication.policy(app, "guarded")
    selections.processing.instrument(app)
    source = app / "Sources/SwiftTerm"
    selections.processing.project_together(source / "PrismTerminalView.swift")
    selections.instrument(app)
    selections.policy(app, "guarded")
    instrument(app)
    policy(app)
    verify_suites(work, app)
    if before != replies.inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print(f"VERIFIED  {len(MODES)} runs of {len(CASES)} reflow schedules and 378 prior and continuity observations.")


def verify_suites(work, app):
    for suite in ("ReflowStudy", "SelectionStudy", "SelectionContinuityStudy"):
        _, summary, nodes = replies.execute(work, app, suite, suite)
        log = (work / f"{suite}.log").read_text()
        if suite == "ReflowStudy":
            count, warnings = check(log, summary, nodes)
        else:
            count, warnings = selections.check(log, summary, nodes, "guarded",
                                                continuity=suite == "SelectionContinuityStudy")
        print(f"{suite}  {count} observations, runtime warnings "
              f"{warnings if warnings is not None else 'unavailable'}", flush=True)
    selections.regressions(work, app)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=REVISIONS, default="8525606")
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-reflow.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, REVISIONS[args.revision])
