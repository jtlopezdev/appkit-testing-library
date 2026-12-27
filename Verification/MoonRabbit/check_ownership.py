# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Compare the same held searches before and after changing ownership checks in an export."""
import argparse
from pathlib import Path
import shutil
import tempfile

import check_replies as replies
from study import HERE, ROOT, replace, toolchain, verify


def guarded_rows():
    # Start from the independent strict rows, never from an observed trace.
    # Even deliberate bypasses of the cancellation/session comparisons now
    # encounter a second, independent owner check.
    bypass = {
        "allowCancelled": "ATL allowCancelled same cancelled 23 l decisions=2:apply,3:apply "
                          "installs=2:7+2:original,3:0+1:original final=0+1",
        "allowReopen": "ATL allowReopen lost cancelled 2 l decisions=2:apply installs=2:0+1:original final=0+1",
        "skipSession": "ATL skipSession stale live - - decisions=- installs=- final=-",
    }
    return replies.EXPORTS + [bypass.get(line.split()[1], line) for line in replies.FIND] + replies.HISTORY


def verify_guard(log):
    return verify(log, guarded_rows())


def phases(guarded):
    # One background start in each of the 31 original search schedules.
    # Record the cancel count and generation increment *inside* the clear,
    # then each commit's request ID and increments before / during commit.
    stable = "1:0/0"
    during = "1:0/1"
    second = "2:0/0"
    both = "2:0/0,3:0/0"
    commits = {
        "control": stable, "faster": second, "allowFaster": second, "sameQuery": both,
        "allowCancelled": both if guarded else both + ",1:2/0",
        "dismiss": "-", "allowDismiss": "-", "reopen": second,
        "allowReopen": second if guarded else second + ",1:2/0",
        "replace": "-", "skipSession": "-" if guarded else "1:1/0", "rebind": "-" if guarded else "1:2/0",
        "moveDuringCommit": during, "replaceDuringCommit": during, "returnDuringCommit": during,
        "checkMove": during, "checkReplace": during, "checkReturn": during,
        "countEveryCancel": stable if guarded else "-", "countReturn": during, "countRebind": "-",
        "countSameQuery": both, "countControl": stable, "restored": stable,
        "textKit.control": stable, "textKit.move": during, "textKit.checkMove": during,
        "textKit.replace": during, "textKit.checkReplace": during,
        "textKit.checkReturn": during, "textKit.countReturn": during,
    }
    return [f"PHASE {name} 1:0+0 1/{int(name == 'countEveryCancel' and not guarded)} {receipt}"
            for name, receipt in commits.items()]


def check_replies(log, summary, nodes, guarded):
    warnings = replies.completed_case(summary, nodes)
    rows = verify_guard(log) if guarded else verify(log, replies.expected(True))
    interleaved = list(replies.EXPORTS)
    for phase, row in zip(phases(guarded), rows[len(replies.EXPORTS):]):
        interleaved.extend([phase, row])
    observed = [line for line in log.splitlines() if line.startswith(("PHASE ", "ATL "))]
    if observed != interleaved:
        raise ValueError(f"Unexpected launch or commit phases: {observed!r}")
    return len(rows), warnings


def navigation(mode):
    # "qneedle\nqagain" has exactly two q's, at offsets 0 and 8. Reopening
    # Find starts at the first. A previous Next may never carry across.
    normal = (
        "clears=1:0+0,2:0+0 retired=2 queued=0 decisions=1:apply,2:apply "
        "installs=1:0+1:original,2:8+1:original final=8+1",
        "clears=1:0+0,2:0+0,3:0+0 retired=3 decisions=1:apply,2:apply,3:apply "
        "installs=1:0+1:original,2:8+1:original,3:0+1:original final=0+1")
    leak = (
        "clears=1:0+0 retired=1 queued=1 decisions=1:apply installs=- final=-",
        "clears=1:0+0,2:0+0,3:0+0 retired=3 decisions=1:apply,2:apply,3:apply "
        "installs=2:0+1:original,3:8+1:original final=8+1")
    dropped = (
        "clears=1:0+0 retired=1 queued=0 decisions=1:apply installs=- final=-",
        "clears=1:0+0,2:0+0 retired=2 decisions=1:apply,2:apply installs=2:0+1:original final=0+1")
    changed = {"original": normal, "guard": leak, "retire": dropped, "resign": dropped, "restored": normal}[mode]
    rows = []
    for name, state, (first, renewed) in (
        ("stable", "same", normal), ("focus", "noFocus", changed), ("session", "stale", changed),
        ("paneStable", "same", normal), ("paneFocus", "noFocus", dropped if mode == "resign" else normal),
    ):
        rows.append(f"ATL queue {name} {state} history {first}")
        rows.append(f"ATL renewed {name} {renewed}")
    apply = ("history q busy=false clears=1:0+0,2:0+0 decisions=1:retry,2r:apply "
             "installs=2:0+1:original final=0+1")
    busy = ("tail - busy=true clears=1:0+0,2:0+0 decisions=1:retry,2r:busy "
            "installs=2:0+0:original final=-")
    refused = "tail - busy=false clears=1:0+0,2:0+0 decisions=1:retry installs=- final=-"
    rebind = apply if mode in ("original", "restored") else refused
    return rows + ["ATL retry once same " + apply, "ATL retry twice same " + busy, "ATL retry rebind stale " + rebind]


def check_navigation(log, summary, nodes, mode):
    warnings = replies.completed_case(summary, nodes, method="QueueStudy/navigation()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected ReplyStudy phase in navigation")
    return len(verify(log, navigation(mode))), warnings


def guard_results(app, *, retire):
    # The existing study already increments generation on edits, options,
    # end editing, dismissal and changes of the terminal's session. Apply
    # one policy to every request, including synchronous and retry paths.
    source = app / "Sources/SwiftTerm"
    find = source / "PrismFind.swift"
    if retire:
        # Drop only directions that predate the transition. Cancelling at
        # return from commit could erase a replacement launched inside it.
        replace(source / "PrismFindWorker.swift", "    var generation: UInt64 = 0",
                """    var generation: UInt64 = 0 {
        didSet { waiting.removeAll() }
    }""")
    replace(find, "        if worker.countEveryCancel { worker.generation &+= 1 }\n", "")
    replace(find, "            if self.worker.countChanges && self.worker.generation != generation { return }\n"
                  "            let before", "            guard self.worker.generation == generation else { return }\n"
                  "            let before")
    replace(find, """            if self.worker.checkAgain {
                guard owner.permits(view), self.current(request) else { return }
            }
            if self.worker.countChanges && self.worker.generation != generation { return }""",
            """            guard owner.permits(view), self.current(request),
                self.worker.generation == generation else { return }""")


def evidence(app):
    source = app / "Sources/SwiftTerm"
    worker = source / "PrismFindWorker.swift"
    replace(worker, "    var pending: Bool", """    var studyQueued: Int { waiting.count }
    var studyClears: [String] = []
    var studyClearing = false
    var studyClearCancels = 0
    var studyClearChanges: UInt64 = 0
    var studyPhases: [String] = []
    var studyStarts: String { studyClears.joined(separator: ",") }
    var pending: Bool""")
    selection = source / "PrismSelection.swift"
    replace(selection, """        if !restoringSelection && displayedRevision != nil {
            liveFind?.cancel()""", """        if !restoringSelection && displayedRevision != nil {
            if let worker = liveFind?.worker, worker.studyClearing { worker.studyClearCancels += 1 }
            liveFind?.cancel()""")
    find = source / "PrismFind.swift"
    # A queued Next can begin inside the previous finish. Attribute its
    # initial clear separately from the outer request's result setter.
    replace(find, """        if background {
            view.setSelectedRange(NSRange(location: 0, length: 0))""", r"""        if background {
            do {
                let previous = view.studyDidSelect
                let clearing = worker.studyClearing
                let priorGeneration = worker.generation
                worker.studyClearing = true
                view.studyDidSelect = { [weak worker] range, _ in
                    worker?.studyClears.append("\(studyID):\(range.location)+\(range.length)")
                }
                defer {
                    view.studyDidSelect = previous
                    worker.studyClearing = clearing
                    worker.studyClearChanges &+= worker.generation &- priorGeneration
                }
                view.setSelectedRange(NSRange(location: 0, length: 0))
            }""")
    anchor = "            let decision = source.commit(result.scroll, request.retrying)"
    replace(find, anchor, "            let before = self.worker.generation\n" + anchor + r"""
            let after = self.worker.generation
            self.worker.studyPhases.append("\(studyID):\(before &- generation)/\(after &- before)")""")
    for name, anchor, prefix in (("FindReplies", "        let order = commits.isEmpty", ""),
                                 ("HistoryReplies", '        print("ATL textKit', "textKit.")):
        path = app / f"Tests/{name}.swift"
        replace(path, anchor, r'''        let phases = worker.studyPhases.joined(separator: ",")
        let clear = "\(worker.studyStarts) \(worker.studyClearCancels)/\(worker.studyClearChanges)"
        print("PHASE ''' + prefix + r'''\(change.rawValue) \(clear) \(phases.isEmpty ? "-" : phases)")
''' + anchor)
    replace(source / "TerminalFindControls.swift", "    private let feedback =",
            "    var studyFeedback: NSTextField { feedback }\n    private let feedback =")
    shutil.copy(HERE / "QueueStudy.swift", app / "Tests")
    shutil.copy(HERE / "RetryStudy.swift", app / "Tests")


def track_resignation(app):
    # With a dismissed bar, Command-G starts on the terminal. No search
    # field ends editing when the terminal relinquishes first responder.
    selection = app / "Sources/SwiftTerm/PrismSelection.swift"
    replace(selection, "        return super.resignFirstResponder()", """        let owner = liveFind?.worker
        let resigned = super.resignFirstResponder()
        if resigned { owner?.generation &+= 1 }
        return resigned""")


MODES = ("original", "guard", "retire", "resign", "restored")


def compare(repo, work, revision):
    before, tools = replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = replies.prepare(repo, work, moon=revision)
    replies.install(app, True)
    evidence(app)
    source = app / "Sources/SwiftTerm"
    files = [source / "PrismFind.swift", source / "PrismFindWorker.swift", source / "PrismSelection.swift"]
    original = {file: file.read_bytes() for file in files}
    for mode in MODES:
        guarded = mode not in ("original", "restored")
        try:
            if guarded:
                guard_results(app, retire=mode != "guard")
            if mode == "resign":
                track_resignation(app)
            for suite in ("ReplyStudy", "QueueStudy"):
                label = f"{mode}-{suite}"
                _, summary, nodes = replies.execute(work, app, label, suite)
                log = (work / f"{label}.log").read_text()
                if suite == "ReplyStudy":
                    count, warnings = check_replies(log, summary, nodes, guarded)
                else:
                    count, warnings = check_navigation(log, summary, nodes, mode)
                print(f"{label}  {count} observations, runtime warnings "
                      f"{warnings if warnings is not None else 'unavailable'}", flush=True)
        finally:
            for file, data in original.items():
                if file.read_bytes() != data:
                    file.write_bytes(data)
    if before != replies.inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print(f"VERIFIED  {len(MODES)} runs including both controls, each with 39 replies, "
          "31 phase records and 13 navigation and retry observations.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    choices = [name for name, sha in replies.REVISIONS.items() if sha != replies.MOON]
    parser.add_argument("--revision", choices=choices, default=replies.LATEST[:7])
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-ownership.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, replies.REVISIONS[args.revision])
