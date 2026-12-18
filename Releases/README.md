<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Replacement confidence by release

**How often did a hidden test stay green when a visible test caught a defect?** In the [17 paired reference workflows](../Verification/README.md#scope-of-the-evidence), zero of 121 injected defects. This is a count for a fixed set of shared assertions. It excludes the supplementary probes and cannot predict an arbitrary application’s miss rate.

See the [latest GitHub release](https://github.com/jtlopezdev/appkit-testing-library/releases/latest) for its tested commit, per-driver results and replay checks. [Download the report and manifest](#check-a-release-download) to verify the evidence.

## 0.5.0

See the [upgrade notes](0.5.0.md) and [release assets](https://github.com/jtlopezdev/appkit-testing-library/releases/tag/0.5.0). The new per-test table groups changed observations by defect. The [Moon Rabbit follow-up](../Verification/MoonRabbit/Followup.md) compares two sets of application tests on 0.4.0. Its four additional detections measure the revised tests.

## 0.4.0

The [0.4.0 release report](https://github.com/jtlopezdev/appkit-testing-library/releases/tag/0.4.0) identifies the tested commit, the fresh comparison and the three macOS replay jobs. See the [upgrade notes](0.4.0.md) for size negotiation, fit estimates, announcement recording and the optional Swift Testing product.

In a [separate development comparison](../Verification/README.md#migration-comparison-results) on macOS 27.3, both drivers distinguished seven of eight defects. Only the component test detected a one-point view overlap. The accessibility frames remained apart. The four Save checks used an instrumented model and outgoing requests. Keep these results separate from the 121 shared defects in the release report.

## 0.3.0

[0.3.0](https://github.com/jtlopezdev/appkit-testing-library/releases/tag/0.3.0) shipped at [`b76bf3c`](https://github.com/jtlopezdev/appkit-testing-library/commit/b76bf3c805af9829415c62b063ce4062f0f9ff37). See the [upgrade notes](0.3.0.md) for changes to layout, queries and diagnostics.

- **Fresh comparisons** Two runs each on macOS 15, 26 and 27 produced [six reports at the published revision](#foreground-runs-at-the-030-tag). The macOS 26 pair includes the independent check and release run. The other four reports were collected after release.
- **Replay** At that commit, [macOS 15.8.3](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50113996414/job/154536131561) and [26.7.3](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50113996414/job/154536127718) used Xcode 26.3. [macOS 27.0.1](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50113996414/job/154536127044) used Xcode 27.2. Each job passed 750/750 tests in each of three configurations, 21/21 Tags tests under both schedules, 12 replays and six compatibility comparisons.
- **Defects** Each run matched 5,165 ordered observations per driver. Both drivers caught 121 defects, visible only 0, hidden only 0, neither 0. The repeat covers the same cases.
- **Visible coverage** The reference applications exercise 17 workflows. Keep application-level tests for routing, window focus, rendering and system input.
- **Differences** Supplementary TextKit 2 checks differed at 16 of 288 checkpoints. [Other limits](#where-the-shared-cases-stop) still apply.

The [development comparisons](Development-0.3.0.md) identify the earlier commits tested with Moon Rabbit and the reference application. They are separate from the release measurement.

### Foreground runs at the 0.3.0 tag

Each completed run on 17 December 2026 UTC used a clean checkout of `b76bf3c` on a separate Apple Silicon Mac. The [reports and original SHA-256 manifests](../Verification/Evidence/b76bf3c/) are ordered by report time within each pair. They cover the [same 121 defects in 17 workflows](../Verification/README.md#defects-caught-by-workflow). Changes since 0.3.0 have a separate [local comparison of eight defects](../Verification/README.md#migration-comparison-results).

| macOS and build | Xcode and Swift | Run A | Run B | Runtime warnings per run | Strict pair review |
| --- | --- | --- | --- | --- | --- |
| 15.8.3 (24H241) | 26.3 (17C529), 6.2.4 | [A](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50150042796) | [B](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50150005952) | Unknown | Blocked by missing counts |
| 26.7.3 (25G342) | 26.3 (17C529), 6.2.4 | [Independent](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50117256548) | [Release](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50123601847) | 1 from the result bundle | Passed |
| 27.0.1 (26A434) | 27.2 (27B52), 6.4.2 | [A](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50150054096/job/154645038647) | [B, retry](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50150031837/job/154669912330) | 1 from the summary | Passed |

The [first attempt at run B on macOS 27](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50150031837/job/154644956911) passed the desktop probe but XCUITest reported no process for the reference app at `app.launch()`. It produced no paired report. That attempt is inconclusive and excluded from the counts.

Within each pair only the completion time differed. Against the [earlier reports at `f70d386`](../Verification/Evidence/f70d386/) from the same system, only the time and revision differed. Missing warning counts on 15 remain unknown even when every observation matches.

**All three system pairs passed compatibility review.** This allows only the [previously measured differences](../Verification/README.md#check-compatibility-across-recorded-environments). The stepper parent was hittable only on 15. The supplementary Touch Bar finding appeared on 15 and 26. Strict `--across-os` review requires known warning counts and matching toolchains. The pairs involving 15 lack warning counts, and 26 and 27 used different Xcode and Swift versions.

To recheck two systems without operating the desktop, keep the tagged commit in local Git history and run this from the package root.

```sh
./Verification/replay.sh --compatibility \
    Verification/Evidence/b76bf3c/macos-15.8.3-xcode-26.3-{a,b}.json \
    Verification/Evidence/b76bf3c/macos-26.7.3-xcode-26.3-{a,b}.json
```

Substitute `Verification/Evidence/b76bf3c/macos-27.0.1-xcode-27.2-{a,b}.json` for either pair to include macOS 27. For a strict repeat on one system use `--pair` with just its two reports.

## Earlier releases

| Revision | Fresh foreground at that revision | Hidden replay against older foreground runs | Both caught | Visible only | Hidden only | Neither |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Reference inputs `32336a8`, `f70d386` | 12 runs total | — | 121 | 0 | 0 | 0 |
| [0.1.0](0.1.0.md#verification) | [A](../Verification/Evidence/92e6625/a.json) and [B](../Verification/Evidence/92e6625/b.json) after release | [12 recordings per system](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49958079684) | 121 | 0 | 0 | 0 |
| [0.2.0](0.2.0.md#verification) | [A](../Verification/Evidence/bc14801/a.json) and [B](../Verification/Evidence/bc14801/b.json) after release | [12 recordings per system](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49973489853) | 121 | 0 | 0 | 0 |

Each row counts the same cases once. A replay compares new hidden output to recorded visible output. A release with only replay has **no measured fresh miss rate**. Each paired run covers 5,165 ordered observations per driver.

### Tested systems for 0.1.0 and 0.2.0

The original release jobs ran hidden tests. Each job verified all selected tests, all 12 replays and six compatibility comparisons. The jobs used the same three configurations as the [original visible recordings](../Verification/README.md#scope-of-the-evidence).

| macOS on Apple Silicon | Xcode | Swift | 0.1.0 checks | 0.2.0 checks |
| --- | --- | --- | --- | --- |
| 15.8.3 (24H241) | 26.3 (17C529) | 6.2.4 | [704/704](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49958079684/job/153986308837) | [716/716](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49973489853/job/154037192071) |
| 26.7.3 (25G342) | 26.3 (17C529) | 6.2.4 | [704/704](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49958079684/job/153986308810) | [716/716](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49973489853/job/154037192402) |
| 27.0.1 (26A434) | 27.2 (27B52) | 6.4.2 | [704/704](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49958079684/job/153986308850) | [716/716](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/49973489853/job/154037192460) |

Counts are per run under serial Debug, default scheduling and Release. All six jobs also completed 21/21 Tags tests under both schedules.

On 17 December 2026 UTC, two independent foreground runs at **each original tag** passed strict same-revision review on arm64 macOS 27.3 (26C62), Xcode 27.3 (27C47) and Swift 6.4.4. Each run reported one priority-inversion warning. The stacks included pending text checking and first-responder resignation. That evidence alone cannot identify a cause.

## Check a release download

New releases also provide `report.defects.md`, a table of the two collecting tests and the observation keys that changed for each defect. Each driver runs all scenarios in one method. A detection requires the expected difference against the healthy workflow. An incomplete or mismatched comparison stops publication and stays separate from the counts. For a comparison of individual application methods see [Moon Rabbit](../Verification/MoonRabbit/Followup.md).

Keep the original `report.json` and `report.sha256` together. From this package with the measured commit in local Git history, run `./Verification/replay.sh --report /path/to/report.json`. This checks the manifest, reference sources and a fresh hidden run against one saved comparison. It leaves the desktop alone. A separate foreground collection is needed to check repeatability.

## Recheck a pair

Use a checkout with the measured commit in local Git history. From the package root, run the following for 0.1.0. Substitute `bc14801` for 0.2.0. This checks the original manifests and compares a fresh hidden run with both saved reports, including the separate probes. It leaves the desktop alone.

```sh
./Verification/replay.sh --pair Verification/Evidence/92e6625/a.json Verification/Evidence/92e6625/b.json
```

Expect `REPEAT  All ordered steps and separate probes match in both reports.` The standard `make replay` matrix continues to use the 12 recordings from the two original input revisions.

## Development builds for 0.3.0

[The development report](Development-0.3.0.md#fresh-foreground-comparisons) includes two fresh foreground comparisons on macOS 26 at `ed047db` after review and two on macOS 27 at `1e5c6eb` before review. Both pairs passed strict repeatability within their own environment. To recheck either pair, substitute its commit prefix in the [pair command](#recheck-a-pair).

In [Moon Rabbit](../Verification/MoonRabbit/README.md) at `1e5c6eb`, XCUITest alone caught 2 of 7 deliberately chosen defects. Both involved application routing. Both drivers caught the five isolated component defects. The hidden rerun at `ed047db` reproduced all eight component rows, including the healthy control. These counts are separate from the reference workflows.

## Where the shared cases stop

A direct accessibility press missed a mouse-specific failure. A local shortcut could not exercise application menu fallback. Window routing changed Undo. The supplementary TextKit 2 Undo study had 16 differences in 288 observations. A center click can place the caret where focusing alone selects the entire field. Keep visible tests for these paths, actual rendering, pointer tracking, gestures, complex input, system accessibility and window management. Stepper parent hits and audit findings differed across systems. Missing warning counts on macOS 15 prevent strict repeatability. No OS pair has passed strict cross-version review.

## Publishing a report

Use the [release labels](../README.md#publishing-a-release) on the PR. **Release** checks the selection when a PR opens, changes or gets relabeled. The preview shows the requested change and version options based on the current release. Reviewers should check behavior and platform requirements. Software can detect many changes to declarations but cannot infer the intent of an interaction.

- **Package changes** include `Sources/`, `Plugins/`, `Package.swift` and version-specific manifests at the package root. Other changes alone skip publication. A change to the root manifest requires at least a minor release.
- **Multiple merges** use the highest requested bump among eligible PRs since the last published tag. A failed push can be included in a later successful release. A PR marked `release:none` does not request a release or appear in generated notes. Its code remains on `main` and will be included in the next tag. Direct pushes without an associated PR do not request a release.
- **Migration guidance** belongs in the PR description for features and breaking changes. GitHub links the merged PRs from the release. To add reviewed guidance directly to the release, include `Releases/<version>.md` with the five verification bullets in [0.3.0](0.3.0.md#verification). Identify measurements by revision and keep development evidence separate. Update the installation example and [recipe test](../Tests/VerificationTests/RecipeTests.swift) together if the recommended dependency range changes.

### What the workflow checks

1. The [macOS workflow](../.github/workflows/macos.yml) [calls Release](https://docs.github.com/en/actions/reference/workflows-and-actions/reusing-workflow-configurations) with the same commit after every Mac job passes on a push to `main`. GitHub [queues releases](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency) so that one job selects and publishes a version at a time. Already released revisions and net reverts are skipped.
2. [Release Drafter](https://github.com/release-drafter/release-drafter/tree/v8.0.0#version-resolver) runs in read-only mode with a [version policy](../.github/release-drafter.yml) scoped to package files. Only merged PRs count. [SwiftPM](https://docs.swift.org/main/documentation/packagemanagerdocs/releasingpublishingapackage/) requires a full numeric version. SwiftPM’s `diagnose-api-breaking-changes` compares all patches and, starting at 1.0, minor releases with the last published commit.
3. Every release runs a desktop probe and a fresh hidden and visible comparison on an exclusive hosted Mac. The job checks the clean revision, original manifest and shared defect results. The normal package checks stay quiet.
4. Only the release publishing job can write repository contents. On Ubuntu without a checkout, GitHub’s [artifact action](https://github.com/actions/download-artifact/tree/v8.0.2) downloads the exact artifact ID and fails on a digest mismatch. The job rechecks the previous release and tag before creating a new tag. SwiftPM can resolve that tag as soon as it exists.
5. [GitHub CLI](https://cli.github.com/manual/gh_release_create) publishes with `--verify-tag` and [GitHub-generated notes](../.github/release.yml). The release includes the exact SHA, replay link and measured results. The job compares all three public downloads with the originals. Follow the [main push](https://github.com/jtlopezdev/appkit-testing-library/actions/workflows/macos.yml) through publication.

### Recovering a failed run

- **Before tagging** Fix a failing check or use **Re-run failed jobs** on the `main` push for a transient runner issue. **Re-run all jobs** recomputes the version against current tags. The workflow skips commits already covered by a release.
- **After tagging** Check the target against the tested SHA and inspect the draft or published release, notes and downloads. If needed, finish publishing from that same tag using the reviewed or generated notes and original validated files from the run. Never move, delete or recreate the tag, or regenerate a manifest to make it match. A tag ahead of the latest published release blocks the next automatic publication.
