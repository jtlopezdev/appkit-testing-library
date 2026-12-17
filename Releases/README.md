<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Replacement confidence by release

**How often did a hidden test stay green when a visible test caught a defect?** In the [17 paired reference workflows](../Verification/README.md#scope-of-the-evidence), zero of 121 injected defects. This is a count for a fixed set of shared assertions. It excludes the supplementary probes and cannot predict an arbitrary application’s miss rate.

See the [latest GitHub release](https://github.com/jtlopezdev/appkit-testing-library/releases/latest) for its tested commit, per-driver results and replay checks. [Download both files](#check-a-release-download) to verify the evidence.

## 0.3.0

[0.3.0](https://github.com/jtlopezdev/appkit-testing-library/releases/tag/0.3.0) shipped at [`b76bf3c`](https://github.com/jtlopezdev/appkit-testing-library/commit/b76bf3c805af9829415c62b063ce4062f0f9ff37). See the [upgrade notes](0.3.0.md) for changes to layout, queries and diagnostics.

- **Fresh comparisons** Both the [independent run](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50117256548) and the [release run](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50123601847) used arm64 macOS 26.7.3, Xcode 26.3 and Swift 6.2.4. Their reports differed only in the timestamp. Each recorded one runtime warning.
- **Replay** At that commit, [macOS 15.8.3](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50113996414/job/154536131561) and [26.7.3](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50113996414/job/154536127718) used Xcode 26.3. [macOS 27.0.1](https://github.com/jtlopezdev/appkit-testing-library/actions/runs/50113996414/job/154536127044) used Xcode 27.2. Each job passed 750/750 tests in each of three configurations, 21/21 Tags tests under both schedules, 12 replays and six compatibility comparisons.
- **Defects** Each run matched 5,165 ordered observations per driver. Both drivers caught 121 defects, visible only 0, hidden only 0, neither 0. The repeat covers the same cases.
- **Visible coverage** The reference applications exercise 17 workflows. Keep application-level tests for routing, window focus, rendering and system input.
- **Differences** Supplementary TextKit 2 checks differed at 16 of 288 checkpoints. [Other limits](#where-the-shared-cases-stop) still apply.

The [development comparisons](Development-0.3.0.md) identify the earlier commits tested with Moon Rabbit and the reference application. They are separate from the release measurement.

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

Open **Release** in the PR checks to preview the version. The [macOS workflow](../.github/workflows/macos.yml) calls the [release workflow](../.github/workflows/release.yml) after all three Mac jobs pass on a push to `main`. Find publication and its downloads in that same [Actions run](https://github.com/jtlopezdev/appkit-testing-library/actions/workflows/macos.yml).

| Change since the latest stable tag | What to include in the PR | Result |
| --- | --- | --- |
| No net package change in `Sources/`, `Plugins/` or the root package manifests | Nothing extra | Skip publication, including on reruns of a published commit. |
| Compatible fix on the current 0.x line | A clear PR title. Optional reviewed patch notes in `Releases/<version>.md`. | Increment the patch number. SwiftPM checks for API breaks against the published commit. |
| New minor series, changed contract or root manifest | Update the installation example and [recipe test](../Tests/VerificationTests/RecipeTests.swift) to the next minor floor. Include `Releases/<version>.md`. | Advance one minor and start at patch zero. |

For example, after 0.3.0 a compatible fix ships as 0.3.1. For a new API or changed interaction semantics, set the tested floor to 0.4.0 and include `Releases/0.4.0.md` with the implementation. Document upgrades and the five verification bullets in [0.3.0](0.3.0.md#verification). Identify measurements by revision and distinguish fresh comparisons from replay. Changes to the manifest require this review because they can affect toolchains, platforms or dependencies. SwiftPM can catch removed declarations. Reviewers must still check behavior and compatibility. The 0.x policy never promotes the library to 1.0 automatically.

### What the workflow checks

1. GitHub [reuses the workflow](https://docs.github.com/en/actions/reference/workflows-and-actions/reusing-workflow-configurations) with the tested push’s SHA. Only a successful push to `main` in this repository qualifies. [Queued release jobs](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency) select versions one at a time. A later successful push includes any still-unreleased package changes. Older commits already covered by a tag are skipped.
2. Before publishing a patch, `swift package diagnose-api-breaking-changes` checks the candidate against the last released revision. Every automatic release runs the desktop probe and a fresh paired comparison on an exclusive hosted Mac. The job verifies the clean revision, original manifest and shared defect results. The package's normal checks stay quiet.
3. Only the publishing job has write access. It runs on Ubuntu without checking out the repository. GitHub’s [artifact action](https://github.com/actions/download-artifact/tree/v8.0.2) downloads the exact artifact ID and fails on a digest mismatch. The job rechecks the previous tag before creating a new numeric tag. [SwiftPM consumes that tag](https://docs.swift.org/main/documentation/packagemanagerdocs/releasingpublishingapackage/), so every prepublication check happens first.
4. [GitHub CLI](https://cli.github.com/manual/gh_release_create) publishes with `--verify-tag` and [generated release notes](https://docs.github.com/en/repositories/releasing-projects-on-github/automatically-generated-release-notes) since the previous tag. The release includes any reviewed guidance, the exact SHA and replay link. The job compares both public downloads with the originals. No extra release PR, personal token or local desktop session is needed.

### Recovering a failed run

- **Before tagging** Fix a failing check or use **Re-run failed jobs** on the `main` push for a transient runner issue. **Re-run all jobs** recomputes the version against current tags. The workflow skips commits already covered by a release.
- **After tagging** Check the target against the tested SHA and inspect the draft or published release, notes and downloads. If needed, finish publishing from that same tag using the reviewed or generated notes and original validated files from the run. Never move, delete or recreate the tag, or regenerate a manifest to make it match. A tag ahead of the latest published release blocks the next automatic publication.
