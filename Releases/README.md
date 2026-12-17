<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Replacement confidence by release

**How often did a hidden test stay green when a visible test caught a defect?** In the [17 paired reference workflows](../Verification/README.md#scope-of-the-evidence), zero of 121 injected defects. This is a count for a fixed set of shared assertions. It excludes the supplementary probes and cannot predict an arbitrary application’s miss rate.

## 0.3.0

The [release notes](0.3.0.md) explain what the new checks cover. The [published release](https://github.com/jtlopezdev/appkit-testing-library/releases/tag/0.3.0) lists the exact commit, foreground results and defect counts under **Release commit**. Follow its replay link for the macOS 15, 26 and 27 jobs and their Xcode versions. Download the report and manifest together to [check the recording](#check-a-release-download).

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

The manual Release workflow appends the exact release SHA and a link to its successful macOS push checks. Select **compare** to collect a fresh hidden and visible pair on an exclusive hosted Mac before tagging. The job checks the revision, original manifest and shared workflow results. It adds the counts to the notes and attaches `report.json` and `report.sha256` to the release. The publishing job verifies both files against the collecting job’s digest before creating a tag.

A missing or mismatched requested comparison blocks publication. Leaving the option off explicitly reports that no pair was requested. Review the release notes separately for supplementary differences, unsupported interactions and independent consumer evidence. Never label a pre-release measurement as a fresh run at a different release commit.
