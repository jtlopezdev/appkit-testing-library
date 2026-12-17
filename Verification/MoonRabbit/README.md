# Moon Rabbit component and application study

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

The study ran on arm64 macOS 27.3 (26C62), Xcode 27.3 (27C47) and Swift 6.4.4. Each driver completed one test with no failures or skips. The visible driver reported zero runtime warnings. Xcode flagged one priority inversion at `abortEditing()` during hidden field-editor teardown. The stack included pending text checking and first-responder resignation. This does not establish a cause.

The [earlier full study](8ef839a.json) and the one at `1e5c6eb` produced the same 18 observation rows. The hidden runs at [`5d43b75`](5d43b75.json) and [`ed047db`](ed047db.json) each reproduced all eight component rows. Neither included a new visible run. The latter exercises the revised layout checks after accessibility callbacks and recorded one priority inversion. Earlier development runs at `8487ccb`, `f712358` and `6c332b1` also returned the same 18 rows.

As a separate consumer check, the three existing Moon Rabbit tests that import AppKitTesting passed with the package at 0.1.0, 0.2.0, `8ef839a`, `4b619fc`, `5d43b75` and `1e5c6eb`. Each run used an unmodified export of the app and tests with only the package reference changed. The tests covered Find replacement, three picker widths and five badge themes including icon pixels. All six runs reported a priority inversion in the Find test.

At `1e5c6eb`, the picker, Find and diagnostic examples in the [cookbook](../../Migration.md) passed as two additional tests in the Moon Rabbit Xcode project. Xcode reported one priority inversion in Find. The two examples also passed in a SwiftPM test target linked to the app’s debug build at `4b619fc`. The library sources at the two revisions are identical.

After review, we repeated all three original tests and both cookbook tests against `ed047db`. The original tests and the cookbook tests each completed without skips or failures. Each run recorded one priority inversion in Find.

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
