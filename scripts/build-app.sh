#!/bin/sh
# Builds Chakana.app from the ChakanaApp target and signs it for this Mac (ad hoc).
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product ChakanaApp
bin="$(swift build -c release --product ChakanaApp --show-bin-path)"
app="build/Chakana.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/ChakanaApp" "$app/Contents/MacOS/Chakana"
cp App/Info.plist "$app/Contents/Info.plist"
cp -R App/en.lproj App/es.lproj "$app/Contents/Resources/"
cp App/AppIcon.icns "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist" >/dev/null
codesign --force --sign - "$app"
echo "Built $app"
