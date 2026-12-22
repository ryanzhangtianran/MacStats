#!/bin/bash
# 构建 build/MacStats.app 并自检，只需 Command Line Tools。加参数 dmg 时再打包成安装用的 .dmg。
set -euo pipefail
cd "$(dirname "$0")"
app=build/MacStats.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
build() { swiftc -O -parse-as-library -target arm64-apple-macosx14.0 "$@"; }
build Helper/FanHelper.swift Sources/SMC.swift -o "$app/Contents/Helpers/FanHelper" & helper=$!
build Sources/*.swift -o "$app/Contents/MacOS/MacStats"
wait $helper
cp Info.plist "$app/Contents/"
cp icon/AppIcon.icns "$app/Contents/Resources/"

# 有 Apple Development 证书就用它签名，否则用临时签名。
identity=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
xattr -cr "$app"
codesign --force --sign "${identity:--}" "$app/Contents/Helpers/FanHelper"
codesign --force --sign "${identity:--}" "$app"
codesign --verify --deep --strict "$app"
"$app/Contents/MacOS/MacStats" --check
echo "$app"

if [ "${1:-}" = dmg ]; then
    version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
    dmg="build/MacStats-$version-macos-arm64.dmg"
    staging=$(mktemp -d)
    trap 'rm -rf "$staging"' EXIT
    cp -R "$app" "$staging/"
    ln -s /Applications "$staging/Applications"
    hdiutil create -quiet -ov -format UDZO -fs APFS -volname MacStats -srcfolder "$staging" "$dmg"
    echo "$dmg"
fi
