#!/bin/bash
# Builds "build/Desk Buddy.app". Needs only the Xcode command line tools.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Desk Buddy.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# one binary for Apple Silicon and Intel Macs
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" Sources/*.swift -o "$TMP/DeskBuddy-$arch"
done
lipo -create "$TMP/DeskBuddy-arm64" "$TMP/DeskBuddy-x86_64" -output "$APP/Contents/MacOS/DeskBuddy"

cp Info.plist "$APP/Contents/Info.plist"
cp Resources/* "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null 2>&1

echo "Built $APP"
echo "Run it with:  open \"$APP\""
