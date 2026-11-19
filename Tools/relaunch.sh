#!/bin/zsh
# Install build.noindex/Caffeinate.app into /Applications and restart it, WITHOUT ending the user's
# keep-awake session. (A deliberate quit clears the session, so save it and put it back for the new
# process to restore.) The build is moved, so there is only ever one Caffeinate.app on disk.
set -euo pipefail
cd "$(dirname "$0")/.."
BUNDLE_ID=local.caffeinate.menubar
APP=build.noindex/Caffeinate.app
DEST=/Applications/Caffeinate.app

if [[ -d "$DEST" ]]; then
  EXISTING=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$DEST/Contents/Info.plist" 2>/dev/null || true)
  if [[ "$EXISTING" != "$BUNDLE_ID" ]]; then
    echo "Refusing to replace $DEST: it's a different app ($EXISTING)." >&2
    exit 1
  fi
fi

SAVED=$(defaults export $BUNDLE_ID - 2>/dev/null | plutil -extract session raw -o - - 2>/dev/null || true)
osascript -e "tell application id \"$BUNDLE_ID\" to quit" 2>/dev/null || true
sleep 1
[[ -n "$SAVED" ]] && defaults write $BUNDLE_ID session -data "$(echo "$SAVED" | base64 -d | xxd -p | tr -d '\n')"
rm -rf "$DEST"
# Move, don't copy: a second Caffeinate.app anywhere on disk can show up in Spotlight.
mv "$APP" "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" 2>/dev/null || true
open "$DEST"
echo "Installed and relaunched $DEST${SAVED:+ (session kept)}"
