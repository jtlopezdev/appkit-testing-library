#!/bin/bash
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
out="$1"
shift

# SwiftPM can write to stderr in the middle of a UTF-8 character on
# stdout. Keep both streams live and separate until the command and both
# copies finish. Descriptor 3 carries stdout past the inner stderr pipe.
result=0
{ "$@" 2>&1 1>&3 3>&- | tee "$out/stderr.log" >&2; } 3>&1 | tee "$out/stdout.log" || result=$?

# A missing final newline must not join a test record and a diagnostic.
{
    cat "$out/stdout.log"
    printf '\n'
    cat "$out/stderr.log"
} > "$out/console.log"
exit "$result"
