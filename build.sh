#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/Circuits.iconset
cache="$PWD/.build/modules"
swiftc -module-cache-path "$cache" Tools/Icon.swift -o .build/mark
.build/mark .build/Circuits.iconset
arch="$(uname -m)"
compile=()
sign=()
if [[ "${SANDBOXED:-1}" == 1 ]]; then
    compile+=(-D SANDBOXED)
    sign+=(--entitlements Resources/Circuits.entitlements)
fi
swiftc -O -whole-module-optimization -target "$arch-apple-macosx15.0" -module-name Circuits -module-cache-path "$cache" ${compile[@]+"${compile[@]}"} Sources/Circuits/*.swift -o .build/Circuits
app="${APP_PATH:-Circuits.app}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/Circuits "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string net.artifiction.circuits "$app/Contents/Info.plist"
cp .build/Circuits.icns Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist" Resources/Circuits.entitlements Resources/PrivacyInfo.xcprivacy
codesign --force --sign - --options runtime --identifier net.artifiction.circuits ${sign[@]+"${sign[@]}"} "$app"
codesign --verify --deep --strict "$app"
echo "Built $PWD/$app"
