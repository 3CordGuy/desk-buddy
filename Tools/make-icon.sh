#!/bin/bash
# Draws the app icon (Tools/icon.swift) and packs it into Resources/AppIcon.icns.
# Needs only the Xcode command line tools.
set -euo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

swiftc -O Tools/icon.swift -o "$TMP/icon"
"$TMP/icon" "$TMP/icon.png"            # the full drawing, 1024 px
"$TMP/icon" "$TMP/small.png" small     # heavier strokes and less detail, for 16 and 32 px

SET="$TMP/AppIcon.iconset"
mkdir "$SET"
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    px=$((size * scale))
    if [ "$scale" = 1 ]; then name="icon_${size}x${size}.png"; else name="icon_${size}x${size}@2x.png"; fi
    if [ "$px" -le 32 ]; then src="$TMP/small.png"; else src="$TMP/icon.png"; fi
    sips -z "$px" "$px" "$src" --out "$SET/$name" >/dev/null
  done
done

mkdir -p Resources
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
