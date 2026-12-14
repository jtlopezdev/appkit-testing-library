#!/bin/bash
set -euo pipefail
# Run at the package root. Include the recorded bytes and every source used by
# either Xcode target. Omit developer-local Xcode state and the hidden driver.
export LC_ALL=C
shasum -a 256 < "$1"
find Tests/VerificationTests/{Form,Shared} Verification/{App,UITests,Reference.xcodeproj} \
    -name xcuserdata -prune -o -type f ! -name .DS_Store -print |
    sort | while IFS= read -r source; do
        shasum -a 256 "$source"
    done
