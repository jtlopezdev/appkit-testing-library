#!/bin/bash
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
root="$(cd "$here/../.." && pwd -P)"
usage() {
    echo "Usage: check.sh [--visible] [--fault prefix|restored|stale] PATH_TO_TRANSMISSION_SOURCE" >&2
    exit 2
}
visible=0
fault=""
if [[ "${1:-}" == --visible ]]; then visible=1; shift; fi
if [[ "${1:-}" == --fault ]]; then
    case "${2:-}" in
        prefix|restored|stale) fault="$2"; shift 2 ;;
        *) usage ;;
    esac
fi
if [[ $# != 1 || ! -d "$1/macosx" ]]; then usage; fi
source="$(cd "$1" && pwd -P)"
mkdir -p "$root/.build"
work="$(mktemp -d "$root/.build/independent.XXXXXXXX")"
echo "Checking two Transmission controllers under $work"
cd "$work"
mkdir -p macosx licenses
cp "$source"/macosx/{FileRenameSheetController.{h,mm,xib},URLSheetWindowController.{h,mm},URLSheetWindow.xib} macosx/
cp "$source/licenses/mit.txt" licenses/
shasum -a 256 -c "$here/Inputs.sha256"

# A private copy of the original application target. No Transmission
# dependencies, build scripts, code signing identities or settings are used.
form="$work/Tests/VerificationTests/Form"
shared="$work/Tests/VerificationTests/Shared"
mkdir -p "$form" "$shared"
cp macosx/* "$here"/Support/* "$form/"
cp "$here/Shared/Trace.swift" "$shared/"

# Inject one defect only in the disposable build copy. The input sources and
# checksums stay intact. The separate verifier requires the predicted effects.
validate=(./validate)
if [[ -n "$fault" ]]; then
    echo "Negative control. Injecting $fault."
    validate+=(--fault "$fault")
    case "$fault" in
        prefix)
            sed -i '' 's/string\.length == NSMaxRange/string.length < NSMaxRange/' "$form/URLSheetWindowController.mm"
            ;;
        restored)
            sed -i '' 's/:self\.originalName\];/:self.originalName.uppercaseString];/' "$form/FileRenameSheetController.mm"
            ;;
        stale)
            sed -i '' '/renameFileNode:/s/withName:self\.inputField\.stringValue/withName:self.originalName/' "$form/FileRenameSheetController.mm"
            ;;
    esac
fi

target="$(uname -m)-apple-macosx15.0"
clang=(xcrun clang++ -target "$target" -std=c++17 -fobjc-arc -fmodules -I "$form")
swift=(xcrun swiftc -target "$target" -parse-as-library -swift-version 6 -warnings-as-errors)

bundle="$work/Hidden.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
plutil -create xml1 "$bundle/Info.plist"
plutil -insert CFBundleIdentifier -string local.appkittesting.hiddenstudy "$bundle/Info.plist"
plutil -insert CFBundleExecutable -string Hidden "$bundle/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$bundle/Info.plist"
plutil -insert LSBackgroundOnly -bool YES "$bundle/Info.plist"
# Only the hidden build creates the backing window immediately. A deferred
# nib window can accept edits without the events identifying that window.
# The visible app still compiles the original form.
mkdir HiddenForms
for file in "$form"/*.xib; do
    copy="HiddenForms/$(basename "$file")"
    sed 's/<window title=/<window deferred="NO" title=/' "$file" > "$copy"
    [[ "$(grep -c '<window deferred="NO"' "$copy")" == 1 ]] || {
        echo "Expected one nondeferred window in each hidden form." >&2
        exit 1
    }
    xcrun ibtool --compile "$bundle/Resources/$(basename "$copy" .xib).nib" "$copy"
done
for file in "$form"/*.mm "$here/Quiet/Capture.mm"; do
    "${clang[@]}" -c "$file" -o "$(basename "$file" .mm).o"
done
"${swift[@]}" -emit-module -emit-library -module-name AppKitTesting -package-name AppKitTestingLibrary \
    "$root"/Sources/AppKitTesting/*.swift -o "$work/libAppKitTesting.dylib"
"${swift[@]}" -I "$work" -L "$work" -lAppKitTesting -lc++ -Xlinker -rpath -Xlinker "$work" \
    -Xcc -I -Xcc "$form" -import-objc-header "$here/Quiet/Capture.h" \
    "$here"/Quiet/Quiet.swift "$shared"/Trace.swift ./*.o -o "$bundle/MacOS/Hidden"
"${swift[@]}" "$here"/Validate.swift "$shared"/Trace.swift \
    "$root"/Tests/VerificationTests/Contract/{Discrepancy,UISummary}.swift -o validate
"$bundle/MacOS/Hidden" "$work/hidden.json"
"${validate[@]}" hidden.json
if [[ -n "$fault" ]]; then
    if ./validate hidden.json > healthy-check.log 2>&1; then
        echo "The healthy verifier missed $fault." >&2
        exit 1
    else
        status=$?
        [[ $status == 1 ]] && grep -q '^Independent comparison failed' healthy-check.log || exit 1
    fi
fi
if [[ "$visible" == 0 ]]; then exit 0; fi

# Build an independent app and UI test target from a copy of the reference
# project. Add a resources phase for the two nibs. Leave the original alone.
project=Verification/Reference.xcodeproj
mkdir -p "$project/xcshareddata/xcschemes"
cp -R "$here"/{App,UITests} Verification/
cp "$root/$project/FixtureInfo.plist" "$project/"
cp "$root/$project/xcshareddata/xcschemes/Reference.xcscheme" "$project/xcshareddata/xcschemes/"
sed -e 's/local.appkittesting.reference/local.appkittesting.sheetstudy/g' \
    -e 's/buildPhases = (AC0000000000000000000021);/buildPhases = (AC0000000000000000000021, AC0000000000000000000023);/' \
    -e '/AC0000000000000000000021 = { isa = PBXSourcesBuildPhase/i\
        AC0000000000000000000023 = { isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };' \
    "$root/$project/project.pbxproj" > "$project/project.pbxproj"
echo "Visible comparison starting. XCUITest will use the screen, pointer and keyboard."
if ! xcodebuild -project "$project" -scheme Reference -destination "platform=macOS,arch=$(uname -m)" \
    -parallel-testing-enabled NO -derivedDataPath "$work/DerivedData" -resultBundlePath "$work/visible.xcresult" \
    -only-testing:AppKitReferenceUITests/SheetTests/testSheets \
    'OTHER_LDFLAGS=$(inherited) -framework AppKit' CLANG_ENABLE_OBJC_ARC=YES 'HEADER_SEARCH_PATHS=$(SRCROOT)/../Tests/VerificationTests/Form' \
    test > xcodebuild.log 2>&1; then
    tail -n 40 xcodebuild.log >&2
    exit 1
fi
echo "The desktop is free."
xcrun xcresulttool get test-results summary --path visible.xcresult > summary.json
xcrun xcresulttool export attachments --path visible.xcresult --output-path attachments \
    --filter '*controller-observations*'
exports=(attachments/*-*.json)
if [[ ${#exports[@]} != 1 || ! -s "${exports[0]}" ]]; then
    echo "Expected one exported controller trace." >&2
    exit 1
fi
"${validate[@]}" hidden.json "${exports[0]}" \
    "macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion))" "$(uname -m)"
