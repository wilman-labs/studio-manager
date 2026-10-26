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

# Verify the binary actually being deployed, not a debug build sitting nearby.
# A stale copy here is invisible otherwise: the client would keep launching an
# old server and nothing would look wrong.
echo
echo "Verifying..."
if ! ./test_mcp.py "$DEST" >/tmp/smcp-verify.log 2>&1; then
    echo
    tail -25 /tmp/smcp-verify.log
    echo
    echo "Refusing to recommend a binary that fails its own checks."
    exit 1
fi
echo "  $(grep -c '^ok' /tmp/smcp-verify.log) checks passed, including no diary title in any output."
echo
echo "Built: $ABS"
CFG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"
echo
echo "Add an mcpServers key to:"
echo "  $CFG"
echo
echo "MERGE this in alongside whatever keys are already there. That file"
echo "usually holds other settings, and replacing it wholesale loses them."
echo
cat <<JSON
  "mcpServers": {
    "studio-manager": {
      "command": "$ABS"
    }
  }
JSON
echo
if [ -f "$CFG" ] && command -v python3 >/dev/null; then
    python3 - "$CFG" "$ABS" <<'PY'
import json, sys
try:
    cfg = json.load(open(sys.argv[1]))
except Exception:
    sys.exit()
existing = cfg.get("mcpServers", {})
current = existing.get("studio-manager", {}).get("command")
if current == sys.argv[2]:
    print("Already configured and pointing at this binary.")
elif current:
    print("Already configured, but pointing somewhere else:")
    print("  " + current)
else:
    keys = [k for k in cfg if k != "mcpServers"]
    if keys:
        print("Not configured yet. Keep these keys when you edit: " + ", ".join(sorted(keys)))
    else:
        print("Not configured yet.")
PY
    echo
fi
echo "Then restart Claude Desktop."
