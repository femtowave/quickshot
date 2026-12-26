#!/bin/bash
# Build build/QuickShot.app and a disk image. "./build.sh test" runs the tests.
set -euo pipefail
cd "$(dirname "$0")"
if [[ "${1:-}" == test ]]; then exec swift test; fi

archs=(--arch arm64 --arch x86_64)
swift build -c release "${archs[@]}"
bin="$(swift build -c release "${archs[@]}" --show-bin-path)/QuickShot"

out=../build/mac
app="$out/QuickShot.app"
rm -rf "$out"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/QuickShot"
cp ../docs/images/quickshot-dawn.png "$app/Contents/Resources/Dawn.png"
cp Info.plist "$app/Contents/Info.plist"

# Reuse the Windows icon.
icons="$out/QuickShot.iconset"
mkdir "$icons"
sips -s format png ../QuickShot.ico --out "$out/icon.png" >/dev/null
for size in 16 32 128 256 512; do
  sips -z $size $size "$out/icon.png" --out "$icons/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$out/icon.png" --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/QuickShot.icns"
rm -rf "$icons" "$out/icon.png"

# Ad-hoc by default. Set SIGN_IDENTITY to a Developer ID to sign for distribution.
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --entitlements QuickShot.entitlements --sign "$SIGN_IDENTITY" "$app"
else
  codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"

stage="$out/stage"
mkdir "$stage"
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname QuickShot -srcfolder "$stage" -format UDZO "$out/QuickShot-macOS.dmg"
rm -rf "$stage"
echo "Built $app and $out/QuickShot-macOS.dmg"
