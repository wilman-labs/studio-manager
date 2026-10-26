#!/bin/bash
# The MCP server now ships inside Studio Manager.app rather than as a loose
# binary, so there is one artifact to install and one path to point a client
# at. This script stays only so an old habit still works.
set -euo pipefail
cd "$(dirname "$0")"
echo "The MCP server is now bundled into the app. Running make_app.sh instead."
echo
exec ./make_app.sh "$@"
