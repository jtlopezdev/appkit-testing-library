# Verifying AppKit interactions

Run `make check` from the package root on a Mac with Xcode selected and a windowing session. The quiet tests use hidden AppKit controls. See the [package README](../README.md) for examples.

The [recorded result](Evidence/macos-27.2.1-xcode-27.2.json) covers one revision and runtime. Hidden tests cannot establish pointer delivery, system routing or rendering on another Mac.

Use `make replay` to compare fresh hidden observations with the saved visible results. A replay collects no new desktop input.

## Visible tests

`make compare` launches a visible app and takes over the pointer and keyboard. Run it only with permission on an exclusive, unlocked Mac with XCUITest enabled and US keyboard input. Keep the raw logs, attachments and screenshots private.

### Measure center clicks

`make caret-study` also requires permission to use the desktop.

### Measure checkbox tracking

`make checkbox-study` also requires permission to use the desktop.

### Compare fitted controls

`make fitted-study` also requires permission to use the desktop.

## Workflow checks

| Workflow | Healthy checkpoints | Injected faults | Paired observations per driver |
| --- | ---: | ---: | ---: |
| [Task form](../Tests/VerificationTests) | 29 | 11 | 249 |
| [Space picker](../Tests/VerificationTests) | 36 | 7 | 288 |
| [Notification settings](../Tests/VerificationTests) | 34 | 6 | 238 |
| [Invoice archive](../Tests/VerificationTests) | 27 | 7 | 216 |
| [Draft editor](../Tests/VerificationTests) | 153 | 8 | 457 |
| [Document transfer](../Tests/VerificationTests) | 51 | 8 | 459 |
| [Schedule](../Tests/VerificationTests) | 28 | 5 | 168 |
| [Order form](../Tests/VerificationTests) | 39 | 7 | 312 |
| [Button shortcuts](../Tests/VerificationTests) | 28 | 6 | 196 |
| [Contact search](../Tests/VerificationTests) | 36 | 6 | 252 |
| [Frame gallery](../Tests/VerificationTests) | 46 | 7 | 368 |
| [Revision editor](../Tests/VerificationTests) | 40 | 6 | 280 |
| [Shipping label](../Tests/VerificationTests) | 38 | 9 | 380 |
| [Cost estimate](../Tests/VerificationTests) | 54 | 7 | 432 |
| [Parts inventory](../Tests/VerificationTests) | 39 | 8 | 351 |
| [Caption history](../Tests/VerificationTests) | 36 | 6 | 252 |
| [Shift roster](../Tests/VerificationTests) | 29 | 7 | 232 |

## What one result would miss

| Workflow | Sampled key | Changed | Unchanged | Unreached |
| --- | --- | ---: | ---: | ---: |
| Task form | `feedback` | 4 | 2 | 5 |
| Space picker | `press.outcome` | 3 | 4 | 0 |
| Notification settings | `preview.final` | 2 | 4 | 0 |
| Invoice archive | `inside.status` | 5 | 2 | 0 |
| Draft editor | `draft.saved` | 5 | 3 | 0 |
| Document transfer | `queue.outcome` | 6 | 2 | 0 |
| Schedule | `schedule.receipt` | 4 | 1 | 0 |
| Order form | `confirm.result` | 5 | 2 | 0 |
| Button shortcuts | `click.effect` | 2 | 4 | 0 |
| Contact search | `contact.open` | 4 | 2 | 0 |
| Frame gallery | `compare.comparison` | 1 | 6 | 0 |
| Revision editor | `revision.receipt` | 4 | 2 | 0 |
| Shipping label | `label.receipt` | 7 | 2 | 0 |
| Cost estimate | `estimate.receipt` | 3 | 4 | 0 |
| Parts inventory | `ship.receipt` | 4 | 4 | 0 |
| Caption history | `history.receipt` | 4 | 2 | 0 |
| Shift roster | `roster.receipt` | 5 | 2 | 0 |
| **All** | | **68** | **48** | **5** |
