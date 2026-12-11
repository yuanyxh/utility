#!/bin/bash
# End-to-end check for the offscreen renderer against a local JavaScript page.
set -euo pipefail
cd "$(dirname "$0")/.."

SKIP_BUILD="${SKIP_BUILD:-0}"
KEEP_TEMP="${KEEP_TEMP:-0}"
PORT="${PORT:-18081}"

if [ "$SKIP_BUILD" != "1" ]; then
    swift build >/dev/null
fi
BIN_DIR="$(swift build --show-bin-path)"
BIN="$BIN_DIR/utility"
[ -x "$BIN" ] || {
    echo "utility binary not found: $BIN"
    exit 2
}

WORK="$(mktemp -d "${TMPDIR:-/tmp}/utility-render.XXXXXX")"
SERVER_PID=""
cleanup() {
    local rc=$?
    [ -n "$SERVER_PID" ] && kill "$SERVER_PID" 2>/dev/null || true
    if [ "$KEEP_TEMP" != "1" ] && [ -d "$WORK" ]; then
        mkdir -p "$HOME/.Trash"
        mv "$WORK" "$HOME/.Trash/utility-render-e2e.$$" 2>/dev/null || true
    fi
    exit "$rc"
}
trap cleanup EXIT

cat > "$WORK/index.html" <<'HTML'
<!doctype html><html><body><div id="app">loading</div>
<script>setTimeout(function(){document.getElementById('app').textContent='RENDER-E2E-MARKER';},300);</script>
</body></html>
HTML

if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "port $PORT is already in use (set PORT to another value)"
    exit 2
fi

(cd "$WORK" && exec /usr/bin/python3 -m http.server "$PORT" >/dev/null 2>&1) &
SERVER_PID=$!
sleep 1

OUT="$WORK/out.json"
"$BIN" render --url "http://127.0.0.1:$PORT/index.html" --timeout 10 > "$OUT"
/usr/bin/python3 - "$OUT" <<'PY'
import json
import sys

payload = json.load(open(sys.argv[1], encoding="utf-8"))
assert payload["ok"] is True, payload
assert "RENDER-E2E-MARKER" in payload["html"], "marker missing from rendered html"
print(
    f"render e2e ok: status={payload['status']} "
    f"text_chars={payload['text_chars']} elapsed={payload['elapsed_ms']}ms"
)
PY

echo "=== render e2e passed ==="
