# Moon Rabbit component and application study

For the separate 0.4.0 migration, see [detections by test, controls and inconclusive attempts](Followup.md).

This opt-in study uses [Moon Rabbit at ed29896](https://github.com/jtlopezdev/moon-rabbit/tree/ed298969d024472bd5d96c7489b1a10971e6b637) and its SwiftTerm pin `d764453`. It exports both Git trees into a new ignored directory, points the consumer project at this package and installs [independent probes](study.py) in its test targets. No upstream checkout, reference recording or general pasteboard is edited. The visible fixture uses a private Find pasteboard.

| Temporary change | [Hidden component](Hidden.swift) | [Visible application](Visible.swift) |
| --- | --- | --- |
| Remove the Find label | Search field accessible name | Named search field after ⌘F |
| Repeat the announcement request | Ordered recorder messages | Instrumented pre-post count in the app |
| Collapse selection during feedback | Selected text and replacement | ⌘A, Return, replacement text |
| Constrain Result Ready to 24 points | Fit and intrinsic width at 280, 296 and 336 points | AX frame versus independently sized string plus screenshot for review |
| Ignore a badge update | Result Ready → Needs Input on a real badge | Needs Input image on a background tab |
| Remove ⌘F | Outside scope | Find appears in a split window |
| Restore the other terminal on Escape | Outside scope | Next line arrives in the original right pane |

The Find component uses a simulated key-window predicate. The visible fixture records only a fixed marker for each “No matches” request. Neither driver verifies speech. To exercise the update path on demand the visible fixture constructs a Result Ready badge before applying the requested content. The badge check covers the exposed label. Keep the upstream icon checks. The focus defect changes SwiftTerm’s dismissal route. Neither the menu nor dismissal executes in the hidden driver.

## Measured result

In [the study at `1e5c6eb`](1e5c6eb.json), both paths caught five defects. XCUITest alone caught two. The component tests caught no additional defects. XCUITest caught all seven. The healthy picker screenshot showed the full “Result Ready” text. The 24-point variant showed only an ellipsis. See [the per-defect results](../../Releases/Development-0.3.0.md).

| Workflow | Both | Visible only | Hidden only | Neither |
| --- | ---: | ---: | ---: | ---: |
| Find, including shortcut and dismissal | 3 | 2 | 0 | 0 |
| Picker | 1 | 0 | 0 | 0 |
| Badge | 1 | 0 | 0 | 0 |

The study ran on arm64 macOS 27.3 (26C62), Xcode 27.3 (27C47) and Swift 6.4.4. Each driver completed one test with no failures or skips. The visible driver reported zero runtime warnings. Xcode flagged one priority inversion at `abortEditing()` during hidden field-editor teardown. The stack included pending text checking and first-responder resignation. This does not establish a cause.

The [earlier full study](8ef839a.json) and the one at `1e5c6eb` produced the same 18 observation rows. The hidden runs at [`5d43b75`](5d43b75.json) and [`ed047db`](ed047db.json) each reproduced all eight component rows. Neither included a new visible run. The latter exercises the revised layout checks after accessibility callbacks and recorded one priority inversion. Earlier development runs at `8487ccb`, `f712358` and `6c332b1` also returned the same 18 rows.

As a separate consumer check, the three existing Moon Rabbit tests that import AppKitTesting passed with the package at 0.1.0, 0.2.0, `8ef839a`, `4b619fc`, `5d43b75` and `1e5c6eb`. Each run used an unmodified export of the app and tests with only the package reference changed. The tests covered Find replacement, three picker widths and five badge themes including icon pixels. All six runs reported a priority inversion in the Find test.

At `1e5c6eb`, the picker, Find and diagnostic examples in the [cookbook](../../Migration.md) passed as two additional tests in the Moon Rabbit Xcode project. Xcode reported one priority inversion in Find. The two examples also passed in a SwiftPM test target linked to the app’s debug build at `4b619fc`. The library sources at the two revisions are identical.

After review, we repeated all three original tests and both cookbook tests against `ed047db`. The original tests and the cookbook tests each completed without skips or failures. Each run recorded one priority inversion in Find.

## Comparing two generations of component tests

A separate, hidden-only check used the published [0.3.0 source at `b76bf3c`](https://github.com/jtlopezdev/appkit-testing-library/tree/b76bf3c805af9829415c62b063ce4062f0f9ff37) for **both** sets of tests. [Earlier tests at `a742d45`](https://github.com/jtlopezdev/moon-rabbit/tree/a742d450f007f6c779cc9742d4cf3f197e8389ba/Tests) already used AppKitTesting. [Converted tests at `c6e126d`](https://github.com/jtlopezdev/moon-rabbit/tree/c6e126d2bb9e1882566f7e7d26ea17a366a7e8c2/Tests) added the layout observations, recorder, short queries and a second badge transition. This comparison measures changes in assertions. It cannot establish that component tests can replace a visible journey.

| Single change | Earlier | Converted |
| --- | --- | --- |
| Change the accessible Find name | Caught | Caught |
| Repeat the request to the intended window | Caught | Caught |
| Collapse selection during feedback | Caught | Caught |
| Limit Result Ready to 24 points | Caught | Caught |
| Leave the old badge image and label on update | Caught | Caught |
| Redirect the only request to another window | Missed | Caught |
| Send an extra request to another window | Caught | Caught |

The earlier callback collected every message without checking its destination. The converted callback checked the window identity itself. In the last case, the intended window's filtered messages alone remained correct. With the new recorder, check both the [total and the messages](../../Migration.md#split-a-find-journey).

In a separate check with this checkout, we passed `recorder.record` directly to the Find component and removed the test's manual window check. Sending an extra request to the second window left `messages(in: host)` equal to `["No matches"]`. Only the `requestCount == 1` assertion in that test failed. All seven tests passed after restoring the app.

To repeat this hidden comparison, use a trusted checkout containing both Moon Rabbit commits and the [prepared dependencies](#reproduce). The library checkout needs the 0.3.0 commit in local Git history. Run from the library root.

```sh
python3 -B Verification/MoonRabbit/compare_tests.py /path/to/moon-rabbit
```

The [checker](compare_tests.py) exports the release, Moon Rabbit at `c6e126d` and its SwiftTerm pin `ba1640d` into a disposable directory. It copies only the three component tests and their helpers from each commit into serialized main-actor suites. Each run uses the app's test host with parallel testing off. It checks the initial and restored controls and the exact failed expressions for each change, including repeated checks during feedback. All three picker widths and five named badge themes must finish. When Xcode lists failures in the summary, their test identifiers must match the test tree. Missing, extra or unrelated failures invalidate the comparison.

Only a complete comparison writes `comparison.json`. New reports include `effectiveness` with distinct defect counts per suite and method and the detecting methods for each defect. Each scored change must trigger its expected assertions. An interrupted or invalid comparison leaves `inconclusive.json` with completed checks and no score. Xcode’s failure text and private fixture details stay in the ignored build directory. The checker uses the recorded test names and Swift Testing issue format. Inspect any mismatch locally before attributing a change to AppKit.

In the [first comparison](b76bf3c-tests.json) and a [complete repeat](b76bf3c-tests-repeat.json) on the same arm64 Mac with macOS 27.3 (26C62), Xcode 27.3 (27C47) and Swift 6.4.4, all nine runs per comparison completed six tests without skips. The initial and restored runs passed. Each mutation failed only the tests listed above. The checker confirmed the exact failed expressions in all 18 result bundles. Xcode reported one thread-priority warning per run. Only the completion times differed between the two reports. These hidden checks are separate from the paired results and the pinned study script below.

An intervening attempt passed the healthy control, then Xcode’s test service timed out during setup for the changed Find name. We stopped the stalled run before it executed that case. It produced no comparison report and is excluded from the counts.

As a separate check on the same Mac, we rebuilt Moon Rabbit’s debug library for each of the nine states and linked the component tests to it in SwiftPM. We ran the six tests with 0.3.0 and 11 with this checkout, including the direct recorder test and four cookbook cases. Both groups passed before and after the seven changes. For the six common tests, all failed expressions matched the Xcode results at every argument. With the direct recorder, redirecting the only request failed the host message check, an extra destination failed only the total, and duplicating the request to the intended window failed both. SwiftPM exercised the controls outside Xcode’s application test host.

### Checking the updated cookbook

On the same Mac we added four tests from the [cookbook](../../Migration.md) to the two suites and the direct recorder check. All 11 tests passed with healthy code and after restoration. Each run reported one thread-priority warning. The detached pane kept its 110 × 150 frame. Hosting it at the same size yielded 124 × 150 and requesting 260 × 50 yielded 260 × 52.

With the 24-point constraint, all three picker tests failed. At each cookbook width the status had 28 × 16 points available, an intrinsic size of 81 × 16 and an estimated requirement of about 84.82 × 16. The label exceeded its available space without ancestor clipping. The measurement left the presence of an ellipsis unknown. With the extra destination instead, the four Find tests failed. Both recorder-only checks caught it by total count.

## Reproduce

Use a clean committed library checkout and a trusted local Moon Rabbit checkout with its prepared SwiftTerm Git repository in `.build/Dependencies/SwiftTerm` and Xcode dependencies in `.build/SourcePackages`. The script copies the package cache and builds the actual Moon Rabbit Xcode project. It runs only the added test. Use a Mac with Xcode and a windowing session.

```sh
python3 -B Verification/MoonRabbit/study.py /path/to/moon-rabbit
```

Only with permission for an exclusive, unlocked desktop, run the following instead. It launches the accessibility fixture, types into its controlled shell and uses XCUITest.

```sh
python3 -B Verification/MoonRabbit/study.py /path/to/moon-rabbit --visible
```

Each run prints its private directory. Review both build logs and the two Status attachments in `MoonRabbitAccessibility.xcresult`. Keep inputs, logs, bundles and screenshots out of Git. The checker requires ordered output, exact healthy controls, the specified single change per mutation, and an unchanged toolchain and revision. It checks each Xcode result for one completed test with no failures or skips. The report records runtime warning counts separately for each driver. A missing list produces `null`. It writes `study.json` only after validation. A mismatch stops the study and leaves the original output intact. Run `python3 -B Verification/MoonRabbit/test_study.py` to challenge that checker.

Hidden bit order is name, request count, selection, picker, badge. Visible Find bit order is shortcut, name, request count, replacement, focus restoration. A dash denotes a step unreachable after a missing shortcut. Each other visible probe has one bit. A one means the healthy assertion held. The two application-only changes pass the isolated suite by construction. Never treat them as extra shared cases. See the [release evidence](../../Releases/README.md) for measured results.
