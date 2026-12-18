# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

import hashlib
import json
from pathlib import Path
import unittest

from release_summary import defect_table, summary


class SummaryTests(unittest.TestCase):
    def setUp(self):
        path = next(Path(__file__).with_name("Evidence").glob("macos-15*.json"))
        self.report = json.loads(path.read_text())
        self.revision = self.report["revision"]

    def test_defect_table_names_both_tests_and_only_observed_changes(self):
        table = defect_table(self.report, self.revision)
        rows = [line for line in table.splitlines() if line.startswith("| `")]
        self.assertEqual(len(rows), 121)
        self.assertEqual(len(set(rows)), len(rows))
        self.assertIn("checksEveryScenarioWithoutPresentingAWindow", table)
        self.assertIn("testVisibleObservations", table)
        self.assertIn("| `form` | `renamed` | `submit.label`, `submit.count` |", rows[0])
        self.report["proof"]["scenarios"][1]["differences"] = []
        with self.assertRaises(ValueError):
            defect_table(self.report, self.revision)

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

    def test_published_pairs_preserve_the_verified_results(self):
        evidence = Path(__file__).with_name("Evidence")
        reference = evidence / "f70d386/macos-26.7.3-xcode-26.3-a.json"
        sources = reference.with_suffix(".sha256").read_text().splitlines()[1:]
        macos26 = json.loads(reference.read_text())
        reviewed = "ed047db57846889c6f981e6c669cae893b881fda"
        for revision in [
            reviewed,
            "1e5c6ebb15811012aaa3b2f13aeacea9bddf862e",
            "bc1480144fb94843f67d88e0e52010b2409f045c",
            "92e6625c0f0b3800172f211cd676857991620ff7",
        ]:
            directory = evidence / revision[:7]
            reports = []
            for name in ["a", "b"]:
                raw = (directory / f"{name}.json").read_bytes()
                manifest = (directory / f"{name}.sha256").read_text().splitlines()
                self.assertEqual(manifest[0], hashlib.sha256(raw).hexdigest() + "  -")
                self.assertEqual(manifest[1:], sources)
                report = json.loads(raw)
                self.assertIn("121 both", summary(report, revision))
                reports.append(report)
            first, second = reports
            self.assertLess(first["date"], second["date"])
            self.assertEqual(first["runtimeWarningCount"], 1)
            for key in ["operatingSystem", "architecture", "xcode", "swift", "runtimeWarningCount",
                        "warningSource", "audit", "proof"]:
                self.assertEqual(first[key], second[key], key)
                if revision == reviewed:
                    self.assertEqual(first[key], macos26[key], key)

    def test_development_recording_preserves_the_measured_commit_and_inputs(self):
        evidence = Path(__file__).with_name("Evidence")
        raw = (evidence / "8ef839a/a.json").read_bytes()
        manifest = (evidence / "8ef839a/a.sha256").read_text().splitlines()
        original = (evidence / "f70d386/macos-26.7.3-xcode-26.3-a.sha256").read_text().splitlines()
        self.assertEqual(manifest[0], hashlib.sha256(raw).hexdigest() + "  -")
        self.assertEqual(manifest[1:], original[1:])
        report = json.loads(raw)
        self.assertIn("121 both", summary(report, "8ef839afcece4e662fb0397352c1dec7774dc2b7"))
        self.assertEqual(report["runtimeWarningCount"], 1)

    def test_tagged_platform_pairs_preserve_their_manifests_and_observations(self):
        revision = "b76bf3c805af9829415c62b063ce4062f0f9ff37"
        evidence = Path(__file__).with_name("Evidence")
        root = evidence.parent.parent
        release = json.loads((root / "capabilities.json").read_text())["releaseEvidence"]
        self.assertEqual(release["tag"], "0.3.0")
        self.assertEqual(release["revision"], revision)
        self.assertEqual(root / release["directory"], evidence / revision[:7])
        self.assertIn(release["measurements"], (root / "README.md").read_text())
        platforms = ["macos-15.8.3-xcode-26.3", "macos-26.7.3-xcode-26.3", "macos-27.0.1-xcode-27.2"]
        saved_reports = {p.name for p in (root / release["directory"]).glob("*.json")}
        self.assertEqual(saved_reports, {f"{name}-{suffix}.json" for name in platforms for suffix in "ab"})
        self.assertEqual(release["reportCount"], len(saved_reports))
        self.assertIn(release["inconclusiveAttempt"], (root / "Releases/README.md").read_text())
        for platform in platforms:
            dates = []
            for suffix in ["a", "b"]:
                name = f"{platform}-{suffix}.json"
                saved = evidence / revision[:7] / name
                reference = evidence / "f70d386" / name
                raw = saved.read_bytes()
                manifest = saved.with_suffix(".sha256").read_text().splitlines()
                inputs = reference.with_suffix(".sha256").read_text().splitlines()[1:]
                self.assertEqual(manifest, [hashlib.sha256(raw).hexdigest() + "  -", *inputs])
                report = json.loads(raw)
                self.assertIn("121 both", summary(report, revision))
                # Preserve the entire platform result, including absent warning counts.
                original = json.loads(reference.read_text())
                self.assertGreater(report["date"], original["date"])
                self.assertEqual(report.keys(), original.keys())
                changed = {key for key in original if original[key] != report[key]}
                self.assertEqual(changed, {"date", "revision"}, name)
                dates.append(report["date"])
            self.assertLess(*dates)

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
