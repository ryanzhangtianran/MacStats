#!/bin/bash
# 构建 build/MacStats.app 并自检，只需 Command Line Tools。
set -euo pipefail
cd "$(dirname "$0")"
app=build/MacStats.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
build() { swiftc -O -parse-as-library -target arm64-apple-macosx14.0 "$@"; }
build Helper/FanHelper.swift Sources/SMC.swift -o "$app/Contents/Helpers/FanHelper" & helper=$!
build Sources/*.swift -o "$app/Contents/MacOS/MacStats"
wait $helper
codesign --force --sign - "$app/Contents/Helpers/FanHelper"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
"$app/Contents/MacOS/MacStats" --check
echo "$app"
