# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Check split keyboard destinations without installing a menu or showing a window."""
import argparse
from pathlib import Path
import shutil
import tempfile

from check_shortcuts import MOON, execute, inputs, prepare
from compare_tests import cases_in
from study import HERE, ROOT, completed, replace, toolchain, verify


REVISIONS = {MOON[:7]: MOON, "6390a96": "6390a96bfc930d593fa583817c58a3b033182d79"}
EXPECTED = """ATL control window declined offers=1
ATL control host R>R RaRbRc L=end R=abc
ATL control element R>R RaRbRc L=end R=abc
ATL window window handled offers=1
ATL window host R>R RaRbRc L=end R=abc
ATL window element R>R RaRbRc L=end R=abc
ATL dismissal host L>L LaLbLc L=abc R=end
ATL dismissal element L>L - stopped
ATL transfer host R>R RaLbRc L=bend R=ac
ATL transfer element R>L Ra stopped
ATL restored window declined offers=1
ATL restored host R>R RaRbRc L=end R=abc
ATL restored element R>R RaRbRc L=end R=abc
ATL picker control selected=0>1 reveals=1 original
ATL picker sameTitle selected=0>1 reveals=1 other
ATL picker restored selected=0>1 reveals=1 original""".splitlines()


def install(app):
    helper = app / "Tests/TerminalHostedCommands.swift"
    replace(helper, "prepared.verify(shortcut, item:", "prepared.verify(shortcut, in: root, item:")
    window = app / "Sources/TerminalWindow.swift"
    marker = "    static let defaultContentRect = "
    replace(window, marker, '''    var interceptFind = false
    var findOffers = 0
    weak var dismissTo: NSView?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.charactersIgnoringModifiers == "f", event.keyCode == 3,
            event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
        {
            findOffers += 1
            if interceptFind { return true }
        }
        return super.performKeyEquivalent(with: event)
    }

''' + marker)
    replace(app / "Sources/SwiftTerm/PrismFind.swift", "view.window?.makeFirstResponder(view)",
            "view.window?.makeFirstResponder((view.window as? TerminalWindow)?.dismissTo ?? view)")
    picker = app / "Sources/TerminalPanePicker.swift"
    replace(picker, "    @objc private func openSelection() {",
            "    var resolveByTitle = false\n    @objc private func openSelection() {")
    replace(picker, "        if reveal(selected.id) {", '''        let destination = resolveByTitle
            ? rows.first(where: { $0.title == selected.title }) ?? selected : selected
        if reveal(destination.id) {''')
    shutil.copy(HERE / "SplitRoutes.swift", app / "Tests")


def check(log, summary, nodes):
    count = completed(summary)
    cases = list(cases_in(nodes))
    if (len(cases) != 1 or cases[0].get("nodeIdentifier") != "SplitRoutes/destinations()"
            or cases[0].get("result") != "Passed" or cases[0].get("children")):
        raise ValueError("Expected one completed split destination test")
    verify(log, EXPECTED)
    return count


def compare(repo, work, revision):
    before, tools = inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = prepare(repo, work, moon=revision)
    install(app)
    _, summary, nodes = execute(work, app, "routes", "SplitRoutes")
    count = check((work / "routes.log").read_text(), summary, nodes)
    if before != inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    print(f"VERIFIED  {len(EXPECTED)} split and picker fixtures, four injected faults. "
          f"Runtime warnings {count if count is not None else 'unavailable'}.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=REVISIONS, default=MOON[:7])
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-routes.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, REVISIONS[args.revision])
