# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

import hashlib
import json
from pathlib import Path
import tempfile
import unittest

from validate import compare, read_trace, validate


class MigrationChecks(unittest.TestCase):
    def setUp(self):
        self.rows = [
            ["complete", "x"], ["replace", "blue"], ["resize", "x"], ["collapse", "bluex"],
            ["healthy", "Records|Ada||left-Saved-high"],
            ["otherRow", "Records|Grace||left-Saved-high"],
            ["otherWindow", "Records||Ada|left-Saved-high"],
            ["extraDestination", "Records|Ada||left-Saved-high,right-Saved-high"],
            ["wrongPriority", "Records|Ada||left-Saved-low"],
            ["touch", "0.0"], ["overlap", "1.0"], ["minimum", "124.0"], ["lower", "123.0"],
        ]
        flags = ["false", "true"]
        self.control = {
            "completingASearchCanReplaceTheFieldWithoutChangingItsValue(replace:)": flags,
            "focusCanSurviveAResizeThatCollapsesTheSelection(collapse:)": flags,
            "savingOneOfSeveralIdenticallyNamedControls(_:)": [
                ".healthy", ".otherRow", ".otherWindow", ".extraDestination", ".wrongPriority",
            ],
            "individuallyFittingLabelsCanOverlap(overlap:)": flags,
            "aMinimumWidthRegressionCanLeaveTheRequestedBoundaryUnchanged(tooSmall:)": flags,
        }

    def test_recorded_comparison_preserves_the_accessibility_frame_miss(self):
        root = Path(__file__).resolve().parents[2]
        study = json.loads((root / "capabilities.json").read_text())["migration"]
        path = root / study["migrationComparisonReport"]
        # Preserve the original run and its pre-build inputs as historical evidence.
        # A future checkout may legitimately have different library sources.
        self.assertEqual(hashlib.sha256(path.with_suffix(".inputs").read_bytes()).hexdigest(),
                         "063751bb7267761a2514e8e38d0a5ae8edc5453c26c2c951b3ec630a64df38e0")
        raw = path.read_bytes()
        self.assertEqual(hashlib.sha256(raw).hexdigest(),
                         "2df2cedf2df532d8387ebac3c224808062882f99722281cb13232162aa9f7e58")
        report = json.loads(raw)
        self.assertEqual(report["hiddenPassed"], self.control)
        self.rows[10] = ["overlap", "0.0"]
        self.assertEqual(report["visible"], self.rows)
        self.assertEqual(report["visibleRuntimeWarnings"], 1)
        self.assertEqual(report["counts"], compare(report["visible"]))
        for workflow, catches in dict(complete=1, resize=1, healthy=4, touch=0, minimum=1).items():
            self.assertEqual(report["counts"][workflow],
                             dict(both=catches, visibleOnly=0, hiddenOnly=int(workflow == "touch"), neither=0))

    def test_only_the_named_ui_test_can_supply_the_observations(self):
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            export = folder / "original-export.json"
            export.write_text(json.dumps(self.rows))
            manifest = folder / "manifest.json"
            item = dict(exportedFileName=export.name, suggestedHumanReadableName="migration-observations_0_id.json",
                        isAssociatedWithFailure=False)
            test = dict(testIdentifier="MigrationTests/testMigration()", attachments=[item])
            manifest.write_text(json.dumps([test]))
            self.assertEqual(read_trace(folder), self.rows)
            for invalid in ([], [test, test], [dict(test, testIdentifier="Other/test()")],
                            [dict(test, attachments=[])], [dict(test, attachments=[item, item])]):
                manifest.write_text(json.dumps(invalid))
                with self.assertRaises(ValueError):
                    read_trace(folder)
            for change in (dict(isAssociatedWithFailure=True), dict(suggestedHumanReadableName="other"),
                           dict(exportedFileName="different-export.json"), dict(exportedFileName="../other.json")):
                manifest.write_text(json.dumps([dict(test, attachments=[{**item, **change}])]))
                with self.subTest(change=change), self.assertRaises(ValueError):
                    read_trace(folder)
            manifest.write_text(json.dumps([test]))
            (folder / "second-export.json").write_text(json.dumps(self.rows))
            with self.assertRaises(ValueError):
                read_trace(folder)

    def test_require_the_specific_change_or_an_unchanged_control(self):
        self.assertEqual([c["both"] for c in compare(self.rows).values()], [1, 1, 4, 1, 1])
        for i, (name, _) in enumerate(self.rows):
            for replacement in [[], [self.rows[i]] * 2, [[name, "unexpected"]]]:
                with self.subTest(name=name, change=replacement), self.assertRaises(ValueError):
                    compare(self.rows[:i] + replacement + self.rows[i+1:])
        self.rows[1][1] = self.rows[0][1]
        self.assertEqual(compare(self.rows)["complete"], dict(both=0, visibleOnly=0, hiddenOnly=1, neither=0))
        self.rows[10][1] = "0.0"
        self.assertEqual(compare(self.rows)["touch"], dict(both=0, visibleOnly=0, hiddenOnly=1, neither=0))

    def test_other_parameterized_tests_do_not_substitute_for_the_hidden_checks(self):
        log = "VERIFIED  Completed 5 of 5 selected tests.\n" + "".join(
            f"Test other with {n} test cases passed after 0.01 seconds.\n" for n in [2, 2, 5, 2, 2])
        result = dict(result="Passed", passedTests=1, failedTests=0, totalTestCount=1,
                      skippedTests=0, expectedFailures=0)
        with self.assertRaises(ValueError):
            validate(log, result, self.rows)

    def test_check_the_case_arguments_completion_and_warning_source(self):
        lines = ["VERIFIED  Completed 5 of 5 selected tests."]
        for method, arguments in self.control.items():
            lines.extend(f"Test case passing 1 argument value → {arg} to {method} started." for arg in arguments)
            lines.append(f"Test {method} with {len(arguments)} test cases passed after 0.1 seconds.")
        log = "\n".join(lines)
        summary = dict(result="Passed", passedTests=1, failedTests=0, totalTestCount=1,
                       skippedTests=0, expectedFailures=0)
        for i in range(len(lines)):
            for changed in [lines[:i] + lines[i + 1:], lines + [lines[i]]]:
                with self.assertRaises(ValueError):
                    validate("\n".join(changed), summary, self.rows)
        with self.assertRaises(ValueError):
            validate(log.replace(".otherRow", ".otherWindow"), summary, self.rows)
        for key, value in dict(result="Failed", skippedTests=1, expectedFailures=1, failedTests=1,
                               passedTests=0, totalTestCount=2, runtimeWarnings=[{}], testFailures=[{}]).items():
            with self.subTest(key=key), self.assertRaises(ValueError):
                validate(log, {**summary, key: value}, self.rows)
        self.assertIsNone(validate(log, summary, self.rows)["visibleRuntimeWarnings"])
        summary.update(runtimeWarnings=[])
        self.assertEqual(validate(log, summary, self.rows)["visibleRuntimeWarnings"], 0)


if __name__ == "__main__":
    unittest.main()
