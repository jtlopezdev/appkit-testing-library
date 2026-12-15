# Testing two Transmission controllers

This optional check exercises the address and rename sheets using Transmission’s own AppKit controllers and Interface Builder connections. It uses in-memory models. No files are renamed, no addresses are opened and no Transmission installation is needed.

## Run the quiet check

Use a local checkout or source archive of [Transmission at the pinned revision](https://github.com/transmission/transmission/tree/4c99ee734cd91797f003b66efc371c7e5915ece2). On a Mac with Xcode selected, run this from the library root.

```sh
./Verification/Independent/check.sh /path/to/transmission
```

[The script](check.sh) copies six source and interface files and their MIT license into a temporary build directory. It checks the [SHA-256 digests](Inputs.sha256) before compiling. It never modifies the supplied checkout or runs upstream build scripts. The [validator](Validate.swift) checks field text, button states and rename requests independently of the drivers.

### A hidden sheet needs a window number

The [quiet driver](Quiet/Quiet.swift) captures the sheet before presentation and borrows its window. For keyboard input, the event must identify that window. The script sets `deferred="NO"` in hidden-only copies of the two XIBs to create the backing windows immediately. The visible app uses the original forms.

## Compare with visible input

**The probe and the visible check take over the keyboard and pointer.** Use only an authorized, exclusive, unlocked session with XCUITest enabled and a US keyboard layout. Run `make desktop-probe` first. After it passes, run the comparison in that session.

```sh
./Verification/Independent/check.sh --visible /path/to/transmission
```

The [visible driver](UITests/SheetTests.swift) presents the sheets and confirms with a click or Return. Both drivers check the edits and model rename requests. Only the foreground app submits an address. The tests stop at the request and leave persistence, downloads and error handling outside their scope. Keep Xcode output and screenshots private.

## Check that defects are visible

Add one of the following options before the source path. If using `--visible`, put it before `--fault`. Each change applies only to a disposable copy. The check passes only if the expected differences appear and the other readings still match.

| Option | Expected difference |
| --- | --- |
| `--fault prefix` | Open remains enabled for an incomplete address ending in `https://`. |
| `--fault restored` | Rename remains enabled after the original name is restored. |
| `--fault stale` | The field reads `report` while the model receives `notes`. All 108 field and button readings still match. |
