# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Exercise the real Find editor, menu and terminal layer under local callback faults."""
import argparse
from pathlib import Path
import re
import shutil
import tempfile

from check_replies import LATEST
from check_shortcuts import execute, inputs, prepare
from compare_tests import cases_in
from study import HERE, ROOT, completed, replace, toolchain, verify


EXPECTED = """ATL type separate routed=original transfers=blocked
ATL type shared routed=original transfers=blocked
ATL offer separate routed=original transfers=blocked
ATL offer shared routed=original transfers=blocked
ATL direct separate routed=original transfers=blocked
ATL direct shared routed=original transfers=blocked
ATL selectMenu separate routed=original transfers=blocked
ATL selectMenu shared routed=original transfers=blocked
ATL consumption declined count=1
ATL consumption handled count=1
ATL watch focus noFocus
ATL watch document stale
ATL menu target rejected
ATL menu selector rejected
ATL menu restored focused
ATL layer clean false
ATL layer dirty rejected""".splitlines()


def install(app):
    helper = app / "Tests/TerminalHostedCommands.swift"
    replace(helper, "prepared.verify(shortcut, item:", "prepared.verify(shortcut, in: root, item:")
    window = app / "Sources/TerminalWindow.swift"
    marker = "    static let defaultContentRect = "
    replace(window, marker, """    var studyRead: (() -> Void)?
    var studyOffer: (() -> Bool)?
    override var isKeyWindow: Bool {
        studyRead?()
        return super.isKeyWindow
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let studyOffer, event.modifierFlags.contains(.command),
            event.charactersIgnoringModifiers == "a" { return studyOffer() }
        return super.performKeyEquivalent(with: event)
    }

""" + marker)
    menu = app / "Sources/TerminalMainMenu.swift"
    replace(menu, "private final class TerminalMainMenu: NSMenu {", """final class TerminalMainMenu: NSMenu {
    var studyRebind: (() -> (() -> Void))?""")
    marker = "        return super.performKeyEquivalent(with: event)"
    replace(menu, marker, """        let restore = studyRebind?()
        defer { restore?() }
""" + marker)
    shutil.copy(HERE / "BoundaryStudy.swift", app / "Tests")


def check(log, summary, nodes):
    warnings = completed(summary)
    tests = list(cases_in(nodes))
    if (len(tests) != 1 or tests[0].get("nodeIdentifier") != "BoundaryStudy/boundaries()"
            or tests[0].get("result") != "Passed" or tests[0].get("children")):
        raise ValueError("Expected one complete boundary test")
    verify(log, EXPECTED)
    sweeps = [line for line in log.splitlines() if line.startswith("SWEEP ")]
    expected = [f"{action} {kind}" for action in ("type", "offer", "direct", "selectMenu")
                for kind in ("separate", "shared")]
    if len(sweeps) != len(expected):
        raise ValueError("Expected one nonempty transfer sweep for each editor and input")
    for key, line in zip(expected, sweeps):
        match = re.fullmatch(rf"SWEEP {key} ([1-9][0-9]*) fresh transfers reached=([0-9,]+)", line)
        if not match:
            raise ValueError(f"Missing handoff data for {key}")
        reached = match[2].split(",")
        if len(reached) != int(match[1]) or any(value != str(i) for i, value in enumerate(reached, 1)):
            raise ValueError(f"Did not exercise every control read exactly once for {key}")
    return warnings


def run(app, work, label="boundaries"):
    _, summary, nodes = execute(work, app, label, "BoundaryStudy")
    log = (work / (label + ".log")).read_text()
    warnings = check(log, summary, nodes)
    for line in log.splitlines():
        if line.startswith("SWEEP "):
            print(line.partition(" reached=")[0])
    print(f"VERIFIED  {len(EXPECTED)} boundary observations. Runtime warnings {warnings}.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    repo = parser.parse_args().checkout.resolve()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="moon-boundaries.", dir=directory))
    before = inputs(), toolchain()
    print(work, LATEST, before[1], flush=True)
    app = prepare(repo, work, moon=LATEST)
    install(app)
    run(app, work)
    if before != (inputs(), toolchain()):
        raise ValueError("Package sources or toolchain changed during the study")
