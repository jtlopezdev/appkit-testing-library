# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import compare_tests
from study import HIDDEN, MOON, TERM, VISIBLE, completed, verify


class StudyTest(unittest.TestCase):
    def test_interrupted_xcode_is_inconclusive_before_reading_a_partial_bundle(self):
        with tempfile.TemporaryDirectory() as folder:
            work = Path(folder)
            for code in [-15, 1, 64]:
                with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], code)), \
                     patch.object(subprocess, "check_output") as inspect:
                    with self.assertRaisesRegex(ValueError, "Xcode.*name"):
                        compare_tests.run(work, work, "name")
                    inspect.assert_not_called()

    def test_recorded_component_comparison_keeps_both_controls_and_the_destination_miss(self):
        report = json.loads(Path(__file__).with_name("b76bf3c-tests.json").read_text())
        self.assertEqual(report["revision"], compare_tests.RELEASE)
        self.assertEqual(report["moonRabbit"], compare_tests.MOON)
        self.assertEqual(report["earlierTests"], compare_tests.EARLIER)
        self.assertEqual(report["swiftTerm"], compare_tests.TERM)
        both = ["Earlier", "Converted"]
        expected = [
            ("healthy", []), ("name", both), ("duplicate", both), ("selection", both),
            ("picker", both), ("badge", both), ("destination", ["Converted"]),
            ("extraDestination", both), ("restored", []),
        ]
        self.assertEqual(report["observations"], [
            dict(change=change, failed=failed, runtimeWarningCount=1) for change, failed in expected
        ])
        repeat = json.loads(Path(__file__).with_name("b76bf3c-tests-repeat.json").read_text())
        self.assertLess(report.pop("date"), repeat.pop("date"))
        self.assertEqual(repeat, report)

    def test_distinct_defects_and_actual_methods_are_separate(self):
        rows = json.loads(Path(__file__).with_name("b76bf3c-tests.json").read_text())["observations"]
        result = compare_tests.effectiveness(rows)
        self.assertEqual(result["distinctDefects"], 7)
        self.assertEqual(result["bySuite"], {"Earlier": 6, "Converted": 7})
        self.assertEqual(result["detectedBy"]["destination"], ["Converted/" + compare_tests.FIND])
        self.assertEqual(len(result["detectedBy"]["picker"]), 2)
        self.assertEqual(result["byMethod"]["Earlier/" + compare_tests.FIND], 4)
        self.assertEqual(result["byMethod"]["Converted/" + compare_tests.FIND], 5)
        self.assertEqual(sum(result["byMethod"].values()), 13)
        self.assertNotIn("healthy", result["detectedBy"])
        for invalid in [rows[:-1], rows + [rows[-1]], rows[:1] + rows[2:]]:
            with self.assertRaises(ValueError):
                compare_tests.effectiveness(invalid)
        rows[6]["failed"] = []
        with self.assertRaises(ValueError):
            compare_tests.effectiveness(rows)

    def test_comparing_consumers_requires_the_specific_failure_and_complete_controls(self):
        check_results = compare_tests.check_results
        summary = dict(result="Failed", passedTests=5, totalTestCount=6, failedTests=1, skippedTests=0,
                       expectedFailures=0, runtimeWarnings=[])
        cases = []
        for suite in ["Earlier", "Converted"]:
            for method, arguments in [
                ("findFeedbackKeepsTheQuerySelectedForReplacement()", []),
                ("longPickerLabelsLeaveRoomForSplitPositionAndStatus(width:)", ["280.0", "296.0", "336.0"]),
                ("tabBadgesRenderTheSameMarksInEveryTheme(_:)", [
                    f'TerminalTheme(rawValue: "{name}", ...)'
                    for name in ["moonRabbit", "mercuryMist", "venusRibbon", "jupiterClover", "marsAfterglow"]
                ]),
            ]:
                children = [dict(nodeType="Arguments", name=name, result="Passed") for name in arguments]
                cases.append(dict(nodeType="Test Case", nodeIdentifier=f"{suite}/{method}",
                                  result="Passed", children=children))
        reason = "Expectation failed: window === expectedWindow"
        failure = dict(nodeType="Failure Message", name=reason + "\nprivate detail")
        missing = dict(nodeType="Failure Message",
                       name='Expectation failed: try recorder.messages(in: host) == ["No matches"]')
        cases[3].update(result="Failed", children=[failure, missing, missing, missing])
        tree = [dict(nodeType="Test Plan", children=cases)]
        result = check_results("destination", 65, summary, tree)
        self.assertEqual(result, dict(change="destination", failed=["Converted"], runtimeWarningCount=0))
        converted = dict(testIdentifierString=cases[3]["nodeIdentifier"])
        earlier = dict(testIdentifierString=cases[0]["nodeIdentifier"])
        self.assertEqual(check_results("destination", 65, dict(summary, testFailures=[converted]), tree), result)
        for failures in [[], [earlier], [converted, converted], [{}]]:
            with self.subTest(failures=failures), self.assertRaises(ValueError):
                check_results("destination", 65, dict(summary, testFailures=failures), tree)
        for extra in [failure, dict(nodeType="Failure Message", name="An unrelated problem")]:
            cases[3]["children"].append(extra)
            with self.assertRaises(ValueError):
                check_results("destination", 65, summary, tree)
            cases[3]["children"].pop()
        theme = cases[2]["children"][1]
        old_name = theme["name"]
        theme["name"] = 'TerminalTheme(rawValue: "moonRabbit", another description)'
        with self.assertRaises(ValueError):
            check_results("destination", 65, summary, tree)
        theme["name"] = old_name
        for wrong in [dict(skippedTests=1), dict(expectedFailures=1), dict(totalTestCount=5),
                      dict(result="Passed"), dict(failedTests=2), dict(runtimeWarnings="unknown")]:
            with self.subTest(wrong=wrong), self.assertRaises(ValueError):
                check_results("destination", 65, {**summary, **wrong}, tree)
        for change, code in [("destination", 0), ("extraDestination", 65), ("duplicate", 65)]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_results(change, code, summary, tree)
        for changed in [cases[:-1], cases + [cases[0]], cases[:1] + cases[:1] + cases[2:]]:
            with self.assertRaises(ValueError):
                check_results("destination", 65, summary, changed)
        failure["name"] = "Failed to load the fixture"
        with self.assertRaises(ValueError):
            check_results("destination", 65, summary, tree)
        failure["name"] = reason
        cases[1]["children"][1]["name"] = "280.0"
        with self.assertRaises(ValueError):
            check_results("destination", 65, summary, tree)

    def test_published_results_cover_both_paths_and_pinned_inputs(self):
        earlier = None
        for revision, paired in [
            ("8ef839afcece4e662fb0397352c1dec7774dc2b7", True),
            ("5d43b753cbbd34958e89463d71e4a2825e0ad25d", False),
            ("1e5c6ebb15811012aaa3b2f13aeacea9bddf862e", True),
            ("ed047db57846889c6f981e6c669cae893b881fda", False),
        ]:
            with self.subTest(revision=revision):
                report = json.loads(Path(__file__).with_name(revision[:7] + ".json").read_text())
                self.assertEqual(report["revision"], revision)
                self.assertEqual(report["moonRabbit"], MOON)
                self.assertEqual(report["swiftTerm"], TERM)
                self.assertEqual(report["observations"], HIDDEN + VISIBLE if paired else HIDDEN)
                counts = dict(hidden=1, visible=0) if paired else dict(hidden=1)
                self.assertEqual(report["runtimeWarningCount"], counts)
                if earlier:
                    for key in ("architecture", "macOS", "build", "xcode", "swift"):
                        self.assertEqual(report[key], earlier[key], key)
                    self.assertGreater(report["date"], earlier["date"])
                earlier = report

    def test_warning_counts_require_a_single_completed_case(self):
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, skippedTests=0, expectedFailures=0, failedTests=0)
        self.assertIsNone(completed(summary))
        self.assertEqual(completed(dict(summary, runtimeWarnings=[])), 0)
        self.assertEqual(completed(dict(summary, runtimeWarnings=[{"message": "private"}])), 1)
        for key, value in dict(result="Failed", passedTests=0, totalTestCount=2, skippedTests=1,
                               expectedFailures=1, failedTests=1, runtimeWarnings="missing").items():
            with self.subTest(key=key), self.assertRaises(ValueError):
                completed({**summary, key: value})

    def test_requires_exactly_one_complete_ordered_result(self):
        for expected in (HIDDEN, VISIBLE):
            end = ["** TEST SUCCEEDED **"]
            lines = expected + end
            self.assertEqual(verify("\n".join(lines), expected), expected)
            for index in range(len(lines)):
                for replacement in ([], [lines[index]] * 2, [lines[index] + "x"]):
                    with self.assertRaises(ValueError):
                        verify("\n".join(lines[:index] + replacement + lines[index + 1:]), expected)
            for index, row in enumerate(expected):
                for offset, bit in enumerate(row):
                    if bit in "01-":
                        changed = lines.copy()
                        changed[index] = row[:offset] + ("1" if bit != "1" else "0") + row[offset + 1:]
                        with self.assertRaises(ValueError):
                            verify("\n".join(changed), expected)


if __name__ == "__main__":
    unittest.main()
