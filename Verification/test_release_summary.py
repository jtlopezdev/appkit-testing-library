# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

import json
from pathlib import Path
import unittest

from release_summary import summary


class SummaryTests(unittest.TestCase):
    def setUp(self):
        path = next(Path(__file__).with_name("Evidence").glob("macos-15*.json"))
        self.report = json.loads(path.read_text())
        self.revision = self.report["revision"]

    def test_originals(self):
        evidence = Path(__file__).with_name("Evidence")
        for path in [*evidence.glob("*.json"), *evidence.glob("f70d386/*.json")]:
            report = json.loads(path.read_text())
            line = summary(report, report["revision"])
            self.assertIn("121 both", line)
            self.assertIn("0 visible only", line)
            self.assertIn(report["operatingSystem"], line)
            self.assertNotIn("\n", line)
        self.assertIn("warnings unknown", summary(self.report, self.revision))

    def test_wrong_revision_or_dirty(self):
        with self.assertRaises(ValueError):
            summary(self.report, "0" * 40)
        with self.assertRaises(ValueError):
            summary(dict(self.report, cleanCheckout=False), self.revision)

    def test_a_different_defect_or_wrong_result_cannot_keep_the_same_counts(self):
        row = self.report["proof"]["scenarios"][1]
        for key, changed in [("fault", "unexpected"), ("differences", [{"key": "wrong", "value": "1"}])]:
            original = row[key]
            row[key] = changed
            with self.subTest(key=key), self.assertRaises(ValueError):
                summary(self.report, self.revision)
            row[key] = original

    def test_incomplete_and_duplicate(self):
        rows = self.report["proof"]["scenarios"]
        rows[1]["differences"] = []
        with self.assertRaises(ValueError):
            summary(self.report, self.revision)
        rows[1] = rows[2]
        with self.assertRaises(ValueError):
            summary(self.report, self.revision)
        rows.pop()
        with self.assertRaises(ValueError):
            summary(self.report, self.revision)


if __name__ == "__main__":
    unittest.main()
