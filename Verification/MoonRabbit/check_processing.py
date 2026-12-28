# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Test wrapped terminal projections and the limits of a TextKit delegate in a disposable export."""
import argparse
from pathlib import Path
import shutil
import tempfile

import check_publication as publication
from check_publication import replies
from study import HERE, ROOT, replace, toolchain, verify


def instrument(app):
    for name in ("ProcessingStudy.swift", "WrapStudy.swift"):
        shutil.copy(HERE / name, app / "Tests")
    replace(app / "Sources/SwiftTerm/PrismFind.swift", "    private var latest: Attempt?",
            "    private var latest: Attempt?\n    var studyAttempt: AnyObject? { latest }")
    view = app / "Sources/SwiftTerm/PrismTerminalView.swift"
    replace(view, "    var studyPainted:", "    var studyApproval: FindWillCheck?\n    var studyPainted:")
    # An ordinary observer must not edit the characters. Test a single
    # adjustment by the app's own will-process delegate, if it has one.
    with view.open("a") as swift:
        swift.write("""
@MainActor
final class FindWillCheck: NSObject, @MainActor NSTextStorageDelegate {
    var action: ((NSTextStorage) -> Void)?
    var observe: ((NSTextStorage) -> Void)?

    func textStorage(
        _ textStorage: NSTextStorage, willProcessEditing mask: NSTextStorageEditActions,
        range: NSRange, changeInLength delta: Int
    ) {
        guard mask.contains(.editedCharacters) else { return }
        let check = action
        action = nil
        observe?(textStorage)
        check?(textStorage)
    }
}
""")
    replace(view, "        studyStorage?()", """        let delegate = draft == nil || mayPublishFind == nil ? nil : studyApproval
        let old = delegate == nil ? nil : storage.map { NSAttributedString(attributedString: $0) }
        studyStorage?()
        let installed = delegate != nil && storage?.delegate === delegate""")
    replace(view, "        storage?.setAttributedString(next)", """        if installed, let storage, let delegate, let old, let allow {
            delegate.action = { [self] value in
                guard value === storage, !allow(), value.delegate === delegate,
                    textStorage === value, sequence == presentation else { return }
                value.setAttributedString(old)
            }
            defer { delegate.action = nil }
            storage.setAttributedString(next)
        } else {
            storage?.setAttributedString(next)
        }""")


def project_together(view):
    # No incoming line joins or breaks are visible to the old page's readers.
    # Keep selection changes out of preparation, including a rejected rewrap.
    replace(view, """        self.cursor = cursor
        if composition.hasMarkedText() { composition.context.invalidateCharacterCoordinates() }
        let rewrapped = self.joins != joins
        if rewrapped {
            cancelSelectionDrag()
            self.joins = joins
            selectedReferenceWatch = nil
            setSelectedRange(NSRange(location: 0, length: 0))
        }
        if self.lines != lines {
            self.lines = lines
            refresh(draft) { [self] in""", """        if composition.hasMarkedText() { composition.context.invalidateCharacterCoordinates() }
        guard current == presentation else { return }
        let rewrapped = self.joins != joins
        if self.lines != lines {
            let proposal = draft ?? prepareText(lines)
            guard current == presentation else { return }
            refresh(proposal, rewrapped: rewrapped, publish: { [self] in
                self.lines = lines
                self.joins = joins
                self.cursor = cursor
            }) { [self] in""")
    replace(view, """                return false
            }
        }
        guard current == presentation else { return }""", """                return false
            }
        } else {
            guard allow?() != false, current == presentation else { return }
            self.cursor = cursor
            if rewrapped {
                cancelSelectionDrag()
                self.joins = joins
                selectedReferenceWatch = nil
                setSelectedRange(NSRange(location: 0, length: 0))
            }
        }
        guard current == presentation else { return }""")
    replace(view, "    private func refresh(_ draft: PreparedText? = nil, allow: (() -> Bool)? = nil) {",
            """    private func refresh(
        _ draft: PreparedText? = nil, rewrapped: Bool = false,
        publish: (() -> Void)? = nil, allow: (() -> Bool)? = nil
    ) {""")
    replace(view, "        rowBreaks = prepared.breaks\n", "")
    replace(view, """        selectionDrag = selectionDrag.invalidated(if: !sameText)
        let preserve = sameText || (selectionDrag == .idle && keepsReference(in: next))""",
            """        let preserve = !rewrapped && (sameText || (selectionDrag == .idle && keepsReference(in: next)))""")
    replace(view, "        let previous = restoringSelection", """        let previous = restoringSelection
        selectionDrag = selectionDrag.invalidated(if: rewrapped || !sameText)
        publish?()
        rowBreaks = prepared.breaks""")


def delegates():
    # The first observation and the delegates have different jobs. Check
    # the order as measured on this system, even for a pre-existing delegate.
    source = {line.split()[1] + line.split()[2]: line.split(" events=")[0]
              for line in publication.expected("guarded")}
    result = []
    for order in ("baseline", "early", "late", "occupied", "restored"):
        installed = order in ("early", "late")
        mark = "g" if installed else "s" if order == "occupied" else ""

        def notification(page, *, during="", restore=False):
            delegate = f",{mark}{page}" if mark else ""
            return f"w{page}{during}{delegate},d{'T' if restore else page}"

        history = notification("H")
        tail = notification("T")
        update = notification("U")

        def row(name, events, *, later=False):
            # The focus, page, selection and work contracts are shared
            # with the equivalent earlier intervention before storage.
            original = name if name in ("willFocus", "willRead") else name.replace("will", "paint")
            for phase in ("first", "end"):
                header = source[phase + original]
                body = header.replace(f"{phase} {original} ", f"{phase} {order} {name} ")
                extra = "," + history if phase == "end" and later else ""
                result.append(f"{body} events={events}{extra}")

        row("stable", history)
        for name in ("willFocus", "willRead", "willEdit", "willSame", "willIntake", "willIntakeEdit"):
            inside = ",xH,aH,noFocus" if name == "willRead" else ",xH"
            events = notification("H", during=inside, restore=installed)
            if name.startswith("willIntake"):
                events += "," + update
            elif not installed:
                events += "," + tail
            row(name, events, later=name in ("willSame", "willIntake"))
        row("didFocus", history + ",xH," + tail)
        row("storedEdit", history + ",xH," + tail)
        row("storageReadPage", "xT," + notification("P") + ",aT,noFocus")
    return result


def wrapped(together):
    # M is physical tail with history joins. R is physical history with
    # tail joins. Neither is a coherent version of the terminal.
    preparing = "pT,sT,bT" if together else "pT,sM,bM"
    returning = "pH,sH,bH" if together else "pR,sR,bR"
    edit = preparing + ",wH,dH,eH"
    recovery = edit + "," + returning + ",wT,dT,eT"
    rows = []
    for wide in ("history", "tail"):
        for name, events in (("stable", edit), ("storageEdit", preparing), ("willEdit", recovery),
                             ("delegateEdit", preparing + ",wH,gH,dT,eT"), ("didEdit", recovery)):
            for phase in ("first", "end"):
                if name == "stable":
                    state = "H qold mutations=1 queued=0 exit=[1] decisions=1:apply set=[1]"
                elif phase == "first":
                    state = "T - mutations=0 queued=2 exit=[1] decisions=1:nil set=[]"
                else:
                    state = ("T qzthird mutations=0 queued=0 exit=[1, 2, 3, 4] "
                             "decisions=1:nil,2:apply,3:apply,4:apply set=[2, 3, 4]")
                rows.append(f"ATL {phase} {wide} {name} {state} events={events}")
    return rows


def identities():
    # The same physical answer can survive the session watch and fail
    # the request watch, or survive both and lose the intake revision.
    first = {
        "stable": "aT,focused,owned,ok,wH,dH",
        "paintRead": "xT,aT,noFocus",
        "paintReadSession": "xT,aT,stale",
        "paintReadEdit": "xT,aT,focused,stale",
        "paintSame": "xT,aT,focused,stale",
        "paintIntake": "xT,aT,focused,owned,mutated,wU,dU",
        "paintIntakeEdit": "xT,aT,focused,stale,wU,dU",
        "storageReadPage": "xT,wP,dP,aT,noFocus",
        "willRead": "wH,xH,aH,noFocus,dH,wT,dT",
    }
    headers = {tuple(row.split()[1:3]): row.split(" events=")[0] for row in publication.expected("guarded")}
    rows = []
    for name, events in first.items():
        for phase in ("first", "end"):
            later = ",wH,dH" if phase == "end" and name in ("paintSame", "paintIntake") else ""
            rows.append(headers[phase, name] + " events=" + events + later)
    return rows


def check(log, summary, nodes, suite, *, together):
    if suite == "ProcessingStudy":
        rows = delegates()
    elif suite == "WrapStudy":
        rows = wrapped(together)
    elif suite == "ReadIdentityStudy":
        rows = identities()
    else:
        raise ValueError(suite)
    warnings = replies.completed_case(summary, nodes, method=suite + "/scenarios()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected phase in processing study")
    return len(verify(log, rows)), warnings


def measure(work, app):
    view = app / "Sources/SwiftTerm/PrismTerminalView.swift"
    control = view.read_bytes()
    for mode in ("before", "together", "restored"):
        together = mode == "together"
        try:
            if together:
                project_together(view)
            suites = ("WrapStudy", "ProcessingStudy", "ReadIdentityStudy", "PublicationStudy") if together else ("WrapStudy",)
            for suite in suites:
                label = mode + "-" + suite
                _, summary, nodes = replies.execute(work, app, label, suite)
                log = (work / f"{label}.log").read_text()
                if suite == "PublicationStudy":
                    count, warnings = publication.check(log, summary, nodes, "guarded")
                else:
                    count, warnings = check(log, summary, nodes, suite, together=together)
                print(f"{label}  {count} observations, runtime warnings "
                      f"{warnings if warnings is not None else 'unavailable'}", flush=True)
        finally:
            if view.read_bytes() != control:
                view.write_bytes(control)


def compare(repo, work, revision):
    before, tools = replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = publication.prepare(repo, work, revision)
    publication.policy(app, "guarded")
    instrument(app)
    measure(work, app)
    if before != replies.inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print("VERIFIED  Three wrapped-line runs of 20 observations, 100 delegate observations, "
          "18 request identity observations and 52 publication observations.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    choices = [name for name, sha in replies.REVISIONS.items() if sha != replies.MOON]
    parser.add_argument("--revision", choices=choices, default=replies.LATEST[:7])
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-processing.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, replies.REVISIONS[args.revision])
