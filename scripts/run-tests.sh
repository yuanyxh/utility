#!/bin/bash
# Local verification for this repo (Swift host + Swift-side i18n).
# Python tests, vector-cache invariants and the web-search checks moved to the agent-gateway
# repo together with the package; run them from that repo's root.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "=== 1/9 Examples parity ==="
python3 scripts/check-examples-parity.py

echo ""
echo "=== 2/9 i18n catalog ==="
python3 scripts/gen-l10n.py --check

echo ""
echo "=== 3/9 i18n contract ==="
python3 scripts/check-l10n-contract.py

echo ""
echo "=== 4/9 架构与数据契约 ==="
python3 scripts/check-architecture.py
DATA_CONTRACT=""
if [ -f "${GATEWAY_REPO:-$(cd .. && pwd)/agent-gateway}/contracts/data.json" ]; then
    DATA_CONTRACT="${GATEWAY_REPO:-$(cd .. && pwd)/agent-gateway}/contracts/data.json"
elif [ -f Sources/Gateway/data.json ]; then
    DATA_CONTRACT="Sources/Gateway/data.json"
fi
if [ -n "$DATA_CONTRACT" ]; then
    python3 scripts/check-data-contract.py --contract "$DATA_CONTRACT"
else
    echo "跳过数据契约（未找到 data.json）"
fi

echo ""
echo "=== 5/9 入口契约 ==="
ENTRIES=""
if [ -f Sources/Gateway/entries.json ]; then
    ENTRIES="Sources/Gateway/entries.json"
elif [ -f "${GATEWAY_REPO:-$(cd .. && pwd)/agent-gateway}/contracts/entries.json" ]; then
    ENTRIES="${GATEWAY_REPO:-$(cd .. && pwd)/agent-gateway}/contracts/entries.json"
fi
if [ -n "$ENTRIES" ]; then
    python3 scripts/check-gateway-entries.py --entries "$ENTRIES"
else
    echo "跳过入口契约（未找到 entries.json）"
fi

GRAPH_CONTRACT=""
if [ -f Sources/Gateway/graph.json ]; then
    GRAPH_CONTRACT="Sources/Gateway/graph.json"
elif [ -f "${GATEWAY_REPO:-$(cd .. && pwd)/agent-gateway}/contracts/graph.json" ]; then
    GRAPH_CONTRACT="${GATEWAY_REPO:-$(cd .. && pwd)/agent-gateway}/contracts/graph.json"
fi
if [ -n "$GRAPH_CONTRACT" ]; then
    python3 scripts/check-graph-contract.py --contract "$GRAPH_CONTRACT"
else
    echo "跳过图库契约（未找到 graph.json）"
fi

echo ""
echo "=== 5b/9 prompt contract ==="
PROMPTS_REPO="${GATEWAY_REPO:-$(cd .. && pwd)/agent-gateway}"
PROMPTS_CONTRACT=""
PROMPTS_DIR=""
if [ -f "$PROMPTS_REPO/contracts/prompts.json" ] && [ -d "$PROMPTS_REPO/src/agent_gateway/prompts" ]; then
    PROMPTS_CONTRACT="$PROMPTS_REPO/contracts/prompts.json"
    PROMPTS_DIR="$PROMPTS_REPO/src/agent_gateway/prompts"
elif [ -f Sources/Gateway/prompts.json ] && [ -d Sources/Gateway/prompts ]; then
    PROMPTS_CONTRACT="Sources/Gateway/prompts.json"
    PROMPTS_DIR="Sources/Gateway/prompts"
fi
if [ -n "$PROMPTS_CONTRACT" ]; then
    python3 scripts/check-prompts-contract.py --contract "$PROMPTS_CONTRACT" --prompts-dir "$PROMPTS_DIR"
else
    echo "error: prompts.json contract not found" >&2
    exit 1
fi

echo ""
echo "=== 6/9 workspace-check ==="
BIN=".build/debug/utility"
if [ ! -x "$BIN" ]; then
    swift build >/dev/null
fi
TMP="$(mktemp -d)"
trap 'mv "$TMP" "${HOME}/.Trash/" 2>/dev/null || true' EXIT
cat > "$TMP/workspaces.json" <<'JSON'
{
  "version" : 1,
  "layout" : { "sidebarWidth" : 220, "rightPaneWidth" : 580, "fileListWidth" : 200, "subTerminalHeight" : 260 },
  "workspaces" : [
    {
      "id" : "ws-probe", "name" : "probe", "path" : "/tmp", "subSessionIDs" : [ ],
      "lastOpenedRelativePath" : "a.md",
      "ui" : { "activeList" : "files", "expandedPaths" : [ ], "caretLocation" : 3 }
    }
  ]
}
JSON
STATE_OUT="$("$BIN" workspace-check --state "$TMP/workspaces.json")"
echo "$STATE_OUT" | grep -qx "workspaces: 1"
ROUNDTRIP_OUT="$("$BIN" workspace-check --roundtrip "$TMP/workspaces.json")"
echo "$ROUNDTRIP_OUT" | grep -qx "roundtrip: ok"
echo "[workspace-check] ok"

echo ""
echo "=== 7/9 archive-check ==="
ARCHIVE_OUT="$("$BIN" archive-check --roundtrip)"
echo "$ARCHIVE_OUT" | grep -qx "roundtrip: ok"
echo "[archive-check] ok"
SETUP_OUT="$("$BIN" setup-check)"
echo "$SETUP_OUT" | grep -q "^python:"
echo "$SETUP_OUT" | grep -q "^gateway:"
echo "[setup-check] ok"

echo ""
echo "=== 8/9 Swift tests ==="
swift test

echo ""
echo "=== 9/9 过拟合门 ==="
python3 scripts/check-overfitting.py

echo ""
echo "=== All checks passed ==="
