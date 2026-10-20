#!/bin/bash
# Builds the MCP server and puts it at a stable path.
#
# SwiftPM's own output lives under .build, which `swift package clean` wipes
# and whose layout changes between toolchains. An MCP client config points at
# an absolute path, so the binary is copied somewhere it will stay.
set -euo pipefail

cd "$(dirname "$0")"
DEST="build/smcp"

echo "Building (release)..."
swift build -c release --product smcp

mkdir -p build
cp "$(swift build -c release --product smcp --show-bin-path)/smcp" "$DEST"

# Ad-hoc signature, same reason as the app: without a stable one macOS treats
# each rebuild as a different program and re-asks for calendar access.
codesign --force --sign - "$DEST"

ABS="$(cd "$(dirname "$DEST")" && pwd)/$(basename "$DEST")"
echo
echo "Built: $ABS"
echo
echo "Add to ~/Library/Application Support/Claude/claude_desktop_config.json:"
echo
cat <<JSON
{
  "mcpServers": {
    "studio-manager": {
      "command": "$ABS"
    }
  }
}
JSON
echo
echo "Then restart Claude Desktop."
