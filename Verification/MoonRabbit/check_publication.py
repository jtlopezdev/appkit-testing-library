# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Check when a Moon Rabbit Find result first reaches TextKit and local accessibility readers."""
import argparse
from pathlib import Path
import shutil
import tempfile
import uuid

import check_reentrant as reentry
from check_reentrant import ownership, replies
from study import HERE, ROOT, replace, toolchain, verify

REVISIONS = {name: sha for name, sha in replies.REVISIONS.items() if sha != replies.MOON}
REVISIONS["d4e489e"] = "d4e489ee9fa05b98b81a131829ffd6cbfd8a6b6e"


def instrument(app):
    # Observe work at fixed points outside text storage processing.
    # The callbacks receive neither the proposal nor a way to accept it.
    source = app / "Sources/SwiftTerm"
    view = source / "PrismTerminalView.swift"
    replace(view, "    private(set) var presentation:", """    var studyPainted: (() -> Void)?
    var studySelected: (() -> Void)?
    var studyStorage: (() -> Void)?
    var studyStored: (() -> Void)?
    var studyRead: (() -> Void)?
    private(set) var presentation:""")
    for line, action in (("let next = paint.text(lines, breaks: &rowBreaks)", "studyPainted"),
                         ("let selected = selectedRanges", "studySelected")):
        replace(view, line, line + "\n        " + action + "?()")
    replace(view, "        textStorage?.setAttributedString(next)", """        let storage = textStorage
        studyStorage?()
        storage?.setAttributedString(next)
        studyStored?()""")
    replace(source / "PrismViewReading.swift",
            "    override func accessibilityValue() -> String? { reading.text as String }",
            """    override func accessibilityValue() -> String? {
        let value = reading.text as String
        studyRead?()
        return value
    }""")
    for name in ("ReentrantStudy.swift", "PublicationStudy.swift"):
        shutil.copy(HERE / name, app / "Tests")


MODES = ("staged", "front", "draft", "prepared", "guarded", "restored")


def policy(app, mode):
    if mode not in MODES:
        raise ValueError(mode)
    if mode in ("staged", "restored"):
        return
    source = app / "Sources/SwiftTerm"
    session = source / "PrismSession.swift"
    # Control with only an extra permission and intake check. It still
    # converts cells to attributed text after that check.
    anchor = "        let sequence = terminal.presentation &+ 1"
    replace(session, anchor, """        let start = terminal.presentation
        guard permit(), !isClosed, terminal.fileSession === self,
            terminal.window === window, terminal.presentation == start else { return nil }
        let (mutationBeforeWrite, revisionBeforeWrite) = live.withLock { ($0.mutation, $0.revision) }
        guard mutationBeforeWrite == sampled else {
            return TerminalFindAdmission.decide(
                sampled: sampled, live: mutationBeforeWrite, retrying: retrying)
        }
        guard revisionBeforeWrite == base else { return nil }
""" + anchor)
    if mode in ("draft", "prepared", "guarded"):
        prepare_text(source, guard_return=mode != "draft")
    if mode == "guarded":
        guard_storage(source)


def prepare_text(source, *, guard_return):
    # The proposal is a value, never a temporary NSTextStorage. Keep the
    # terminal's live lines and row breaks untouched until admission.
    session = source / "PrismSession.swift"
    replace(session, "        let start = terminal.presentation", """        let start = terminal.presentation
        let page = frame.machine
        let lines = page.viewport().map { $0.map(PrismViewCell.init) }
        let draft = terminal.prepareText(lines)""")
    replace(session, """        let page = frame.machine
        terminal.show(
            page.viewport().map { $0.map(PrismViewCell.init) }, cursor: page.cursor,
            joins: page.viewportJoins, revision: nil)""", """        terminal.show(
            lines, cursor: page.cursor, joins: page.viewportJoins, revision: nil, draft: draft)""")
    view = source / "PrismTerminalView.swift"
    replace(view, "        revision: UInt64? = nil", "        revision: UInt64? = nil, draft: PreparedText? = nil")
    replace(view, "            self.lines = lines\n            refresh()",
            "            self.lines = lines\n            refresh(draft)")
    replace(view, """    private func refresh() {
        rowBreaks.removeAll(keepingCapacity: true)
        let next = paint.text(lines, breaks: &rowBreaks)
        studyPainted?()""", """    typealias PreparedText = (text: NSAttributedString, breaks: [Int])

    func prepareText(_ lines: [[PrismViewCell]]) -> PreparedText {
        var breaks: [Int] = []
        let next = paint.text(lines, breaks: &breaks)
        studyPainted?()
        return (next, breaks)
    }

    private func refresh(_ draft: PreparedText? = nil) {
        let prepared = draft ?? prepareText(lines)
        let next = prepared.text
        rowBreaks = prepared.breaks""")
    if guard_return:
        # A later presentation can finish inside the original refresh.
        # Protect both the actual write and the trailing selection restore.
        replace(view, "        let prepared = draft ?? prepareText(lines)", """        let sequence = presentation
        let prepared = draft ?? prepareText(lines)
        guard sequence == presentation else { return }""")
        replace(view, """        restoringSelection = true
        defer { restoringSelection = false }
        let storage = textStorage
        studyStorage?()
        storage?.setAttributedString(next)
        studyStored?()""", """        let storage = textStorage
        studyStorage?()
        guard sequence == presentation else { return }
        let previous = restoringSelection
        restoringSelection = true
        defer { restoringSelection = previous }
        storage?.setAttributedString(next)
        studyStored?()
        guard sequence == presentation else { return }""")


def guard_storage(source):
    # Read AppKit state first. Validate the same proposal at the actual
    # write boundary, with no AppKit access inside the intake lock.
    session = source / "PrismSession.swift"
    replace(session, "retrying: Bool, permit: () -> Bool", "retrying: Bool, permit: @escaping @MainActor () -> Bool")
    replace(session, "        let sequence = terminal.presentation &+ 1",
            "        var refused = false\n        let sequence = terminal.presentation &+ 1")
    replace(session, "            lines, cursor: page.cursor, joins: page.viewportJoins, revision: nil, draft: draft)",
            """            lines, cursor: page.cursor, joins: page.viewportJoins, revision: nil, draft: draft
        ) { [self] in
            refused = !permit()
            guard !refused, !isClosed, terminal.fileSession === self, terminal.window === window,
                terminal.presentation == sequence else { return false }
            return live.withLock { $0.mutation == sampled && $0.revision == base }
        }""")
    replace(session, "        let accepted = permit() && terminal.fileSession === self",
            """        guard terminal.presentation == sequence else { return nil }
        let accepted = !refused && permit() && terminal.fileSession === self""")
    view = source / "PrismTerminalView.swift"
    replace(view, "        revision: UInt64? = nil, draft: PreparedText? = nil",
            "        revision: UInt64? = nil, draft: PreparedText? = nil, allow: (() -> Bool)? = nil")
    # Only the write that still owns this presentation may abandon its
    # unpublished metadata. No text, selection or model is written back.
    replace(view, "        let current = presentation",
            """        let current = presentation
        let prior = (self.lines, self.joins, rowBreaks, self.cursor)""")
    replace(view, "            refresh(draft)", """            refresh(draft) { [self] in
                guard allow?() == false else { return true }
                if current == presentation {
                    (self.lines, self.joins, rowBreaks, self.cursor) = prior
                }
                return false
            }""")
    replace(view, "    private func refresh(_ draft: PreparedText? = nil)",
            "    private func refresh(_ draft: PreparedText? = nil, allow: (() -> Bool)? = nil)")
    replace(view, "        studyStorage?()\n        guard sequence == presentation else { return }",
            """        studyStorage?()
        guard sequence == presentation, allow?() != false, sequence == presentation else { return }""")


def expected(mode):
    # Only a change before the first storage write can prevent that write.
    # w and d are mounted will/did notifications, x is the interference
    # point and a is the actual value returned by a reentered AX getter.
    if mode not in MODES:
        raise ValueError(mode)
    prepared = mode in ("draft", "prepared", "guarded")
    guarded = mode == "guarded"
    retained = mode in ("prepared", "guarded")
    front = prepared or mode == "front"
    history = "wH,dH"
    restore = "wT,dT"
    first = []
    changed = ("qzfirst.2", "qzsecond.2", "qzthird.2")
    repeated = ("qold.1", "qmid.1", "qend.1")

    def row(name, context, events, *, hits=(), page="TTT", selected="-", movement=0, notification="-"):
        stable = name == "stable"
        retry = name in ("paintIntake", "storageIntake")
        queued = bool(hits)
        count = 4 if queued else 1
        starts = ",".join(f"{i}:0+0" for i in range(1, count + 1))
        exits = ",".join(str(i) for i in range(1, count + 1))
        decision = "1:apply" if stable else "1:retry" if retry else "1:nil"
        first.append(f"ATL first {name} {context} {page} {selected} mutations={movement} "
                     f"queued={2 if queued else 0} events={events}")
        writes = "-"
        if stable:
            writes = "1:qold.1"
            notification = "qold.1"
        elif queued:
            decision += ",2r:apply,3:apply,4:apply" if retry else ",2:apply,3:apply,4:apply"
            writes = ",".join(f"{i}:{word}" for i, word in enumerate(hits, 2))
            notification = ",".join(hits)
            selected = hits[-1]
            if hits == repeated:
                page = "HHH"
                movement = 1
                events += "," + history
        first.append(f"ATL end {name} {page} {selected} mutations={movement} exit={exits} "
                     f"decisions={decision} clears={starts} set={writes} returned={writes} "
                     f"selection={notification} events={events}")

    row("stable", "same", history, page="HHH", selected="qold.1", movement=1)
    permission = "xT" if front else "wH,dH,xH,wT,dT"
    row("permissionFocus", "noFocus", permission)
    row("permissionEdit", "same", permission, hits=changed)
    paint = "xT" if prepared else "xT,wH,dH,wT,dT"
    row("paintFocus", "noFocus", paint)
    row("paintSession", "stale", paint)
    row("paintEdit", "same", paint, hits=changed)
    row("paintSame", "same", paint, hits=repeated)
    row("paintRead", "noFocus", paint.replace("xT", "xT,aT,noFocus"))
    row("paintReadSession", "stale", paint.replace("xT", "xT,aT,stale"))
    row("paintReadEdit", "same", paint.replace("xT", "xT,aT,ok"), hits=changed)
    output = "xT,wU,dU" if prepared else "xT,wH,dH,wU,dU"
    row("paintIntake", "same", output, hits=repeated, page="UUU")
    row("paintIntakeEdit", "same", output, hits=changed, page="UUU")
    last = "xT" if guarded else "xT,wH,dH,wT,dT"
    for boundary in ("selection", "storage"):
        row(boundary + "Focus", "noFocus", last)
        row(boundary + "Edit", "same", last, hits=changed)
    row("storageReadPage", "noFocus", "xT,wP,dP,aT,noFocus" + ("" if retained else ",wH,dH"),
        page="PPP" if retained else "HPP", selected="page" if retained else "-", movement=1, notification="page")
    last_output = "xT,wU,dU" if guarded else "xT,wH,dH,wU,dU"
    row("storageIntake", "same", last_output, hits=repeated, page="UUU")
    row("storageIntakeEdit", "same", last_output, hits=changed, page="UUU")
    row("willFocus", "noFocus", "wH,xH,dH," + restore)
    row("didFocus", "noFocus", "wH,dH,xH," + restore)
    row("willRead", "noFocus", "wH,xH,aH,noFocus,dH," + restore)
    row("storedEdit", "same", "wH,dH,xH," + restore, hits=changed)
    row("paintPage", "noFocus", "xT,wP,dP" if prepared else "xT,wP,dP,wH,dH",
        page="PPP" if prepared else "HPP", selected="page" if prepared else "-", movement=1, notification="page")
    row("storedPage", "noFocus", "wH,dH,xH,wP,dP",
        page="PPP", selected="page" if retained else "-", movement=1, notification="page")
    row("storageDeny", "same", "xT" if guarded else "wH,dH,xH,wT,dT")
    return first


def check(log, summary, nodes, mode):
    warnings = replies.completed_case(summary, nodes, method="PublicationStudy/scenarios()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected phase in publication study")
    return len(verify(log, expected(mode))), warnings


def regressions(work, app):
    label = "guarded-ReentrantStudy"
    _, summary, nodes = replies.execute(work, app, label, "ReentrantStudy")
    count, warnings = reentry.check((work / f"{label}.log").read_text(), summary, nodes, "staged")
    print(f"{label}  {count} observations, runtime warnings "
          f"{warnings if warnings is not None else 'unavailable'}", flush=True)
    reentry.regressions(work, app)


def isolate_host(app):
    # Another worktree can run the real Debug host outside our launch
    # lock. Keep the app identity unique to this export across all modes.
    identifier = "local.appkittesting.moonrabbit.study-" + uuid.uuid4().hex
    replace(app / "MoonRabbit.xcodeproj/project.pbxproj",
            "PRODUCT_BUNDLE_IDENTIFIER = local.moonrabbit.debug;",
            f"PRODUCT_BUNDLE_IDENTIFIER = {identifier};")


def prepare(repo, work, revision):
    app = replies.prepare(repo, work, moon=revision)
    isolate_host(app)
    replies.install(app, True)
    ownership.evidence(app)
    ownership.guard_results(app, retire=True)
    ownership.track_resignation(app)
    reentry.instrument(app)
    reentry.policy(app, "staged")
    instrument(app)
    return app


def compare(repo, work, revision):
    before, tools = replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = prepare(repo, work, revision)
    source = app / "Sources/SwiftTerm"
    files = [source / name for name in ("PrismTerminalView.swift", "PrismSession.swift")]
    control = {file: file.read_bytes() for file in files}
    for mode in MODES:
        try:
            policy(app, mode)
            _, summary, nodes = replies.execute(work, app, mode, "PublicationStudy")
            log = (work / f"{mode}.log").read_text()
            count, warnings = check(log, summary, nodes, mode)
            print(f"{mode}  {count} observations, runtime warnings "
                  f"{warnings if warnings is not None else 'unavailable'}", flush=True)
            if mode == "guarded":
                regressions(work, app)
        finally:
            for file, data in control.items():
                if file.read_bytes() != data:
                    file.write_bytes(data)
    if before != replies.inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print(f"VERIFIED  {len(MODES)} runs including both controls, each with {count} observations. "
          "Guarded candidate also verified 28 reentry observations, 39 replies, 31 phase records "
          "and 13 navigation and retry observations.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=REVISIONS, default=replies.LATEST[:7])
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-publication.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, REVISIONS[args.revision])
