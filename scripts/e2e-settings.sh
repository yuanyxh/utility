#!/bin/bash
# Isolated end-to-end check for the visual settings coverage and save round-trip.
# Runs the real binary under a throwaway HOME; the user's config stays untouched.
set -euo pipefail
cd "$(dirname "$0")/.."

REAL_HOME="$HOME"
SKIP_BUILD="${SKIP_BUILD:-0}"
KEEP_TEMP="${KEEP_TEMP:-0}"

if [ "$SKIP_BUILD" != "1" ]; then
    swift build >/dev/null
fi
BIN_DIR="$(swift build --show-bin-path)"
BIN="$BIN_DIR/utility"
[ -x "$BIN" ] || {
    echo "utility binary not found: $BIN"
    exit 2
}

hash_of() {
    if [ -e "$1" ]; then
        shasum -a 256 "$1" | awk '{print $1}'
    else
        echo "absent"
    fi
}

GATEWAY_FILE_NAME="$(python3 -c 'import json; print(json.load(open("Sources/Gateway/config.json"))["config_file"])')"
PROD_DIR="$REAL_HOME/.config/utility"
PROD_CONFIG_BEFORE="$(hash_of "$PROD_DIR/config.yaml")"
PROD_GATEWAY_BEFORE="$(hash_of "$PROD_DIR/$GATEWAY_FILE_NAME")"
PROD_BAK_BEFORE="$(hash_of "$PROD_DIR/config.yaml.bak")"

TMP_BASE="${TMPDIR:-/tmp}"
TMP_BASE="${TMP_BASE%/}"
WORK="$(mktemp -d "$TMP_BASE/utility-settings-e2e.XXXXXX")"
HOME_DIR="$WORK/home"
mkdir -p "$HOME_DIR"
cleanup_keep() {
    local rc=$?
    if [ "$rc" -ne 0 ]; then
        echo "E2E failed (exit $rc); artifacts kept at $WORK"
    fi
}
trap cleanup_keep ERR

echo "=== 1/4 settings coverage and round-trip (isolated HOME) ==="
OUT="$(HOME="$HOME_DIR" CFFIXED_USER_HOME="$HOME_DIR" \
    "$BIN" settings-check --coverage --roundtrip 2>&1)"
echo "$OUT"
echo "$OUT" | grep -qx "roundtrip: ok"
echo "$OUT" | grep -Eq "^coverage: [0-9]+/[0-9]+$"
! echo "$OUT" | grep -q "^missing "

echo "=== 2/4 isolated artifacts ==="
CONFIG="$HOME_DIR/.config/utility/config.yaml"
GATEWAY="$HOME_DIR/.config/utility/$GATEWAY_FILE_NAME"
[ -f "$CONFIG" ] || { echo "isolated config missing"; false; }
[ -f "$CONFIG.bak" ] || { echo "config backup missing"; false; }
[ -f "$GATEWAY" ] || { echo "gateway config missing"; false; }
python3 scripts/check-config-contract.py --generated "$GATEWAY"
grep -q "settingsCheckUnknown:" "$CONFIG"
echo "isolated config, backup and gateway config written"

echo "=== 3/4 offscreen settings render ==="
if [ "${RENDER:-1}" = "1" ]; then
    RENDER_DIR="$WORK/rendered"
    RENDER_OUT="$(HOME="$HOME_DIR" CFFIXED_USER_HOME="$HOME_DIR" \
        "$BIN" settings-check --render "$RENDER_DIR" 2>&1)"
    echo "$RENDER_OUT"
    echo "$RENDER_OUT" | grep -Eq "^render: 35 pages -> "
    PNG_COUNT="$(ls "$RENDER_DIR"/*.png 2>/dev/null | wc -l | tr -d ' ')"
    [ "$PNG_COUNT" = "35" ] || { echo "expected 35 rendered pages, got $PNG_COUNT"; false; }
    for page in proxy-providers classifier-adapters classifier-rules mcp-brain rss-fetch prompts-translation; do
        [ -f "$RENDER_DIR/$page.png" ] || { echo "missing rendered subpage: $page"; false; }
    done
    for png in "$RENDER_DIR"/*.png; do
        [ "$(wc -c < "$png" | tr -d ' ')" -gt 10000 ] || {
            echo "rendered png looks empty: $png"
            false
        }
    done
else
    echo "render skipped (RENDER=0)"
fi

echo "=== 4/4 production data untouched ==="
PROD_CONFIG_AFTER="$(hash_of "$PROD_DIR/config.yaml")"
PROD_GATEWAY_AFTER="$(hash_of "$PROD_DIR/$GATEWAY_FILE_NAME")"
PROD_BAK_AFTER="$(hash_of "$PROD_DIR/config.yaml.bak")"
[ "$PROD_CONFIG_BEFORE" = "$PROD_CONFIG_AFTER" ] || {
    echo "production config changed"
    false
}
[ "$PROD_GATEWAY_BEFORE" = "$PROD_GATEWAY_AFTER" ] || {
    echo "production gateway config changed"
    false
}
[ "$PROD_BAK_BEFORE" = "$PROD_BAK_AFTER" ] || {
    echo "production config backup changed"
    false
}
echo "production config hashes unchanged"

trap - ERR
echo ""
echo "=== E2E passed ==="
if [ "$KEEP_TEMP" = "1" ]; then
    echo "artifacts kept at $WORK"
else
    TRASH="$REAL_HOME/.Trash/utility-settings-e2e-$(date +%Y%m%d%H%M%S)-$$"
    mkdir -p "$REAL_HOME/.Trash"
    mv "$WORK" "$TRASH"
    echo "artifacts moved to $TRASH"
fi
