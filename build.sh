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
# the version comes from the VERSION file; the build number is the number of commits, when this is a git checkout
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
cp Resources/* "$APP/Contents/Resources/"
# Sign with the local certificate if there is one (Tools/make-signing-cert.sh makes it): the app then has the
# same identity at every build, so macOS remembers the permissions you gave it. Otherwise sign ad hoc.
SIGNER="Desk Buddy Local Signing"
SIGNED="ad hoc"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGNER\"" \
   && codesign --force --sign "$SIGNER" "$APP" >/dev/null 2>&1; then
  SIGNED="$SIGNER"
else
  codesign --force --sign - "$APP" >/dev/null 2>&1
fi

echo "Built $APP ($VERSION, build $BUILD, signed: $SIGNED)"
echo "Run it with:  open \"$APP\""
