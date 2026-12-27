# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

"""A build error, early exit or unrelated trace difference cannot count as a detected fault."""
import argparse
from pathlib import Path
import tempfile

import check_replies as replies
from study import ROOT, replace, verify


FAULTS = ("decline", "omit", "offset", "truncate")
LATE = {"allowCancelled", "allowReopen"}
OFFSET = {"control", "sameQuery", "reopen", "skipSession", "rebind", "moveDuringCommit",
          "replaceDuringCommit", "returnDuringCommit", "checkReturn", "countControl", "restored"}


def inject(app, fault):
    source = app / "Sources"
    find = source / "SwiftTerm/PrismFind.swift"
    export = source / "TerminalScrollbackExport.swift"
    setter = "            view.setSelectedRange(range)"
    if fault == "decline":
        line = "        let displayed = terminal.displayedRevision"
        replace(source / "SwiftTerm/PrismSession.swift", line, "        if Task.isCancelled { return nil }\n" + line)
    elif fault == "omit":
        replace(find, setter, "            if !Task.isCancelled { view.setSelectedRange(range) }")
    elif fault == "offset":
        replace(find, setter, '''            let line = (view.string as NSString).range(of: "latest line")
            if line.location != NSNotFound && range == NSRange(location: line.location, length: 1)
                && !worker.allowCancelled {
                view.setSelectedRange(NSRange(location: range.location + 7, length: 1))
            } else {
                view.setSelectedRange(range)
            }''')
    elif fault == "truncate":
        line = "let result = Result { try snapshot.write(to: destination, options: .atomic) }"
        replace(export, line, r'''let receipt = String(decoding: snapshot, as: UTF8.self)
            .components(separatedBy: .newlines).filter { $0.contains("fixture received") }
            .joined(separator: "\n")
        let result = Result { try Data(receipt.utf8).write(to: destination, options: .atomic) }''')
    else:
        raise ValueError("Unknown fault")
    replies.require_private_chooser(export.read_text())


def altered(row, fault):
    name = row.split()[1]
    if fault in ("decline", "omit") and name in LATE:
        # The newer job already selected the very same l. Suppressing a second
        # selection must change its receipt even though the endpoint is identical.
        row = row.replace(",1:0+1:original final=", " final=")
        if fault == "decline":
            row = row.replace(",1:apply installs=", ",1:nil installs=")
    if fault == "offset" and name in OFFSET:
        row = row.replace(":0+1:", ":7+1:").replace("final=0+1", "final=7+1")
    if fault == "truncate" and name in {"snapshots", "latest", "restored", "failed"}:
        row = row.replace(" right", " corrupt").replace(" left", " corrupt")
    return row


def require_rejection(log, summary, nodes, fault):
    warnings = replies.completed_case(summary, nodes)
    baseline = replies.expected(True)
    changed = [altered(row, fault) for row in baseline]
    differences = sum(a != b for a, b in zip(baseline, changed))
    if differences != {"decline": 2, "omit": 2, "offset": 11, "truncate": 6}[fault]:
        raise ValueError("Incomplete counterexample")
    verify(log, changed)
    try:
        replies.check(log, summary, nodes, True)
    except ValueError:
        return differences, warnings
    raise ValueError(f"The ordinary checker accepted {fault}")


def run(app, work, prefix=""):
    files = ["SwiftTerm/PrismSession.swift", "SwiftTerm/PrismFind.swift", "TerminalScrollbackExport.swift"]
    original = {app / "Sources" / name: (app / "Sources" / name).read_bytes() for name in files}
    for trial in ("control", *FAULTS, "restored"):
        label = prefix + trial
        try:
            if trial in FAULTS:
                inject(app, trial)
            _, summary, nodes = replies.execute(work, app, label, "ReplyStudy")
            log = (work / (label + ".log")).read_text()
            if trial in FAULTS:
                changed, warnings = require_rejection(log, summary, nodes, trial)
                result = f"rejected with {changed} changed observations"
            else:
                count, warnings = replies.check(log, summary, nodes, True)
                result = f"accepted {count} observations"
            print(f"{trial} {result}, runtime warnings {warnings}", flush=True)
        finally:
            for file, data in original.items():
                if file.read_bytes() != data:
                    file.write_bytes(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--revision", choices=[k for k, v in replies.REVISIONS.items() if v != replies.MOON],
                        default=replies.LATEST[:7])
    args = parser.parse_args()
    revision = replies.REVISIONS[args.revision]
    directory = ROOT / ".build"
    directory.mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="moon-faults.", dir=directory))
    before = replies.inputs(), replies.toolchain()
    print(work, revision, before[1], flush=True)
    app = replies.prepare(args.checkout.resolve(), work, moon=revision)
    replies.install(app, True)
    run(app, work)
    if before != (replies.inputs(), replies.toolchain()):
        raise ValueError("Package sources or toolchain changed during the study")
    print(f"VERIFIED  Both controls passed and the ordinary checker rejected all {len(FAULTS)} faults.")
