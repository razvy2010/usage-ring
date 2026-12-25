#!/bin/bash
# Builds Usage Ring, installs it in /Applications and makes a zip for another Mac.
# Usage: bash build.sh
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="UsageRing"
# Outside the project, because code signing fails inside folders synced by iCloud.
BUILD_DIR="$HOME/Library/Caches/ro.usagering.build"
LOG="$PWD/build.log"
BUILT_APP="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
INSTALLED_APP="/Applications/$APP_NAME.app"
ZIP="$PWD/$APP_NAME.zip"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

# Point at Xcode directly, so the Command Line Tools do not have to be installed or selected.
for xcode in /Applications/Xcode.app /Applications/Xcode*.app; do
  if [ -d "$xcode/Contents/Developer" ]; then
    export DEVELOPER_DIR="$xcode/Contents/Developer"
    break
  fi
done
if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode is not ready. Open it once, accept the license, then run this again."
  exit 1
fi

mkdir -p "$BUILD_DIR"
echo "Building, this takes a minute or two…"
if ! xcodebuild -project "$APP_NAME.xcodeproj" -scheme "$APP_NAME" -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath "$BUILD_DIR" \
  -allowProvisioningUpdates build >"$LOG" 2>&1; then
  echo "The build failed. First errors:"
  grep -E "error:" "$LOG" | sort -u | head -20 || true
  echo "Full log: $LOG"
  exit 1
fi

pkill -x "$APP_NAME" >/dev/null 2>&1 || true
rm -rf "$INSTALLED_APP" "$ZIP"
ditto "$BUILT_APP" "$INSTALLED_APP"
ditto -c -k --keepParent "$BUILT_APP" "$ZIP"

# Keep a single registered copy, so the widget gallery does not list it twice.
"$LSREGISTER" -u "$BUILT_APP" >/dev/null 2>&1 || true
rm -rf "$BUILT_APP"
for copy in "$HOME/Library/Developer/Xcode/DerivedData/$APP_NAME-"*/Build/Products/*/"$APP_NAME.app"; do
  if [ -d "$copy" ]; then "$LSREGISTER" -u "$copy" >/dev/null 2>&1 || true; fi
done
"$LSREGISTER" -f "$INSTALLED_APP" >/dev/null 2>&1 || true

open "$INSTALLED_APP"
echo "Done. Usage Ring is in Applications and running in the menu bar."
echo "To share: $ZIP"
