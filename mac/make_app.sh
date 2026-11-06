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

# One source of truth for the version, so the app and the server can't disagree.
VERSION="$(sed -n 's/.*static let current = "\(.*\)".*/\1/p' Sources/StudioManagerKit/AppVersion.swift)"
if [ -z "$VERSION" ]; then
    echo "Couldn't read the version from AppVersion.swift."
    exit 1
fi
BUILD="$(git rev-list --count HEAD)"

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
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN_DIR/StudioManagerApp" "$BUNDLE/Contents/MacOS/StudioManagerApp"
cp "$BIN_DIR/smcp" "$BUNDLE/Contents/MacOS/smcp"
cp Sources/StudioManagerApp/Info.plist "$BUNDLE/Contents/Info.plist"
cp "$ICON" "$BUNDLE/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$BUNDLE/Contents/PkgInfo"

# The debug symbols name every object file and source folder by full path, home
# folder included. Nothing at run time needs them, and a copy given away
# shouldn't say where or by whom it was built.
strip -S -x "$BUNDLE/Contents/MacOS/StudioManagerApp" "$BUNDLE/Contents/MacOS/smcp"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
                        -c "Set :CFBundleVersion $BUILD" "$BUNDLE/Contents/Info.plist"

# Ad-hoc signature, because no signing identity is set up. It is a hash of the
# code, so macOS can treat any rebuild that changes the code as a new program,
# and that can mean a fresh calendar prompt. A Developer ID would fix that. The
# nested helper is signed first, then sealed by signing the bundle around it.
echo "Signing (ad-hoc)..."
codesign --force --sign - "$BUNDLE/Contents/MacOS/smcp"
codesign --force --sign - "$BUNDLE"

# `strings` misses the symbol table, which is where these paths were found, so
# search the raw bytes of every file instead.
if LC_ALL=C grep -a -r -q "/Users/" "$BUNDLE"; then
    echo
    echo "A file in the bundle still holds a /Users/ path. Not shipping that:"
    LC_ALL=C grep -a -r -l "/Users/" "$BUNDLE"
    exit 1
fi

# Check the helper that is actually shipping, not a debug build sitting
# nearby. A stale or leaking one is invisible otherwise: a client would just
# keep launching it and nothing would look wrong.
echo "Verifying the bundled MCP server..."
VERIFY_LOG="build/smcp-verify.log"
if ! ./test_mcp.py "$BUNDLE/Contents/MacOS/smcp" >"$VERIFY_LOG" 2>&1; then
    echo
    tail -25 "$VERIFY_LOG"
    echo
    echo "Refusing to ship a server that fails its own checks."
    exit 1
fi
echo "  $(grep -c '^ok' "$VERIFY_LOG") checks passed, including no diary title in any output."

# Everything is signed and verified by now, so a mismatch here means this script
# or the bundle is wrong, not the code.
STAMPED="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$BUNDLE/Contents/Info.plist")"
REPORTED="$("$BUNDLE/Contents/MacOS/smcp" --version)"
if [ "$STAMPED" != "$VERSION" ] || [ "$REPORTED" != "$VERSION" ]; then
    echo "Version mismatch: source $VERSION, app $STAMPED, server $REPORTED."
    exit 1
fi

if [ "$ACTION" = "install" ]; then
    if pgrep -f "$INSTALLED/Contents/MacOS/StudioManagerApp" >/dev/null 2>&1; then
        echo
        echo "Quit Studio Manager first (power button in the panel), then run this again."
        exit 1
    fi
    PREVIOUS="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INSTALLED/Contents/Info.plist" 2>/dev/null || echo "none")"
    echo "Installing to $INSTALLED, replacing version $PREVIOUS..."
    rm -rf "$INSTALLED"
    cp -R "$BUNDLE" "$INSTALLED"
    APP_PATH="$INSTALLED"
else
    APP_PATH="$(pwd)/$BUNDLE"
fi

HELPER="$APP_PATH/Contents/MacOS/smcp"

echo
echo "Built: $APP_PATH"
echo "Version: $VERSION (build $BUILD)"
if [ -n "$(git status --porcelain)" ]; then
    echo "Uncommitted changes: build $BUILD isn't exactly that commit."
fi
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
