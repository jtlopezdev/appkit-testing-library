<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Notebook application checks

Notebook is a small standalone Mac app with a real menu, a document window and an editing sheet. Its window embeds the [Tags example](../../Examples/Tags/Sources/Tags/TagEditor.swift) directly. Adding a tag changes the example's temporary feedback. The **card** has a separately saved title, owner and revision. The app and its XCUITest target have no third-party dependencies and do not import AppKitTesting.

Use these journeys to check what happens beyond the hidden host. They run independently of the paired observations. They do not establish behavior in a third-party app.

## Build offline

From the repository root on macOS 15 or newer with full Xcode selected, run the following command. It only builds the demo. It needs no package downloads.

```sh
./Verification/Integration/build.sh
```

To try it by hand, open `.build/NotebookDemo/Build/Products/Debug/Notebook.app` in Finder. In a terminal on your own desktop you can also run the following command.

```sh
open .build/NotebookDemo/Build/Products/Debug/Notebook.app
```

Use synthetic names. A manual Save writes `~/Library/Application Support/local.appkittesting.notebook/card.json`. An existing file supplies the initial values and revision. The steps below assume a first launch. On later runs use the existing values as your baseline and expect the revision to increase by exactly one per save. The automated tests use separate temporary files.

## Walk through the application

1. On first launch, look for **Notebook**, **atlas**, **kim**, **Draft** and a red rectangle. The tag area reads **No tags yet**. Check that text and controls are visible at the display scale you use.
2. Open **Card → Edit details** from the menu. The sheet shows **Title** with `atlas` and **Owner** with `kim`, plus **Save** and **Cancel**. Press Command-A and type `pearl`. Only Title should change. Press Escape. Both original values and the red Draft state should remain.
3. For a keyboard-only pass, start from the main window. Press Command-E to open the sheet. In Title, press Command-A, Delete and Return. The sheet should stay open with **Enter a title**. Type `orbit` without clicking. It should land in Title.
4. Press Tab, Command-A and type `lee`. Only Owner should change. Press Shift-Tab, Command-A and type `delta`. Title should now read `delta` and Owner should still read `lee`. With keyboard navigation of all controls enabled, also check forward order **Title → Owner → Save → Cancel → Title** and reverse order. With text fields only enabled, expect Tab to skip the buttons.
5. Press Return once to save. The sheet should close and the window should read **delta**, **lee**, **Saved 1** with a green rectangle. Press Command-E, replace Title with `discard` and press Escape. Check that the dashboard and revision are unchanged.
6. Press Command-Q, reopen the same app and check **delta**, **lee**, **Saved 1** and the green rectangle again. A current display alone can hide an incorrect disk write.
7. In the main window leave **Tag** empty and click **Add tag**. Expect **Enter a tag**. Type `swift` without clicking again, then press Return. Expect **Added swift** and a cleared Tag field. This feedback is local to the example and resets on launch.

### VoiceOver

Use your normal VoiceOver settings. With Quick Nav off for editing, check the menu command, sheet announcement, field names, values and button names. With the default VoiceOver modifier, use Control-Option-Right Arrow to explore and Control-Option-Space to activate a button. Confirm that the main window stays outside the modal editing sequence. Track whether focus returns to a useful place after Cancel and Save. Verify **Tag**, **Add tag**, **Enter a tag** and **Added swift** separately.

Check whether **Enter a title** and the change from **Draft** to **Saved 1** are announced when they happen, then check whether they can be found by navigating. Record these as separate outcomes. The text should convey saved state without relying on red or green. Report missing announcements, unlabeled controls, duplicate announcements or focus escaping the sheet even if the visual steps pass. Exact spoken order can depend on verbosity and language.

Compare Return in **Title** with Return and Space on the focused **Save** button. Check the new revision and listen for the confirmation on each save. VoiceOver can omit a requested announcement during a focus change. Reopen the sheet immediately after saving and check for a delayed confirmation from the previous edit.

### Text composition

With the US input source, replace Title with `caf`, press Option-E, then E. Confirm **café** appears in Title, Owner is unchanged and the sheet stays open. Save and verify after relaunch. With an installed input method that offers conversion, also try composing a phrase, for example `にほん` → `日本` with Japanese input. Inspect marked text and the candidate window. Confirming a candidate should commit text once and leave the sheet open. Use a separate Return to save. Try cancelling composition in a new edit. Once the candidate window and marked text have cleared, Escape should discard the sheet.

For each manual check, record the macOS and Xcode builds, processor, keyboard layout, input source, keyboard navigation settings, VoiceOver settings if used, the first unexpected step and the observed result. Mark unavailable input methods or untested assistive technology as unverified. Keep recordings and machine identifiers private.

## Hosted foreground run

**This command controls the keyboard and pointer.** Use only on an authorized, exclusive, unlocked Apple Silicon test Mac with XCUITest ready, English (US) and a US keyboard. Run from the repository root.

```sh
./Verification/Integration/run.sh --visible
```

The script checks Xcode's completion counts, the ordered checkpoints and exactly one pass per case. A complete run prints `INTEGRATION VERIFIED 5/5` with nine launches including four reopens. The negative cases pass only when their injected faults are observed.

| Case | Signal required |
| --- | --- |
| `keyboard` | Command-E, empty-title validation, typing, Tab, Shift-Tab, Return, Escape, independent JSON read and relaunch. No pointer input. |
| `menu` | Add tag validation and Return, then a real menu click to open the sheet and the same save and reopen checks. |
| `wrongFocus` | The first edit changes Owner instead of Title. Escape leaves the original bytes intact. |
| `staleWrite` | The window shows owner `lee` but the disk and fresh process both return `kim`. |
| `stalePaint` | Saved text and disk are correct but the sampled indicator stays red until relaunch. |

The launch script creates a private card for each case and removes its own files on exit. Use the script to run these tests. The UI test process has read-only access to the cards. Only Notebook saves the edits. Title and Owner have explicit accessibility labels. The native push buttons expose titles. On each of the three tested systems, Add tag, Save and Cancel each matched once by title and zero times by explicit label. A title lookup cannot establish what VoiceOver speaks.

Each test starts with a private, synthetic card. The test reads the file independently of the app's decoder. A 5 × 5 patch inside the indicator checks the rendered color. It cannot establish the entire window's layout or contrast. The printed records contain synthetic values. Xcode may retain screenshots and logs in the ignored `.build/integration` directory. Keep these results private. Automated completion does not verify speech, input-method composition or any of the hands-on checks above.

## Recorded results

At `9cfcc30`, all five journeys passed on [macOS 15.8.3](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49665022855/job/152973646657) and [26.7.3](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49665033831/job/152973681831) with Xcode 26.3, and on [27.0.1](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49663789178/job/152969259519) with Xcode 27.2. Each Apple Silicon job recorded the same 41 ordered checkpoints across nine launches, including four relaunches. The Xcode 27.2 summary reported one runtime warning. Both 26.3 summaries omitted the count.
