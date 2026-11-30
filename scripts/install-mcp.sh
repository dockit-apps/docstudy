#!/bin/zsh
# Registers DocStudy's MCP server with Claude Desktop, so Claude can use DocStudy.
# Usage: scripts/install-mcp.sh [path to docstudy-mcp]
# Keeps a backup of the config (claude_desktop_config.json.bak) and leaves other entries alone.
set -euo pipefail

SERVER="${1:-/Applications/DocStudy.app/Contents/MacOS/docstudy-mcp}"
CONFIG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"

[[ -x "$SERVER" ]] || { echo "No MCP server at $SERVER. Run scripts/build-app.sh release --install first."; exit 1; }
mkdir -p "$(dirname "$CONFIG")"
[[ -f "$CONFIG" ]] && cp "$CONFIG" "$CONFIG.bak"

/usr/bin/python3 - "$CONFIG" "$SERVER" <<'PY'
import json, os, sys
path, server = sys.argv[1], sys.argv[2]
config = {}
if os.path.exists(path):
    with open(path) as f:
        text = f.read().strip()
        config = json.loads(text) if text else {}
config.setdefault("mcpServers", {})["docstudy"] = {"command": server, "args": []}
with open(path, "w") as f:
    json.dump(config, f, indent=2)
    f.write("\n")
PY

echo "Registered docstudy in $CONFIG"
echo "Quit and reopen Claude Desktop to load it."
