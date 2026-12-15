# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
"""Offline controls for the Xcode 26.3 full-comparison warning reader."""

import io
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch
from copy import deepcopy

from runtime_warnings import decode, main, warning_count


class WarningTests(unittest.TestCase):
    def setUp(self):
        method = "VisibleDriver/testVisibleObservations()"
        device = {"architecture": "arm64", "platform": "macOS"}
        plan = {"configurationId": "1"}
        self.summary = {
            "result": "Passed", "totalTestCount": 1, "passedTests": 1,
            "devicesAndConfigurations": [{"device": device, "testPlanConfiguration": plan}],
        }
        self.nodes = [{"nodeType": "Runtime Warning", "name": "First warning", "children": []}]
        self.other = deepcopy(self.nodes)
        case = {"nodeType": "Test Case", "nodeIdentifier": method, "result": "Passed",
                "children": self.nodes}
        self.case = case
        for kind in ("Test Suite", "UI test bundle", "Test Plan"):
            case = {"nodeType": kind, "result": "Passed", "children": [case]}
        destination = {"devices": [device], "testPlanConfigurations": [plan]}
        self.tree = dict(destination, testNodes=[case])
        self.run = {"nodeType": "Test Plan Configuration", "result": "Passed",
                    "children": self.other}
        self.details = dict(destination, testIdentifier=method, testResult="Passed", testRuns=[
            {"nodeType": "Device", "result": "Passed", "children": [self.run]},
        ])
        self.entries = [{
            "_type": {"_name": "TestIssueSummary"},
            "testCaseName": {"_value": "VisibleDriver.testVisibleObservations()"},
            "message": {"_value": "First warning"},
        }]
        self.array = {"_type": {"_name": "Array"}, "_values": self.entries}
        self.action = {
            "schemeCommandName": {"_value": "Test"},
            "actionResult": {"status": {"_value": "succeeded"},
                             "issues": {"testWarningSummaries": self.array}},
        }
        self.legacy = {"actions": {"_values": [self.action]}}

    def count(self):
        def read(*args):
            if args[0] == "object":
                return self.legacy
            return {"summary": self.summary, "tests": self.tree, "test-details": self.details}[args[1]]
        return warning_count(self.summary, read)

    def test_primary_list_is_authoritative(self):
        self.summary["runtimeWarnings"] = []
        self.assertEqual(self.count(), 0)
        self.summary["runtimeWarnings"] = [{"issueType": "Runtime Warning"}] * 2
        self.assertEqual(self.count(), 2)
        self.summary["runtimeWarnings"] = None
        with self.assertRaises(ValueError):
            self.count()

    def test_same_positive_list_in_all_three_views(self):
        self.assertEqual(self.count(), 1)
        self.nodes.append({"nodeType": "Runtime Warning", "name": "Second warning"})
        self.other.insert(0, deepcopy(self.nodes[1]))
        self.entries.append(deepcopy(self.entries[0]))
        self.entries[1]["message"]["_value"] = "Second warning"
        self.assertEqual(self.count(), 2)

    def test_empty_and_absent_lists_never_prove_zero(self):
        self.nodes.clear()
        self.other.clear()
        self.entries.clear()
        self.assertIsNone(self.count())
        del self.case["children"], self.run["children"], self.array["_values"]
        self.assertIsNone(self.count())
        del self.action["actionResult"]["issues"]["testWarningSummaries"]
        self.assertIsNone(self.count())

    def test_single_changes_are_rejected(self):
        for item, key, change in [
            (self.summary, "passedTests", True),
            (self.tree, "testPlanConfigurations", []),
            (self.details, "testResult", "Failed"),
            (self.entries[0]["_type"], "_name", "IssueSummary"),
            (self.tree, "testNodes", self.tree["testNodes"] * 2),
            (self.case, "nodeIdentifier", "VisibleDriver/testDesktopInput()"),
            (self.case, "result", "Failed"),
            (self.case, "children", []),
            (self.details, "testIdentifier", "VisibleDriver/testDesktopInput()"),
            (self.details, "testRuns", self.details["testRuns"] * 2),
            (self.details, "devices", [{"platform": "iOS"}]),
            (self.run, "children", None),
            (self.other[0], "nodeType", "Failure Message"),
            (self.other[0], "name", "Different warning"),
            (self.nodes[0], "name", ""),
            (self.nodes[0], "children", [{"nodeType": "Runtime Warning"}]),
            (self.legacy["actions"], "_values", [self.action] * 2),
            (self.action["actionResult"]["status"], "_value", "failed"),
            (self.array["_type"], "_name", "String"),
            (self.array, "_values", []),
            (self.entries[0]["testCaseName"], "_value", "VisibleDriver.testDesktopInput()"),
            (self.entries[0]["message"], "_value", "Different warning"),
        ]:
            with self.subTest(key=key):
                previous, item[key] = item[key], change
                with self.assertRaises(ValueError):
                    self.count()
                item[key] = previous

    def test_wrong_bundle(self):
        with self.assertRaises(ValueError):
            warning_count(self.summary, lambda *args: {"result": "Passed"})

    def test_partial_evidence(self):
        for record, field in [(self.case, "children"), (self.run, "children"),
                              (self.array, "_values"),
                              (self.action["actionResult"]["issues"], "testWarningSummaries")]:
            original = record.pop(field)
            with self.assertRaises(ValueError):
                self.count()
            record[field] = original

    def test_duplicate_warnings(self):
        for group in (self.nodes, self.other, self.entries):
            group.append(deepcopy(group[0]))
        with self.assertRaises(ValueError):
            self.count()

    def test_failure_diagnostics_keep_result_contents_private(self):
        stderr, stdout = io.StringIO(), io.StringIO()
        with patch.object(Path, "read_bytes", return_value=b'{"result":"private-message"}'):
            with redirect_stdout(stdout), redirect_stderr(stderr):
                result = main(Path("private-path"))
        self.assertEqual(result, 1)
        self.assertEqual(stdout.getvalue(), "")
        self.assertIn("summary", stderr.getvalue())
        self.assertIn("ValueError", stderr.getvalue())
        self.assertNotIn("private", stderr.getvalue())

    def test_duplicate_json_fields(self):
        with self.assertRaises(ValueError):
            decode(b'{"runtimeWarnings": [], "runtimeWarnings": []}')
        with self.assertRaises(ValueError):
            decode(b'{"unknown": NaN}')


if __name__ == "__main__":
    unittest.main()
