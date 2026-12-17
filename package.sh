#!/bin/bash
# Builds the app and packages it to send to someone, with a note on how to open it, as both
#   dist/Desk Buddy <version>.dmg   a disk image: the app beside a shortcut to Applications to drag it onto
#   dist/Desk Buddy <version>.zip   the same app in a plain folder, for people who prefer a zip
# The version is the one line in the VERSION file: change it there before a new release. Earlier versions'
# files in dist/ are left alone; only this version's dmg and zip are replaced.
# SKIP_BUILD=1 ./package.sh   packages the existing build/Desk Buddy.app without running ./build.sh.
# If Resources/AppIcon.icns exists, the disk image's volume gets that icon.
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Desk Buddy.app"
if [ "${SKIP_BUILD:-}" = "1" ]; then
  if [ ! -d "$APP" ]; then
    echo "package.sh: SKIP_BUILD=1 is set, but there is no \"$APP\" to package." >&2
    echo "            Run ./build.sh first, or run ./package.sh without SKIP_BUILD." >&2
    exit 1
  fi
else
  ./build.sh >/dev/null
fi

V="$(tr -d '[:space:]' < VERSION)"
if [ -z "$V" ]; then
  echo "package.sh: the VERSION file is empty." >&2
  exit 1
fi
NAME="Desk Buddy $V"
ICON="Resources/AppIcon.icns"

# With SKIP_BUILD the app may be older than the VERSION file: say so, since the package is named after VERSION.
APP_V="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null || true)"
if [ "$APP_V" != "$V" ]; then
  echo "package.sh: warning: \"$APP\" says it is version ${APP_V:-unknown}, but VERSION says $V." >&2
  echo "            This package is for testing only: run ./package.sh without SKIP_BUILD before sending it." >&2
fi

# Everything is made in a temporary folder and moved into dist/ only at the end, so a run that fails
# part-way leaves the previous dmg and zip as they were.
WORK="$(mktemp -d -t desk-buddy-package)"
MOUNT="$WORK/mount"
MOUNTED=0
cleanup() {
  if [ "$MOUNTED" = "1" ]; then
    hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# Runs a command silently, showing its output only if it fails. (hdiutil is chatty, and on recent macOS
# it prints a deprecation notice on every call.)
quietly() {
  local out
  if ! out="$("$@" 2>&1)"; then
    printf '%s\n' "$out" >&2
    return 1
  fi
}

# write_note <file> <step 1>: the note that goes beside the app. Step 1 differs between the zip and the dmg.
write_note() {
  cat > "$1" <<NOTE
Desk Buddy $V

Stick and Twig, two stick figures who live on your desktop. They walk along
the tops of your windows, climb their sides, hang from their bottom edges,
and can be picked up by any limb and thrown.

TO RUN IT

$2
2. The first time, macOS will refuse to open it, because it isn't signed by
   a registered developer. Click Done, then open
   System Settings > Privacy & Security, scroll down to the line about
   Desk Buddy being blocked, and click Open Anyway.
   (On macOS 13 or 14 you can instead right-click the app and choose Open.)
   You only have to do this once.

USING IT

- It has no Dock icon: look for it in the menu bar. Pause and Quit are there.
- Drag one to pick him up; click one to poke him.
- "Drop a Ball" gives them a ball; you can pick it up and throw it too.
- "About Desk Buddy" at the bottom of the menu says which version this is,
  what it needs and what it can see.
- "Climb Inside Windows" lets them use toolbars and dividers inside windows.
  It needs macOS's Accessibility permission, which it asks for only if you
  choose that menu item. It is optional: without it they keep to window
  outlines.

Needs macOS 13 or later. Runs on Apple Silicon and Intel Macs.
Source: https://github.com/3CordGuy/desk-buddy
NOTE
}

# --- the staged folder: first as the zip wants it ---
STAGE="$WORK/$NAME"
mkdir "$STAGE"
cp -R "$APP" "$STAGE/"
write_note "$STAGE/How to open.txt" \
'1. Drag "Desk Buddy" into Applications (or anywhere) and double-click it.'
ditto -c -k --keepParent "$STAGE" "$WORK/$NAME.zip"

# --- then the same folder with the dmg's extras: the Applications shortcut and its own step 1 ---
ln -s /Applications "$STAGE/Applications"
write_note "$STAGE/How to open.txt" \
'1. Drag "Desk Buddy" onto the Applications folder beside it. Then open your
   Applications folder and double-click Desk Buddy there.'

# A volume icon needs the file .VolumeIcon.icns plus the "custom icon" flag on the volume itself, which
# SetFile sets. Without SetFile (it comes with the Xcode command line tools) the icon is skipped.
VOLUME_ICON=0
if [ -f "$ICON" ] && command -v SetFile >/dev/null 2>&1 && xcode-select -p >/dev/null 2>&1; then
  cp "$ICON" "$STAGE/.VolumeIcon.icns"
  VOLUME_ICON=1
fi

if [ "$VOLUME_ICON" = "1" ]; then
  # hdiutil does not carry the flag over from the source folder, so it has to be set on the mounted
  # volume: make the image writable, mount it out of sight, set the flag, then compress it.
  quietly hdiutil create -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW "$WORK/writable.dmg"
  mkdir "$MOUNT"
  MOUNTED=1
  quietly hdiutil attach -nobrowse -noautoopen -mountpoint "$MOUNT" "$WORK/writable.dmg"
  SetFile -a C "$MOUNT"
  quietly hdiutil detach "$MOUNT" || { sleep 2; quietly hdiutil detach "$MOUNT" -force; }
  MOUNTED=0
  quietly hdiutil convert "$WORK/writable.dmg" -format UDZO -o "$WORK/$NAME.dmg"
else
  quietly hdiutil create -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$WORK/$NAME.dmg"
fi

mkdir -p dist
mv -f "$WORK/$NAME.dmg" "dist/$NAME.dmg"
mv -f "$WORK/$NAME.zip" "dist/$NAME.zip"

echo "Made:"
if [ "$VOLUME_ICON" = "1" ]; then
  echo "  $PWD/dist/$NAME.dmg  (with the volume icon)"
else
  echo "  $PWD/dist/$NAME.dmg"
fi
echo "  $PWD/dist/$NAME.zip"
