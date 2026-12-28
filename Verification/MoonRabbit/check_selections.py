# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Challenge late selection writers on the same Moon Rabbit page in isolated exports."""
import argparse
from pathlib import Path
import shutil
import tempfile

import check_processing as processing
from check_processing import publication, replies
from study import HERE, ROOT, replace, toolchain, verify


MODES = ("control", "late", "attributes", "owned", "write", "guarded", "restored")
CONTINUITY_MODES = ("control", "guarded", "restored")


def instrument_page(app, *, interrupt_range=True):
    shutil.copy(HERE / "SelectionPage.swift", app / "Tests")
    source = app / "Sources/SwiftTerm"
    # An earlier draw may already include the final input before its own
    # invalidation has even been posted. Observe both ends of that handoff.
    replace(source / "PrismSession.swift", "    nonisolated let output = PrismOutput()", """    nonisolated let output = PrismOutput()
    nonisolated let studyReceiving = Mutex(false)""")
    replace(source / "PrismSession.swift", "        output.receive(slice, consume: consume)", """        studyReceiving.withLock { $0 = true }
        defer { studyReceiving.withLock { $0 = false } }
        output.receive(slice, consume: consume)""")
    replace(source / "PrismOutput.swift", "    private let drawScheduled = Mutex(false)", """    private let drawScheduled = Mutex(false)
    var studyDrawing: Bool { drawScheduled.withLock { $0 } }""")
    if not interrupt_range:
        return
    replace(source / "PrismViewReading.swift",
            "    override func accessibilitySelectedTextRange() -> NSRange { reading.logical(selectedRange()) }",
            """    override func accessibilitySelectedTextRange() -> NSRange {
        let range = reading.logical(selectedRange())
        studyRange?(range)
        return range
    }""")


def instrument(app):
    shutil.copy(HERE / "SelectionStudy.swift", app / "Tests")
    source = app / "Sources/SwiftTerm"
    instrument_page(app)
    replace(source / "PrismFindWorker.swift", "    var studyIntent:",
            "    var studyWrite: ((Int, Bool) -> Void)?\n    var studyIntent:")
    replace(source / "PrismFind.swift", "    private var position: PrismFindPosition?",
            "    private var position: PrismFindPosition?\n    var studyPosition: NSRange? { position?.hit.selection }")
    replace(source / "PrismFind.swift", "            view.setSelectedRange(range)", """            let number = worker.studyFinishing
            if let number { worker.studyWrite?(number, false) }
            view.setSelectedRange(range)
            if let number { worker.studyWrite?(number, true) }""")
    replace(source / "PrismTerminalView.swift", "    var studyRead:", """    var studyRange: ((NSRange) -> Void)?
    var studyLength: (() -> Void)?
    override var string: String {
        get {
            let value = super.string
            studyLength?()
            return value
        }
        set { super.string = newValue }
    }
    var studyRead:""")


def policy(app, mode):
    if mode not in MODES:
        raise ValueError(mode)
    source = app / "Sources/SwiftTerm"
    view = source / "PrismTerminalView.swift"
    if mode == "late":
        replace(view, "        let selected = selectedRanges\n        studySelected?()",
                "        _ = selectedRanges\n        studySelected?()")
        replace(view, "        let previous = restoringSelection",
                "        let selected = selectedRanges\n        let previous = restoringSelection")
        return
    if mode in ("attributes", "owned", "write", "guarded"):
        replace(view, "        let installed = delegate", """        let styling = sameText && !rewrapped
        if styling {
            guard let storage, storage === textStorage, displaysSameText(as: next) else { return }
        }
        let installed = delegate""")
        replace(view, "        restoringSelection = true", """        if styling, let storage {
            // Apply the actual new styling without telling TextKit that
            // the characters were replaced. No saved selection is replayed.
            storage.beginEditing()
            next.enumerateAttributes(in: NSRange(location: 0, length: next.length)) { style, range, _ in
                storage.setAttributes(style, range: range)
            }
            storage.endEditing()
            studyStored?()
            if sequence == presentation { needsDisplay = true }
            return
        }
        restoringSelection = true""")
    if mode in ("owned", "write", "guarded"):
        own_selection(source, late_check=mode != "owned")
    if mode == "guarded":
        guard_auxiliary_writes(source / "PrismFind.swift")


def own_selection(source, *, late_check):
    # Mark exactly one native setter. A nested selection notification may
    # carry an independent request even with the same recipient and range.
    view = source / "PrismTerminalView.swift"
    replace(view, "    var studyDidSelect:", """    var findRange: NSRange?

    func setFindSelection(_ range: NSRange) {
        let previous = findRange
        findRange = range
        defer { findRange = previous }
        setSelectedRange(range)
    }

    var studyDidSelect:""")
    selection = source / "PrismSelection.swift"
    replace(selection, "        if !restoringSelection && displayedRevision != nil {", """        let fromFind = findRange != nil && ranges.count == 1 && ranges.first?.rangeValue == findRange
        findRange = nil
        if !restoringSelection && displayedRevision != nil {
            if !fromFind { liveFind?.selectionChanged() }""")
    find = source / "PrismFind.swift"
    replace(find, "    func cancel() {", """    func selectionChanged() {
        position = nil
        worker.generation &+= 1
    }

    func cancel() {""")
    replace(find, "                view.setSelectedRange(NSRange(location: 0, length: 0))",
            "                view.setFindSelection(NSRange(location: 0, length: 0))")
    replace(find, "        view.setSelectedRange(NSRange(location: 0, length: 0))",
            "        view.setFindSelection(NSRange(location: 0, length: 0))")
    replace(find, "            view.setSelectedRange(range)", "            view.setFindSelection(range)")
    if late_check:
        replace(find, "            let number = worker.studyFinishing", """            guard owns() else { return }
            let number = worker.studyFinishing""")


def guard_auxiliary_writes(find):
    # The length getter can supersede the occurrence before it is saved.
    # The native clear can synchronously start a different search.
    replace(find, "            guard NSMaxRange(range) <= view.string.utf16.count else {", """            let length = view.string.utf16.count
            guard owns() else { return }
            guard NSMaxRange(range) <= length else {""")
    replace(find, """            bar.showFeedback(.clear)
            guard owns() else { return }""", """            guard owns() else { return }
            bar.showFeedback(.clear)
            guard owns() else { return }""")
    replace(find, "    private func clear(in view: PrismTerminalView, feedback: TerminalFindFeedback) {",
            "    private func clear(in view: PrismTerminalView, feedback: TerminalFindFeedback, owns: () -> Bool) {")
    replace(find, "        bar.showFeedback(feedback)", "        if owns() { bar.showFeedback(feedback) }")
    replace(find, "        guard !request.text.isEmpty else { return clear(in: view, feedback: .clear) }",
            """        guard !request.text.isEmpty else {
            let generation = worker.generation
            let attempt = latest
            return clear(in: view, feedback: .clear) {
                latest === attempt && worker.generation == generation
            }
        }""")
    for feedback in (".notFound", '.message("Invalid regular expression")'):
        replace(find, f"clear(in: view, feedback: {feedback})", f"clear(in: view, feedback: {feedback}, owns: owns)")
    for prefix in ("            clear", "                return clear"):
        replace(find, prefix + "(in: view, feedback: .changed)", prefix + "(in: view, feedback: .changed, owns: owns)")


def paints(mode):
    # The expected occurrence comes from the shell script, never a search
    # of the view's current value. A and B select identical logical bytes.
    targets = dict(stable="A", selected="B", storage="B", will="B", did="B", stored="B",
                   read="B", back="A", tracking="B", nested="J", native="K", multiple="M",
                   hard="H", caret="C", separator="S", leading="L", trailing="T",
                   decomposed="D", angstrom="U", line="P")
    styles = mode in ("attributes", "owned", "write", "guarded")
    edit = "a" if styles else "c"
    rows = []
    for name, target in targets.items():
        phase = name if name in ("stable", "selected", "will", "did", "stored") else "storage"
        current = saved = "A"
        events = []
        for point in ("selected", "storage", "will", "did", "stored"):
            if point == "will" and mode == "late":
                saved = current
            if point == "stored" and not styles:
                current = "E"
                events.append("nE")
            prefix = edit if point in ("will", "did") else ""
            events.append(prefix + point + current)
            if point == phase:
                events.extend({
                    "read": ["nB", "stale"],
                    "back": ["nB", "nA", "stale"],
                    "tracking": ["stale", "nB"],
                    "nested": ["nB", "nJ"],
                }.get(name, ["n" + target]))
                current = target
                events.append("x" + current)
        if not styles:
            current = saved
            events.append("n" + current)
        revived = not styles and phase in ("will", "did", "stored")
        valid = str(name == "stable" or revived).lower()
        rows.append(f"ATL paint {name} {current} reference={valid} events={','.join(events)}")
    return rows


def searches(mode):
    # q has six immutable occurrences. qz has three, with different
    # lengths at the same offsets. The digit is an occurrence ID in
    # the fixture, independent of the app's chosen start or direction.
    owned = mode in ("owned", "write", "guarded")
    guarded = mode == "guarded"
    write = mode in ("write", "guarded")
    rows = []

    def row(name, selected, events, *, position="-", hits=(), miss=False, lost=False,
            stopped=False, cancelled=False):
        held = [] if stopped else [1, 2] if hits or lost else [1]
        jobs = 2 if hits or lost else 1
        exits = "" if stopped else "1x" if cancelled else "1"
        feedback = "miss" if miss else "-"

        def record(phase, pending, queued):
            rows.append(f"ATL {phase} {name} {selected} position={position} feedback={feedback} "
                        f"pending={str(pending).lower()} queued={queued} jobs={jobs} held={held} "
                        f"exits={exits} events={events}")

        record("first", bool(hits), max(0, len(hits) - 1))
        if lost:
            exits += ",2x"
        for number, hit in enumerate(hits, 2):
            if number > 2:
                events += ",n0"
            jobs = number
            selected = position = f"Q{hit}"
            feedback = "-"
            events += f",d{number}apply,i{number}{selected},w{number}0,n{selected},r{number}{selected}"
            exits += f",{number}"
        record("end", False, 0)

    offered = "n0,d1apply,i1Q1"
    queued = "n0,keys0+2,d1apply,i1Q1,w10,nQ1"
    edit = (4, 5, 6)
    restart = (1, 2, 3)
    row("stable", "Q1", offered + ",w10,nQ1,r1Q1", position="Q1")
    row("queued", "0", queued + ",r1Q1,n0", hits=(2, 3))
    if owned:
        row("clear", "B", "n0,nB,xB", stopped=True)
        row("pending", "B", "n0,nB,xB", cancelled=True)
        row("permission", "B", "n0,nB,xB")
        row("decision", "B", "n0,d1apply,nB,xB")
    else:
        row("clear", "Q1", "n0,nB,xB,d1apply,i1Q1,w1B,nQ1,r1Q1", position="Q1")
        row("pending", "B", "n0,nB,xB", cancelled=True)
        row("permission", "Q1", "n0,nB,xB,d1apply,i1Q1,w1B,nQ1,r1Q1", position="Q1")
        row("decision", "Q1", "n0,d1apply,nB,xB,i1Q1,w1B,nQ1,r1Q1", position="Q1")
    for name, key, change in (("intent", "B", "nB"), ("native", "K", "nK"),
                              ("multiple", "M", "nM"), ("back", "0", "nB,n0")):
        events = offered + f",{change},x{key}"
        if write:
            row(name, key, events)
        else:
            row(name, "Q1", events + f",w1{key},nQ1,r1Q1", position="-" if owned else "Q1")
    for name, key, old in (("notice", "B", (1, 2)), ("reassert", "Q1", (2, 3))):
        events = queued + f",n{key},x{key},r1{key}"
        if owned:
            row(name, key, events)
        else:
            row(name, "0", events + ",n0", hits=old)
    for name, hits in (("intentEdit", edit), ("intentReturn", restart)):
        events = offered + ",nB,xB,n0,keys0+2"
        if write:
            row(name, "0", events, hits=hits)
        else:
            row(name, "Q1", events + ",w10,nQ1,r1Q1", lost=True)
    row("noticeEdit", "0", queued + ",nB,xB,n0,keys0+2,r10", hits=edit)
    if owned:
        row("noticeReturn", "0", queued + ",nB,xB,n0,keys0+2,r10", hits=restart)
    else:
        row("noticeReturn", "0", queued + ",nB,xB,n0,keys2+2,r10", hits=restart + (7, 8))

    length = "n0,d1apply,length,nB,xB"
    newer = length + ",n0,keys0+2"
    if guarded:
        row("length", "B", length)
        row("lengthEdit", "0", newer, hits=edit)
    elif write:
        row("length", "B", length + ",i1Q1", position="Q1")
        row("lengthEdit", "0", newer + ",i1Q1", position="Q1", hits=edit)
    else:
        row("length", "Q1", length + ",i1Q1,w1B,nQ1,r1Q1", position="Q1")
        row("lengthEdit", "Q1", newer + ",i1Q1,w10,nQ1,r1Q1", position="Q1", lost=True)
    row("miss", "0", "n0,d1apply,n0", miss=True)
    row("missNotice", "B", "n0,d1apply,n0,nB,xB", miss=not guarded)
    row("missEdit", "0", "n0,d1apply,n0,nB,xB,n0,keys0+2", miss=not guarded, hits=restart)
    return rows


def expected(mode):
    if mode not in MODES:
        raise ValueError(mode)
    return paints(mode) + searches(mode)


def continuity_expected(mode):
    if mode not in CONTINUITY_MODES:
        raise ValueError(mode)
    rows = []
    for name, target in (("stable", "A"), ("notified", "B"), ("wrapped", "B"), ("emoji", "K"),
                         ("decomposed", "D"), ("multiple", "M"), ("separator", "S"), ("same", "A")):
        # Count independent setters before completing the tracking gesture.
        count = 0 if name == "stable" else 1 if name == "same" else 2
        delta = count if mode == "guarded" else 0
        span = "stale" if count == 2 else "ok"
        owner = "stale" if delta else "ok"
        events = {
            "stable": "returned",
            "notified": "nB,xB,nA,xA,returned",
            "same": "xA,returned,nA",
        }.get(name, f"x{target},xA,returned,nA")
        for side in ("up",) if name == "stable" else ("down", "up"):
            raw = "stale" if name == "notified" or side == "down" else "ok"
            rows.append(f"ATL continuity {name} affinity={side} raw={raw} span={span} owner={owner} "
                        f"valid={str(count != 2).lower()} delta={delta} events={events}")
    return rows


def check(log, summary, nodes, mode, *, continuity=False):
    suite = "SelectionContinuityStudy" if continuity else "SelectionStudy"
    warnings = replies.completed_case(summary, nodes, method=suite + "/scenarios()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected phase in selection study")
    rows = continuity_expected(mode) if continuity else expected(mode)
    return len(verify(log, rows)), warnings


def regressions(work, app):
    for suite in ("WrapStudy", "ProcessingStudy", "ReadIdentityStudy", "PublicationStudy"):
        label = "guarded-" + suite
        _, summary, nodes = replies.execute(work, app, label, suite)
        log = (work / f"{label}.log").read_text()
        if suite == "PublicationStudy":
            count, warnings = publication.check(log, summary, nodes, "guarded")
        else:
            count, warnings = processing.check(log, summary, nodes, suite, together=True)
        print(f"{label}  {count} observations, runtime warnings "
              f"{warnings if warnings is not None else 'unavailable'}", flush=True)
    publication.regressions(work, app)


def compare(repo, work, revision, *, continuity=False):
    before, tools = replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = publication.prepare(repo, work, revision)
    publication.policy(app, "guarded")
    processing.instrument(app)
    source = app / "Sources/SwiftTerm"
    processing.project_together(source / "PrismTerminalView.swift")
    instrument(app)
    files = [source / name for name in ("PrismTerminalView.swift", "PrismSelection.swift", "PrismFind.swift")]
    control = {file: file.read_bytes() for file in files}
    suite = "SelectionContinuityStudy" if continuity else "SelectionStudy"
    for mode in CONTINUITY_MODES if continuity else MODES:
        try:
            policy(app, mode)
            _, summary, nodes = replies.execute(work, app, mode, suite)
            log = (work / f"{mode}.log").read_text()
            count, warnings = check(log, summary, nodes, mode, continuity=continuity)
            print(f"{mode}  {count} observations, runtime warnings "
                  f"{warnings if warnings is not None else 'unavailable'}", flush=True)
            if mode == "guarded" and not continuity:
                regressions(work, app)
        finally:
            for file, data in control.items():
                if file.read_bytes() != data:
                    file.write_bytes(data)
    if before != replies.inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    if continuity:
        print("VERIFIED  Three runs of 15 selection continuity observations.")
    else:
        print("VERIFIED  Seven runs of 20 repaints and 42 Find observations, "
              "plus 301 earlier observations in seven regression suites.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=publication.REVISIONS, default="d4e489e")
    parser.add_argument("--continuity", action="store_true",
                        help="Run only the three comparisons of in-progress selections and identity watches")
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-selections.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, publication.REVISIONS[args.revision], continuity=args.continuity)
