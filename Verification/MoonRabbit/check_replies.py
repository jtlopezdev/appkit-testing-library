# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""Hold actual Find results and export destinations in a hidden Moon Rabbit test host."""
import argparse
from pathlib import Path
import shutil
import tempfile

from check_shortcuts import MOON, execute, inputs, prepare
from compare_tests import cases_in
from study import HERE, ROOT, completed, replace, toolchain, verify


LATEST = "6e3bd241a773b6688e7288de8726ea35fff1f943"
REVISIONS = {sha[:7]: sha for sha in (MOON, "6390a96bfc930d593fa583817c58a3b033182d79", LATEST)}
EXPORTS = """ATL binding s declined
ATL binding S declined
ATL snapshots 01 right left
ATL snapshots 10 right left
ATL latest 01 left left
ATL latest 10 left left
ATL restored 10 right left
ATL failed 10 missing left""".splitlines()
# The fixture starts with "latest line". The first l and the only li
# start at UTF-16 offsets 0 and 7. Entry, admission and installation are
# independent observations. All these fixed schedules expect no retries.
FIND = """ATL control same live 1 l decisions=1:apply installs=1:0+1:original final=0+1
ATL faster same cancelled 2 li decisions=2:apply installs=2:7+2:original final=7+2
ATL allowFaster same cancelled 2 li decisions=2:apply installs=2:7+2:original final=7+2
ATL sameQuery same cancelled 23 l decisions=2:apply,3:apply installs=2:7+2:original,3:0+1:original final=0+1
ATL allowCancelled same cancelled 231 l decisions=2:apply,3:apply,1:apply installs=2:7+2:original,3:0+1:original,1:0+1:original final=0+1
ATL dismiss lost cancelled - - decisions=- installs=- final=-
ATL allowDismiss lost cancelled - - decisions=- installs=- final=-
ATL reopen lost cancelled 2 l decisions=2:apply installs=2:0+1:original final=0+1
ATL allowReopen lost cancelled 21 l decisions=2:apply,1:apply installs=2:0+1:original,1:0+1:original final=0+1
ATL replace stale live - - decisions=- installs=- final=-
ATL skipSession stale live 1 l decisions=1:apply installs=1:0+1:replacement final=0+1
ATL rebind stale live - - decisions=- installs=- final=-
ATL moveDuringCommit lost live 1 - decisions=1:apply installs=- final=-
ATL replaceDuringCommit stale live 1 - decisions=1:apply installs=- final=-
ATL returnDuringCommit lost live 1 - decisions=1:apply installs=- final=-
ATL checkMove lost live 1 - decisions=1:apply installs=- final=-
ATL checkReplace stale live 1 - decisions=1:apply installs=- final=-
ATL checkReturn lost live 1 - decisions=1:apply installs=- final=-
ATL countEveryCancel same live 1 l decisions=1:apply installs=1:0+1:original final=0+1
ATL countReturn lost live 1 - decisions=1:apply installs=- final=-
ATL countRebind stale live - - decisions=- installs=- final=-
ATL countSameQuery same cancelled 23 l decisions=2:apply,3:apply installs=2:7+2:original,3:0+1:original final=0+1
ATL countControl same live 1 l decisions=1:apply installs=1:0+1:original final=0+1
ATL restored same live 1 l decisions=1:apply installs=1:0+1:original final=0+1""".splitlines()
HISTORY = """ATL textKit control same history q decisions=1:apply installs=1:0+1:original final=0+1
ATL textKit move lost history - decisions=1:apply installs=- final=-
ATL textKit checkMove lost history - decisions=1:apply installs=- final=-
ATL textKit replace stale history - decisions=1:apply installs=- final=-
ATL textKit checkReplace stale history - decisions=1:apply installs=- final=-
ATL textKit checkReturn lost history - decisions=1:apply installs=- final=-
ATL textKit countReturn lost history - decisions=1:apply installs=- final=-""".splitlines()

# Keep the stricter expectations above. These deviations are required to
# reproduce exactly, including the counterexample to the second check.
DIFFERENCES = {
    "ATL rebind stale live - - decisions=- installs=- final=-":
        "ATL rebind stale live 1 l decisions=1:apply installs=1:0+1:original final=0+1",
    "ATL moveDuringCommit lost live 1 - decisions=1:apply installs=- final=-":
        "ATL moveDuringCommit lost live 1 l decisions=1:apply installs=1:0+1:original final=0+1",
    "ATL replaceDuringCommit stale live 1 - decisions=1:apply installs=- final=-":
        "ATL replaceDuringCommit stale live 1 l decisions=1:apply installs=1:0+1:replacement final=0+1",
    "ATL returnDuringCommit lost live 1 - decisions=1:apply installs=- final=-":
        "ATL returnDuringCommit lost live 1 l decisions=1:apply installs=1:0+1:original final=0+1",
    "ATL checkReturn lost live 1 - decisions=1:apply installs=- final=-":
        "ATL checkReturn lost live 1 l decisions=1:apply installs=1:0+1:original final=0+1",
    "ATL countEveryCancel same live 1 l decisions=1:apply installs=1:0+1:original final=0+1":
        "ATL countEveryCancel same live - - decisions=- installs=- final=-",
    "ATL textKit move lost history - decisions=1:apply installs=- final=-":
        "ATL textKit move lost history q decisions=1:apply installs=1:0+1:original final=0+1",
    "ATL textKit replace stale history - decisions=1:apply installs=- final=-":
        "ATL textKit replace stale history q decisions=1:apply installs=1:0+1:replacement final=0+1",
    "ATL textKit checkReturn lost history - decisions=1:apply installs=- final=-":
        "ATL textKit checkReturn lost history q decisions=1:apply installs=1:0+1:original final=0+1",
}


def install_search(app):
    source = app / "Sources/SwiftTerm"
    worker = source / "PrismFindWorker.swift"
    replace(worker, "    private var task:", """    var studyHold: (@MainActor @Sendable () async -> Void)?
    var studyRetire: (@MainActor (Bool) -> Void)?
    var allowCancelled = false
    var skipSession = false
    private var task:""")
    replace(worker, "            await self?.complete(job, result: result)",
            """            await self?.studyHold?()
            await self?.complete(job, result: result)""")
    replace(worker, "        task = nil", """        defer { studyRetire?(Task.isCancelled) }
        task = nil""")
    replace(worker, "} else if !Task.isCancelled, let result {",
            "} else if !Task.isCancelled || allowCancelled, let result {")
    find = source / "PrismFind.swift"
    replace(find, "private let worker = PrismFindWorker()", "let worker = PrismFindWorker()")
    replace(find, "&& view.fileSession === session &&",
            "&& (view.liveFind?.worker.skipSession == true || view.fileSession === session) &&")
    install_variants(app)
    observe_selection(source)
    shutil.copy(HERE / "FindReplies.swift", app / "Tests")
    shutil.copy(HERE / "HistoryReplies.swift", app / "Tests")


def observe_selection(source):
    """Associate each real selection setter with its original request, including nested calls."""
    worker = source / "PrismFindWorker.swift"
    replace(worker, "@MainActor\nfinal class PrismFindWorker", "import Foundation\n\n@MainActor\nfinal class PrismFindWorker")
    replace(worker, "    var allowCancelled = false", """    var studyNumber = 0
    var studyDecision: ((Int, Bool, TerminalFindAdmission?) -> Void)?
    var studyInstalled: ((Int, NSRange, PrismSession?) -> Void)?
    var allowCancelled = false""")
    view = source / "PrismTerminalView.swift"
    replace(view, "    var findPasteboard =", """    var studyDidSelect: ((NSRange, PrismSession?) -> Void)?
    override func setSelectedRange(_ range: NSRange) {
        super.setSelectedRange(range)
        studyDidSelect?(selectedRange(), fileSession)
    }

    var findPasteboard =""")
    find = source / "PrismFind.swift"
    replace(find, "        let owner = PrismFindOwner(view)", """        worker.studyNumber += 1
        let studyID = worker.studyNumber
        let owner = PrismFindOwner(view)""")
    commit = "            let decision = source.commit(result.scroll, request.retrying)"
    replace(find, commit, commit + """
            self.worker.studyDecision?(studyID, request.retrying, decision)""")
    finish = "            self.finish(result, decision: decision, in: view)"
    replace(find, finish, """            let previous = view.studyDidSelect
            let observe = self.worker.studyInstalled
            view.studyDidSelect = { range, session in observe?(studyID, range, session) }
            defer { view.studyDidSelect = previous }
""" + finish)


def install_variants(app):
    """Compare a post-commit check with an edit/session generation, in the export only."""
    source = app / "Sources/SwiftTerm"
    replace(source / "PrismFindWorker.swift", "    var skipSession = false", """    var skipSession = false
    var checkAgain = false
    var countChanges = false
    var countEveryCancel = false
    var generation: UInt64 = 0""")
    replace(source / "PrismTerminalView.swift", "    weak var fileSession: PrismSession?",
            """    weak var fileSession: PrismSession? {
        didSet {
            if oldValue !== fileSession { liveFind?.worker.generation &+= 1 }
        }
    }""")
    find = source / "PrismFind.swift"
    replace(find, "    func cancel() {", """    func cancel() {
        if worker.countEveryCancel { worker.generation &+= 1 }""")
    replace(find, "bar.onEndEditing = { [weak self] in self?.cancel() }",
            """bar.onEndEditing = { [weak self] in
            self?.worker.generation &+= 1
            self?.cancel()
        }""")
    replace(find, "        case .edit, .options:", """        case .edit, .options:
            worker.generation &+= 1""")
    replace(find, "        case .dismiss:", """        case .dismiss:
            worker.generation &+= 1""")
    replace(find, "        let owner = PrismFindOwner(view)", """        let owner = PrismFindOwner(view)
        let generation = worker.generation""")
    replace(find, "            let decision = source.commit(result.scroll, request.retrying)",
            """            if self.worker.countChanges && self.worker.generation != generation { return }
            let decision = source.commit(result.scroll, request.retrying)
            if self.worker.checkAgain {
                guard owner.permits(view), self.current(request) else { return }
            }
            if self.worker.countChanges && self.worker.generation != generation { return }""")


def install(app, search):
    helper = app / "Tests/TerminalHostedCommands.swift"
    replace(helper, "prepared.verify(shortcut, item:", "prepared.verify(shortcut, in: root, item:")
    # Permit only the injected chooser, with no attached sheet. Keep the
    # original visibility check for all fixtures outside this probe.
    source = app / "Sources"
    replace(source / "TerminalFocusedCommands.swift", "window.canPresentSheet, let session =",
            """(window.canPresentSheet || (scrollbackExports.studyChooser != nil
                && !window.isVisible && window.attachedSheet == nil)), let session =""")
    exports = source / "TerminalScrollbackExport.swift"
    replace(exports, "    private var writesInProgress = 0", """    private var writesInProgress = 0
    var studyChooser: ScrollbackDestinationChooser?
    var studyFinished: ((URL) -> Void)?
    var reuseLatest = false
    private var latest: Data?""")
    replace(exports, "        chooseDestination(window, previous) { [self, weak window] destination in",
            """        guard let studyChooser else { return }
        if reuseLatest { latest = snapshot }
        studyChooser(window, previous) { [self, weak window] destination in
            let snapshot = latest ?? snapshot""")
    replace(exports, "        writesInProgress -= 1",
            "        defer { studyFinished?(destination) }\n        writesInProgress -= 1")
    # An in-flight write can fail even after the study clears its chooser.
    # Keep the original accounting but remove any route to a real alert.
    replace(exports, "        case .failure(let error):", "        case .failure:")
    replace(exports, "            offerRecovery(from: error, snapshot: snapshot, destination: destination, in: window)\n",
            "")
    require_private_chooser(exports.read_text())
    shutil.copy(HERE / "ReplyStudy.swift", app / "Tests")
    if search:
        install_search(app)
    else:
        replace(app / "Tests/ReplyStudy.swift", "        try await findScenarios()", "")


def require_private_chooser(source):
    if ("guard let studyChooser else { return }" not in source or "?? chooseDestination" in source
            or "chooseDestination(window," in source or "offerRecovery(from:" in source):
        raise ValueError("The test export still has a route to a chooser or recovery alert")


def completed_case(summary, nodes, *, method="ReplyStudy/scenarios()"):
    warnings = completed(summary)
    tests = list(cases_in(nodes))
    if (len(tests) != 1 or tests[0].get("nodeIdentifier") != method
            or tests[0].get("result") != "Passed" or tests[0].get("children")):
        raise ValueError(f"Expected one completed {method} test")
    return warnings


def expected(search):
    return EXPORTS + ([DIFFERENCES.get(row, row) for row in FIND + HISTORY] if search else [])


def check(log, summary, nodes, search):
    warnings = completed_case(summary, nodes)
    trace = verify(log, expected(search))
    return len(trace), warnings


def compare(repo, work, revision):
    before, tools = inputs(), toolchain()
    print(dict(moonRabbit=revision, **tools), flush=True)
    app = prepare(repo, work, moon=revision)
    search = revision != MOON
    install(app, search)
    _, summary, nodes = execute(work, app, "replies", "ReplyStudy")
    count, warnings = check((work / "replies.log").read_text(), summary, nodes, search)
    if before != inputs() or tools != toolchain():
        raise ValueError("Package sources or toolchain changed during the study")
    if search:
        for expected, actual in DIFFERENCES.items():
            print(f"DIFFERENCE  expected {expected}, observed {actual}")
    print(f"VERIFIED  {count} delayed reply fixtures. "
          f"Runtime warnings {warnings if warnings is not None else 'unavailable'}.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=REVISIONS, default=LATEST[:7])
    args = parser.parse_args()
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="moon-replies.", dir=directory))
    print(folder, flush=True)
    compare(args.checkout.resolve(), folder, REVISIONS[args.revision])
