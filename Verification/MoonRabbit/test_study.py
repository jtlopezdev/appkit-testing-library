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
    def test_endpoint_checker_preserves_late_misses_and_delivery(self):
        import check_phase as study
        suite = "EndpointStudy"
        rows = study.expected(suite)
        self.assertEqual((len(rows), len(set(rows))), (120, 120))
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier=suite + "/scenarios()", result="Passed")
        log = "\n".join([*rows, "** TEST SUCCEEDED **"])
        self.assertEqual(study.check(log, summary, [case], suite), (120, 0))
        # Count stale endpoints, positive intermediate samples and refused
        # intermediate samples separately, including the new last returns.
        counts = {"1": (5, 5, 0), "2": (3, 3, 0), "primary": (2, 2, 0),
                  "redraw": (5, 5, 0), "deferred": (2, 0, 2)}
        unchanged = skipped = 0
        for phase in ("before", "during", "after"):
            for timing, (refusals, positives, uncertain) in counts.items():
                trials = [row for row in rows if row.startswith(f"ATL endpoint {phase} {timing} ")]
                hits = [row for row in trials if "range=true" in row or "side=true" in row]
                self.assertEqual(len(trials), 8)
                self.assertEqual(len(hits), {"before": 5 - refusals, "during": positives, "after": 0}[phase])
                self.assertEqual(sum(" stale " in row for row in trials),
                                 uncertain if phase == "during" else refusals)
                for row in trials:
                    name, trace = row.split()[5], row.split("trace=")[1]
                    self.assertEqual(trace.count("C"), int(phase != "before" or " stale " not in row))
                    self.assertEqual(trace.count("B"), int(phase == "during"))
                    self.assertEqual(trace.count("A"), 1)
                    if name in {"idle", "same", "normalized"}:
                        self.assertIn("range=false side=false", row)
                        unchanged += 1
                        skipped += "skipped=true" in row
                    if row in hits:
                        self.assertEqual("side=true" in row, name in {"caretSide", "affinity"})
                        self.assertEqual("range=true" in row, name in {"caret", "wrapped", "secondary"})
                    for token in row.split()[6:]:
                        with self.assertRaises(ValueError):
                            study.check(log.replace(row, row.replace(token, "wrong")), summary, [case], suite)
        self.assertEqual((unchanged, skipped), (45, 18))
        for altered in [log.replace("stale trace=A", "stale trace=AC"), log.replace("trace=CA", "trace=A"),
                        log.replace("trace=CAB", "trace=ACB"), log.replace("during 2", "during 1"),
                        log.replace("trace=CRA", "trace=CAR"), log.replace("primary primary", "primary ranges"),
                        "\n".join([*rows[:48], "** TEST SUCCEEDED **"])]:
            with self.assertRaises(ValueError):
                study.check(altered, summary, [case], suite)

    def test_within_phase_keeps_skipped_hints_distinct_from_changes(self):
        import check_phase as study
        rows = study.expected("PhaseStudy") + study.expected("GetterStudy")
        self.assertEqual(len(rows), 448)
        self.assertEqual(len(set(rows)), len(rows))
        sampled = [row.split() for row in rows if " sampled " in row]
        self.assertEqual(len(sampled), 112)
        changed = flagged = skipped = controls = 0
        for row in sampled:
            site, when, _, case = row[2:6]
            control = case in {"idle", "same", "normalized"}
            controls += control
            moved = "range=true" in row or "side=true" in row
            if control:
                self.assertFalse(moved)
            if moved:
                self.assertEqual("side=true" in row, case in {"caretSide", "affinity"})
                self.assertEqual("range=true" in row, case in {"caret", "wrapped", "secondary"})
            if case in {"caret", "caretSide", "affinity"}:
                self.assertEqual(moved, (site, when) in {
                    ("direct", "format"), ("ax", "format"), ("ranges", "hold"), ("affinity", "hold")})
            self.assertEqual(row[-1], {"format": "events=AwdB", "batch": "events=ABwd"}.get(when, "events=AB"))
            changed += moved
            skipped += "skipped=true" in row
            flagged += control and "skipped=true" in row
        self.assertEqual((changed, controls, skipped, flagged), (32, 42, 24, 6))

    def test_phase_checker_rejects_each_flag_flip_and_wrong_delivery(self):
        import check_phase as study
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        mutations = 0
        for suite, count in [("PhaseStudy", 128), ("GetterStudy", 320)]:
            case = dict(nodeType="Test Case", nodeIdentifier=suite + "/scenarios()", result="Passed")
            rows = study.expected(suite)
            end = "** TEST SUCCEEDED **"
            log = "\n".join([*rows, end])
            self.assertEqual(study.check(log, summary, [case], suite), (count, 0))
            for row in rows:
                for flag in row.split():
                    if not flag.startswith(("range=", "side=", "skipped=")):
                        continue
                    key, value = flag.split("=")
                    other = key + ("=false" if value == "true" else "=true")
                    with self.subTest(row=row, flag=flag), self.assertRaises(ValueError):
                        study.check(log.replace(row, row.replace(flag, other)), summary, [case], suite)
                    mutations += 1
            for altered in [log.replace("AwdB", "ABwd"), log.replace("ABwd", "AwdB"),
                            log.replace("events=AB", "events=ABB"), log.replace(end, ""), log + "\n" + end,
                            log + "\n" + rows[-1], "PHASE unexpected\n" + log, "\n".join([*rows[1:], end]),
                            "\n".join([*reversed(rows), end])]:
                with self.assertRaises(ValueError):
                    study.check(altered, summary, [case], suite)
            with self.assertRaises(ValueError):
                study.check(log, summary, [dict(case, nodeIdentifier="LayerStudy/scenarios()")], suite)
            with self.assertRaises(ValueError):
                study.check(log, dict(summary, skippedTests=1), [case], suite)
        self.assertEqual(mutations, 336)

    def test_turns_require_all_misses_controls_and_callback_boundaries(self):
        import check_passive as study
        expected = study.turn_expected()
        self.assertEqual(len(expected), 384)
        self.assertEqual(len({rows[0] for rows in expected}), 384)
        exposed = {"entry", "exit", "separate", "nested"}
        missed = {"adjacent", "callback", "siblings", "otherMode"}
        for schedule in exposed | missed:
            for state in ("clean", "dirty"):
                prefix = f"ATL turns {schedule} {state} sampled "
                cases = {rows[0].split()[5]: rows for rows in expected if rows[0].startswith(prefix)}
                self.assertEqual(set(cases), {"idle", "same", "affinity", "caret", "normalized", "caretSide"})
                for flag, names in (("range", {"caret"}), ("side", {"affinity", "caretSide"})):
                    detected = {name for name, rows in cases.items() if f"{flag}=true" in rows[0]}
                    self.assertEqual(detected, names if schedule in exposed else set())
                for options in cases.values():
                    if state == "dirty" and schedule not in {"adjacent", "otherMode"}:
                        self.assertEqual(options[0].replace("pending=true", "pending=false"), options[1])
                    else:
                        self.assertEqual(len(options), 1)

    def test_turn_checker_rejects_flag_changes_and_incomplete_trials(self):
        import check_passive as study
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="RunLoopStudy/scenarios()", result="Passed")
        expected = study.turn_expected()
        end = "** TEST SUCCEEDED **"
        rows = [options[0] for options in expected]
        log = "\n".join([*rows, end])
        self.assertEqual(study.check(log, summary, [case], turns=True), (384, 0))
        self.assertEqual(study.check_turns("\n".join([*(opts[-1] for opts in expected), end])), 384)
        mutations = 0
        for row in rows:
            for flag in row.split():
                if not flag.startswith(("range=", "side=")):
                    continue
                key, value = flag.split("=")
                other = key + ("=false" if value == "true" else "=true")
                with self.subTest(row=row, flag=flag), self.assertRaises(ValueError):
                    study.check_turns(log.replace(row, row.replace(flag, other)))
                mutations += 1
        self.assertEqual(mutations, 192)
        for altered in [log.replace(end, ""), log + "\n" + end, log + "\n" + rows[-1],
                        log.replace("reference=false", "reference=true"),
                        log.replace("pending=true", "pending=false"), log.replace("pending=false", "pending=true"),
                        log.replace("pending=true", "pending=?"), log.replace("siblings", "entry"),
                        "\n".join([*reversed(rows), end]), "\n".join([*rows[1:], end]), "PHASE unexpected\n" + log]:
            with self.assertRaises(ValueError):
                study.check(altered, summary, [case], turns=True)
        with self.assertRaises(ValueError):
            study.check(log, summary, [dict(case, nodeIdentifier="LayerStudy/scenarios()")], turns=True)

    def test_direct_writes_preserve_controls_and_missed_changes_on_both_layers(self):
        import check_passive as study
        rows = study.direct_expected()
        self.assertEqual(len(set(rows)), 128)
        for state in ("clean", "dirty"):
            cases = {row.split()[4]: row for row in rows if row.startswith(f"ATL layer {state} sampled ")}
            controls = {"idle", "same", "redraw", "layout", "normalized"}
            misses = {"affinity", "caret", "caretSide"}
            self.assertEqual(len(cases), 16)
            self.assertEqual({name for name, row in cases.items() if "range=false" in row}, controls | misses)
            self.assertEqual({name for name, row in cases.items() if "side=true" in row}, {"combined"})
            self.assertIn("pending=true reference=true", cases["redraw"])
            self.assertIn("reference=false", cases["caret"])
            self.assertIn("reference=true", cases["normalized"])
            if state == "dirty":
                self.assertTrue(all("pending=true" in row for row in cases.values()))

    def test_direct_checker_rejects_each_flag_flip_and_incomplete_controls(self):
        import check_passive as study
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="LayerStudy/scenarios()", result="Passed")
        rows, end = study.direct_expected(), "** TEST SUCCEEDED **"
        log = "\n".join([*rows, end])
        self.assertEqual(study.check(log, summary, [case], direct=True), (128, 0))
        mutations = 0
        for row in rows:
            for flag in row.split():
                if "=" not in flag:
                    continue
                key, value = flag.split("=")
                other = key + ("=false" if value == "true" else "=true")
                with self.subTest(row=row, flag=flag), self.assertRaises(ValueError):
                    study.check(log.replace(row, row.replace(flag, other)), summary, [case], direct=True)
                mutations += 1
        self.assertEqual(mutations, 320)
        for altered in [log + "\n" + rows[0], "\n".join([*rows[1:], end]), "\n".join([*reversed(rows), end]),
                        log.replace("restored", "plain"), log.replace(end, "")]:
            with self.assertRaises(ValueError):
                study.check(altered, summary, [case], direct=True)
        with self.assertRaises(ValueError):
            study.check(log, summary, [dict(case, nodeIdentifier="PassiveStudy/scenarios()")], direct=True)

    def test_sampling_counts_observed_changes_and_preserves_blind_spots(self):
        import check_passive as study
        rows = study.expected()
        self.assertEqual(len(set(rows)), 195)
        for host, changes, count, controls in (
            ("find", {"round", "side", "dirtySide", "dirtyRange", "stackRange", "stackSide"}, 5, 8),
            ("terminal", study.RETURNS, 9, 5),
            ("cold", study.RETURNS, 2, 5),
            ("laid", study.RETURNS, 11, 5),
        ):
            cases = [row for row in rows if row.startswith(f"ATL passive sampled {host} ")]
            observed = {row.split()[4] for row in cases if "range=true" in row or "side=true" in row}
            self.assertEqual(len(cases), len(changes) + controls)
            self.assertEqual(len(observed), count)
            self.assertTrue(observed <= changes)
            if host == "laid":
                self.assertEqual(changes - observed, {"affinity"})
            if host == "terminal":
                self.assertEqual(changes - observed, {"affinity", "caret", "caretSide"})
            if host == "find":
                self.assertEqual(changes - observed, {"stackSide"})

    def test_sampling_checker_rejects_optimistic_and_pessimistic_edits(self):
        import check_passive as study
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="PassiveStudy/scenarios()", result="Passed")
        rows = study.expected()
        end = "** TEST SUCCEEDED **"
        log = "\n".join([*rows, end])
        self.assertEqual(study.check(log, summary, [case]), (195, 0))
        for row in rows:
            for field in ("range", "side"):
                if f"{field}=" not in row:
                    continue
                old = f"{field}=true" if f"{field}=true" in row else f"{field}=false"
                new = f"{field}=false" if old.endswith("true") else f"{field}=true"
                with self.subTest(row=row, field=field), self.assertRaises(ValueError):
                    study.check(log.replace(row, row.replace(old, new)), summary, [case])
        for altered in [
            log.replace("Ed,Ed,return", "Eu,Ed,return"), log.replace("extend replace", "collapse insert"),
            log.replace("reference=true", "reference=false"), log.replace("at=2", "at=3"),
            log.replace("Bu,Au,return", "Au,return"), log.replace("writes=3", "writes=2"),
            log.replace(end, ""), log + "\n" + end, log + "\n" + rows[0],
            "\n".join([*rows[1:], end]), "\n".join([*reversed(rows), end]), "PHASE other\n" + log,
        ]:
            self.assertNotEqual(altered, log)
            with self.assertRaises(ValueError):
                study.check(altered, summary, [case])
        with self.assertRaises(ValueError):
            study.check(log, summary, [dict(case, nodeIdentifier="TrackingStudy/scenarios()")])
        with self.assertRaises(ValueError):
            study.check(log, dict(summary, skippedTests=1), [case])

    def test_tracking_distinguishes_attempts_changes_and_returns(self):
        import check_tracking as study

        def verdicts(mode):
            rows = study.expected(mode)
            result = {row.split()[3]: row.split()[4] for row in rows}
            self.assertEqual(len(rows), len(result))
            self.assertEqual(len(result), 16)
            return {name for name, result in result.items() if result == "stale"}

        native = {"notified", "stays"}
        silent = {"first", "second", "wrapped", "emoji", "decomposed", "multiple",
                  "separator", "secondary", "affinity", "seam", "repaint"}
        self.assertEqual(study.SILENT, silent)
        self.assertEqual(verdicts("control"), native)
        self.assertEqual(verdicts("restored"), native)
        self.assertEqual(verdicts("primary"), native | (silent - {"secondary", "affinity"}))
        self.assertEqual(verdicts("ranges"), native | (silent - {"affinity"}))
        self.assertEqual(verdicts("attempts"), native | silent | {"same", "refused"})
        self.assertEqual(verdicts("installed"), native | silent)

    def test_tracking_requires_each_verdict_intermediate_state_and_followup_edit(self):
        import check_tracking as study
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="TrackingStudy/scenarios()", result="Passed")
        rows = [row for mode in study.EDGE_MODES for row in study.edges(mode)]
        rows.extend(row for mode in study.MODES for row in study.expected(mode))
        end = "** TEST SUCCEEDED **"
        log = "\n".join([*rows, end])
        self.assertEqual(study.check(log, summary, [case]), (124, 0))
        self.assertIn("ATL findEdge changes same ok writes=1 reports=0 extend replace", rows)
        self.assertIn("ATL findEdge writes forwardSame stale writes=1 reports=1 extend replace", rows)
        self.assertIn("ATL findEdge writes other ok writes=0 reports=0 collapse insert", rows)
        # Keep all final ranges, change just one observation or one outcome.
        for row in rows:
            status = " stale " if " stale " in row else " ok "
            other = " ok " if status == " stale " else " stale "
            with self.subTest(row=row), self.assertRaises(ValueError):
                study.check(log.replace(row, row.replace(status, other)), summary, [case])
        for fault in (log.replace("Wu,Lu", "Lu,Lu"), log.replace("Ad,Au", "Au,Au"),
                      log.replace("reference=true", "reference=false"), log.replace("notices=0", "notices=2"),
                      log.replace("extend replace", "extend insert"), log.replace("collapse insert", "extend insert"),
                      log.replace("reports=2", "reports=1"), log.replace("at=3", "at=1"),
                      log.replace(rows[0], rows[1]), log.replace(rows[-1], ""), log.replace(end, ""),
                      log + "\nPHASE extra", log + "\n" + end):
            with self.assertRaises(ValueError):
                study.check(fault, summary, [case])
        for wrong in ([], [case, case], [dict(case, result="Skipped")],
                      [dict(case, nodeIdentifier="SelectionStudy/scenarios()")]):
            with self.assertRaises(ValueError):
                study.check(log, summary, wrong)

    def test_reflow_requires_the_right_side_and_the_intermediate_screen(self):
        import check_reflow as study

        def observations(mode):
            rows = study.expected(mode)
            self.assertEqual(len(rows), 36)
            result = {row.split()[3]: row.split(maxsplit=4)[4] for row in rows}
            self.assertEqual(len(result), 36)
            return result

        control, staged, spelling, guarded, restored = map(observations, study.MODES)
        self.assertEqual(control, restored)
        self.assertEqual(sum("!" in row for row in control.values()), 25)
        self.assertFalse(any("!" in row for row in guarded.values()))
        self.assertEqual([key for key, row in guarded.items() if "nEd" in row], ["atEnd"])
        self.assertEqual(guarded["atEnd"].count("nEd"), 1)
        self.assertEqual(staged["atEnd"].count("nEd"), 2)
        self.assertEqual(guarded["quiet"], "0d events=Bu,n0d")
        self.assertEqual(guarded["edge"], "Pd events=Pd,sPd,nPd,wPd,dPd,tPd,mPd,sPd,nPd,wPd,dPd,tPd")
        self.assertEqual(guarded["rechoose"], "Fd events=Pd,sPd,nPd,wPd,dPd,tPd,mPd,rPd,sPd,nFd,wFd,dFd,tFd")
        self.assertEqual(guarded["flip"], "Bd events=Bu,sBu,nBu,wBu,dBu,nBd,xBd,tBd")
        self.assertIn("nBu,nJd,xJd,dJd,tJd", guarded["nested"])
        self.assertEqual({key for key in guarded if spelling[key] != guarded[key]},
                         {"identical", "quiet", "edge", "raceChanged"})
        self.assertIn("mBu,sBu,n0d", spelling["raceChanged"])
        self.assertIn("m0d,s0d,w0d", guarded["raceChanged"])
        self.assertIn("mBu,sBu,wBu", guarded["race"])

    def test_reflow_rejects_control_traces_even_with_matching_last_ranges(self):
        import check_reflow as study
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="ReflowStudy/scenarios()", result="Passed")
        rows = [row for mode in study.MODES for row in study.expected(mode)]
        end = "** TEST SUCCEEDED **"
        log = "\n".join([*rows, end])

        def check(text):
            return study.check(text, summary, [case])

        self.assertEqual(check(log), (180, 0))
        substitutions = []
        for mode in ("control", "staged", "spelling"):
            for expected, other in zip(study.expected("guarded"), study.expected(mode)):
                wrong = other.replace("reflow " + mode, "reflow guarded")
                if wrong != expected:
                    substitutions.append((expected, wrong))
                    with self.subTest(mode=mode, row=expected), self.assertRaises(ValueError):
                        check(log.replace(expected, wrong))
        # The three incomplete policies give the same result for the
        # identical rewrite without a repaint. Count that fault once.
        unique = set(substitutions)
        self.assertEqual((len(substitutions), len(unique)), (76, 74))
        self.assertEqual(sum(a.split()[4] == b.split()[4] for a, b in unique), 9)
        for bad in (log.replace(end, ""), log + "\n" + rows[-1], "PHASE unknown\n" + log,
                    log.replace(rows[0], ""), log.replace(",nJd,xJd,", ",xJd,"),
                    log.replace(",rPd,", ","), log.replace("w!Au", "wAu"), log.replace("xBd", "xBu")):
            with self.assertRaises(ValueError):
                check(bad)
        with self.assertRaises(ValueError):
            study.check(log, summary, [{**case, "result": "Skipped"}])

    def test_repainting_an_unchanged_page_can_revive_a_retired_reference(self):
        import check_selections as study
        control, late, candidate = (study.paints(m) for m in ("control", "late", "guarded"))
        self.assertEqual(len(set(candidate)), 20)
        self.assertEqual(study.paints("restored"), control)
        self.assertEqual(study.paints("attributes"), candidate)
        for rows, wrong, transient in ((control, 18, 20), (late, 3, 20), (candidate, 0, 0)):
            self.assertEqual(sum(a.split()[3] != b.split()[3] for a, b in zip(rows, candidate)), wrong)
            self.assertEqual(sum(",nE," in r for r in rows), transient)
        self.assertIn("ATL paint will A reference=true events=selectedA,storageA,cwillA,nB,xB,cdidB,nE,storedE,nA",
                      late)
        self.assertIn("ATL paint will B reference=false events=selectedA,storageA,awillA,nB,xB,adidB,storedB",
                      candidate)
        for when, key, events in (("back", "A", "nB,nA,stale"), ("read", "B", "nB,stale"),
                                  ("tracking", "B", "stale,nB"), ("nested", "J", "nB,nJ")):
            self.assertIn(f"ATL paint {when} {key} reference=false events=selectedA,storageA,"
                          f"{events},x{key},awill{key},adid{key},stored{key}", candidate)

    def test_the_find_occurrence_queue_and_message_have_independent_failure_modes(self):
        import check_selections as study

        def observations(mode):
            rows = study.searches(mode)
            self.assertEqual(len(set(rows)), 42)
            return {(r.split()[1], r.split()[2]): r for r in rows}

        control, owned, write, candidate = map(observations, ("control", "owned", "write", "guarded"))
        self.assertIn("jobs=2 held=[1, 2] exits=1,2x", owned["end", "intentEdit"])
        self.assertIn("intentEdit Q6 position=Q6", candidate["end", "intentEdit"])
        self.assertIn("reassert Q3 position=Q3", control["end", "reassert"])
        self.assertIn("reassert Q1 position=-", candidate["end", "reassert"])
        self.assertIn("noticeReturn Q8", control["end", "noticeReturn"])
        self.assertIn("noticeReturn Q3", candidate["end", "noticeReturn"])
        self.assertIn("length B position=Q1", write["end", "length"])
        self.assertIn("length B position=-", candidate["end", "length"])
        self.assertIn("feedback=miss pending=true", write["first", "missEdit"])
        self.assertIn("feedback=- pending=true", candidate["first", "missEdit"])
        self.assertEqual(write["end", "missEdit"], candidate["end", "missEdit"])
        self.assertIn("feedback=miss pending=false", candidate["end", "miss"])
        for rows in (control, owned, write):
            for healthy in ("stable", "pending", "queued", "miss", "noticeEdit"):
                for phase in ("first", "end"):
                    self.assertEqual(rows[phase, healthy], candidate[phase, healthy])

    def test_the_selection_checker_requires_each_read_and_the_named_completion(self):
        import check_selections as study
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="SelectionStudy/scenarios()", result="Passed")
        end = "** TEST SUCCEEDED **"
        rows = study.expected("guarded")
        log = "\n".join([*rows, end])
        for mode in study.MODES:
            other = study.expected(mode)
            text = "\n".join([*other, end])
            self.assertEqual(study.check(text, summary, [case], mode), (62, 0))
            for before, after in zip(rows, other):
                if before != after:
                    with self.subTest(mode=mode, row=before), self.assertRaises(ValueError):
                        study.check(log.replace(before, after), summary, [case], "guarded")
        for row in rows:
            with self.subTest(row=row), self.assertRaises(ValueError):
                study.check(log.replace(row, ""), summary, [case], "guarded")
        for old, new in ((end, ""), (end, end + "\n" + end), (end, "PHASE extra\n" + end),
                         ("nB,nA,stale", "nB,nA,accepted"), ("stale,nB", "nB,stale"),
                         ("nB,nJ", "nJ"), ("xS,", "xC,"), ("w10,nQ1,r1Q1", "nQ1"),
                         ("reference=false", "reference=true"), ("queued=2", "queued=1"),
                         ("nQ1,nQ1", "nQ1"), ("i3Q3", "i3Q2"), ("exits=1x", "exits=1")):
            self.assertIn(old, log)
            with self.assertRaises(ValueError):
                study.check(log.replace(old, new, 1), summary, [case], "guarded")
        for cases in ([], [case, case], [dict(case, nodeIdentifier="WrapStudy/scenarios()")]):
            with self.assertRaises(ValueError):
                study.check(log, summary, cases, "guarded")
        with self.assertRaises(ValueError):
            study.check(log, dict(summary, skippedTests=1), [case], "guarded")
        with self.assertRaises(ValueError):
            study.check(log, summary, [case], "unknown")

    def test_silent_selection_changes_can_only_be_proved_with_an_application_witness(self):
        import check_selections as study
        case = dict(nodeType="Test Case", nodeIdentifier="SelectionContinuityStudy/scenarios()", result="Passed")
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        before = study.continuity_expected("control")
        after = study.continuity_expected("guarded")
        self.assertEqual(study.continuity_expected("restored"), before)
        self.assertEqual(before[0], after[0])
        self.assertEqual(sum("raw=ok span=stale" in r for r in after), 5)
        self.assertEqual(sum("owner=stale" in r for r in after), 14)
        self.assertEqual(sum("affinity=down raw=stale" in r for r in after), 7)
        self.assertIn("same affinity=up raw=ok span=ok owner=stale valid=true delta=1 events=xA,returned,nA",
                      after[-1])
        self.assertIn("same affinity=down raw=stale span=ok owner=stale", after[-2])
        self.assertIn("notified affinity=up raw=stale span=stale owner=stale", after[2])
        log = "\n".join([*after, "** TEST SUCCEEDED **"])

        def check(text):
            return study.check(text, summary, [case], "guarded", continuity=True)

        self.assertEqual(check(log), (15, 0))
        for row, wrong in zip(after, before):
            with self.assertRaises(ValueError):
                check(log.replace(row, ""))
            if row != wrong:
                with self.assertRaises(ValueError):
                    check(log.replace(row, wrong))
        for old, new in (("returned,nA", "nA,returned"), ("span=stale", "span=ok"), ("delta=2", "delta=0"),
                         ("raw=ok span=stale", "raw=stale span=stale"), ("affinity=down", "affinity=up")):
            with self.assertRaises(ValueError):
                check(log.replace(old, new, 1))
        with self.assertRaises(ValueError):
            study.check(log, summary, [case], "guarded")

    def test_publication_hosts_cannot_reuse_another_worktrees_debug_identity(self):
        from check_publication import isolate_host
        debug = "PRODUCT_BUNDLE_IDENTIFIER = local.moonrabbit.debug;"
        release = 'PRODUCT_BUNDLE_IDENTIFIER = "$(MOON_RABBIT_RELEASE_BUNDLE_ID)";'
        with tempfile.TemporaryDirectory() as temporary:
            identifiers = set()
            for export in ("one", "two"):
                app = Path(temporary) / export
                project = app / "MoonRabbit.xcodeproj/project.pbxproj"
                project.parent.mkdir(parents=True)
                project.write_text(debug + "\n" + release)
                isolate_host(app)
                host, untouched = project.read_text().splitlines()
                self.assertRegex(host, r"^PRODUCT_BUNDLE_IDENTIFIER = local\.appkittesting\.moonrabbit\.study-[0-9a-f]{32};$")
                self.assertEqual(untouched, release)
                identifiers.add(host)
                with self.assertRaises(ValueError):
                    isolate_host(app)
                project.write_text(debug + "\n" + debug)
                with self.assertRaises(ValueError):
                    isolate_host(app)
            self.assertEqual(len(identifiers), 2)

    def test_hidden_exports_share_one_launch_lock_and_release_it_on_error(self):
        import fcntl
        import check_shortcuts as routes
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            work = root / ".build/trial"
            work.mkdir(parents=True)
            lock = work.parent / "moon-rabbit-host.lock"

            def try_another_launch():
                with lock.open("a") as other:
                    fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)

            def xcode(*args, **kwargs):
                with self.assertRaises(BlockingIOError):
                    try_another_launch()
                raise RuntimeError("simulated launch failure")

            with patch.object(routes, "ROOT", root), patch.object(routes.subprocess, "run", side_effect=xcode):
                with self.assertRaisesRegex(RuntimeError, "simulated launch failure"):
                    routes.execute(work, work, "test", "ReplyStudy")
            try_another_launch()

    def test_the_recorded_save_events_are_not_interchangeable_with_an_uppercase_perturbation(self):
        import check_export_keys as keys
        reports = keys.calibration()
        self.assertEqual(len(reports), 12)
        report = json.loads(next(iter(reports.values())))
        revision = report["revision"]
        groups = report["proof"]["baselines"]
        group = next(g for g in groups if g["workflow"] == "shortcuts")
        checks = group["checks"]
        copy = next(c for c in checks if c["key"] == "copy.event")
        self.assertEqual(copy["value"], "1/18/115/83")
        with self.assertRaises(ValueError):
            keys.check_events(report, "another revision")
        for entries in ([], [group, group], [dict(group, checks=checks + [copy])],
                        [dict(group, checks=[copy])]):
            with self.assertRaises(ValueError):
                keys.check_events(dict(report, proof=dict(baselines=entries)), revision)
        copy["value"] = "1/18/83/83"
        with self.assertRaises(ValueError):
            keys.check_events(report, revision)

    def test_a_matching_disabled_export_can_consume_the_event_without_dispatching(self):
        import check_export_keys as keys
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="ExportKeyStudy/bindings()", result="Passed")
        rows = keys.expected()
        self.assertEqual(len(set(rows)), 50)
        self.assertIn("ATL key original root plain 1/16/115/115 handled=true dispatch=WD requests=1", rows)
        self.assertIn("ATL key original file recorded 1/18/115/83 handled=false dispatch=- requests=0", rows)
        self.assertIn("ATL key upper root recorded 1/18/115/83 handled=true dispatch=WD requests=1", rows)
        self.assertIn("ATL key upper gated recorded 1/18/115/83 handled=true dispatch=- requests=0", rows)
        self.assertIn("ATL key original root shiftOnly 1/18/115/115 handled=true dispatch=WD requests=1", rows)
        self.assertIn("ATL key original root keyOnly 1/16/115/83 handled=false dispatch=- requests=0", rows)
        self.assertIn("ATL key upper root keyOnly 1/16/115/83 handled=true dispatch=WD requests=1", rows)
        log = "\n".join([*rows, "** TEST SUCCEEDED **"])
        self.assertIn("ATL competing native true-WD offers=1 saves=0 requests=1", rows)
        self.assertIn("ATL competing collision invalidBinding offers=0 saves=0 requests=0", rows)
        self.assertEqual(keys.check(log, summary, [case]), (50, 0))
        for old, new in (("1/18/115/83", "1/18/83/83"), ("dispatch=WD", "dispatch=DW"),
                         ("requests=1", "requests=2"), ("handled=true dispatch=-", "handled=false dispatch=-"),
                         ("handled=true dispatch=-", "handled=true dispatch=WD"), ("** TEST SUCCEEDED **", ""),
                         ("invalidBinding offers=0", "invalidBinding offers=1"), ("saves=1", "saves=0"),
                         (rows[-1], rows[-2])):
            with self.subTest(old=old), self.assertRaises(ValueError):
                keys.check(log.replace(old, new, 1), summary, [case])
        with self.assertRaises(ValueError):
            keys.check(log, summary, [dict(case, nodeIdentifier="ReplyStudy/scenarios()")])

    def test_reject_a_different_search_phase_even_with_identical_setters(self):
        import check_ownership as owner
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0)
        cases = [dict(nodeType="Test Case", nodeIdentifier="ReplyStudy/scenarios()", result="Passed")]
        for guarded in (False, True):
            phases = owner.phases(guarded)
            self.assertEqual(len(phases), 31)
            rows = owner.guarded_rows() if guarded else owner.replies.expected(True)
            lines = rows[:8]
            for phase, row in zip(phases, rows[8:]):
                lines.extend([phase, row])
            log = "\n".join([*lines, "** TEST SUCCEEDED **"])
            self.assertEqual(owner.check_replies(log, summary, cases, guarded), (39, None))
            for phase in phases:
                with self.subTest(phase=phase), self.assertRaises(ValueError):
                    owner.check_replies(log.replace(phase, "", 1), summary, cases, guarded)
            for bad in (log.replace("1:0/1", "1:1/0", 1), log.replace("1:0+0 1/", "1:0+0 0/", 1),
                        log.replace("\n".join(lines[8:10]), "\n".join(reversed(lines[8:10])))):
                with self.assertRaises(ValueError):
                    owner.check_replies(bad, summary, cases, guarded)
        self.assertIn("PHASE countEveryCancel 1:0+0 1/1 -", owner.phases(False))
        self.assertIn("PHASE countEveryCancel 1:0+0 1/0 1:0/0", owner.phases(True))

    def test_queued_directions_and_actual_retry_admission_need_separate_evidence(self):
        import check_ownership as owner
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0)
        case = dict(nodeType="Test Case", nodeIdentifier="QueueStudy/navigation()", result="Passed")
        rows = {mode: owner.navigation(mode) for mode in owner.MODES}
        self.assertEqual(rows["original"], rows["restored"])
        self.assertEqual(len(set(map(tuple, rows.values()))), 4)
        self.assertIn("queued=1", rows["guard"][2])
        self.assertIn("final=8+1", rows["guard"][3])
        self.assertIn("final=0+1", rows["retire"][3])
        self.assertIn("installs=-", rows["resign"][8])
        self.assertIn("decisions=1:retry,2r:apply installs=2:0+1:original", rows["resign"][-3])
        self.assertIn("decisions=1:retry,2r:busy installs=2:0+0:original", rows["resign"][-2])
        self.assertIn("stale tail - busy=false", rows["resign"][-1])
        for mode, expected in rows.items():
            log = "\n".join([*expected, "** TEST SUCCEEDED **"])
            self.assertEqual(owner.check_navigation(log, summary, [case], mode), (13, None))
            with self.assertRaises(ValueError):
                owner.check_navigation(log, summary, [case, case], mode)
            for other in rows.values():
                for real, substitute in zip(expected, other):
                    if real != substitute:
                        with self.subTest(mode=mode, row=real), self.assertRaises(ValueError):
                            owner.check_navigation(log.replace(real, substitute), summary, [case], mode)
            for old, new in (("2r:apply", "2:apply"), ("2r:busy", "2r:apply"), ("busy=true", "busy=false"),
                             ("2:8+1:original", "1:0+0:original,2:8+1:original"), ("** TEST SUCCEEDED **", "")):
                with self.subTest(mode=mode, old=old), self.assertRaises(ValueError):
                    owner.check_navigation(log.replace(old, new, 1), summary, [case], mode)

    def test_reentry_requires_preserved_work_and_an_exact_record_of_intermediate_effects(self):
        import check_reentrant as reentry
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="ReentrantStudy/scenarios()", result="Passed")
        rows = {mode: reentry.expected(mode) for mode in reentry.MODES}
        self.assertEqual(rows["prior"], rows["restored"])
        self.assertEqual(len(set(map(tuple, rows.values()))), 4)
        end = "** TEST SUCCEEDED **"
        for mode, expected in rows.items():
            self.assertEqual(len(set(expected)), 28)
            log = "\n".join([*expected, end])
            self.assertEqual(reentry.check(log, summary, [case], mode), (28, 0))
            for other in rows.values():
                for real, substitute in zip(expected, other):
                    if real != substitute:
                        with self.subTest(mode=mode, row=real), self.assertRaises(ValueError):
                            reentry.check(log.replace(real, substitute), summary, [case], mode)
        staged = rows["staged"]
        self.assertIn("ATL nested anchored noFocus PPP pending=false queued=0 mutations=0 selected=-", staged)
        self.assertIn("ATL nested same same TTT pending=true queued=2 mutations=0 selected=-", staged)
        self.assertEqual([a.split()[2] for a, b in zip(staged, rows["discard"]) if a != b], ["intake"] * 2)
        log = "\n".join([*staged, end])
        for row in staged:
            with self.subTest(row=row), self.assertRaises(ValueError):
                reentry.check(log.replace(row, ""), summary, [case], "staged")
        for old, new in (("H/TT,T/TT", "T/TT"), ("H/PP,P/PP", "H/TT,T/TT"), ("H/TT,U/UU", "H/TT,T/TT"),
                         ("returned=1:-", "returned=1:qold.1"), ("selection=qold.1,qzfirst", "selection=qzfirst"),
                         ("2r:apply", "2:apply"), ("exit=1,2,", "exit=1,2x,"), ("queued=2", "queued=1"),
                         ("set=2:qzfirst", "set=1:qold.1,2:qzfirst"), ("mutations=0", "mutations=2"),
                         ("starts=1:0+0,2:0+0", "starts=1:0+0"), (end, ""), (end, end + "\n" + end),
                         (end, "PHASE unknown\n" + end), (staged[0], staged[0] + "\n" + staged[0]),
                         ("\n".join(staged[:2]), "\n".join(reversed(staged[:2])))):
            self.assertIn(old, log)
            with self.subTest(old=old), self.assertRaises(ValueError):
                reentry.check(log.replace(old, new, 1), summary, [case], "staged")
        for nodes in ([], [case, case], [dict(case, nodeIdentifier="ReplyStudy/scenarios()")]):
            with self.assertRaises(ValueError):
                reentry.check(log, summary, nodes, "staged")
        with self.assertRaises(ValueError):
            reentry.check(log, dict(summary, skippedTests=1), [case], "staged")

    def test_staging_may_only_change_the_nine_rejected_scroll_outcomes_in_the_previous_tests(self):
        import check_ownership as owner
        import check_reentrant as reentry
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0)
        for suite, method, baseline, changes in (
                ("ReplyStudy", "scenarios", owner.guarded_rows(), 6),
                ("QueueStudy", "navigation", owner.navigation("resign"), 6)):
            case = dict(nodeType="Test Case", nodeIdentifier=f"{suite}/{method}()", result="Passed")
            expected = reentry.previous(suite)
            self.assertEqual(len(expected), len(baseline))
            changed = [(a, b) for a, b in zip(baseline, expected) if a != b]
            self.assertEqual(len(changed), changes)
            lines = list(expected)
            if suite == "ReplyStudy":
                lines = list(owner.replies.EXPORTS)
                for phase, row in zip(owner.phases(True), expected[len(lines):]):
                    lines.extend([phase, row])
            log = "\n".join([*lines, "** TEST SUCCEEDED **"])
            self.assertEqual(reentry.check_previous(log, summary, [case], suite), (len(baseline), None))
            for old, new in changed:
                if new.startswith("ATL renewed "):
                    self.assertIn("decisions=1:nil,2:apply installs=2:0+1:original final=0+1", new)
                    wrong = new.replace("2:apply", "2:nil")
                else:
                    self.assertIn(" tail ", new)
                    self.assertIn("decisions=1:nil installs=- final=-", new)
                    wrong = new.replace("tail", "other")
                for substitute in (old, wrong, new.replace("1:nil", "1:apply")):
                    with self.assertRaises(ValueError):
                        reentry.check_previous(log.replace(new, substitute), summary, [case], suite)
            for line in lines:
                with self.assertRaises(ValueError):
                    reentry.check_previous(log.replace(line, ""), summary, [case], suite)

    def test_publication_measures_early_rejection_and_preserves_late_exposure(self):
        import check_publication as publication
        rows = {mode: publication.expected(mode) for mode in publication.MODES}
        self.assertEqual(rows["staged"], rows["restored"])
        self.assertEqual(len(set(map(tuple, rows.values()))), 5)
        self.assertEqual([sum("wH" in row for row in data[::2]) for data in rows.values()],
                         [26, 24, 14, 13, 6, 26])
        final = rows["guarded"]
        self.assertEqual([r.split()[2] for r in final[::2] if "wH" in r],
                         ["stable", "willFocus", "didFocus", "willRead", "storedEdit", "storedPage"])
        self.assertEqual(sum("queued=2" in r for r in final[::2]), 11)
        self.assertIn("ATL first storageReadPage noFocus PPP page mutations=1 queued=0 "
                      "events=xT,wP,dP,aT,noFocus", final)
        self.assertIn("ATL first storageDeny same TTT - mutations=0 queued=0 events=xT", final)
        self.assertIn("ATL first paintReadEdit same TTT - mutations=0 queued=2 events=xT,aT,ok", final)
        self.assertIn("ATL first willRead noFocus TTT - mutations=0 queued=0 events=wH,xH,aH,noFocus,dH,wT,dT",
                      final)
        self.assertEqual([a.split()[2] for a, b in zip(rows["draft"][::2], rows["prepared"][::2]) if a != b],
                         ["storageReadPage", "storedPage"])
        for mode, data in rows.items():
            self.assertEqual(len(set(data)), 52)
            self.assertEqual([r.split()[2] for r in data[::2]], [r.split()[2] for r in data[1::2]])
            self.assertEqual(sum("1:retry,2r:apply,3:apply,4:apply" in r for r in data), 2)

    def test_publication_rejects_a_missing_or_changed_read_even_if_the_endpoint_matches(self):
        import check_publication as publication
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="PublicationStudy/scenarios()", result="Passed")
        end = "** TEST SUCCEEDED **"
        rows = publication.expected("guarded")
        log = "\n".join([*rows, end])
        for mode in publication.MODES:
            other = publication.expected(mode)
            text = "\n".join([*other, end])
            self.assertEqual(publication.check(text, summary, [case], mode), (52, 0))
            for original, altered in zip(rows, other):
                if original != altered:
                    with self.subTest(mode=mode, row=altered), self.assertRaises(ValueError):
                        publication.check(log.replace(original, altered), summary, [case], "guarded")
        for row in rows:
            with self.subTest(row=row), self.assertRaises(ValueError):
                publication.check(log.replace(row, ""), summary, [case], "guarded")
        for old, new in (("wH,xH,dH", "xH,dH"), ("wH,xH,aH,noFocus", "wH,xH,aT,noFocus"),
                         ("xT,wP,dP,aT,noFocus", "xT,wP,dP,aP,noFocus"), ("aT,stale", "aT,ok"),
                         ("aT,ok", "aT,noFocus"), ("aT,noFocus", "aT,ok"), ("wU,dU", "wT,dT"),
                         ("wP,dP", "wP,dP,wH,dH"), ("PPP page", "HPP page"), ("selection=page", "selection=-"),
                         ("queued=2", "queued=1"), ("mutations=0", "mutations=2"), ("2r:apply", "2:apply"),
                         ("1:nil", "1:apply"), (end, ""), (end, "PHASE extra\n" + end), (end, end + "\n" + end),
                         (rows[1], rows[1] + "\n" + rows[1]), ("\n".join(rows[:2]), "\n".join(reversed(rows[:2])))):
            self.assertIn(old, log)
            with self.subTest(old=old), self.assertRaises(ValueError):
                publication.check(log.replace(old, new, 1), summary, [case], "guarded")
        for cases in ([], [case, case], [dict(case, nodeIdentifier="ReentrantStudy/scenarios()")]):
            with self.assertRaises(ValueError):
                publication.check(log, summary, cases, "guarded")
        with self.assertRaises(ValueError):
            publication.check(log, dict(summary, skippedTests=1), [case], "guarded")

    def test_an_earlier_reader_cannot_be_erased_by_a_later_delegate(self):
        import check_processing as study
        rows = study.delegates()
        self.assertEqual(len(set(rows)), 100)
        groups = [rows[i:i + 20] for i in range(0, len(rows), 20)]
        base, early, late, occupied, restored = groups
        self.assertEqual(base, [r.replace("restored", "baseline") for r in restored])
        self.assertEqual(early, [r.replace("late ", "early ") for r in late])
        self.assertIn("wH,xH,aH,noFocus,gH,dT", early[4])
        self.assertIn("wH,xH,aH,noFocus,sH,dH,wT,sT,dT", occupied[4])
        self.assertIn("wH,gH,dH,xH,wT,gT,dT", early[14])
        self.assertIn("wH,xH,gH,dT,wU,gU,dU,wH,gH,dH", early[11])
        self.assertIn("wH,xH,gH,dT,wU,gU,dU", early[13])
        for group in groups:
            self.assertEqual(sum("wH" in r for r in group[::2]), 9)
            self.assertEqual(sum("dH" in r for r in group[::2]), 3 if group in (early, late) else 9)
            self.assertEqual(sum("queued=2" in r for r in group[::2]), 5)
            self.assertEqual(sum("1:retry,2r:apply" in r for r in group), 1)
            self.assertEqual(sum("1:nil,2:apply" in r for r in group), 4)

    def test_an_identical_query_can_supersede_a_read_without_changing_focus_or_session(self):
        import check_processing as study
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        case = dict(nodeType="Test Case", nodeIdentifier="ReadIdentityStudy/scenarios()", result="Passed")
        rows = study.identities()
        log = "\n".join([*rows, "** TEST SUCCEEDED **"])
        self.assertEqual(study.check(log, summary, [case], "ReadIdentityStudy", together=True), (18, 0))
        self.assertEqual(len(set(rows)), 18)
        self.assertEqual([r.split()[2] for r in rows[::2] if ",focused,stale" in r],
                         ["paintReadEdit", "paintSame", "paintIntakeEdit"])
        self.assertEqual([r.split()[2] for r in rows[::2] if ",focused,owned" in r],
                         ["stable", "paintIntake"])
        self.assertIn("focused,owned,mutated,wU,dU", rows[10])
        self.assertIn("1:retry,2r:apply,3:apply,4:apply", rows[11])
        self.assertIn("1:nil,2:apply,3:apply,4:apply", rows[13])
        for old, new in (("focused,owned,ok", "focused,stale"), ("focused,owned,mutated", "focused,owned,ok"),
                         ("focused,stale", "focused,owned,ok"), ("aT,noFocus", "aT,stale"),
                         ("aH,noFocus", "aT,noFocus"), ("aT,stale", "aT,focused,stale"),
                         ("queued=2", "queued=0"), ("2r:apply", "2:apply")):
            self.assertIn(old, log)
            with self.subTest(old=old), self.assertRaises(ValueError):
                study.check(log.replace(old, new, 1), summary, [case], "ReadIdentityStudy", together=True)
        for row in rows:
            with self.assertRaises(ValueError):
                study.check(log.replace(row, ""), summary, [case], "ReadIdentityStudy", together=True)

    def test_the_wrapped_line_checker_requires_each_read_even_when_no_text_was_published(self):
        import check_processing as study
        control, candidate = study.wrapped(False), study.wrapped(True)
        self.assertEqual(len(set(candidate)), 20)
        self.assertEqual([r.split(" events=")[0] for r in control],
                         [r.split(" events=")[0] for r in candidate])
        self.assertTrue(all("sM,bM" in r for r in control))
        self.assertTrue(all("sT,bT" in r for r in candidate))
        self.assertEqual(sum("pR,sR,bR" in r for r in control[::2]), 4)
        self.assertEqual(sum("pH,sH,bH" in r for r in candidate[::2]), 4)
        self.assertEqual(sum("wH,gH,dT,eT" in r for r in candidate[::2]), 2)
        self.assertEqual(sum(r.endswith("events=pT,sT,bT") for r in candidate[::2]), 2)
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        end = "** TEST SUCCEEDED **"
        for suite, rows, together in (("WrapStudy", control, False), ("WrapStudy", candidate, True),
                                      ("ProcessingStudy", study.delegates(), True)):
            case = dict(nodeType="Test Case", nodeIdentifier=suite + "/scenarios()", result="Passed")
            log = "\n".join([*rows, end])

            def verify(text, tests=None):
                return study.check(text, summary, [case] if tests is None else tests, suite, together=together)

            self.assertEqual(verify(log), (len(rows), 0))
            for row in rows:
                with self.subTest(row=row), self.assertRaises(ValueError):
                    verify(log.replace(row, ""))
            with self.assertRaises(ValueError):
                verify(log, [case, case])
            with self.assertRaises(ValueError):
                verify(log, [])
            for altered in (log.replace(end, ""), log + "\nPHASE extra", log + "\n" + rows[0],
                            log.replace("queued=2", "queued=0", 1)):
                with self.assertRaises(ValueError):
                    verify(altered)
            if suite == "WrapStudy":
                for row, wrong in zip(rows, control if together else candidate):
                    with self.assertRaises(ValueError):
                        verify(log.replace(row, wrong))
            else:
                for old, new in (("wH,xH,aH,noFocus,gH,dT", "wH,xH,aT,noFocus,gH,dT"),
                                 ("wH,xH,gH,dT", "gH,wH,xH,dT"), ("sH", "gH"),
                                 ("wU,gU,dU", "wT,gT,dT"), ("1:retry", "1:nil")):
                    self.assertIn(old, log)
                    with self.assertRaises(ValueError):
                        verify(log.replace(old, new, 1))

    def test_the_guard_must_resolve_the_nine_differences_without_losing_healthy_results(self):
        import check_ownership as ownership
        import check_replies as replies
        before = replies.expected(True)
        after = ownership.guarded_rows()
        self.assertEqual(len(after), 39)
        self.assertEqual(after[:8], before[:8])
        for strict, original in replies.DIFFERENCES.items():
            self.assertEqual(after[before.index(original)], strict)
        self.assertEqual([a.split()[1] for a, b in zip(after, replies.EXPORTS + replies.FIND + replies.HISTORY)
                          if a != b], ["allowCancelled", "allowReopen", "skipSession"])
        self.assertIn("ATL countEveryCancel same live 1 l decisions=1:apply installs=1:0+1:original final=0+1", after)
        self.assertIn("ATL allowCancelled same cancelled 23 l decisions=2:apply,3:apply "
                      "installs=2:7+2:original,3:0+1:original final=0+1", after)
        self.assertIn("ATL allowReopen lost cancelled 2 l decisions=2:apply installs=2:0+1:original final=0+1", after)
        self.assertIn("ATL skipSession stale live - - decisions=- installs=- final=-", after)
        for i, (old, new) in enumerate(zip(before, after)):
            if old == new:
                continue
            reverted = after.copy()
            reverted[i] = old
            with self.subTest(row=old), self.assertRaises(ValueError):
                ownership.verify_guard("\n".join([*reverted, "** TEST SUCCEEDED **"]))

    def test_a_fault_requires_the_exact_wrong_outcome_and_a_completed_hosted_test(self):
        import check_reply_faults as faults
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        cases = [dict(nodeType="Test Case", nodeIdentifier="ReplyStudy/scenarios()", result="Passed")]
        baseline = faults.replies.expected(True)
        end = "** TEST SUCCEEDED **"
        normal = "\n".join([*baseline, end])
        for fault, count in [("decline", 2), ("omit", 2), ("offset", 11), ("truncate", 6)]:
            log = "\n".join([*(faults.altered(row, fault) for row in baseline), end])
            self.assertEqual(faults.require_rejection(log, summary, cases, fault), (count, 0))
            for bad in (normal, log.replace(end, ""), log.replace("binding s", "binding x"),
                        log + "\n" + baseline[-1]):
                with self.assertRaises(ValueError):
                    faults.require_rejection(bad, summary, cases, fault)
            with self.assertRaises(ValueError):
                faults.require_rejection(log, dict(summary, skippedTests=1), cases, fault)
            with patch("check_replies.check", return_value=(39, 0)), self.assertRaises(ValueError):
                faults.require_rejection(log, summary, cases, fault)

    def test_boundary_receipts_cannot_drop_a_transfer_or_substitute_consumption(self):
        import check_boundaries as boundaries
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        cases = [dict(nodeType="Test Case", nodeIdentifier="BoundaryStudy/boundaries()", result="Passed")]
        sweeps = [f"SWEEP {action} {kind} 5 fresh transfers reached=1,2,3,4,5"
                  for action in ["type", "offer", "direct", "selectMenu"] for kind in ["separate", "shared"]]
        lines = [*sweeps, *boundaries.EXPECTED, "** TEST SUCCEEDED **"]
        log = "\n".join(lines)
        self.assertEqual(boundaries.check(log, summary, cases), 0)
        for index in range(len(lines)):
            with self.assertRaises(ValueError):
                boundaries.check("\n".join(lines[:index] + lines[index+1:]), summary, cases)
        with self.assertRaises(ValueError):
            boundaries.check(log.replace("declined count=1", "handled count=1"), summary, cases)
        with self.assertRaises(ValueError):
            boundaries.check(log.replace("5 fresh", "0 fresh"), summary, cases)
        for wrong in ("", "1,2,3,4", "1,2,3,4,4", "1,3,2,4,5", "1,2,3,4,5,6"):
            with self.subTest(indices=wrong), self.assertRaises(ValueError):
                boundaries.check(log.replace("1,2,3,4,5", wrong, 1), summary, cases)
        with self.assertRaises(ValueError):
            boundaries.check(log, summary, [dict(cases[0], children=[{"nodeType": "Failure Message"}])])

    def test_equal_text_cannot_hide_refusal_missing_application_or_another_occurrence(self):
        import check_replies as replies
        # Exercise the checker with changed outcomes but identical callback entry,
        # cancellation, editor, document and selected text.
        rows = [*replies.EXPORTS, *(replies.DIFFERENCES.get(row, row)
                                   for row in replies.FIND + replies.HISTORY)]
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        cases = [dict(nodeType="Test Case", nodeIdentifier="ReplyStudy/scenarios()", result="Passed")]
        log = "\n".join([*rows, "** TEST SUCCEEDED **"])
        for good, bad in [
                ("decisions=2:apply,3:apply,1:apply", "decisions=2:apply,3:apply,1:nil"),
                ("decisions=2:apply,1:apply", "decisions=2:apply,1:busy"),
                ("decisions=2:apply,1:apply", "decisions=2:apply,1:retry"),
                ("installs=2:0+1:original,1:0+1:original", "installs=2:0+1:original"),
                ("installs=1:0+1:original", "installs=1:7+1:original"),
                ("installs=1:0+1:replacement", "installs=1:0+1:original"),
                ("final=0+1", "final=7+1"),
                ("snapshots 01 right left", "snapshots 01 corrupt left")]:
            with self.subTest(change=bad):
                self.assertIn(good, log)
                with self.assertRaises(ValueError):
                    replies.check(log.replace(good, bad, 1), summary, cases, True)

    def test_failed_write_cannot_reach_a_panel_after_removing_the_chooser(self):
        from check_replies import require_private_chooser
        guard = "guard let studyChooser else { return }"
        require_private_chooser(guard)
        for source in ["", guard + "\nchooseDestination(window, previous)",
                       guard + "\n(studyChooser ?? chooseDestination)(window, previous)",
                       guard + "\nif studyChooser == nil { offerRecovery(from: error) }"]:
            with self.assertRaises(ValueError):
                require_private_chooser(source)

    def test_replies_distinguish_output_from_the_order_of_writes(self):
        import check_replies as replies
        self.assertEqual(set(replies.REVISIONS), {"ce34581", "6390a96", "6e3bd24"})
        self.assertEqual(len(replies.EXPORTS), 8)
        self.assertEqual(len(replies.FIND), 24)
        self.assertEqual(len(set(replies.FIND)), 24)
        self.assertEqual(len(replies.HISTORY), 7)
        scenarios = replies.FIND + replies.HISTORY
        self.assertEqual(len(replies.DIFFERENCES), 9)
        self.assertTrue(set(replies.DIFFERENCES) < set(scenarios))
        self.assertTrue(set(replies.DIFFERENCES.values()).isdisjoint(scenarios))
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        cases = [dict(nodeType="Test Case", nodeIdentifier="ReplyStudy/scenarios()", result="Passed")]
        end = "** TEST SUCCEEDED **"
        older = "\n".join([*replies.EXPORTS, end])
        self.assertEqual(replies.check(older, summary, cases, False), (8, 0))
        observations = [replies.DIFFERENCES.get(line, line) for line in scenarios]
        lines = [*replies.EXPORTS, *observations, end]
        log = "\n".join(lines)
        self.assertEqual(replies.check(log, summary, cases, True), (39, 0))
        for index in range(len(lines)):
            with self.assertRaises(ValueError):
                replies.check("\n".join(lines[:index] + lines[index+1:]), summary, cases, True)
        for before, after in [
                ("same cancelled 231 l", "same cancelled 23 l"),
                ("lost cancelled 21 l", "lost cancelled 2 l"),
                ("countRebind stale live - -", "countRebind same live - -"),
                ("countControl same live 1 l", "countControl same live - -"),
                ("textKit countReturn lost history -", "textKit countReturn lost history q"),
                ("textKit checkMove lost history -", "textKit checkMove lost other -"),
                ("latest 10 left left", "latest 10 right left"),
                ("failed 10 missing left", "failed 10 missing missing"),
                ("snapshots 01 right left", "snapshots 01 left right"),
                ("binding s declined", "binding s dispatched"),
                *[(actual, expected) for expected, actual in replies.DIFFERENCES.items()]]:
            self.assertIn(before, log)
            with self.assertRaises(ValueError):
                replies.check(log.replace(before, after), summary, cases, True)
        for nodes in [[], cases + cases, [dict(cases[0], result="Skipped")],
                      [dict(cases[0], children=[{"nodeType": "Failure Message"}])]]:
            with self.assertRaises(ValueError):
                replies.check(log, summary, nodes, True)
        for contents, search in [(older, True), (log, False), (log + "\n" + lines[0], True)]:
            with self.assertRaises(ValueError):
                replies.check(contents, summary, cases, search)
        with self.assertRaises(ValueError):
            replies.check(log, dict(summary, skippedTests=1), cases, True)

    def test_split_routes_pin_both_consumer_versions(self):
        import check_routes as routes
        self.assertEqual(routes.REVISIONS, {
            "ce34581": "ce3458193d2973bae1d9171f036e5d45c276e1c0",
            "6390a96": "6390a96bfc930d593fa583817c58a3b033182d79",
        })
        for commit in routes.REVISIONS.values():
            with tempfile.TemporaryDirectory() as folder, patch(
                    "check_shortcuts.export", side_effect=RuntimeError("stop at export")) as export:
                work = Path(folder)
                with self.assertRaisesRegex(RuntimeError, "stop at export"):
                    routes.prepare(work, work, moon=commit)
                export.assert_called_once_with(work, commit, work / "consumer")

    def test_split_routes_require_both_receipts_and_each_complete_control(self):
        import check_routes as routes
        summary = dict(result="Passed", passedTests=1, totalTestCount=1, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        cases = [dict(nodeType="Test Case", nodeIdentifier="SplitRoutes/destinations()", result="Passed")]
        lines = [*routes.EXPECTED, "** TEST SUCCEEDED **"]
        log = "\n".join(lines)
        self.assertEqual(routes.check(log, summary, cases), 0)
        for index in range(len(lines)):
            with self.assertRaises(ValueError):
                routes.check("\n".join(lines[:index] + lines[index+1:]), summary, cases)
        for before, after in [("L=bend", "L=end"), ("R=ac", "R=abc"), ("Ra stopped", "RaLb stopped"),
                              ("handled offers=1", "declined offers=1"), ("handled offers=1", "handled offers=2"),
                              ("R>R RaLbRc", "R>L RaLbRc"),
                              ("reveals=1 other", "reveals=1 original")]:
            with self.assertRaises(ValueError):
                routes.check(log.replace(before, after), summary, cases)
        for nodes in [[], cases + cases, [dict(cases[0], result="Skipped")]]:
            with self.assertRaises(ValueError):
                routes.check(log, summary, nodes)

    def test_shortcut_study_requires_the_exact_failures_and_all_other_cases(self):
        import check_shortcuts as routes
        self.assertEqual(sorted(routes.METHODS["hostedActivityRequest(_:)"]),
                         ['"Clear Events"', '"Done"', '"Pause Recording"', '"Resume Recording"'])
        cases = []
        summary = dict(result="Passed", passedTests=19, totalTestCount=19, failedTests=0,
                       skippedTests=0, expectedFailures=0, runtimeWarnings=[])
        for name, arguments in routes.METHODS.items():
            children = [dict(nodeType="Arguments", name=a, result="Passed") for a in arguments]
            cases.append(dict(nodeType="Test Case", nodeIdentifier=routes.SUITE + "/" + name,
                              result="Passed", children=children))
        check = routes.check_results
        check(False, 0, summary, cases)
        summary.update(result="Failed", passedTests=16, failedTests=3)
        failure = dict(nodeType="Failure Message", name=routes.MISSING + "\nprivate details")
        failed = [case for case in cases if case["nodeIdentifier"] in routes.FAILURES]
        for case in failed:
            case.update(result="Failed", children=[failure])
        check(True, 65, summary, cases)
        for code, change, nodes in [(0, {}, cases), (65, {"skippedTests": 1}, cases),
                                    (65, {}, cases[:-1]), (65, {}, cases[:-1] + cases[:1]),
                                    (65, {"testFailures": []}, cases)]:
            with self.assertRaises(ValueError):
                check(True, code, dict(summary, **change), nodes)
        with self.assertRaises(ValueError):
            check(False, 65, summary, cases)
        argument = next(c for c in cases if c["children"] and c["children"][0]["nodeType"] == "Arguments")
        last = argument["children"].pop()
        with self.assertRaises(ValueError):
            check(True, 65, summary, cases)
        argument["children"].append(last)
        failure["name"] = "An unrelated error"
        with self.assertRaises(ValueError):
            check(True, 65, summary, cases)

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
