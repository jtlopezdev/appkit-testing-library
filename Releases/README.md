<!--
SPDX-FileCopyrightText: 2026 AppKitTesting contributors
SPDX-License-Identifier: MPL-2.0
-->

# Replacement confidence by release

**How often did a hidden test stay green when a visible test caught a defect?** In the [17 paired reference workflows](../Verification/README.md#scope-of-the-evidence), zero of 121 injected defects. This is a count for a fixed set of shared assertions. It excludes the supplementary probes and cannot predict an arbitrary application’s miss rate.

| Revision | Fresh foreground at that revision | Hidden replay against older foreground runs | Both caught | Visible only | Hidden only | Neither |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Reference inputs `32336a8`, `f70d386` | 12 runs total | — | 121 | 0 | 0 | 0 |
| [0.1.0](0.1.0.md#verification) | None | 12 recordings per system | 121 | 0 | 0 | 0 |
| [0.2.0](0.2.0.md#verification) | None | 12 recordings per system | 121 | 0 | 0 | 0 |

Each row counts the same cases once. A replay compares new hidden output to recorded visible output. A release with only replay has **no measured fresh miss rate**. Each original pair covered 5,165 ordered observations per driver. The [original builds and CI links](../Verification/README.md#scope-of-the-evidence) cover macOS 15.8.3 and 26.7.3 with Xcode 26.3 and macOS 27.0.1 with Xcode 27.2. The release replay jobs used macOS 15 and 26 with Xcode 26.3, and macOS 27 with Xcode 27.2.

## Where the shared cases stop

A direct accessibility press missed a mouse-specific failure. A local shortcut could not exercise application menu fallback. Window routing changed Undo. The supplementary TextKit 2 Undo study had 16 differences in 288 observations. A center click can place the caret where focusing alone selects the entire field. Keep visible tests for these paths, actual rendering, pointer tracking, gestures, complex input, system accessibility and window management. Stepper parent hits and audit findings differed across systems. Missing warning counts on macOS 15 prevent strict repeatability. No OS pair has passed strict cross-version review.

## Publishing a report

The manual Release workflow appends the exact release SHA and a link to its successful macOS push checks. Select **compare** to collect a fresh pair on an exclusive hosted Mac before tagging. The job checks the revision and original manifest, then summarizes the paired validator’s result. A missing or mismatched requested comparison blocks publication. Leaving the option off explicitly reports that no pair was requested. Review the release notes separately for supplementary differences, unsupported interactions and independent consumer evidence. Never label a pre-release measurement as a fresh run at a different release commit.
