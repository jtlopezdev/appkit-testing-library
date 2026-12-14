# Verifying AppKit interactions

Run `make check` from the package root on a Mac with Xcode selected and a windowing session. The quiet tests use hidden AppKit controls. See the [package README](../README.md) for examples.

The [recorded result](Evidence/macos-27.2.1-xcode-27.2.json) covers one revision and runtime. Hidden tests cannot establish pointer delivery, system routing or rendering on another Mac.

Use `make replay` to compare fresh hidden observations with the saved visible results. A replay collects no new desktop input.

## Visible tests

`make compare` launches a visible app and takes over the pointer and keyboard. Run it only with permission on an exclusive, unlocked Mac with XCUITest enabled and US keyboard input. Keep the raw logs, attachments and screenshots private.

## Workflow checks

| Workflow | Healthy checkpoints | Injected faults | Paired observations per driver |
| --- | --- | --- | --- |
| Task form | 29 | 11 | 249 |
| Space picker | 36 | 7 | 288 |
| Notification settings | 22 | 4 | 110 |
