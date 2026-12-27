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

## Check the detached root

In a separate quiet check on macOS 27.3.1 with Xcode 27.3, we exported [Moon Rabbit at `ce34581`](https://github.com/jtlopezdev/moon-rabbit/tree/ce3458193d2973bae1d9171f036e5d45c276e1c0) with its pinned SwiftTerm. We substituted the local package for its 0.8.0 dependency and ran only `TerminalHostedAccessibilityTests` in the hidden Debug agent. The production menu is built fresh in `Tests/TerminalHostedCommands.swift`. Pass `in: root` to the prepared window's `verify` call there to exercise the root handler too.

| Temporary change in the exported copy | Offer to item's menu | Offer to detached root |
| --- | --- | --- |
| Original production handlers | 19 passed | 19 passed |
| Root returns true for Command-F without opening Find | 19 passed | 3 Find failures, 16 passed |
| Restore the original root | | 19 passed |

The failures were the missing Find field in split-pane dismissal, Return to Live and narrow split feedback. To reproduce the fault, intercept only unshifted Command-F at the start of `TerminalMainMenu.performKeyEquivalent`. Use the same faulty root for each input. The [library regressions](../../Tests/AppKitTestingTests/MenuDispatchTests.swift) also exercise wrong and repeated item dispatch and immediate reuse of a sibling submenu. The check leaves the application menu uninstalled. Keep a foreground journey for key-window choice, installed menus and the destination of the first keystroke after dismissal. These results are separate from the paired study below.

To repeat the five quiet runs, use a trusted local checkout with the [prepared dependencies](#reproduce), Moon Rabbit commit `ce34581` and SwiftTerm commit `2766371`. Run from the library root.

```sh
python3 -B Verification/MoonRabbit/check_shortcuts.py /path/to/moon-rabbit
```

The [checker](check_shortcuts.py) uses a fresh ignored export and your local package. It checks Xcode completion, all 19 method names and their parameter cases, and the three specific missing-field failures. A skipped test or another failure invalidates the comparison. Xcode runs only the hidden hosted suite. Keep its logs, copied dependencies and result bundles private.

## Check the next destination

This independent study defaults to the same `ce34581` export and hidden Debug agent as the detached root check. A second pin, [`6390a96`](https://github.com/jtlopezdev/moon-rabbit/tree/6390a96bfc930d593fa583817c58a3b033182d79), changes the window and terminal input code. Run from the library root with the same trusted checkout and package cache. The second command requires that revision in local Git history.

```sh
python3 -B Verification/MoonRabbit/check_routes.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_routes.py /path/to/moon-rabbit --revision 6390a96
```

The [driver](SplitRoutes.swift) creates 16 fresh fixtures. Each change affects one route in the exported copy. The [checker](check_routes.py) requires one completed Swift Testing method in Xcode and all 16 ordered observations, including the controls before and after the changes. A missing observation, skip, extra callback or unexpected receipt fails the study. The package and toolchain must stay fixed.

On arm64 macOS 27.3.1 (26C91) with Xcode 27.3 (27C47), both revisions gave the following results. Count the four injected defects once. This study collected no new XCUITest evidence.

| Change | Observation that could miss the defect | Observation that caught it |
| --- | --- | --- |
| Window swallows Command-F | Offering Command-F to the detached root opened Find normally. | `right.element.performFocusedWindowKeyEquivalent(command: "f")` returned true. The window saw one offer, the right pane kept focus and Find stayed closed. |
| Escape returns to the other terminal | Find disappeared normally. | Host typing sent `abc` to the left shell. Typing through the original right handle stopped before the first byte. |
| Focus moves left after `a` and back right after `b` | Both focus checks around host typing reported right. | Right received `ac`. The left receipt was `bend` instead of `end`. Element typing stopped after `a`, before sending anything left. |
| Resolve the selected pane by title | Both native and accessible selection moved from row 0 to 1 after reordering identical rows. The panel closed. | The single reveal callback named the other pane's ID. |

The terminal test uses the production Find menu and Escape path. Each pane runs a controlled child with echo disabled. The child prints a receipt for each line and never executes its contents. An observer records which session received each input before forwarding it once. After uninterrupted typing the test sends Return, waits for a receipt, switches through the production menu and submits `end` in the other pane. This second reply exposes a stray byte even when the child was still waiting for a newline. Both controls returned `abc` on the right and `end` on the left. A stopped edit ends the fixture immediately.

The picker uses a local recorder in place of bringing a window forward. The window and menu offers use separate fixtures. This demonstrates where a quiet check can detect a defect. Keep a foreground test for the installed menu, actual window choice, presentation and keyboard delivery. These counts do not change the earlier seven-defect comparison below.

## Transfer the Find editor during validation

Run the [boundary study](check_boundaries.py) from the library root with [prepared dependencies](#reproduce) and a local copy of revision `6e3bd24`. The [driver](BoundaryStudy.swift) uses the production Find field, detached menu and terminal in a disposable export.

```sh
python3 -B Verification/MoonRabbit/check_boundaries.py /path/to/moon-rabbit
```

A borrowed window can run a callback while the host checks whether it is key. Count the reads in a successful control. For each position, start a new hidden window and move focus once during that read. The getter returns AppKit’s own answer. The normal second field uses a different editor from Find. A separate fixture configures its cell to borrow Find’s editor. Require the actual editor identities in both cases.

| Operation | Separate editors | Shared editor |
| --- | ---: | ---: |
| Type one letter into Find | 21 | 21 |
| Offer Command-A to the window | 18 | 18 |
| Request Select All on the field | 40 | 40 |
| Use the detached Select All binding | 58 | 58 |

On arm64 macOS 27.3.1 (26C91) with Xcode 27.3 (27C47), all 274 transfers fired. Each operation reported a failure and the second field kept its text and, for selection, its distinct range. An earlier valid event can already have reached Find. Every window offer that occurred saw the original client. Read counts describe this run and are recalculated on each build.

The same hosted method checks both window answers with a count of one, a sampled focus departure and return, a sampled session replacement and restoration, temporary Find menu target and selector substitutions, and a terminal layer dirtied just before a no-op. The restored menu must open Find. An initially clean layer must stay clean in the control, and the dirty case must fail before the action starts. Require all 17 ordered observations and eight nonempty transfer sweeps. Each injection reports the read it actually reached. The checker requires every position through the control count exactly once, in order. These checks do not cover changes between samples, installed menu routing or the displayed frame.

## Delay Find results and export destinations

Use a trusted checkout with the [prepared dependencies](#reproduce) and SwiftTerm `2766371`. The [checker](check_replies.py) builds the hidden Debug test host from a local Git archive in a fresh ignored directory. It runs one named Swift Testing method, checks Xcode's result tree and requires the exact sequence of observations. Private logs and build data stay in that directory. It uses only controlled child shells and temporary files.

The shortcut, route, boundary and reply checkers share a launch lock under this package's `.build`. The lock serializes Xcode test commands within this checkout. A Moon Rabbit build in a different worktree can use the same Debug bundle identifier. The publication and processing checkers additionally assign a separate host identifier per export. All modes of one experiment keep that identifier. A failed launch or missing observation still fails the study. Do not count a partial run or combine its output with another run.

```sh
python3 -B Verification/MoonRabbit/check_replies.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_replies.py /path/to/moon-rabbit --revision 6390a96
python3 -B Verification/MoonRabbit/check_replies.py /path/to/moon-rabbit --revision ce34581
```

The default is [`6e3bd24`](https://github.com/jtlopezdev/moon-rabbit/tree/6e3bd241a773b6688e7288de8726ea35fff1f943). It and `6390a96` include the asynchronous Find worker. The older `ce34581` has synchronous Find and runs only the eight menu and export cases. Each newer revision runs those eight plus 24 Find and seven TextKit cases. Use the results below as component evidence on arm64 macOS 27.3.1 (26C91) with Xcode 27.3 (27C47). No new visible recording was collected.

### Save the requested document

The [export test](ReplyStudy.swift) offers Shift-Command-S to the detached production menu. In two fresh fixtures the original lowercase `s` with an explicit Shift mask declined the event with both `s` and `S` for its characters. Both used `S` for characters ignoring modifiers. No request arrived. Keep the installed menu and shortcut in a visible test.

Six separate fixtures set just the item's key equivalent to uppercase `S` before the offer. The export permits an injected destination chooser on the hidden window with no sheet attached. It suppresses presentation of write errors and checks the failure count. This bypasses normal sheet eligibility. It does not exercise a save panel, recovery UI or permissions.

Request a snapshot of the right pane, switch to the left pane, request its snapshot and append a later line. Return both destinations in capture order or reverse order. Wait for both write callbacks. Compare the files byte for byte in **request** order. Build the expected UTF-8 independently from the controlled child's two unwrapped lines, `latest line` and `fixture received right` or `fixture received left`, and the number of rows at each request. Include every blank row and the final line feed. A file containing only the right receipt fails this check.

| Export behavior | First file | Second file |
| --- | --- | --- |
| Original snapshot capture, either order | right | left |
| Inject a shared latest snapshot, either order | left | left |
| Restore per-request capture, reverse order | right | left |

The files excluded the later line. Focus stayed in the left pane even when the first file contained the wrong snapshot.

The last fixture delivers the second destination first, then returns a path under an absent temporary subdirectory for the first request. It clears the chooser before the writes finish. Require one recorded failure, no file at the failed destination, and the left receipt in the surviving file. The checker removes both UI fallbacks in the exported source before Xcode runs. This keeps a late write failure from opening a recovery alert during teardown.

### Separate key matching from Export

The [key study](ExportKeyStudy.swift) uses one fresh split per offer. It builds the production menu without installing it. The [checker](check_export_keys.py) compares the event with two signatures from all 12 saved pairs. Run `make compatibility` for the complete source and evidence check.

```sh
python3 -B Verification/MoonRabbit/check_export_keys.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_export_keys.py /path/to/moon-rabbit --revision 6390a96
python3 -B Verification/MoonRabbit/check_export_keys.py /path/to/moon-rabbit --revision ce34581
```

The recorded US Command-S and Shift-Command-S signatures are `1/16/115/115` and `1/18/115/83`. The numbers are key code, device-independent modifier bits shifted right 16, and the first UTF-16 units of `characters` and `charactersIgnoringModifiers`. These came from **buttons in the reference form**. They establish the event fields to test here. Routing through Moon Rabbit's installed menu still needs a visible test.

| Export item on a detached menu | Command-S | Shift-Command-S | Shift-Command-S with uppercase characters |
| --- | --- | --- | --- |
| Original lowercase `s` and explicit Shift | Export | Refused | Refused |
| Uppercase `S` and explicit Shift | Refused | Export | Export |
| Uppercase `S` and Command alone | Refused | Export | Export |
| Fresh original | Export | Refused | Refused |

Here **Export** requires a true answer, exactly one will/did pair on the File menu for the expected item, spelling, modifiers, selector and target, and exactly one request to the private chooser. Decline the destination with `nil`. A refusal requires a false answer, no dispatch and no request. Check focus and session as well. The original two refusals remain required by the separate reply study.

The study calls `performKeyEquivalent(with:)` directly on the detached root or File menu to examine wrong bindings. It never posts an event. The uppercase-characters event and two additional variations are synthetic controls. Starting from Command-S, change only the Shift bit or only the case in `charactersIgnoringModifiers`. These last two events are deliberately inconsistent and unsuitable as substitutes for real input. Across both routes, changing just the bit left dispatch unchanged. Changing just the case reversed the match. This accounts for 40 offers across four spellings, two routes and five events.

Four more offers use normal sheet eligibility on an invisible window with no chooser. The original plain combination and uppercase shifted combination returned **true without dispatch or a request**. Both other combinations returned false. A true answer alone cannot prove the shortcut worked. Keep the actual save panel, permissions and installed application routing in a visible test.

The last six cases add a local Save Sample item bound to Command-S after Export. A counter records entry into Moon Rabbit's root. The save action only increments a counter. This deliberately creates a collision that the production menu alone does not contain.

| Case | Root offers | Saves | Export requests |
| --- | ---: | ---: | ---: |
| Plain Command-S offered directly with the original Export spelling | 1 | 0 | 1 |
| Verify the same Save Sample binding with `PreparedWindow` | 0 | 0 | 0 |
| Uppercase Export spelling, verify Save Sample | 1 | 1 | 0 |
| Uppercase Export spelling, verify Shift-Command-S | 1 | 0 | 1 |
| Supply an uppercase shortcut without Shift | 0 | 0 | 0 |
| Restore the collision and verify Save Sample | 0 | 0 | 0 |

The verifier must reject both collisions as `invalidBinding` and the malformed shortcut as `invalidEvent`. This brings the total to 50 cases, each with a fresh fixture. The verifier checks the original item's literal key and mask at both notifications and after observing the effect. An error after dispatch cannot undo an action.

### Check the result after suspension

The [Find test](FindReplies.swift) enters `l` through the native editor. It supplies a large cell count to select the worker path for just the first query and keeps the actual document and search calculation. A test hook suspends the task after the calculation, before the worker consumes its result. A checked continuation resumes the original task even on teardown. The driver waits for retirement independently of the selection. Replacement background jobs normally serialize. A small synchronous query can finish first.

Assign each search a number before suspension. Record entry to the source callback, the returned decision (`apply`, `retry`, `busy` or `nil`) and the retry flag separately. Around Find's result application, observe the native selection setter after it calls through to AppKit. Record the originating request, resulting UTF-16 range and live session identity for each installation. In `latest line`, the first `l` is at offset 0 and `li` starts at 7. Check the final range and text too. The window's responder callback samples a focus watch. The table shows the request numbers that reached commit, starting at 1.

| While the first result waits | Original guards | Temporary fault |
| --- | --- | --- |
| Extend `l` to `li` | 2 | Ignoring cancellation still gives 2 |
| Extend to `li`, delete back to `l` | 2, 3 | Ignoring cancellation gives 2, 3, 1 |
| Dismiss with Escape | None | Ignoring cancellation still gives none |
| Dismiss and reopen in the same editor | 2 | Ignoring cancellation gives 2, 1 |
| Replace the session behind the same field | None | Omitting the session comparison gives 1 |

With cancellation bypassed, request 1 received `apply` and installed range `{0, 1}` once in each of two separate fixtures. In each case a newer request had already installed that exact range. A final selection assertion alone would pass. The [directory comparison](../../Tests/VerificationTests/DirectoryTests.swift) has a related counterexample where stable rows, focus and preview still open a different contact.

### Challenge the reply checker

Run the [fault study](check_reply_faults.py) on the same local checkout. Its default is `6e3bd24`. The other supported asynchronous worker revision is `6390a96`.

```sh
python3 -B Verification/MoonRabbit/check_reply_faults.py /path/to/moon-rabbit
```

Each trial must finish the same hosted method and produce all 39 ordered observations. The unmodified and restored controls must pass. The four changes run separately. Each must produce its precise predicted differences and fail the ordinary reply checker. A skipped case, a build failure, an incomplete run or an unrelated difference invalidates the study.

| Temporary change | Observations that must change |
| --- | ---: |
| Enter the cancelled request's callback but return `nil` | 2 |
| Return `apply` but omit the cancelled request's selection setter | 2 |
| Select the other `l` at offset 7 while keeping the same selected text | 11 |
| Keep only the synthetic receipt in each successful file | 6 |

These counts refer to affected scenarios. Some write two files. The failed-destination scenario must still leave its first path absent.

### Challenge a second identity check

The checker keeps **nine differences** from a strict rule that any intervening departure retires the old result while a valid result still applies. It prints each difference and fails if the observation changes. Four are synthetic changes of context around the real commit path. Two challenge candidate fixes. The final three occur during the TextKit experiment below. These are deliberate schedules in disposable exports. They do not demonstrate a reachable production race.

1. Replace and restore the session before release. The endpoint comparison accepts the original identity and the result applies.
2. Change focus, change the session, or move focus away and back inside the source callback, after the original commit returns. In all three cases the selection is still installed.
3. Recheck ownership and query after commit. This stops both persistent changes. An excursion back to the same field editor still installs the selection.
4. Increment a counter on every cancellation. Even an ordinary successful search loses its result. The initial selection clear can itself call cancellation.

The narrower experiment increments a generation on edits, option changes, end editing, dismissal and session replacement. It checks the captured generation before and after commit and rechecks ownership and query afterward. It stopped the focus round trip, session round trip and extra same-query commit while allowing the healthy result. A check after commit cannot undo effects inside the commit itself. All variants are confined to the export.

### Change context during a real scroll

The [scrollback test](HistoryReplies.swift) prints a marker followed by 3,200 numbered lines from a controlled child. The real cell count admits a background search. The test leaves the source and its commit callback intact. When the worker resumes, Find brings the marker into the viewport. An observer for that terminal's `NSTextStorage.didProcessEditingNotification` injects a change during the edit. Require one matching edit while the view is restoring its selection, before worker retirement.

| Action inside TextKit’s callback | Guard in the export | Page after completion | Selection |
| --- | --- | --- | --- |
| Observe only | Original | History | `q` |
| Move focus to the other pane | Original | History | `q` |
| Move focus to the other pane | Recheck after commit | History | Empty |
| Replace the session | Original | History | `q` |
| Replace the session | Recheck after commit | History | Empty |
| Move focus away and back | Recheck after commit | History | `q` |
| Move focus away and back | Recheck and compare generations | History | Empty |

The original pane had **already scrolled** in every row, including those with empty selection. A test that rejected a late selection could still miss a moved viewport. The notification is real. The responder and session changes inside it are controlled interventions. Keep viewport, selection, model ownership and focus as independent assertions.

### Test ownership across the next search

The [ownership checker](check_ownership.py) runs the same schedules in a disposable export with the original behavior, three successive changes, then the original behavior restored. It requires a completed Xcode test for each suite in each run. No candidate change ships in the library or changes the Moon Rabbit checkout.

```sh
python3 -B Verification/MoonRabbit/check_ownership.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_ownership.py /path/to/moon-rabbit --revision 6390a96
```

Each run repeats 39 reply observations. The 31 searches also record the initial clear, calls to cancel from that clear, and changes of generation before and inside each commit. The two controls must reproduce all nine differences. The first change checks the captured generation on both sides of commit, rechecks ownership and query after commit, and replaces the count-every-cancel policy with tracking edits, option changes, end editing, dismissal and session replacement. It prevents eight stale installations and preserves the healthy result. Even with the three separate cancellation or session checks bypassed, the generation comparison stops the obsolete work. It leaves the two original shortcut refusals intact.

The [navigation test](QueueStudy.swift) queues one more direction while a real worker result is held. It uses Return from the focused Find field or Command-G twice with Find dismissed and the terminal focused. During TextKit's scroll callback, leave and return to the same recipient, or replace and restore the session. Reopen Find after the worker goes idle. The two occurrences of `q` in `qneedle\nqagain` have offsets 0 and 8. The selected text alone cannot distinguish them.

| Behavior in the export | Field or session round trip | Next search | Pane focus round trip with Command-G |
| --- | --- | --- | --- |
| Original or restored | Installs 0 then 8 | 0 | Installs 0 then 8 |
| Check generation around commit | No installation, one direction left | **8** | Installs 0 then 8 |
| Also discard queued directions when the generation changes | No installation, queue empty | 0 | Installs 0 then 8 |
| Also advance the generation on successful terminal resignation | No installation, queue empty | 0 | No installation, queue empty |

Both stable routes must still install 0 then 8 and reopen at 0. A nested request's initial clear belongs to that new request. Counting it as an installation by the outer result would misreport the sequence. In all five navigation fixtures the old page was already in view when the observer fired. Rejecting a later selection leaves that scroll in place.

The [retry test](RetryStudy.swift) uses a private pipe to make the child emit a line while the result is suspended. It uses the terminal's own output, revision check and single retry. It never reissues a test action. With one change, the second computation applies and selects the match in history. With a second change during the retry, the worker reports busy, leaves the live tail in view and shows “Output changed. Find again.” Require both the native label and the accessible text when busy. Check the actual hidden, empty label otherwise, since opaque children prevent a global absence assertion.

Replace and restore the session during the retry instead. The original and restored controls commit the stale result and scroll to history. All three candidates stop it before the second commit and stay at the live tail. Five pairs of navigation observations and three retry outcomes give 13 additional observations per run. These controlled transitions test how the component responds if the change occurs. They do not establish how often a user could trigger it.

### Start a search inside another result

The [reentry test](ReentrantStudy.swift) asks two separate questions. When the first worker returns, has its result already changed what the user can read? When the replacement finishes, did it keep both queued Return presses?

```sh
python3 -B Verification/MoonRabbit/check_reentrant.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_reentrant.py /path/to/moon-rabbit --revision 6390a96
```

The [checker](check_reentrant.py) starts with the **last experimental policy above**, including retirement of queued directions and tracking terminal resignation. It adds three alternatives in turn, then restores that starting policy. All changes to Moon Rabbit stay in a disposable export. Each configuration runs 14 schedules with two ordered observations per schedule. Require the named Xcode test to finish. Comparing just the last selection misses several failures.

On arm64 macOS 27.3.1 with Xcode 27.3, `6e3bd24` and `6390a96` produced identical records. The starting and restored controls cancelled the newer worker in four schedules. The final candidate kept both queued directions in all seven schedules that started a new search inside the old callback. Both revisions use the same Prism sources.

The shell writes `qold`, `qmid` and `qend` near the beginning of its history and `qzfirst`, `qzsecond` and `qzthird` near the live tail. Type `q` in the real Find editor and hold the computed result. During permission checking, a TextKit edit or a selection notification, start a second search by typing `z` or pressing Return with the same query. Press Return twice more. Hold the second worker separately so it cannot repair the first result before inspection. Check each worker's own number and cancellation status, the admission decision, starting clear, requested selection, notification, returned range and final match.

| Intervention | Starting policy | Candidate with a distinct token per search |
| --- | --- | --- |
| Type during permission checking | The first worker cancels the new search | The replacement keeps both directions and reaches `qzthird` |
| Repeat the same query during checking or the text edit | The old occurrence wins and the second worker is cancelled | The second worker starts at `qold` and both directions carry it to `qend` |
| Type while the first selection is being reported | The old callback drains newer work and Find stops at `qzfirst` | The first selection was already observable. The replacement reaches `qzthird` |
| Leave the editor or change the session during the text edit | Selection is withheld but the viewport moves | The same viewport defect remains |

A request token distinguishes two searches even when the query, focus, session and generation all match. Recheck the token after calling the permission hook, before cancelling or starting work, after setting the selection and before taking the next direction. In the selection case the first setter asks for `q`, a notification reports it, then the nested search clears it before the setter returns. The trace requires all three observations.

#### Verify the page as well as the match

The next two alternatives compute the proposed scroll on a copy of the live terminal state. They call the real presentation code without publishing the scroll to either terminal model. They recheck ownership, the mounted terminal, presentation sequence and live revisions before publishing. A rejected projection redraws the current intake on the original terminal if it is still mounted and no newer presentation intervened. No lock spans AppKit calls.

Derive complete pages from the child script and measured grid height. Check both terminal models, the text view, the accessible value and the full exported transcript. Temporary and persistent focus and session changes must preserve the starting page. A local Shift-Page Up inside the hidden window starts one control a page above the bottom so jumping to the bottom fails. A session intervention changes the weak file target. The session's own terminal stays mounted and the replacement terminal must remain untouched.

For example, type `z` during the text edit that brings `qold` into view. The starting policy and the final candidate both finish at **the same occurrence** in `qzthird`. The starting policy leaves that line at the bottom of a page two rows behind live output. The final candidate keeps the live page. Even checking the matched occurrence would miss this difference.

Two cases release an extra line from a real child process **inside** the TextKit notification. A private pipe and a bounded acknowledgement from the independent reader establish that intake advanced before the callback returns.

| During presentation | Discard on every conflict | Recheck admission for a still-current search |
| --- | --- | --- |
| Output arrives with two directions already queued | The line survives but both directions disappear | Moon Rabbit retries once, applies the match and reaches `qend` |
| Output arrives and the query changes | The newer query owns the updated tail | The old search gets no retry. The replacement reaches `qzthird` on the updated tail |

The driver never repeats an action. The checker also reruns the earlier 39 replies, 31 launch and commit records, and 13 navigation and retry observations on the final candidate. Six invalidated history searches and three interrupted navigation searches now require an unchanged tail and no accepted scroll. The renewed search must retain the earlier rejection in its record and still select offset zero. The separate [ownership checker](check_ownership.py) keeps the original expectations.

**A recovered page can still be observed during the edit.** For example, `H/TT,T/TT` means TextKit first reported history while live intake and the last presented model stayed at the tail. It then reported the tail again. In the staged history and navigation tests, read the terminal's accessibility value, visible character range and string for that range inside the edit notification. They expose the proposed page before focus or session changes. These are synchronous component observations. They cannot establish which frames were displayed or which events an assistive technology client received.

### When can a reader see history?

If ownership changes before the first text storage write, can the old page stay completely out of the mounted text view? What if the change starts inside a notification about that very edit? The [publication study](PublicationStudy.swift) tests both timings. Run the [checker](check_publication.py) with the same trusted checkout and prepared dependencies as the reentry study.

```sh
python3 -B Verification/MoonRabbit/check_publication.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_publication.py /path/to/moon-rabbit --revision 6390a96
python3 -B Verification/MoonRabbit/check_publication.py /path/to/moon-rabbit --revision d4e489e
```

The starting control is the staged candidate above. The checker holds the real first search and, when present, the replacement or retry. For each of 26 schedules it checks one record after the first retirement and another when all work has retired. It compares the two terminal models, text storage, accessible text, complete transcript, focus, query, selected occurrence, feedback, queue, worker exits and individual writes. The second observation cannot repair a failed first one.

At every character edit the test reads the mounted storage at both `willProcessEditing` and `didProcessEditing`. It checks the view's text and the terminal's accessibility value, character count, visible character range, plain string and attributed string for that range. The first notification precedes **processing** of the edit. The characters are already present. The observers do not edit that storage. See Apple's [processing order](https://developer.apple.com/documentation/appkit/nstextstorage/processediting%28%29) and [guidance for observers](https://developer.apple.com/documentation/appkit/nstextstorage/willprocesseditingnotification).

| Policy in the disposable export | Schedules exposing the history page before the second worker is released |
| --- | ---: |
| Previous staged result | 26 |
| Also check permission and intake before calling the view | 24 |
| Prepare the attributed string and row breaks off the view before that check | 14 |
| Also check for a newer presentation before writing and after the write returns | 13 |
| Recheck the request, permission, presentation and intake immediately before writing storage | 6 |
| Restore the starting policy | 26 |

The six remaining observations are the healthy search and five changes that start during or after the edit. The test **requires** history to be visible in each of them. When the change starts in a notification, preventing all observers from seeing the page would also remove the event that triggers the change. A later valid search can legitimately present history too. Count that separately.

The final experiment keeps the prepared text in an attributed string. It does not attach another text storage, change a returned accessibility answer or suppress a notification. If a callback invalidates a proposal before the write, discard the unpublished view metadata only while this presentation still owns it. Respect a single refusal even if a later permission check would pass. Recheck the live mutation and frame revision under the intake lock. Keep callbacks outside the lock. A child update may still require the app's one retry. Eleven schedules require two pending Return presses to survive until the second worker is released.

#### Three counterexamples

* **The revision agrees but the text is wrong.** After the original projection is prepared, move focus to the terminal and send Shift-Page Up inside the hidden window. Select the first four digits through the terminal's local accessibility setter. The earlier callback could write history over the newer page even though both models and the revision described the newer page. Repeating this immediately after the write instead lost just the selection. Require both the new page and the original four digits.
* **A correct answer becomes stale before return.** During a local accessibility getter, let Page Up finish after the value has been formed. The raw getter still returns the old tail. The trace records that answer. `watch.read` rejects the observation because focus moved. It also rejects a sampled session excursion. When only the query changes it accepts the read, and the request token still has to prevent a stale write.
* **The observer causes the rejection.** In `wH,xH,aH,noFocus,dH,wT,dT`, the first notification sees history, focus leaves and returns inside the getter, the getter returns history and the focus watch rejects the read. The second notification still sees history. The two tail notifications are the subsequent correction. Checking only the final page or only the thrown error loses this evidence.

Here `w` and `d` mark the two notifications, `x` the intervention and `a` a raw getter return. `H` is the history match, `T` the original tail, `U` the updated tail and `P` the independent page above the tail. Interventions at preparation, selection and storage reads, and between getter evaluation and return are injected timing points. The edit notifications and page contents are native observations. This cannot establish what an external accessibility client received or what appeared on the display.

### Can a reader see a page that never existed?

Yes. Find can propose a page whose long lines wrap at different rows. The terminal stores a newline at each physical row boundary. Its accessibility methods omit that newline when the row continues the preceding line. Applying new wrap information to old characters can make **every local text getter agree on the wrong text** before the first character edit.

Run the [processing checks](check_processing.py) on the same prepared checkout. Both commands use disposable exports. The changes to the consumer are experimental.

```sh
python3 -B Verification/MoonRabbit/check_processing.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_processing.py /path/to/moon-rabbit --revision 6390a96
```

The [wrapped-line fixture](WrapStudy.swift) puts a 207-character line first in history and then near the tail in separate terminals. It derives the physical grid and logical lines from the child script and grid size. It compares the full plain and attributed text, the character count, visible range, line starts and ranges, both terminal models and the physical and logical selection at retirement. For example, on an 86-column grid the tail still had 153 characters while the accessible value had only 151. The new line joins had removed two real newlines.

| Policy | Mixed reads before the first write | Mixed reads while restoring the tail | Replacements reaching the third match |
| --- | ---: | ---: | ---: |
| Guard the storage write alone | 20 | 12 | 8 of 8 |
| Publish rows, joins, cursor and row breaks with the text | 0 | 0 | 8 of 8 |
| Restore the control | 20 | 12 | 8 of 8 |

Count the first trace once per schedule. The final trace repeats those events and checks the later work. Two schedules have **no character edit at all**. An observer of storage notifications alone would miss both. In the traces `p`, `s`, `b` and `e` sample after preparing text, after reading selection, before admission and after storage returns. `M` means tail text with history joins. `R` means history text with tail joins. These cases cover ASCII hard and soft line breaks on a fixed grid.

#### Can a delegate prevent publication?

The [delegate experiment](ProcessingStudy.swift) compares ten schedules in each of five conditions. Start without a delegate, install the check before or after the notification observers, leave an existing delegate in place, then run without a delegate again. Only the app's [will-process delegate](https://developer.apple.com/documentation/appkit/nstextstoragedelegate/textstorage%28_%3Awillprocessediting%3Arange%3Achangeinlength%3A%29?language=objc) adjusts characters. It may restore the previous attributed string once if admission has failed and the same storage and presentation still belong to the operation. The experiment never replaces another delegate.

In both registration orders the first notification came before the delegate on this system. Six changes inside that notification reached the delegate in time for the second notification to see the tail. In `wH,xH,aH,noFocus,gH,dT`, the observer, the raw getter and the delegate all saw history. Only the later observer saw the corrected page. With an existing delegate (`sH` in the delegate experiment), both notifications saw history. A change during the second notification also came too late. Keep the measured order in the check. A different order requires investigation.

#### Which read is still current?

The nine request checks wrap **one** getter call in two focus watches. One tracks the file session, the other the actual search attempt in the experimental consumer. They compare the intake mutation separately. The raw answer remains in the trace even on refusal.

* Editing the query and repeating the identical query both pass the session watch. A replacement attempt makes the outer watch throw `stale`.
* Child output alone passes both watches. The changed intake rejects that snapshot. The app can still perform its one valid retry and process both queued Returns.
* When output and a new query arrive together, the replacement keeps both Returns. The old query gets no retry.

The checker also repeats all 26 publication schedules with the changed projection. These local observations were made on arm64 macOS 27.3.1 (26C91) with Xcode 27.3 (27C47) and Swift 6.4.4. They do not measure on-screen frames, VoiceOver delivery, unsampled changes or other callback schedules.

### Which selection survives a repaint?

An older callback can put the original text back under the highlight while the document, page and focus all stay current. To reproduce this, use the same trusted dependency cache as above. The [selection checker](check_selections.py) starts from the preceding experiment with the rows and joins published together. Each command changes only a fresh, hidden export.

```sh
python3 -B Verification/MoonRabbit/check_selections.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_selections.py /path/to/moon-rabbit --revision 6e3bd24
```

The [terminal fixture](SelectionPage.swift) waits for the child’s final newline, intake and scheduled draw before taking a snapshot. It requires the same presentation, grid, displayed and live revisions, intake mutation, focus and session throughout the sampled work. The child produces two copies of `AB🦊é界` across soft wraps. Each occupies eight UTF-16 units in TextKit, including the physical newline, and seven in the accessible value. For example, on an 86-column, 26-row grid the script puts the first copy at offset 174 in both systems and the second at 296 in storage and 295 in the accessible text. The test derives both sets of ranges from the script and measured grid. It checks native and accessible ranges, the selected units, both terminal models, the exported transcript and the plain and attributed accessible page.

| Experimental change | Wrong final selection in 20 repaints | Temporary end caret in 20 repaints | Find schedules differing from the guarded first observation, out of 21 |
| --- | ---: | ---: | ---: |
| Save the selection and replace all characters | 18 | 20 | 16 |
| Read the selection again just before replacement | 3 | 20 | 16 |
| Apply attributes alone when source, physical text and wraps agree | 0 | 0 | 16 |
| Also retire Find on an independent setter | 0 | 0 | 10 |
| Also recheck immediately before setting the hit | 0 | 0 | 4 |
| Also guard the saved occurrence and feedback | 0 | 0 | 0 |
| Restore the original control | 18 | 20 | 16 |

The last column counts distinct first observations against the specified policy. The [expected traces](check_selections.py) require every configuration’s own outcomes, including its failures. A run must reproduce the intermediate events and both observations for each search. An identical final match alone cannot pass.

#### Keep a newer selection during styling

Switch the local appearance and require a changed foreground color on the same storage. Intervene after the old selection is captured, before storage editing, in either processing notification, or as the edit returns. A later snapshot still missed the last three changes. The old selected reference even became usable again in those three cases. An attribute edit on the same text avoids character replacement and gives the callback no saved range to replay. The native notifications must report an attribute edit and preserve the newer selection. Character changes and different wraps still take the separate page replacement path.

* In the original control, `cwillA,nB,xB,cdidB,nE,storedE,nA` shows a move to the second occurrence during processing, a jump to the end and restoration of the first occurrence. With attributes alone the same part reads `awillA,nB,xB,adidB,storedB`. Here `n` is a native selection notification and `x` samples the new choice.
* The cases include a hard newline, both sides of a soft wrap, disjoint ranges, a decomposed accent, a skin-tone and joiner emoji sequence, U+212B beside U+00C5 and U+2028 displayed through a placeholder. A caret after a wrap and the physical separator itself can have the same empty accessible range. The native ranges and the terminal’s absent versus empty selected text distinguish them.
* One local accessibility range getter forms its answer before a nested setter runs. A notification can invalidate that answer even after a return to the first occurrence. During an in-progress selection the range can move before any notification. The [library checks](../../Tests/AppKitTestingTests/SelectionReentryTests.swift) compare native samples independently of accessible offsets. The experiment finishes tracking only after recording the read.

#### Retire the right Find request

Hold the first real search result and the next one when present. Trigger a newer selection during clearing, permission checks, admission, the native string getter, the final selection request or its native notification. Check the selected span, saved occurrence, feedback, queued directions, job numbers, cancellations and ordered setter entry and return. A setter entered before a newer selection may legitimately return with that newer range. A setter first entered after losing ownership is a different outcome.

The candidate marks one Find setter and consumes that marker before calling through to TextKit. An independent nested setter retires the previous request and its directions, even if it selects the same range. Recheck ownership after reading the string length, before installing the match and before changing feedback. Otherwise the older request can still save its occurrence or display “No matches” during a replacement search.

Three of the weaker control’s older writes cancelled a replacement search. With the guards in place a replacement and two more Returns reach the third match of the new query. Two directions queued before an independent selection expire. Two queued afterward survive. The ordinary queued search, a genuine miss and cancellation while pending remain controls.

The guarded run repeats the seven earlier suites, including the 31 launch and commit records. Each full command requires 735 ordered records across 14 named Xcode tests. These measurements use arm64 macOS 27.3.1 (26C91), Xcode 27.3 (27C47) and Swift 6.4.4. The two revisions share the terminal implementation. These are local observations of the exported experiments. They leave physical drag tracking, on-screen frames, external accessibility delivery and unobserved callback orders open.

#### Can the selection leave and return silently?

Run the [continuity cases](SelectionStudy.swift) separately. Each observer judges the **same single** `textSelection` read. The inner read reports its own verdict before the outer watches verify. An inner error cannot supply the result of an outer check.

```sh
python3 -B Verification/MoonRabbit/check_selections.py /path/to/moon-rabbit --continuity
```

Start on the first wrapped occurrence with upstream affinity. Return to it before the getter completes. The tracking cases use real native setters with `stillSelecting` and finish the gesture after recording the verdicts. Each of seven changes runs twice, once ending downstream and once ending upstream. Both finish at the original range with the original UTF-16 units. The terminal retains focus, session and page.

| Change during the getter | Plain snapshot | Watch the selected reference | Watch the guarded Find generation |
| --- | --- | --- | --- |
| None | Accepted | Accepted | Accepted |
| Move and return with notifications | Stale | Stale | Stale |
| Move and return while tracking, five destinations, changed affinity | Stale | Stale | Stale |
| Same five destinations, original affinity | Accepted | Stale | Stale |
| Reassert the original range while tracking, changed affinity | Stale | Accepted | Stale |
| Reassert the original range and affinity while tracking | Accepted | Accepted | Stale |

The five destinations include the second wrapped copy, a joined emoji, a decomposed accent, a disjoint selection and a soft separator. In each case the notification arrived after the read. The original selected reference was already retired. A reassertion keeps that reference valid but supersedes pending Find work under the experimental policy. In both control runs the older generation check accepted all 15 reads.

When the distinction matters, use an identity the app retires as soon as the newer work begins. Here one `watchFocus` tracks the terminal’s existing selected reference, and another returns the current session only while the captured Find generation is current. Check the generation again even for a request that repeats the same text and range. A component with no such signal cannot establish continuous ownership from two equal samples.

### Detect silent selection returns

Run the [tracking study](TrackingStudy.swift) in a trusted checkout with the [prepared dependencies](#reproduce). Each run creates a fresh export with a private test host. The original terminal selection and repaint policies stay in place. The export adds observation points, one controlled refusal, private pasteboards and a detached root menu offer for Find.

```sh
python3 -B Verification/MoonRabbit/check_tracking.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_tracking.py /path/to/moon-rabbit --revision 6e3bd24
```

The [checker](check_tracking.py) requires a completed named test and all 124 ordered records per run. On arm64 macOS 27.3.1 (26C91), Xcode 27.3 (27C47), Swift 6.4.4, both [8525606](https://github.com/jtlopezdev/moon-rabbit/tree/852560679a17709682670fbb37731313cb277690) and [6e3bd24](https://github.com/jtlopezdev/moon-rabbit/tree/6e3bd241a773b6688e7288de8726ea35fff1f943) gave the same results. They share the terminal source.

#### Which changes can the terminal detect?

Use a fresh terminal for each of 16 schedules per configuration. With Find unopened, interrupt one accessibility range getter before it returns. Verify every intermediate native range, affinity, accessible offset and selected UTF-16 unit, then check the entire [scripted page](SelectionPage.swift), session and focus. End tracking after recording the reader's verdict. Each configuration still catches a notified round trip and a move that stays on the newer occurrence. The other 14 schedules distinguish these policies.

| When the fixture reports a change | Silent returns rejected out of 11 | Rejections with unchanged ranges and affinity out of 3 |
| --- | ---: | ---: |
| No reports | 0 | 0 |
| Every setter attempt | 11 | 2 |
| Changed primary native range | 9 | 0 |
| Changed native range list | 10 | 0 |
| Changed native range list or affinity | 11 | 0 |
| Reports disabled again | 0 | 0 |

The three controls leave the selection alone, reassert the same selection or refuse the proposed change. Counting attempts rejects the latter two. A primary-range check misses a secondary range and a change of affinity. The complete comparison also catches a physical newline added to the selection of `AB` and removed again. At every stage the accessible range and selected text are identical. The app's saved reference remains valid through the affinity change and through a round trip inside selection restoration during an appearance repaint.

The remaining cases move to the other wrapped occurrence while the first, second or third range answer is returning, or select a joined emoji, a decomposed accent, multiple ranges or a soft separator. The independent [callback sweep](../README.md#interrupt-each-selection-callback) checks both TextKit engines.

#### Does an equal selection still behave the same?

The Find trials use the production search cell and its own field editor. After Shift–Left selects `🦊` in `a🦊é界x🦊`, intervene inside the cell's third range answer. Check a fresh selection, press Shift–Right and type `x`. Every pre-key snapshot matches the original. No selection notification arrives during the read.

| During the read | Report changed ranges or affinity | Report every confirmed write | Next Shift–Right and resulting text |
| --- | --- | --- | --- |
| No change, or a report for the terminal | Accepted | Accepted | Collapse, `a🦊xé界x🦊` |
| Other emoji and back, or opposite affinity and back | Stale | Stale | Extend, `ax界x🦊` |
| Reinstall the same range and affinity | Accepted | Stale | Extend, `ax界x🦊` |
| Start with Shift–Right, no change | Accepted | Accepted | Extend, `ax界x🦊` |
| Start with Shift–Right, reinstall the selection | Accepted | Stale | Extend, `ax界x🦊` |

With reports disabled before and after these two configurations, all seven reads succeed and the edits stay the same. A confirmed write can reset the active end even when the range list and affinity are unchanged. It can also leave the next edit unchanged. Choose the report according to the property under test. Check the next movement independently.

The hook requires cooperation from the fixture and invalidates only a read already observing that editor. These tests establish no automatic detection of unreported changes, physical drag behavior, screen rendering or external accessibility delivery.

### Sample without a reporting editor

The [sampling study](PassiveStudy.swift) starts a real child process in a hidden export, as in the [tracking study](#detect-silent-selection-returns). It keeps both selection setters, the terminal’s behavior and the ordinary Find field editor intact. The test can interrupt an accessibility getter, inspect the selected reference and check that intake and drawing have finished. None of these test probes supplies a signal to the sampler. Its only input is the focused element and the operation. Run with the same trusted checkout and [prepared dependencies](#reproduce).

```sh
python3 -B Verification/MoonRabbit/check_passive.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_passive.py /path/to/moon-rabbit --revision 6e3bd24
```

For each intervention, use fresh fixtures with sampling off, on and off again. Check the actual native state between the two writes, no selection notification, the unchanged read, the restored selection, document, page, focus and isolation. At a terminal caret the app supplies no selected text. Interrupt its accessibility range getter directly in those cases. For each terminal page also render the same machine viewport in two fresh instances of the production view. Keep the initial TextKit 1 layout empty in one. In the other, use `ensureLayout(for:)` before the operation. Check the layout extent on both sides. The sampler itself never requests glyph layout during a callback.

The [checker](check_passive.py) requires all 195 ordered observations per revision and the named test’s successful completion. Both revisions above matched on arm64 macOS 27.3.1 (26C91), Xcode 27.3 (27C47), Swift 6.4.4. The table counts **intermediate native differences actually sampled**. Every final range and affinity matched its original value.

| Editor | Silent returns detected | Unchanged range and affinity flagged |
| --- | ---: | ---: |
| Find field editor, TextKit 2 | 5 / 6 | 0 / 8 |
| Full terminal in its original layered window | 9 / 12 | 0 / 5 |
| Terminal component before glyph layout | 2 / 12 | 0 / 5 |
| Terminal component after glyph layout | 11 / 12 | 0 / 5 |

Find exposed a move to a second emoji and back, including when layout was pending or another setter had just run. An equal reinstallation before flipping affinity hid that flip. An equal reinstallation by itself could still change the next edit. Verify Shift–Right and typing `x` in all three configurations. The resulting selection and exact edited text agreed across them.

In both isolated components a check of the hidden window’s key status exposed the temporary caret offset and a caret affinity change. After glyph layout, redraw requests exposed all nine nonempty range-list changes. These include a secondary range and a physical newline invisible in the accessible selection. A change of affinity on a nonempty range still escaped. The requested change of affinity at the final newline left the caret downstream and counted as an unchanged control.

The full terminal already had its text laid out. The earlier sampler missed all 12 excursions in this borrowed window. Observing rectangle invalidations on the editor’s backing layer exposed the same nine nonempty range-list changes as in the laid-out component. The move to another wrapped occurrence accounts for three cases, one per getter position. The remaining misses were a move between empty carets and changes of affinity alone at a caret and a nonempty selection. The app independently retired its saved reference for all ten range-list changes. It retained the reference through both changes of affinity. The sampler never consults that reference.

#### Repeat with the original getters and no intervening reads

The [direct study](LayerStudy.swift) leaves the production selection code, terminal accessibility getters and Find controls intact. The export still uses private pasteboards and checks that PTY input and drawing have settled. Run both revisions.

```sh
python3 -B Verification/MoonRabbit/check_passive.py /path/to/moon-rabbit --direct
python3 -B Verification/MoonRabbit/check_passive.py /path/to/moon-rabbit --direct --revision 6e3bd24
```

Use a fresh full terminal per trial. Wait for AppKit to supply a layer, then check that PTY input and drawing have settled. One preliminary run stopped before the first write with complete output and no layer. The bounded wait fails if backing never appears. The study never sets `wantsLayer`. Take an offscreen drawing sample and check complete glyph layout and a clean layer. In the second condition request a redraw and confirm it remains pending when the operation begins.

One independent run checks the installed intermediate ranges, affinity, text and accessibility mapping. In the next three runs the writer issues the two tracking calls back-to-back with sampling off, on and off again. The checker requires all 128 ordered observations on each revision, including the layer’s pending display state and the app’s reference after the operation.

| Per layer condition | Range flag | Affinity flag |
| --- | ---: | ---: |
| Wrapped occurrence, joined emoji, decomposed accent, multiple ranges, separator, secondary range, soft seam | 7 / 7 | 0 / 7 |
| Wrapped occurrence and affinity changed together | 1 / 1 | 1 / 1 |
| Caret move, caret affinity, nonempty selection affinity | 0 / 3 | 0 / 3 |
| Idle, same selection, redraw, layout, normalized caret | 0 / 5 | 0 / 5 |

The clean and dirty conditions agreed. An unrelated redraw left display pending without a selection change. A caret move retired the app’s reference without making a clean layer dirty. Neither the dirty bit nor the absence of callbacks establishes continuity. The [callback sweep](../README.md#interrupt-each-selection-callback) covers ordinary text views. These observations establish no equivalence with a physical drag, foreground drawing or external accessibility.

#### Vary the timing of the restore

The [run-loop study](LayerStudy.swift) keeps the three missed changes from the full terminal. Move from the final caret to the far side of a soft wrap, flip affinity just before the wrap, or flip affinity on the first nonempty wrapped occurrence. Restore the original selection in each case. The controls leave the selection alone, reinstall it or request an affinity AppKit normalizes away.

```sh
python3 -B Verification/MoonRabbit/check_passive.py /path/to/moon-rabbit --turns
python3 -B Verification/MoonRabbit/check_passive.py /path/to/moon-rabbit --turns --revision 6e3bd24
```

Use a fresh full terminal for each schedule, starting layer condition, observation mode and case. The writer checks callback mode and order and runs the requested blocks once. It enters Core Foundation’s event-tracking mode with zero timeout for the tracking trials. The separate private mode stays outside the common modes. No desktop events are sent. The sampler never drives the loop. It reads native ranges and affinity when [a run-loop observer](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/Multithreading/RunLoopManagement/RunLoopManagement.html) receives a phase notification.

The [checker](check_passive.py) requires 384 ordered records per revision. Use the same independent witness and off, on, off sequence as the direct trial. Only the 96 sampled trials contribute to the table. Each row includes both starting display states.

| Schedule | Caret move | Caret affinity | Nonempty affinity | Unchanged flagged |
| --- | ---: | ---: | ---: | ---: |
| Adjacent writes | 0 / 2 | 0 / 2 | 0 / 2 | 0 / 6 |
| Both writes in one callback | 0 / 2 | 0 / 2 | 0 / 2 | 0 / 6 |
| Two callbacks queued together | 0 / 2 | 0 / 2 | 0 / 2 | 0 / 6 |
| Move before entry, restore in callback | 2 / 2 | 2 / 2 | 2 / 2 | 0 / 6 |
| Move in callback, restore after exit | 2 / 2 | 2 / 2 | 2 / 2 | 0 / 6 |
| Two separate tracking turns | 2 / 2 | 2 / 2 | 2 / 2 | 0 / 6 |
| Restore in a nested tracking loop | 2 / 2 | 2 / 2 | 2 / 2 | 0 / 6 |
| Two separate turns in a private mode | 0 / 2 | 0 / 2 | 0 / 2 | 0 / 6 |

On the system above, the earlier sampler saw 0/48 changes at 8525606. The phase observer saw 24/48, with all 24 detections confined to the four schedules spanning a monitored boundary. Keep the original 9/12 result for immediate writes. The study measures these schedules and does not predict how often a real drag or another runtime will expose a change.

Every trial checks the pending display state immediately before delivery. A tracking loop sometimes services an outstanding redraw, even with sampling off. The checker records the number still pending per mode. It requires a clean layer to stay clean and requires the original display state for adjacent writes and the private mode. It checks both selection flags and reference identity independently of drawing.

An additional control at 8525606 repeated all 384 trials without acquiring the app’s selected reference. All 34 Swift files in `Sources/SwiftTerm` matched that revision apart from two private pasteboard substitutions. With the output and presentation counters removed, the test waited for the final line and matching live and displayed revisions. This gives less information about concurrent output. Both selection flags matched the main study in every sampled trial, including all 24 misses and all 48 unchanged controls. Pending redraw counts varied again.

The [component regressions](../../Tests/AppKitTestingTests/RunLoopSelectionTests.swift) also exercise changes within a turn and a getter that runs a second loop while being sampled. That getter can consume the queued restore itself. The sampler refuses the latter observation with `.unsupported`. A refusal provides no evidence of movement.

#### Inside a single phase

Keep both writes in one synchronous callback. The [direct study](PhaseStudy.swift) leaves the original selection and accessibility implementation intact. The [second build](GetterStudy.swift) runs the writer after a getter has formed its answer, just before returning it. Neither build changes the selection setters, reports a change to the library or acquires the app’s selected reference.

```sh
python3 -B Verification/MoonRabbit/check_phase.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_phase.py /path/to/moon-rabbit --revision 6e3bd24
```

Use a fresh full terminal per trial. Check the intermediate installation in an independent witness run. Repeat with sampling off, on and off again. For a fault inside a native getter, the sampled operation requests layout, which prompts the sampler to read. The three control arms explicitly read the target property after the same request. Only the witness inspects the temporary selection. Require the original text storage and delegate, layer, text engine, transcript, viewport, session, focus and final native and accessible selections. Reject an ordinary selection notification or a common-mode run-loop phase during delivery.

The [checker](check_phase.py) requires 128 direct records and 320 getter records. The table counts only the sampled trials on the system above. Each schedule moves a caret across a soft wrap, flips caret affinity, flips nonempty affinity, moves to the other wrapped occurrence or adds a secondary range. Three controls do nothing, reinstall the same selection or request an affinity AppKit normalizes away.

| Where the temporary selection exists | Earlier detections | Revised detections | Unchanged flagged |
| --- | ---: | ---: | ---: |
| Direct writes or a returning accessibility getter, no edit | 4/10 | 4/10 | 0/6 |
| Same two sites, apply formatting before restoring | 4/10 | 10/10 | 0/6 |
| Same edit batched until after restoring | 4/10 | 4/10 | 0/6 |
| Format a different text storage | 4/10 | 4/10 | 0/6 |
| Fully inside a native range or affinity getter, no edit | 0/10 | 0/10 | 0/6 |
| Fully inside either native getter, apply formatting | 0/10 | 0/10 | 0/6 |
| Still present after the first native getter returns | 2/10 | 10/10 | 0/6 |

The writer records `A` and `B` for its two callbacks. A double underline at a fixed position produces `AwdB` when TextKit processes the edit between them and `ABwd` for the batch. The two extra opportunities come from [willProcessEditing](https://developer.apple.com/documentation/appkit/nstextstorage/willprocesseditingnotification) and [didProcessEditing](https://developer.apple.com/documentation/appkit/nstextstorage/didprocesseditingnotification) for the original storage. Editing another storage yields `AB`. The sampler neither edits text nor forces layout.

In 24 sampled trials a hint arrived while a native getter was already supplying an answer. Four of these trials also showed movement, 14 missed an actual change and six had unchanged selections. Treat `skippedGetterHint` as a gap in observation. A silent change can also escape without setting it.

An extra control at 8525606 removed the test’s editing and run-loop observers, along with the output and presentation counters. The 34 terminal sources matched that revision except for private pasteboards. Wait for the last line and agreement of live and displayed revisions. This gives less evidence about pending output. All 128 direct trials reproduced the selection results, including the skipped-hint flags.

The [component tests](../../Tests/AppKitTestingTests/SelectionGetterTests.swift) cover unstable endpoints, overlapping samplers, permission loss and storage replacement. Keep the original 9/12 immediate result and the [tracking-loop schedules](#vary-the-timing-of-the-restore) separate.

#### Challenge the confirmation read

The same command runs [120 additional trials](EndpointStudy.swift) separately. Use the same five changes and three controls. At an endpoint leave the newer selection installed. For an intermediate read, independently check the new selection when the layout request returns and then restore it. Verify the entire getter order up to the injection and the delivery count. Check the actual native range list, affinity, accessible ranges and exact text after the sampler returns or throws.

In the original 48 trials the fault lands after the relevant getter forms its first or second answer. On the earlier sampler, changing the second answer's underlying state allowed all five operations to start. The difference first appeared later. All five changes escaped during delivery and at the end.

The revised sampler also checks a single native range through [the text input client](https://developer.apple.com/documentation/appkit/nstextinputclient/selectedrange%28%29). In this terminal the client returned the physical range without asking for [the range list](https://developer.apple.com/documentation/appkit/nstextview/selectedranges). At the second occurrence the native range was 296+8 while the accessible range was 295+7. A second selection left the primary at 174+8. The sampler never equates accessible and native offsets. A redraw inside the second getter can prompt one additional full sample after that getter returns.

The remaining 72 trials move the fault into the primary getter, request an unrelated redraw after the second answer forms, or request the redraw first and change the selection inside the resulting deferred read. The last two schedules include the same redraw in the unchanged controls. They measure the effect of an extra signal. The library never requests that redraw.

| Fault after the getter forms its answer | Starting check refused before delivery | Intermediate changes observed | Intermediate checks refused | Final check refused after one delivery |
| --- | ---: | ---: | ---: | ---: |
| First range list or affinity | 5/5 | 5/5 | 0/5 | 5/5 |
| Second range list or affinity | 3/5 | 3/5 | 0/5 | 3/5 |
| Primary range | 2/5 | 2/5 | 0/5 | 2/5 |
| Second range list or affinity with a redraw | 5/5 | 5/5 | 0/5 | 5/5 |
| Deferred range list or affinity | 2/5 | 0/5 | 2/5 | 2/5 |

The second read exposed the caret move, the move between wrapped passages and the secondary addition. Both affinity-only changes escaped. In the primary getter only the wrapped move and secondary addition triggered a follow-up. In the deferred read a conflicting primary range exposed the caret and wrapped moves as inconsistent. The sampler refused both without claiming to have measured movement. The secondary addition escaped there too. See the [component regressions](../../Tests/AppKitTestingTests/SelectionLastReturnTests.swift).

The trace records the injected callback (`A`), delivery (`C`), restore (`B`) and explicit redraw request (`R`). All 45 unchanged controls ran once without a refusal or movement flag. Eighteen still reported a skipped hint. A missed starting change could first appear as a later difference. A final change can escape even if it persists. Do not use these observations to authorize a destructive action or attribute the difference to the operation. Check the next independent read and edit. For continuous ownership use a writer signal.

### What survives a rewrap or a child write?

The [reflow study](ReflowStudy.swift) resizes a real hidden terminal controller and admits child writes through its PTY. Use the [prepared dependencies](#reproduce) in a trusted local checkout.

```sh
python3 -B Verification/MoonRabbit/check_reflow.py /path/to/moon-rabbit
python3 -B Verification/MoonRabbit/check_reflow.py /path/to/moon-rabbit --revision 6e3bd24
```

Each export starts with the guarded same-page and Find experiments above. The [checker](check_reflow.py) runs five configurations in order, each with 36 new terminals, then checks nine earlier suites with the last experimental policy enabled. The two controls disable that policy, including the replacement layout manager. The last control uses fresh hosts in the same binary. Nothing is installed in the checkout or in AppKitTesting.

Two identical hard lines reach the terminal margin immediately after `AB`. The next cells hold a fox emoji, a decomposed accent and a wide character. The expected physical rows and accessible lines come from the child script and the initial grid. At 86 columns the second `AB🦊é界` occupied native UTF-16 range 198+8 and accessible range 197+7. Widening to 107 columns moved it to 197+7 in both. Native carets at 200 and 201 both read as accessible offset 199 on the narrow page. At a caret the terminal omitted AX selected text. The library refused that read. The fixture checked the native and accessible ranges and native affinity directly.

On arm64 macOS 27.3.1 (26C91), Xcode 27.3 (27C47), Swift 6.4.4, the following counts were the same on [8525606](https://github.com/jtlopezdev/moon-rabbit/tree/852560679a17709682670fbb37731313cb277690) and [6e3bd24](https://github.com/jtlopezdev/moon-rabbit/tree/6e3bd241a773b6688e7288de8726ea35fff1f943). They share their terminal source. Matching the intended end state includes rejecting a retired selection. The complete trace also checks the order of callbacks and the selection at each one.

| Configuration | Intended final range list and affinity, out of 36 | Complete intended traces | Schedules exposing prior offsets on a new layout |
| --- | ---: | ---: | ---: |
| Previous guarded same-page policy | 5 | 0 | 25 |
| Map the latest selection before TextKit processes the replacement | 3 | 0 | 0 |
| Also handle the layout adjustment, trust equal line text and use affinity alone at a join | 33 | 32 | 0 |
| Also check source rows, pending intake, the original side of a join and newer setters | 36 | 36 | 0 |
| Return to the first configuration | 5 | 0 | 25 |

The checker requires the specific failures in both controls and both incomplete experiments. A verified run preserves that evidence. It does not turn a discrepancy into an equivalence claim.

* **Track the selection through the edit.** A newer choice can arrive before the write, in either storage notification, in a nested selection notification or when storage returns. The second configuration moved the selection before the storage notifications. TextKit then proposed a caret at the end. Even a deliberate request for that same end caret produced an extra notification. For an unchanged attributed prefix, editing only the tail let AppKit keep the original selection.
* **Separate the two sides of a join.** The earlier side accepted downstream affinity too. Remembering only affinity moved that caret to the later side on a round trip. In a separate run a newer setter chose exactly the same range and affinity while wide, with no notification. That newer request must retire the old side. It then maps to the following row.
* **Compare the source of the whole selected line.** An identical rewrite of a selected row can leave the display completely unchanged. Test both with and without an appended line. A write to another row can shift the selected offset by three units while leaving the selected cells intact. In two other runs the child writes while the resize is still unwinding. Waiting for the last draw hides a stale intermediate selection in the spelling-only experiment.
* **Check the next key at its destination.** Shift–Right followed by Return delivered the six bytes `1b 5b 31 3b 32 43` before the line delimiter to the child, with echo disabled. The terminal kept its selection through the arrow. An [editable text view](../../Tests/AppKitTestingTests/SelectionAffinityTests.swift) behaved differently. Two equal snapshots with the same affinity could collapse or extend on Shift–Right. The next typed character proved which end moved.

Read `events` from left to right. The initial state precedes `s` (before storage), `w` and `d` (will and did process editing), and `t` (storage returned). A selection notification adds `n`, a callback's return adds `x`, an intermediate draw adds `m` and a silent new choice while wide adds `r`. The two occurrences are `A` and `B`, the fox is `J`, both occurrences are `M`, and the soft separator alone is `S`. Carets use `P` before the join or at the merged point, `F` after the join, `0` at the start and `E` at the end. Suffixes `u` and `d` give observed upstream and downstream affinity. A leading `!` requires the exact prior physical coordinates on the changed layout.

**Limits.** The [experimental policy](ReflowPolicy.swift) handles an unclipped live page without history, alternate screens or a height change. A direct resize needs the matching earlier revision. A live edit needs shared backing rows. The layout experiment recognizes a single full-replacement end-caret proposal inside TextKit 1's layout processing. Its shape and timing are empirical. Another caller making an indistinguishable request inside that interval could be misclassified. Keep that experiment out of general-purpose selection reads. These observations do not establish the appearance of the caret, a physical drag's active end, external accessibility delivery or equivalence with a foreground test.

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
