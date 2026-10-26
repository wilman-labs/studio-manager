#!/bin/bash
# Builds Studio Manager.app, with the MCP server bundled inside it.
#
# SwiftPM produces bare executables, but a menu bar app needs a bundle: the
# Info.plist carries LSUIElement (no Dock icon) and the calendar usage string
# TCC insists on, and neither can live in a loose binary.
#
# The MCP server ships as a helper at Contents/MacOS/smcp so there is one
# artifact to install and one path to point a client at. A loose binary in
# this build directory is one `git clean` away from leaving a client pointing
# at nothing.
#
#   ./make_app.sh            build into ./build
#   ./make_app.sh install    build, then copy to /Applications
set -euo pipefail

cd "$(dirname "$0")"

ACTION="${1:-build}"
APP_NAME="Studio Manager"
BUNDLE="build/${APP_NAME}.app"
INSTALLED="/Applications/${APP_NAME}.app"

echo "Building (release)..."
swift build -c release --product StudioManagerApp
swift build -c release --product smcp
BIN_DIR="$(swift build -c release --product StudioManagerApp --show-bin-path)"

# The icon is geometry rather than artwork, so there is nothing binary in the
# repo to keep in sync. Regenerated only when the script that draws it changes,
# because compiling it takes longer than the rest of this build.
ICON="build/AppIcon.icns"
if [ ! -f "$ICON" ] || [ tools/make_icon.swift -nt "$ICON" ]; then
    echo "Drawing the icon..."
    mkdir -p build
    swift tools/make_icon.swift "$ICON" >/dev/null
fi

echo "Assembling $BUNDLE..."
rm -rf "$BUNDLE"
# Clear the old loose binary. Leaving it means a config that still points at
# it keeps working while quietly going stale, which is the exact trap this
# move is meant to close. Better it fails loudly and gets repointed.
rm -f build/smcp
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN_DIR/StudioManagerApp" "$BUNDLE/Contents/MacOS/StudioManagerApp"
cp "$BIN_DIR/smcp" "$BUNDLE/Contents/MacOS/smcp"
cp Sources/StudioManagerApp/Info.plist "$BUNDLE/Contents/Info.plist"
cp "$ICON" "$BUNDLE/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$BUNDLE/Contents/PkgInfo"

# Ad-hoc signature. Without a stable one macOS treats each rebuild as a
# different program and asks for calendar access again every time. The nested
# helper is signed first, then sealed by signing the bundle around it.
echo "Signing (ad-hoc)..."
codesign --force --sign - "$BUNDLE/Contents/MacOS/smcp"
codesign --force --sign - "$BUNDLE"

# Check the helper that is actually shipping, not a debug build sitting
# nearby. A stale or leaking one is invisible otherwise: a client would just
# keep launching it and nothing would look wrong.
echo "Verifying the bundled MCP server..."
if ! ./test_mcp.py "$BUNDLE/Contents/MacOS/smcp" >/tmp/smcp-verify.log 2>&1; then
    echo
    tail -25 /tmp/smcp-verify.log
    echo
    echo "Refusing to ship a server that fails its own checks."
    exit 1
fi
echo "  $(grep -c '^ok' /tmp/smcp-verify.log) checks passed, including no diary title in any output."

if [ "$ACTION" = "install" ]; then
    if pgrep -f "$INSTALLED/Contents/MacOS/StudioManagerApp" >/dev/null 2>&1; then
        echo
        echo "Quit Studio Manager first (power button in the panel), then run this again."
        exit 1
    fi
    echo "Installing to $INSTALLED..."
    rm -rf "$INSTALLED"
    cp -R "$BUNDLE" "$INSTALLED"
    APP_PATH="$INSTALLED"
else
    APP_PATH="$(pwd)/$BUNDLE"
fi

HELPER="$APP_PATH/Contents/MacOS/smcp"

echo
echo "Built: $APP_PATH"
echo "Open:  open '$APP_PATH'"
echo
if [ "$ACTION" != "install" ] && [ ! -d "$INSTALLED" ]; then
    echo "Not installed yet. './make_app.sh install' copies it to /Applications,"
    echo "which keeps the MCP path stable across rebuilds and repo moves."
    echo
fi
echo "MCP server: $HELPER"
echo
echo "Merge into ~/Library/Application Support/Claude/claude_desktop_config.json,"
echo "keeping whatever keys are already there:"
echo
cat <<JSON
  "mcpServers": {
    "studio-manager": {
      "command": "$HELPER"
    }
  }
JSON
echo
CFG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"
if [ -f "$CFG" ] && command -v python3 >/dev/null; then
    python3 - "$CFG" "$HELPER" <<'PY'
import json, sys
try:
    cfg = json.load(open(sys.argv[1]))
except Exception:
    sys.exit()
current = cfg.get("mcpServers", {}).get("studio-manager", {}).get("command")
if current == sys.argv[2]:
    print("Already pointing here. Restart Claude Desktop to pick up the rebuild.")
elif current:
    print("Currently points somewhere else, so update it:")
    print("  " + current)
else:
    keys = [k for k in cfg if k != "mcpServers"]
    print("Not configured yet." + (" Keep these keys: " + ", ".join(sorted(keys)) if keys else ""))
PY
fi
