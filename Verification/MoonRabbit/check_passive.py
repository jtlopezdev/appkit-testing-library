# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Measure silent returns without instrumenting either editor’s selection setters."""
import argparse
from pathlib import Path
import shutil
import tempfile

from check_tracking import REVISIONS, instrument_find, publication, replies, selections
from study import HERE, ROOT, replace, toolchain, verify


def prepare(repo, work, revision, *, direct=False):
    # Keep the application's original selection and repaint policies.
    app = replies.prepare(repo, work, moon=revision)
    source = app / "Sources/SwiftTerm"
    originals = {path: path.read_bytes() for path in (
        source / "PrismSelection.swift", source / "PrismViewReading.swift", source / "TerminalFindControls.swift"
    )} if direct else {}
    publication.isolate_host(app)
    selections.instrument_page(app, interrupt_range=not direct)
    shutil.copy(HERE / ("LayerStudy.swift" if direct else "PassiveStudy.swift"), app / "Tests")
    if not direct:
        instrument_find(app)
    view = source / "PrismTerminalView.swift"
    replace(view, "    var clipboard = NSPasteboard.general", "    var clipboard = NSPasteboard.withUniqueName()")
    replace(view, "    var findPasteboard = NSPasteboard(name: .find)",
            "    lazy var findPasteboard = NSPasteboard.withUniqueName()")
    hook = "" if direct else "    var studyRange: ((NSRange) -> Void)?\n"
    replace(view, "    private(set) var displayedRevision:", hook + """    private(set) var presentation: UInt64 = 0
    private(set) var displayedRevision:""")
    replace(view, "        displayedRevision = nil", "        presentation &+= 1\n        displayedRevision = nil")
    if direct:
        if any(path.read_bytes() != data for path, data in originals.items()):
            raise ValueError("The direct trial requires the original selection and accessibility files")
        for path in (*source.glob("*.swift"), app / "Tests/LayerStudy.swift", app / "Tests/SelectionPage.swift"):
            if any(hook in path.read_text() for hook in ("studyRange", "studyChange", "reportChange")):
                raise ValueError(f"Unexpected selection hook in {path.name}")
    return app


# Independent script and measured profile. The native writer in the Swift
# test checks the actual installations, the app's reference and the next edit.
MODES = ("plain", "sampled", "restored")
HOSTS = ("terminal", "cold", "laid")
FIND_WRITES = {
    "idle": 0, "same": 1, "round": 2, "side": 2, "dirtySide": 2, "dirtyRange": 2,
    "stackSide": 3, "stackRange": 3, "other": 0, "redraw": 0, "layout": 0,
    "typing": 0, "forward": 0, "forwardSame": 1,
}
EVENTS = {
    "idle": "", "same": "Au", "redraw": "", "layout": "",
    "first": "Bu,Au", "second": "Bu,Au", "wrapped": "Bu,Au", "emoji": "Ku,Au",
    "decomposed": "Du,Au", "multiple": "Mu,Au", "separator": "Su,Au", "secondary": "Xu,Au",
    "affinity": "Ad,Au", "seam": "Wu,Lu", "caret": "Cd,Ed", "normalized": "Ed,Ed", "caretSide": "Iu,Id",
}
# A caret at the end of the final newline stayed downstream on a request
# for upstream affinity. Keep it as an unchanged control.
NONEMPTY = {"first", "second", "wrapped", "emoji", "decomposed", "multiple", "separator", "secondary", "seam"}
RETURNS = NONEMPTY | {"affinity", "caret", "caretSide"}


def observation(mode, ranges, side):
    return f"range={str(ranges).lower()} side={str(side).lower()}" if mode == "sampled" else "off"


def expected():
    rows = []
    for mode in MODES:
        for name, writes in FIND_WRITES.items():
            result = observation(mode, name in {"round", "dirtyRange", "stackRange"}, name in {"side", "dirtySide"})
            # Even an equal installation can change the active end. With a
            # forward starting selection the same installation has no effect.
            effect = "extend replace" if writes or name == "forward" else "collapse insert"
            rows.append(f"ATL passive {mode} find {name} {result} writes={writes} {effect}")
        for name, events in EVENTS.items():
            phase = 1 if name in {"first", "caret", "normalized", "caretSide"} else 2 if name == "second" else 3
            retained = name not in NONEMPTY and name != "caret"
            trace = events + ",return" if events else "return"
            for host in HOSTS:
                # Deliberately retain the missed excursions in this profile.
                ranges = (host != "cold" and name in NONEMPTY) or (host != "terminal" and name == "caret")
                result = observation(mode, ranges, host != "terminal" and name == "caretSide")
                rows.append(f"ATL passive {mode} {host} {name} {result} at={phase}"
                            f" reference={str(retained).lower()} events={trace}")
    return rows


def direct_expected():
    rows = []
    # No getter interruptions. The three timings of the wrapped move
    # collapse to a single case. Also change range and affinity together.
    changes = {"wrapped", "emoji", "decomposed", "multiple", "separator", "secondary", "seam", "combined"}
    for preparation in ("clean", "dirty"):
        for mode in ("witness", *MODES):
            for name in ("idle", "same", "redraw", "layout", "wrapped", "emoji", "decomposed",
                         "multiple", "separator", "secondary", "affinity", "seam", "caret",
                         "normalized", "caretSide", "combined"):
                result = observation(mode, name in changes, name == "combined")
                pending = preparation == "dirty" or name in changes or name == "redraw"
                retained = name not in changes and name != "caret"
                rows.append(f"ATL layer {preparation} {mode} {name} {result}"
                            f" pending={str(pending).lower()} reference={str(retained).lower()}")
    return rows


def turn_expected():
    # Each tuple describes exactly one trial. Only an initially pending redraw
    # during event tracking can either remain pending or be serviced by AppKit.
    rows = []
    for schedule in ("adjacent", "callback", "siblings", "entry", "exit", "separate", "nested", "otherMode"):
        exposed = schedule in {"entry", "exit", "separate", "nested"}
        for preparation in ("clean", "dirty"):
            pending = (preparation == "dirty",)
            if preparation == "dirty" and schedule not in {"adjacent", "otherMode"}:
                pending = (True, False)
            for mode in ("witness", *MODES):
                for name in ("idle", "same", "affinity", "caret", "normalized", "caretSide"):
                    result = observation(mode, exposed and name == "caret",
                                         exposed and name in {"affinity", "caretSide"})
                    rows.append(tuple(
                        f"ATL turns {schedule} {preparation} {mode} {name} {result}"
                        f" pending={str(dirty).lower()} reference={str(name != 'caret').lower()}"
                        for dirty in pending))
    return rows


def check_turns(log):
    lines = log.splitlines()
    if lines.count("** TEST SUCCEEDED **") != 1:
        raise ValueError("Missing or duplicate run-loop study completion")
    rows = [line for line in lines if line.startswith("ATL ")]
    expected_rows = turn_expected()
    if len(rows) != len(expected_rows):
        raise ValueError(f"Expected {len(expected_rows)} run-loop observations, got {len(rows)}")
    for number, (row, allowed) in enumerate(zip(rows, expected_rows), 1):
        if row not in allowed:
            raise ValueError(f"Unexpected run-loop observation {number}: {row!r}, expected {allowed!r}")
    return len(rows)


def check(log, summary, nodes, *, direct=False, turns=False):
    suite = "RunLoopStudy" if turns else "LayerStudy" if direct else "PassiveStudy"
    warnings = replies.completed_case(summary, nodes, method=f"{suite}/scenarios()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected phase in passive study")
    if turns:
        return check_turns(log), warnings
    return len(verify(log, direct_expected() if direct else expected())), warnings


def compare(repo, work, revision, *, direct=False, turns=False):
    before, tools = replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = prepare(repo, work, revision, direct=direct or turns)
    suite = "RunLoopStudy" if turns else "LayerStudy" if direct else "PassiveStudy"
    _, summary, nodes = replies.execute(work, app, suite, suite)
    log = (work / f"{suite}.log").read_text()
    count, warnings = check(log, summary, nodes, direct=direct, turns=turns)
    if turns:
        by_mode = {}
        for mode in ("witness", *MODES):
            rows = [line for line in log.splitlines() if line.startswith("ATL turns ") and f" dirty {mode} " in line]
            by_mode[mode] = sum("pending=true" in row for row in rows)
        print("Redraw still pending after initially dirty trials (48 per mode)", by_mode)
    if before != replies.inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print(f"VERIFIED  {count} observations including misses, runtime warnings "
          f"{warnings if warnings is not None else 'unavailable'}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=("8525606", "6e3bd24"), default="8525606")
    kind = parser.add_mutually_exclusive_group()
    kind.add_argument("--direct", action="store_true",
                      help="Run back-to-back terminal writes with unmodified accessibility getters")
    kind.add_argument("--turns", action="store_true",
                      help="Vary run-loop timing of silent terminal caret and affinity changes")
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-passive.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, REVISIONS[args.revision], direct=args.direct, turns=args.turns)
