#!/bin/bash
# Native persistence/notification tests linked against the real app module.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
focus_derived_data="${1:-${TMPDIR:-/tmp}/daytimeline-shared-focus-derived}"
mkdir -p "$focus_derived_data"
if ! xcodebuild -project DayTimeline.xcodeproj -scheme DayTimeline -configuration Debug \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$focus_derived_data" \
    CODE_SIGNING_ALLOWED=NO build > "$focus_derived_data/shared-focus-build.log" 2>&1; then
    tail -50 "$focus_derived_data/shared-focus-build.log"
    exit 1
fi
focus_products="$focus_derived_data/Build/Products/Debug"
focus_binary_directory="$focus_products/DayTimeline.app/Contents/MacOS"
xcrun swiftc -parse-as-library -module-cache-path "$focus_derived_data/NativeTestModuleCache" \
    -I "$focus_products" Tests/Native/SharedFocusSyncTests.swift \
    "$focus_binary_directory/DayTimeline.debug.dylib" \
    -Xlinker -rpath -Xlinker "$focus_binary_directory" \
    -o "$focus_derived_data/SharedFocusSyncTests"
"$focus_derived_data/SharedFocusSyncTests"
