#!/bin/bash
# Measure the consumer examples in one process per configuration. Leave
# the ordinary consumer test target and its discovery results unchanged.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
# Tags already declares a path dependency on the directory two levels up.
package="$(mktemp -d "$PWD/.build/components.XXXXXXXX")"
echo "Temporary consumer under $package"
cp -R Examples/Tags/{Package.swift,Sources,Tests} "$package/"
cp Verification/ComponentTiming.swift "$package/Tests/TagsTests/"
for mode in debug release; do
    echo "Running the Tags component checks in $mode"
    ./Verification/test.sh -c "$mode" --package-path "$package" \
        --filter 'measuringFreshComponents|startIncrementalSearchAfterEarlierWork'
done
# Keep the build and logs for inspection on failure.
rm -rf -- "$package"
