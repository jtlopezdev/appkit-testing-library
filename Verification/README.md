# Verifying AppKit interactions

Run `make check` from the package root on a Mac with Xcode selected and a windowing session. The quiet tests use hidden AppKit controls. See the [package README](../README.md) for examples.

The [recorded result](Evidence/macos-27.2.1-xcode-27.2.json) covers one revision and runtime. Hidden tests cannot establish pointer delivery, system routing or rendering on another Mac.

Use `make replay` to compare fresh hidden observations with the saved visible results. A replay collects no new desktop input.

## Visible tests

`make compare` launches a visible app and takes over the pointer and keyboard. Run it only with permission on an exclusive, unlocked Mac with XCUITest enabled and US keyboard input. Keep the raw logs, attachments and screenshots private.

## Workflow checks

| Workflow | Healthy checkpoints | Injected faults | Paired observations per driver |
| --- | ---: | ---: | ---: |
| [Task form](../Tests/VerificationTests) | 29 | 11 | 249 |
| [Space picker](../Tests/VerificationTests) | 36 | 7 | 288 |
| [Notification settings](../Tests/VerificationTests) | 22 | 4 | 110 |
| [Invoice archive](../Tests/VerificationTests) | 27 | 7 | 216 |
| [Draft editor](../Tests/VerificationTests) | 58 | 8 | 362 |
| [Document transfer](../Tests/VerificationTests) | 51 | 8 | 459 |
| [Schedule](../Tests/VerificationTests) | 28 | 5 | 168 |
| [Order form](../Tests/VerificationTests) | 39 | 7 | 312 |
| [Button shortcuts](../Tests/VerificationTests) | 28 | 6 | 196 |
| [Contact search](../Tests/VerificationTests) | 36 | 6 | 252 |
| [Frame gallery](../Tests/VerificationTests) | 46 | 7 | 368 |
| [Revision editor](../Tests/VerificationTests) | 40 | 6 | 280 |
