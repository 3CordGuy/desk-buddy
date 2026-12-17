#!/bin/bash
# Builds the app and zips it, with a note on how to open it, as "dist/Desk Buddy.zip" to send to someone.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh >/dev/null
rm -rf dist
mkdir -p "dist/Desk Buddy"
cp -R "build/Desk Buddy.app" "dist/Desk Buddy/"

cat > "dist/Desk Buddy/How to open.txt" <<'NOTE'
Desk Buddy

Stick and Twig, two stick figures who live on your desktop. They walk along
the tops of your windows, climb their sides, hang from their bottom edges,
and can be picked up by any limb and thrown.

TO RUN IT

1. Drag "Desk Buddy" into Applications (or anywhere) and double-click it.
2. The first time, macOS will refuse to open it, because it isn't signed by
   a registered developer. Click Done, then open
   System Settings > Privacy & Security, scroll down to the line about
   Desk Buddy being blocked, and click Open Anyway.
   (On macOS 13 or 14 you can instead right-click the app and choose Open.)
   You only have to do this once.

USING IT

- It has no Dock icon: look for it in the menu bar. Pause and Quit are there.
- Drag one to pick him up; click one to poke him.
- "Climb Inside Windows" lets them use toolbars and dividers inside windows.
  It needs macOS's Accessibility permission, which it asks for only if you
  choose that menu item. It is optional: without it they keep to window
  outlines.

Needs macOS 13 or later. Runs on Apple Silicon and Intel Macs.
Source: https://github.com/3CordGuy/desk-buddy
NOTE

ditto -c -k --keepParent "dist/Desk Buddy" "dist/Desk Buddy.zip"
rm -rf "dist/Desk Buddy"
echo "Made dist/Desk Buddy.zip"
