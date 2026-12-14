# Verifying AppKit interactions

Run `make check` from the package root on a Mac with Xcode selected and a windowing session. The quiet tests use hidden AppKit controls. See the [package README](../README.md) for examples.

The [recorded result](Evidence/macos-27.2.1-xcode-27.2.json) covers one revision and runtime. Hidden tests cannot establish pointer delivery, system routing or rendering on another Mac.

## Visible tests

`make compare` launches a visible app and takes over the pointer and keyboard. Run it only with permission on an exclusive, unlocked Mac with XCUITest enabled and US keyboard input. Keep the raw logs, attachments and screenshots private.
