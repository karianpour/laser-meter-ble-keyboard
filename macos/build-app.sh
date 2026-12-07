#!/bin/bash
# Build the distributable .app with the active macOS Swift toolchain.
set -euo pipefail
cd "$(dirname "$0")"
output="$PWD/build"
app="$output/Laser Meter Keyboard.app"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
contents="$work/Laser Meter Keyboard.app/Contents"
mkdir -p "$output" "$contents/MacOS" "$contents/Resources"

sdk=$(xcrun --sdk macosx --show-sdk-path)
for arch in arm64 x86_64; do
    xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library -O -whole-module-optimization \
        -sdk "$sdk" -target "$arch-apple-macosx13.0" -module-name LaserMeterKeyboard \
        -module-cache-path "$output/ModuleCache" Sources/*.swift -o "$work/$arch"
done
xcrun lipo -create "$work/arm64" "$work/x86_64" -output "$contents/MacOS/LaserMeterKeyboard"
cp ../internal/device/profiles.json Artwork/LaserMeter.icns Artwork/BGDLogo.png "$contents/Resources/"
cp Info.plist "$contents/Info.plist"
plutil -replace CFBundleExecutable -string LaserMeterKeyboard "$contents/Info.plist"
plutil -replace CFBundleIdentifier -string org.lasermeter.keyboard "$contents/Info.plist"
plutil -replace CFBundleName -string 'Laser Meter Keyboard' "$contents/Info.plist"
plutil -replace LSMinimumSystemVersion -string 13.0 "$contents/Info.plist"
codesign --force --sign "${LASER_METER_SIGNING_IDENTITY:--}" --options runtime "$work/Laser Meter Keyboard.app"
ditto "$work/Laser Meter Keyboard.app" "$app"
codesign --verify --strict "$app"
echo "$app"
