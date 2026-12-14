#!/bin/bash
set -euo pipefail
# Run at the package root. Include the report and both Xcode targets, omitting
# developer-local state and the hidden driver. An optional revision reads blobs
# from Git, so regenerating a sidecar cannot make an old report current.
export LC_ALL=C
roots=(Tests/VerificationTests/{Form,Shared} Verification/{App,UITests,Reference.xcodeproj})
shasum -a 256 < "$1"
if [[ $# -eq 2 ]]; then
    git ls-tree -r --name-only "$2" -- "${roots[@]}" | sort |
        while IFS= read -r source; do
            hash="$(git cat-file blob "$2:$source" | shasum -a 256 | cut -d ' ' -f 1)"
            printf '%s  %s\n' "$hash" "$source"
        done
else
    find "${roots[@]}" -name xcuserdata -prune -o -type f ! -name .DS_Store -print |
        sort | while IFS= read -r source; do
            shasum -a 256 "$source"
        done
fi
