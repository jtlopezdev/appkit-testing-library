# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Exercise nested Find requests and observe viewport publication in a disposable Moon Rabbit export."""
import argparse
from pathlib import Path
import shutil
import tempfile

import check_ownership as ownership
import check_replies as replies
from study import HERE, ROOT, replace, toolchain, verify

MODES = ("prior", "tickets", "discard", "staged", "restored")


def instrument(app):
    # Carry the request number into each particular worker. Reading the
    # controller's latest number at retirement would conflate nested jobs.
    source = app / "Sources/SwiftTerm"
    session = source / "PrismSession.swift"
    replace(session, "    nonisolated let output = PrismOutput()",
            "    nonisolated let studyIntake = Mutex<DispatchSemaphore?>(nil)\n    nonisolated let output = PrismOutput()")
    received = "        output.receive(slice, consume: consume)"
    replace(session, received, received + "\n        if slice.contains(10) { studyIntake.withLock { $0 }?.signal() }")
    worker = source / "PrismFindWorker.swift"
    replace(worker, "    private struct Job: Sendable {", """    var studyPause: (@MainActor @Sendable (Int) async -> Void)?
    var studyExit: ((Int, Bool) -> Void)?
    var studyFinishing: Int?
    var studyIntent: ((Int, NSRange) -> Void)?
    private struct Job: Sendable {
        let number: Int""")
    replace(worker, "    func run(\n", "    func run(\n        number: Int,\n")
    replace(worker, "let job = Job(search:", "let job = Job(number: number, search:")
    replace(worker, "            await self?.studyHold?()",
            "            await self?.studyPause?(job.number)\n            await self?.studyHold?()")
    replace(worker, "        defer { studyRetire?(Task.isCancelled) }",
            """        defer {
            studyRetire?(Task.isCancelled)
            studyExit?(job.number, Task.isCancelled)
        }""")
    replace(worker, "            job.finish(result)", """            let previous = studyFinishing
            studyFinishing = job.number
            defer { studyFinishing = previous }
            job.finish(result)""")
    find = source / "PrismFind.swift"
    replace(find, "worker.run(search: work", "worker.run(number: studyID, search: work")
    replace(find, "            view.setSelectedRange(range)", """            if let number = worker.studyFinishing { worker.studyIntent?(number, range) }
            view.setSelectedRange(range)""")
    shutil.copy(HERE / "ReentrantStudy.swift", app / "Tests")


def policy(app, mode):
    if mode not in MODES:
        raise ValueError("Unknown policy")
    if mode in ("tickets", "discard", "staged"):
        guard_request(app)
    if mode in ("discard", "staged"):
        stage_scroll(app, readmit=mode == "staged")


def guard_request(app):
    # The worker is already marked idle when finish runs. A newer search
    # may have exactly the same query, session, editor and generation.
    find = app / "Sources/SwiftTerm/PrismFind.swift"
    replace(find, "    private var position: PrismFindPosition?", """    private final class Attempt {}
    private var latest: Attempt?
    private var position: PrismFindPosition?""")
    replace(find, """        let owner = PrismFindOwner(view)
        let generation = worker.generation
""", "")
    replace(find, "        guard let source = view.findSource() else { return worker.cancel() }", """        let token = Attempt()
        latest = token
        let owner = PrismFindOwner(view)
        let generation = worker.generation
        let owns = { @MainActor [weak self] in
            self?.latest === token && self?.worker.generation == generation
        }
        let permitted = { @MainActor [weak self, weak view] in
            guard owns(), let self, let view, owner.permits(view), self.current(request) else { return false }
            return owns()
        }
        guard let source = view.findSource() else {
            if owns() { worker.cancel() }
            return
        }
        guard owns() else { return }""")
    replace(find, """            guard let self, let view, owner.permits(view), self.current(request) else {
                self?.worker.cancel()
                return
            }
            guard self.worker.generation == generation else { return }""",
            """            guard let self, let view, permitted() else {
                if owns() { self?.worker.cancel() }
                return
            }""")
    replace(find, """            guard owner.permits(view), self.current(request),
                self.worker.generation == generation else { return }""",
            "            guard permitted() else { return }")
    replace(find, "            self.finish(result, decision: decision, in: view)",
            "            self.finish(result, decision: decision, in: view, owns: permitted)")
    replace(find, "            worker.run(number:", "            guard owns() else { return }\n            worker.run(number:")
    replace(find, "decision: TerminalFindAdmission?, in view: PrismTerminalView\n",
            "decision: TerminalFindAdmission?, in view: PrismTerminalView,\n        owns: () -> Bool\n")
    replace(find, "            show(result, in: view)", "            show(result, in: view, owns: owns)")
    replace(find, "        if let forward = worker.next()", "        if owns(), let forward = worker.next()")
    replace(find, "private func show(_ result: PrismFindResult, in view: PrismTerminalView)",
            "private func show(_ result: PrismFindResult, in view: PrismTerminalView, owns: () -> Bool)")
    replace(find, """            view.setSelectedRange(range)
            bar.showFeedback(.clear)""", """            view.setSelectedRange(range)
            if owns() { bar.showFeedback(.clear) }""")


def stage_scroll(app, *, readmit):
    source = app / "Sources/SwiftTerm"
    # Keep the real source closure and its admission policy. Scope the
    # permission to this synchronous call, including reentrant invocations.
    replace(source / "PrismFind.swift",
            "            let decision = source.commit(result.scroll, request.retrying)",
            """            let decision: TerminalFindAdmission?
            do {
                let previous = view.mayPublishFind
                view.mayPublishFind = permitted
                defer { view.mayPublishFind = previous }
                decision = source.commit(result.scroll, request.retrying)
            }""")
    view = source / "PrismTerminalView.swift"
    replace(view, "    private(set) var displayedRevision: UInt64?", """    private(set) var displayedRevision: UInt64?
    var mayPublishFind: (@MainActor () -> Bool)?
    private(set) var presentation: UInt64 = 0
    func publishRevision(_ value: UInt64) { displayedRevision = value }""")
    replace(view, "        displayedRevision = nil", """        presentation &+= 1
        let current = presentation
        displayedRevision = nil""")
    replace(view, "        displayedRevision = revision",
            "        guard current == presentation else { return }\n        displayedRevision = revision")
    session = source / "PrismSession.swift"
    replace(session, "        let displayed = terminal.displayedRevision", """        if scroll != 0, let permit = terminal.mayPublishFind {
            return proposeScroll(sampled, scroll: scroll, retrying: retrying, permit: permit)
        }
        let displayed = terminal.displayedRevision""")
    # A copy includes the terminal's real history and frame revision. Never
    # hold the intake mutex while calling AppKit or an ownership callback.
    replace(session, "    func sampleForFind() -> (LiveSession, UInt64) {", """    private func proposeScroll(
        _ sampled: UInt64, scroll: Int, retrying: Bool, permit: () -> Bool
    ) -> TerminalFindAdmission? {
        let displayed = terminal.displayedRevision
        let (decision, frame, base) = live.withLock { state in
            var proposal = state
            let (decision, frame) = proposal.acceptFind(
                sampled, scroll: scroll, retrying: retrying, displayed: displayed)
            return (decision, frame, state.revision)
        }
        guard let frame else { return decision }
        guard let window = terminal.window, terminal.fileSession === self else { return nil }
        let sequence = terminal.presentation &+ 1
        let page = frame.machine
        terminal.show(
            page.viewport().map { $0.map(PrismViewCell.init) }, cursor: page.cursor,
            joins: page.viewportJoins, revision: nil)
        let accepted = permit() && terminal.fileSession === self
        // The session's terminal is immutable. A change to the weak file
        // target forbids publication, but cannot leave provisional text
        // on our own screen. Never follow that pointer to another terminal.
        guard !isClosed, terminal.window === window, terminal.presentation == sequence else { return nil }
        let published = accepted && live.withLock { state in
            guard state.mutation == sampled, state.revision == base else { return false }
            state.machine = page
            state.revision = frame.revision
            return true
        }
        if published {
            machine = page
            terminal.publishRevision(frame.revision)
            terminal.selectedReferenceWatch = nil
            return decision
        }
        // Reproject current intake. Never write a saved page over a newer
        // one and never replay the old keyboard or navigation action.
        let (current, mutation): (PrismFrame, UInt64) = live.withLock {
            (($0.machine, $0.revision), $0.mutation)
        }
        present(current, viewportMoved: false)
        if accepted && mutation != sampled {
            return TerminalFindAdmission.decide(sampled: sampled, live: mutation, retrying: retrying)
        }
        return nil
    }

    func sampleForFind() -> (LiveSession, UInt64) {""")
    if not readmit:
        # This failed candidate gives up on a valid owner if output changes.
        replace(session, """        if accepted && mutation != sampled {
            return TerminalFindAdmission.decide(sampled: sampled, live: mutation, retrying: retrying)
        }""", "        _ = mutation")


def expected(mode):
    # Expected pages come from the child script. T is the complete live tail.
    # H begins at qold. A, B, C end with the first, second and third qz.
    if mode not in MODES:
        raise ValueError("Unknown policy")
    staged = mode in ("discard", "staged")
    tickets = mode == "tickets" or staged
    first = "H/TT" if staged else "H/HH"
    discard = "H/TT,T/TT" if staged else first
    history = "HHH"
    tail = "TTT"
    after = tail if staged else history
    abandoned = "1:nil" if staged else "1:apply"
    lost = not tickets
    rows = []

    def row(name, state, page, *, middle="-", waiting=0, retired="1", decisions="1:apply",
            hits=(), final=None, last=None, pages=first):
        def joined(items):
            return ",".join(items) or "-"
        count = len(retired.split(","))
        starts = joined([f"{i}:0+0" for i in range(1, count + 1)])
        setters = joined([f"{i}:{word}" for i, word in hits])
        returns = setters.replace("1:qold.1", "1:-") if name == "selection" else setters
        observed = joined([word for _, word in hits])
        queued = "true" if waiting or name == "selection" else "false"
        rows.append(f"ATL nested {name} {state} {page} pending={queued} queued={waiting} "
                    f"mutations={int(page == history)} selected={middle}")
        rows.append(f"ATL done {name} {final or page} selected={last or middle} exit={retired} "
                    f"decisions={decisions} starts={starts} set={setters} returned={returns} "
                    f"selection={observed} pages={pages}")

    old = [(1, "qold.1")]
    newer = [(2, "qzfirst.2"), (3, "qzsecond.2"), (4, "qzthird.2")]
    repeated = [(2, "qold.1"), (3, "qmid.1"), (4, "qend.1")]
    next_three = "2:apply,3:apply,4:apply"
    advanced = "H/TT,A/HH,B/AA,C/BB" if staged else "H/HH,A/AA,B/BB,C/CC"
    row("stable", "same", history, middle="qold.1", hits=old)
    row("focus", "noFocus", after, decisions=abandoned, pages=discard)
    row("session", "stale", after, decisions=abandoned, pages=discard)
    row("move", "noFocus", after, decisions=abandoned, pages=discard)
    row("anchored", "noFocus", "PPP" if staged else history, decisions=abandoned,
        pages="H/PP,P/PP" if staged else first)
    row("replace", "stale", after, decisions=abandoned, pages=discard)
    if lost:
        row("permission", "same", tail, retired="1,2x", decisions="-", pages="-")
        row("permissionSame", "same", history, middle="qold.1", retired="1,2x", hits=old)
    else:
        row("permission", "same", tail, waiting=2, retired="1,2,3,4", decisions=next_three,
            hits=newer, last="qzthird.2", pages="-")
        row("permissionSame", "same", tail, waiting=2, retired="1,2,3,4", decisions=next_three,
            hits=repeated, final=history, last="qend.1")

    def edited(name, state):
        row(name, state, after, waiting=2, retired="1,2,3,4", decisions=f"{abandoned},{next_three}",
            hits=newer, final=tail if staged else "CCC", last="qzthird.2", pages=discard if staged else advanced)

    edited("edit", "same")
    if lost:
        row("same", "same", history, middle="qold.1", retired="1,2x", hits=old)
    else:
        row("same", "same", after, waiting=2, retired="1,2,3,4", decisions=f"{abandoned},{next_three}",
            hits=repeated, final=history, last="qend.1", pages=discard + ",H/TT" if staged else first)
    edited("rebindEdit", "stale")
    if lost:
        row("selection", "same", history, retired="1,2x,3", decisions="1:apply,3:apply",
            hits=old + [(3, "qzfirst.2")], final="AAA", last="qzfirst.2", pages="H/HH,A/AA")
    else:
        row("selection", "same", history, waiting=2, retired="1,2,3,4", decisions=f"1:apply,{next_three}",
            hits=old + newer, final="CCC", last="qzthird.2", pages=advanced)
    # A real child writes one line during the first projection. The new
    # live tail U differs from the initial tail. Two presses are queued.
    if mode == "discard":
        row("intake", "same", "UUU", decisions="1:nil", pages="H/TT,U/UU")
    elif staged:
        row("intake", "same", "UUU", waiting=2, retired="1,2,3,4",
            decisions="1:retry,2r:apply,3:apply,4:apply", hits=repeated, final=history,
            last="qend.1", pages="H/TT,U/UU,H/UU")
    else:
        row("intake", "same", history, waiting=1, retired="1,2,3", decisions="1:apply,2:apply,3:apply",
            hits=old + [(2, "qmid.1"), (3, "qend.1")], last="qend.1")
    row("intakeEdit", "same", "UUU" if staged else history, waiting=2, retired="1,2,3,4",
        decisions=f"{abandoned},{next_three}", hits=newer, final="UUU" if staged else "CCC",
        last="qzthird.2", pages="H/TT,U/UU" if staged else advanced)
    return rows


def check(log, summary, nodes, mode):
    warnings = replies.completed_case(summary, nodes, method="ReentrantStudy/scenarios()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected ReplyStudy phase in reentry study")
    return len(verify(log, expected(mode))), warnings


def check_tail(app):
    # The previous tests deliberately require the earlier viewport defect.
    # In the staged export only, require a positive, exact tail measurement
    # instead. Preserve all selections, queue checks and launch evidence.
    history = app / "Tests/HistoryReplies.swift"
    queue = app / "Tests/QueueStudy.swift"
    for file, session, pane in ((history, "session", "right"), (queue, "original", "pane")):
        anchor = "        let storage = try #require(view.textStorage)"
        replace(file, anchor, r'''        let initial = SESSION.sampleForFind()
        let tail = PANE.output
        try #require(initial.0.scrolledBack == 0 && tail.contains("latest line ready"))
        func verifyTail() throws {
            let current = SESSION.sampleForFind()
            try #require(current.1 == initial.1 && current.0.scrolledBack == 0)
            try #require(!SESSION.isScrolledBack && current.0.export() == initial.0.export())
            try #require(SESSION.machine.export() == initial.0.export())
            try #require(view.displayedRevision == SESSION.liveRevision)
            try #require(PANE.output == tail && view.string == tail)
        }
'''.replace("SESSION", session).replace("PANE", pane) + anchor)
        # The provisional edit is already readable synchronously. Keep
        # these reads inside the notification, before changing the owner.
        notice = "            #expect(view.restoringSelection && retired.isEmpty"
        replace(file, notice, '''            let range = NSRange(location: 0, length: storage.length)
            let intake = SESSION.sampleForFind()
            #expect(view.displayedRevision == nil && !SESSION.isScrolledBack)
            #expect(intake.0.scrolledBack == 0 && intake.1 == initial.1)
            #expect(storage.string.hasPrefix("qneedle") && PANE.output == storage.string)
            #expect(view.accessibilityVisibleCharacterRange() == range)
            #expect(view.accessibilityString(for: range) == storage.string)
'''.replace("SESSION", session).replace("PANE", pane) + notice)
    replace(history, '        let page = session.isScrolledBack && right.output.contains("qneedle") ? "history" : "other"',
            '''        let page: String
        if change == .control {
            try #require(session.isScrolledBack && right.output.hasPrefix("qneedle"))
            page = "history"
        } else {
            try verifyTail()
            page = "tail"
        }''')
    replace(queue, "            #expect(original.isScrolledBack)\n", "")
    replace(queue, r'''        try #require(
            view.fileSession === original && original.isScrolledBack
                && pane.output.hasPrefix("qneedle\nqagain"))''', r'''        try #require(view.fileSession === original)
        let page: String
        if change == .stable || change == .paneStable {
            try #require(original.isScrolledBack && pane.output.hasPrefix("qneedle\nqagain"))
            page = "history"
        } else {
            try verifyTail()
            page = "tail"
        }''')
    replace(queue, r"\(state) history clears=", r"\(state) \(page) clears=")


def previous(suite):
    if suite == "QueueStudy":
        rows = ownership.navigation("resign")
        # Both records contain the same first decision. Reopening Find
        # appends a second decision and must still select offset zero.
        return [row.replace(" history ", " tail ").replace("decisions=1:apply", "decisions=1:nil")
                if row.split()[2] in ("focus", "paneFocus", "session")
                else row for row in rows]
    if suite != "ReplyStudy":
        raise ValueError("Unknown regression suite")
    rows = ownership.guarded_rows()
    return [row.replace(" history ", " tail ").replace("decisions=1:apply ", "decisions=1:nil ")
            if row.startswith("ATL textKit ") and not row.startswith("ATL textKit control ")
            else row for row in rows]


def check_previous(log, summary, nodes, suite):
    method = "QueueStudy/navigation()" if suite == "QueueStudy" else "ReplyStudy/scenarios()"
    warnings = replies.completed_case(summary, nodes, method=method)
    rows = verify(log, previous(suite))
    phases = iter(ownership.phases(True))
    required = []
    for row in rows:
        if suite == "ReplyStudy" and row not in replies.EXPORTS:
            required.append(next(phases))
        required.append(row)
    observed = [line for line in log.splitlines() if line.startswith(("PHASE ", "ATL "))]
    if observed != required:
        raise ValueError(f"Unexpected staged phases in {suite}: {observed!r}")
    return len(rows), warnings


def regressions(work, app):
    files = [app / "Tests" / name for name in ("HistoryReplies.swift", "QueueStudy.swift")]
    baseline = {file: file.read_bytes() for file in files}
    try:
        check_tail(app)
        for suite in ("ReplyStudy", "QueueStudy"):
            label = "staged-" + suite
            _, summary, nodes = replies.execute(work, app, label, suite)
            log = (work / f"{label}.log").read_text()
            count, warnings = check_previous(log, summary, nodes, suite)
            print(f"{label}  {count} observations, runtime warnings "
                  f"{warnings if warnings is not None else 'unavailable'}", flush=True)
    finally:
        for file, data in baseline.items():
            file.write_bytes(data)


def compare(repo, work, revision):
    before, tools = replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = replies.prepare(repo, work, moon=revision)
    replies.install(app, True)
    ownership.evidence(app)
    # The starting control is the previous study's strongest candidate,
    # including generation and queue retirement on terminal resignation.
    ownership.guard_results(app, retire=True)
    ownership.track_resignation(app)
    instrument(app)
    source = app / "Sources/SwiftTerm"
    files = [source / name for name in ("PrismFind.swift", "PrismTerminalView.swift", "PrismSession.swift")]
    control = {file: file.read_bytes() for file in files}
    for mode in MODES:
        try:
            policy(app, mode)
            _, summary, nodes = replies.execute(work, app, mode, "ReentrantStudy")
            log = (work / f"{mode}.log").read_text()
            count, warnings = check(log, summary, nodes, mode)
            print(f"{mode}  {count} observations, runtime warnings "
                  f"{warnings if warnings is not None else 'unavailable'}", flush=True)
            if mode == "staged":
                regressions(work, app)
        finally:
            for file, data in control.items():
                if file.read_bytes() != data:
                    file.write_bytes(data)
    if before != replies.inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print(f"VERIFIED  {len(MODES)} runs including both controls, each with {count} observations. "
          "Staged candidate also verified 39 replies, 31 phase records and 13 navigation and retry observations.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    choices = [name for name, sha in replies.REVISIONS.items() if sha != replies.MOON]
    parser.add_argument("--revision", choices=choices, default=replies.LATEST[:7])
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-reentrant.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, replies.REVISIONS[args.revision])
