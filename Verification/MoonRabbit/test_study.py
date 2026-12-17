# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

import json
from pathlib import Path
import unittest

from study import HIDDEN, MOON, TERM, VISIBLE, completed, verify


class StudyTest(unittest.TestCase):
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
