#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Utility"
BUNDLE_ID="com.utility.app"
INITIAL_VERSION="1.0.93"
SIGNING_IDENTITY="${SIGNING_IDENTITY:-}"

if [ -z "$SIGNING_IDENTITY" ]; then
    echo "错误: 请设置 SIGNING_IDENTITY 环境变量"
    echo "用法: SIGNING_IDENTITY=YOUR_SHA1_HASH $0"
    echo ""
    echo "获取可用签名: security find-identity -v -p codesigning"
    exit 1
fi

echo "=== 0/6 Gateway 资源 ==="
# app 不再携带 Python 源码：扫 gateway 仓构建 wheel，prompts 同步拷入资源目录。
# 缺仓库或产物缺失一律硬失败——静默跳过会做出一个启动即崩的包。
GATEWAY_REMOTE="${GATEWAY_REMOTE:-git@github.com:yuanyxh/agent-gateway.git}"
GATEWAY_REF="${GATEWAY_REF:-master}"
GATEWAY_CACHE="${GATEWAY_CACHE:-$HOME/.cache/utility/packaging/agent-gateway}"
PYTHON="${PYTHON:-$HOME/.config/utility/mcp-venv/bin/python3}"
[ -x "$PYTHON" ] || { echo "错误: 未找到 Python: $PYTHON"; exit 1; }
GIT_TERMINAL_PROMPT=0
GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes}"
export GIT_TERMINAL_PROMPT GIT_SSH_COMMAND

sync_gateway_checkout() {
    local repo="$1"
    [ -e "$repo/.git" ] || { echo "提示: gateway 不是 git 仓库，直接使用: $repo"; return 0; }
    if [ -n "$(git -C "$repo" status --porcelain --untracked-files=no)" ]; then
        echo "提示: gateway 工作区有未提交改动，使用本地状态不拉取: $repo"
        return 0
    fi
    if git -C "$repo" pull --ff-only --quiet; then
        echo "gateway 已拉取: $(git -C "$repo" rev-parse --short HEAD)"
    else
        echo "提示: gateway 拉取失败，使用本地状态: $(git -C "$repo" rev-parse --short HEAD)"
    fi
}

if [ -n "${GATEWAY_REPO:-}" ]; then
    GATEWAY_REPO_INPUT="$GATEWAY_REPO"
    GATEWAY_REPO="$(cd "$GATEWAY_REPO_INPUT" 2>/dev/null && pwd)" || { echo "错误: 未找到 agent-gateway 仓库: $GATEWAY_REPO_INPUT"; exit 1; }
    echo "使用指定 gateway 仓库: $GATEWAY_REPO"
else
    SIBLING_REPO="$(cd .. && pwd)/agent-gateway"
    if [ -d "$SIBLING_REPO/src/agent_gateway" ]; then
        GATEWAY_REPO="$SIBLING_REPO"
        sync_gateway_checkout "$GATEWAY_REPO"
    else
        GATEWAY_REPO="$GATEWAY_CACHE"
        if [ -e "$GATEWAY_REPO/.git" ]; then
            git -C "$GATEWAY_REPO" fetch --depth 1 --quiet origin "$GATEWAY_REF" || { echo "错误: 拉取 gateway 失败: $GATEWAY_REMOTE ($GATEWAY_REF)"; exit 1; }
            git -C "$GATEWAY_REPO" checkout --force --quiet FETCH_HEAD || { echo "错误: 切换 gateway 版本失败: $GATEWAY_REF"; exit 1; }
        else
            mkdir -p "$(dirname "$GATEWAY_REPO")"
            git clone --depth 1 --branch "$GATEWAY_REF" --quiet "$GATEWAY_REMOTE" "$GATEWAY_REPO" || { echo "错误: 下载 gateway 失败: $GATEWAY_REMOTE ($GATEWAY_REF)"; exit 1; }
        fi
        echo "已同步 gateway 远端: $(git -C "$GATEWAY_REPO" rev-parse --short HEAD) ($GATEWAY_REMOTE $GATEWAY_REF)"
    fi
fi
[ -d "$GATEWAY_REPO/src/agent_gateway" ] || { echo "错误: 未找到 agent-gateway 仓库: $GATEWAY_REPO"; exit 1; }
rm -rf Sources/Gateway/*.whl Sources/Gateway/prompts
"$PYTHON" -m pip wheel "$GATEWAY_REPO" --no-deps -w Sources/Gateway --quiet --disable-pip-version-check
cp -R "$GATEWAY_REPO/src/agent_gateway/prompts" Sources/Gateway/prompts
ls Sources/Gateway/*.whl >/dev/null 2>&1 || { echo "错误: wheel 构建失败: Sources/Gateway/"; exit 1; }
[ -d Sources/Gateway/prompts ] || { echo "错误: prompts 未拷入 Sources/Gateway/"; exit 1; }
# 入口契约/环境契约从 gateway 源现导，不依赖对方仓的提交状态
PYTHONPATH="$GATEWAY_REPO/src" "$PYTHON" -m agent_gateway.cli.minod --export-contracts --contracts-out "$PWD/Sources/Gateway" >/dev/null
python3 scripts/check-contracts.py --contracts-dir Sources/Gateway --prompts-dir "$GATEWAY_REPO/src/agent_gateway/prompts"
python3 scripts/gen-contracts.py --check --contracts-dir Sources/Gateway
python3 scripts/check-api-paths.py --contract Sources/Gateway/api.json
python3 scripts/check-architecture.py
# 依赖快照：首启按这份 constraints 装，上游发新版也不会改掉已发布 app 的依赖树
"$PYTHON" -m pip freeze --exclude-editable | grep -vi '^agent[-_]gateway' | python3 -c '
import re
import sys
from pathlib import Path

lock, out = (Path(arg) for arg in sys.argv[1:])
pattern = re.compile(r"^([A-Za-z0-9_.-]+)==([^;\s]+)")
merged: dict[str, str] = {}
for line in sys.stdin.read().splitlines() + lock.read_text(encoding="utf-8").splitlines():
    match = pattern.match(line.strip())
    if match is None:
        continue
    name = match.group(1).lower().replace("_", "-")
    if name == "agent-gateway":
        continue
    merged[name] = line.strip()
out.write_text("\n".join(sorted(merged.values())) + "\n", encoding="utf-8")
' "$GATEWAY_REPO/requirements.lock" Sources/Gateway/constraints.txt
[ -s Sources/Gateway/constraints.txt ] || { echo "错误: constraints 快照为空"; exit 1; }
echo "wheel: $(ls Sources/Gateway/*.whl | xargs -n1 basename) / constraints: $(wc -l < Sources/Gateway/constraints.txt) 行"

echo ""
echo "=== 1/6 i18n contract ==="
python3 scripts/gen-l10n.py --check
python3 scripts/check-l10n-contract.py

echo ""
echo "=== 版本自增 ==="
# 版本唯一来源是仓库根目录的 VERSION；每次打包触发即自增 patch（失败也消耗一个版本号）
VERSION_FILE="$PWD/VERSION"
if [ -f "$VERSION_FILE" ]; then
    VERSION="$(tr -d '[:space:]' < "$VERSION_FILE")"
else
    VERSION="$INITIAL_VERSION"
fi
if [[ ! "$VERSION" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    echo "错误: VERSION 格式非法: ${VERSION}（期望 MAJOR.MINOR.PATCH）"
    exit 1
fi
VERSION="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.$((BASH_REMATCH[3] + 1))"
echo "$VERSION" > "$VERSION_FILE"
echo "版本: ${VERSION}（已写入 ${VERSION_FILE}）"
COMMIT_MSG="chore(release): 版本号 ${VERSION}"
echo "Commit: ${COMMIT_MSG}"
echo "Commit command: git commit -m \"${COMMIT_MSG}\""

echo ""
echo "=== 2/6 Clean build ==="
rm -rf .build
swift build -c release

echo ""
echo "=== 3/6 Sign binary ==="
codesign -s "$SIGNING_IDENTITY" --force --options runtime .build/release/utility

echo ""
echo "=== 4/6 Build .app bundle ==="
APP="${APP_NAME}.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

cp .build/release/utility "$APP/Contents/MacOS/"

# 产物路径随 SwiftPM 版本变化（旧：.build/arm64-apple-macosx/release，新：.build/out/Products/Release）。
# 用 --show-bin-path 查询实际布局，不硬编码，否则新版下路径不存在会静默漏拷资源。
BIN_PATH="$(swift build -c release --show-bin-path)"
RES_BUNDLE="$BIN_PATH/utility_utility.bundle"
if [ ! -d "$RES_BUNDLE" ]; then
    echo "错误: 未找到资源 bundle: $RES_BUNDLE"
    echo "缺少它会让 app 启动即崩溃 (Fatal error: unable to find bundle named utility_utility)"
    exit 1
fi
# 资源 bundle 必须放进 Contents/Resources/：放 .app 根目录会被 codesign 判为
# "unsealed contents present in the bundle root" 致签名失败。Bundle.module 第一候选即此处。
cp -R "$RES_BUNDLE" "$APP/Contents/Resources/"

# 源码目录跑过 Python 会留下 __pycache__,随 .copy 被打进资源 bundle。
# 必须在签名前清除:残留 .pyc 会被封入 CodeResources,运行时重生成即破坏签名封印。
find "$APP" -name "__pycache__" -type d -prune -exec rm -rf {} + 2>/dev/null || true

# Gateway 资源必须真的进了 app：缺 wheel 时首启装不了包，app 起来但所有 AI 能力失效。
GATEWAY_IN_APP="$RES_BUNDLE/Contents/Resources/Gateway"
[ -d "$GATEWAY_IN_APP" ] || { echo "错误: 资源 bundle 内缺少 Gateway/: $RES_BUNDLE"; exit 1; }
ls "$GATEWAY_IN_APP"/*.whl >/dev/null 2>&1 || { echo "错误: app 内缺少 gateway wheel: $GATEWAY_IN_APP"; exit 1; }
[ -d "$GATEWAY_IN_APP/prompts" ] || { echo "错误: app 内缺少 prompts: $GATEWAY_IN_APP"; exit 1; }
[ -f "$GATEWAY_IN_APP/prompts.json" ] || { echo "error: prompts contract missing in app: $GATEWAY_IN_APP"; exit 1; }
[ -f "$GATEWAY_IN_APP/entries.json" ] || { echo "错误: app 内缺少入口契约 entries.json: $GATEWAY_IN_APP"; exit 1; }
[ -s "$GATEWAY_IN_APP/constraints.txt" ] || { echo "错误: app 内缺少依赖快照 constraints.txt: $GATEWAY_IN_APP"; exit 1; }

# bundle 内部布局同样随版本变化（旧：AppIcon.icns 在根，新：Contents/Resources/ 下）
ICON="$RES_BUNDLE/Contents/Resources/AppIcon.icns"
[ -f "$ICON" ] || ICON="$RES_BUNDLE/AppIcon.icns"
if [ ! -f "$ICON" ]; then
    echo "错误: 未找到 AppIcon.icns: $RES_BUNDLE"
    exit 1
fi
cp "$ICON" "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>utility</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppSleepDisabled</key>
    <true/>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
</dict>
</plist>
EOF

echo ""
echo "=== 5/6 Sign .app ==="
# 必须签 .app 本身并硬校验：签名失败被吞掉时 bundle 无 _CodeSignature/CodeResources、
# Info.plist 未绑定、identifier 退化为可执行文件名,系统将拒绝为其建立通知授权。
codesign -s "$SIGNING_IDENTITY" --force --options runtime --identifier "$BUNDLE_ID" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo ""
echo "=== 6/6 Package .dmg ==="
DMG="${APP_NAME}-${VERSION}.dmg"
rm -f "$DMG"
# The image copies the source directory's contents to the volume root. Pointing it at the
# .app itself flattens the bundle (Contents/ at root); stage the app so it drags to /Applications.
DMG_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/utility-dmg.XXXXXX")"
DMG_MOUNT="$(mktemp -d "${TMPDIR:-/tmp}/utility-dmg-mount.XXXXXX")"
trap 'hdiutil detach "$DMG_MOUNT" >/dev/null 2>&1 || true; rm -rf "$DMG_STAGE" "$DMG_MOUNT"' EXIT
cp -R "$APP" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
diskutil image create from --format UDZO --volumeName "$APP_NAME" "$DMG_STAGE" "$DMG" >/dev/null
hdiutil attach -nobrowse -readonly "$DMG" -mountpoint "$DMG_MOUNT" >/dev/null
[ -d "$DMG_MOUNT/$APP" ] || { echo "错误: DMG 根目录缺少 $APP: $DMG"; exit 1; }
hdiutil detach "$DMG_MOUNT" >/dev/null

echo ""
echo "=== Done ==="
echo "App:  $APP"
echo "DMG:  $DMG"
echo "Commit: ${COMMIT_MSG}"
echo ""
echo "Install: open $DMG → drag to /Applications"
