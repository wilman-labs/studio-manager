#!/bin/bash
# Assembles StudioManager.app from the SPM build.
#
# SwiftPM produces a bare executable, but a menu bar app needs a bundle: the
# Info.plist carries LSUIElement (no Dock icon) and the calendar usage string
# TCC insists on, and neither can live in a loose binary.
set -euo pipefail

cd "$(dirname "$0")"

CONFIG="${1:-release}"
APP_NAME="Studio Manager"
BUNDLE="build/${APP_NAME}.app"

echo "Building ($CONFIG)..."
swift build -c "$CONFIG" --product StudioManagerApp

BIN="$(swift build -c "$CONFIG" --product StudioManagerApp --show-bin-path)/StudioManagerApp"

echo "Assembling $BUNDLE..."
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN" "$BUNDLE/Contents/MacOS/StudioManagerApp"
cp Sources/StudioManagerApp/Info.plist "$BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$BUNDLE/Contents/PkgInfo"

# Ad-hoc signature. Without a stable signature macOS treats each rebuild as a
# different app and asks for calendar access again every time.
echo "Signing (ad-hoc)..."
codesign --force --deep --sign - "$BUNDLE"

echo
echo "Built: $(pwd)/$BUNDLE"
echo "Run it with:  open '$(pwd)/$BUNDLE'"
