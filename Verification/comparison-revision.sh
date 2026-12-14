#!/bin/bash
# Run at the package root. With no argument, print the starting commit.
# With a commit, require the same clean checkout. Neither mode touches the UI.
set -euo pipefail

if ! root="$(git rev-parse --show-toplevel 2>/dev/null)" || [[ "$root" != "$(pwd -P)" ]] ||
    ! revision="$(git rev-parse --verify 'HEAD^{commit}' 2>/dev/null)" ||
    [[ ! "$revision" =~ ^[0-9a-f]{40}$ ]]; then
    printf 'Comparison requires a Git checkout of this package with a committed revision.\n' >&2
    exit 1
fi
if ! changes="$(git status --porcelain=v1 --untracked-files=all --ignore-submodules=none)" ||
    [[ -n "$changes" ]]; then
    printf 'Comparison requires a clean checkout. Check git status before trying again.\n' >&2
    exit 1
fi
if [[ $# -eq 0 ]]; then
    printf '%s\n' "$revision"
elif [[ "$revision" != "$1" ]]; then
    printf 'The Git revision changed during comparison. Start a new run.\n' >&2
    exit 1
fi
