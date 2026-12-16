# Working on AppKit Testing Library

This Swift package tests isolated AppKit views and controllers with Swift Testing or XCTest. Use XCUITest for journeys through a running app.

## Build and test

- Use macOS 15 or later, a Mac windowing session, Xcode and Swift 6.2 or later.
- Run `make capabilities` for the supported API and commands. Start with `./Verification/test.sh --filter TreeTests` or `make test`.
- Run `make check` before handing off a change. Check the `VERIFIED` counts. AppKit can stop a test process early even when it exits successfully.
- Use `make coverage` for a fresh instrumented build and `make test-default` to check SwiftPM’s default scheduling.

## Keep component tests quiet

- Keep the product in `Sources/AppKitTesting`. Use public AppKit APIs and Swift 6 main-actor isolation. Keep test frameworks, reference fixtures and third-party dependencies out of the library.
- Never activate an app, show a test window, request privacy permissions, post desktop events, move the pointer or use the general pasteboard during a quiet test. Keep fixture callbacks local. Close each host with `defer { host.close() }`.
- Add a failing regression test before changing behavior. Exercise the real control or field editor. Recheck identity, scope, focus, enabled state and isolation after callbacks. Never retry an action, set text as a fallback or invoke a target method directly to make a test pass.
- Query by role and accessible name. Inspect `AppKitTestError.candidates` before narrowing by subrole or group. Treat element properties as snapshots and query again to verify the effect on the UI and model.
- Keep stepper and segmented control activation in visible tests. Their native actions can terminate a quiet run before assertions finish.

## Verify interaction claims

- `make replay` compares fresh hidden observations with saved visible evidence. If the reference inputs or report change, collect a new paired run. Never regenerate a checksum to accept changed inputs.
- Keep the compatibility contracts in `capabilities.json` aligned with the tested API. Run `make compatibility` with both recorded Git commits available. Require independent measurements for new platform differences and keep strict `--across-os` review separate.
- `make desktop-probe`, `make compare`, `make caret-study`, `make checkbox-study`, `make fitted-study` and the `--visible` options in the [controller study](Verification/Independent/README.md) and [Notebook journeys](Verification/Integration/README.md) use the desktop. Run them only with permission for an exclusive, unlocked session. Keep them out of default builds and tests.
- Keep expected results independent of each driver. Preserve mismatches and record the tested macOS and Xcode versions. Keep raw logs, screenshots, result bundles, machine identifiers and upstream inputs out of Git.

Keep `capabilities.json`, API comments, README examples and `Examples/Tags` aligned. Use MPL-2.0 for the library and verification code and MIT-0 for the Tags package and README code samples.
