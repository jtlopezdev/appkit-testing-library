# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Challenge silent selection sampling during synchronous terminal edits and getter returns."""
import argparse
from pathlib import Path
import shutil
import tempfile

import check_passive as passive
from study import HERE, ROOT, replace, toolchain, verify


def getters(app):
    source = app / "Sources/SwiftTerm"
    path = source / "PrismSelection.swift"
    original = path.read_text()
    expression = "selectionDrag == .cancelled ? [NSValue(range: selectedRange())] : super.selectedRanges"
    replace(path, "            " + expression, f"""            let answer = {expression}
            studyGetter?("ranges")
            return answer""")
    if path.read_text().split("override var selectedRanges:")[0] != original.split("override var selectedRanges:")[0]:
        raise ValueError("Changed selection setter")
    primary = "selectionDrag == .cancelled ? NSRange(location: 0, length: 0) : super.selectedRange()"
    replace(path, "        " + primary, f"""        let answer = {primary}
        studyGetter?("primary")
        return answer""")
    replace(source / "PrismTerminalView.swift", "    private(set) var presentation:", """    var studyGetter: ((String) -> Void)?
    override var selectionAffinity: NSSelectionAffinity {
        let answer = super.selectionAffinity
        studyGetter?("affinity")
        return answer
    }
    private(set) var presentation:""")
    replace(source / "PrismViewReading.swift",
            "    override func accessibilitySelectedTextRange() -> NSRange { reading.logical(selectedRange()) }",
            """    override func accessibilitySelectedTextRange() -> NSRange {
        let answer = reading.logical(selectedRange())
        studyGetter?("ax")
        return answer
    }""")
    shutil.copy(HERE / "GetterStudy.swift", app / "Tests")


# These are the observed native differences on the reviewed runtime.
# A skipped hint is checked independently, even in unchanged controls.
SCHEDULES = {
    "direct": ("bare", "format", "batch", "other"),
    "ax": ("bare", "format", "batch", "other"),
    "ranges": ("bare", "format", "hold"),
    "affinity": ("bare", "format", "hold"),
}
SUITES = {"PhaseStudy": ("direct",), "GetterStudy": ("ax", "ranges", "affinity")}
CASES = ("idle", "same", "normalized", "caret", "caretSide", "affinity", "wrapped", "secondary")


def endpoints():
    # Which faults are visible before leaving this check? A primary
    # disagreement on the deferred read can only invalidate the sample.
    changes = {"caret", "wrapped", "secondary", "caretSide", "affinity"}
    visible = {
        "1": changes,
        "2": {"caret", "wrapped", "secondary"},
        "primary": {"wrapped", "secondary"},
        "redraw": changes,
        "deferred": {"caret", "wrapped"},
    }
    rows = []
    for phase in ("before", "during", "after"):
        for timing, detected in visible.items():
            for name in CASES:
                side = name in {"normalized", "caretSide", "affinity"}
                site = "primary" if timing == "primary" else "affinity" if side else "ranges"
                write = {"deferred": "RA", "redraw": "AR"}.get(timing, "A")
                trace = {"before": write + "C", "during": "C" + write + "B", "after": "C" + write}[phase]
                if name in detected and (phase != "during" or timing == "deferred"):
                    result = "stale"
                    if phase == "before":
                        trace = write
                else:
                    # A later difference cannot date the original change.
                    exposed = (phase == "during" and name in detected) or (phase == "before" and name in changes)
                    result = passive.observation("sampled", exposed and not side, exposed and side)
                    skipped = "R" in write or name in {"wrapped", "secondary"}
                    result += f" skipped={str(skipped).lower()}"
                rows.append(f"ATL endpoint {phase} {timing} {site} {name} {result} trace={trace}")
    return rows


def expected(suite):
    if suite == "EndpointStudy":
        return endpoints()
    rows = []
    for site in SUITES[suite]:
        nested = site in {"ranges", "affinity"}
        for schedule in SCHEDULES[site]:
            events = {"format": "AwdB", "batch": "ABwd"}.get(schedule, "AB")
            for mode in ("witness", "plain", "sampled", "restored"):
                for name in CASES:
                    redraw = name in {"wrapped", "secondary"}
                    exposed = schedule == "hold" if nested else redraw or schedule == "format"
                    result = passive.observation(mode, exposed and (redraw or name == "caret"),
                                                 exposed and name in {"caretSide", "affinity"})
                    if mode == "sampled":
                        skipped = nested and (redraw or schedule == "format")
                        result += f" skipped={str(skipped).lower()}"
                    rows.append(f"ATL phase {site} {schedule} {mode} {name} {result} events={events}")
    return rows


def check(log, summary, nodes, suite):
    warnings = passive.replies.completed_case(summary, nodes, method=f"{suite}/scenarios()")
    if any(line.startswith("PHASE ") for line in log.splitlines()):
        raise ValueError("Unexpected phase marker")
    return len(verify(log, expected(suite))), warnings


def compare(repo, work, revision):
    before, tools = passive.replies.inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = passive.prepare(repo, work, revision, direct=True)
    shutil.copy(HERE / "PhaseStudy.swift", app / "Tests")
    for suite in (*SUITES, "EndpointStudy"):
        if suite == "GetterStudy":
            getters(app)
        if suite == "EndpointStudy":
            shutil.copy(HERE / "EndpointStudy.swift", app / "Tests")
        for path in [*(app / "Sources/SwiftTerm").glob("*.swift"),
                     *(app / "Tests").glob("*Study.swift")]:
            source = path.read_text()
            if "reportChange(" in source or (suite == "PhaseStudy" and "studyGetter" in source):
                raise ValueError(f"Unexpected selection hook in {path.name}")
        _, summary, nodes = passive.replies.execute(work, app, suite, suite)
        count, warnings = check((work / f"{suite}.log").read_text(), summary, nodes, suite)
        if before != passive.replies.inputs() or tools != toolchain():
            raise ValueError("Package sources or toolchain changed during the study")
        print(f"VERIFIED  {suite} {count} observations including misses, runtime warnings "
              f"{warnings if warnings is not None else 'unavailable'}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=("8525606", "6e3bd24"), default="8525606")
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-phase.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, passive.REVISIONS[args.revision])
