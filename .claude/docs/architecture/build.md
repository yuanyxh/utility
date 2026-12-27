# 构建、验证与脚本目录

> 从 `AGENTS.md` 分层迁出（2026-11-03），内容逐字保留。
> 交付前必须按本文件实跑对应命令。

## Build

- Clean build: `rm -rf .build && swift build`
- 二进制：`.build/debug/utility`、release 为 `.build/release/utility`（SwiftPM 维护的符号链接）
- 实际产物目录随 SwiftPM 版本变化（旧 `.build/arm64-apple-macosx/{debug,release}`，新 `.build/out/Products/{Debug,Release}`）——**脚本中禁止硬编码，用 `swift build -c <config> --show-bin-path` 查询**
- 验证改动进二进制：`strings .build/debug/utility | grep keyword`
- ⚠️ `package-utility.sh` 曾硬编码 `.build/arm64-apple-macosx/release/utility_utility.bundle` 且包在 `if [ -d ]` 里，新版布局下该目录不存在 → 资源 bundle 被**静默漏拷**（app 18M→9.8M），启动即 `Fatal error: unable to find bundle named utility_utility`（`resource_bundle_accessor.swift`）。资源缺失一律硬失败，不做条件跳过
- `package-utility.sh` 的 gateway 源码解析顺序：显式 `GATEWAY_REPO`（原样使用，不联网）→ 同级 `../agent-gateway`（存在即用；工作区无未提交改动时自动 `git pull --ff-only`，有改动或拉取失败提示后用本地状态）→ 无同级仓时自动浅克隆/更新 `$HOME/.cache/utility/packaging/agent-gateway`（`GATEWAY_REMOTE`、`GATEWAY_REF` 默认 master、`GATEWAY_CACHE` 可覆盖）；克隆/拉取失败硬失败
- 版本唯一来源是仓库根 `VERSION`：`package-utility.sh` 每次打包自增 patch 并写回，无文件时以 `INITIAL_VERSION=1.0.93` 起步
- macOS 26 起 `hdiutil create` 弃用，打包改用 `diskutil image create from --format UDZO --volumeName "$APP_NAME" <暂存目录> "$DMG"`；该命令把源目录的内容铺到卷根，源必须是有 `Utility.app` 的暂存目录，直接指向 `.app` 会把 `Contents/` 铺到根、拖拽安装失效。打包后挂载断言卷根存在 `$APP`，缺了直接失败
- ⚠️ **bash 3.2 会把紧跟 `$VAR` 的全角字符并入变量名**（`$VERSION（` → `VERSION<乱码>: unbound variable`，`set -u` 下直接退出）：变量后接中文/全角标点必须写 `${VAR}`

## Verification

交付前必须实跑（行为约束见 `.claude/rules/verification-before-completion.md`）：

```bash
swift build
python3 scripts/gen-l10n.py --check
python3 scripts/check-l10n-contract.py          # 加 --python-root ../agent-gateway/src/agent_gateway 连 Python 侧一起查
python3 scripts/check-examples-parity.py
python3 scripts/check-architecture.py
python3 scripts/check-dynamic-access.py        # Sources/Tests 动态访问白名单只减不增
python3 scripts/check-contracts.py
python3 scripts/gen-contracts.py --check
python3 scripts/check-doc-contracts.py
python3 scripts/check-docs.py
python3 scripts/check-gateway-entries.py --entries ../agent-gateway/contracts/entries.json
python3 scripts/check-data-contract.py --contract ../agent-gateway/contracts/data.json
python3 scripts/check-prompts-contract.py --contract ../agent-gateway/contracts/prompts.json
bash scripts/run-tests.sh
bash scripts/e2e-isolated.sh                    # 临时 HOME 跑真实 agent 模式 + 图库增量
bash scripts/e2e-settings.sh                    # 临时 HOME 跑真实二进制 settings-check（覆盖 + 保存往返）
```

打包产物验证（本地不打包也能跑 wheel 路径）：`UTILITY_GATEWAY_USE_WHEEL=1 .build/debug/utility`。
干净 clone 直接 `swift build` 不含 wheel、也没有同级仓时 AI 功能不可用——发包必须走 `package-utility.sh`。
**Python 侧验证在 `agent-gateway` 仓内做**（unittest、向量缓存不变式、web-search）：`PYTHONPATH=src ~/.config/utility/mcp-venv/bin/python3 -m unittest discover -s tests -t .`。
本仓已无 Python 源码，`Sources/MCPScripts` 于 2026-10-26 删除。

## scripts 目录

- `scripts/` 根放可执行入口（`check-*.py`、`gen-l10n.py`、`package-utility.sh`、`run-tests.sh`、`e2e-isolated.sh`）与共享辅助模块（`contract_cli.py`、`contract_checks.py`）；入口路径被文档与 `run-tests.sh` 引用，**不得移动**
- 契约生成器与检查器复用 `contract_cli.py` 的版本校验、路径解析、参数解析、生成/校验输出骨架；新增契约脚本不得复制这套 CLI 骨架
- `e2e-isolated.sh`：`HOME`/`CFFIXED_USER_HOME` 指向临时目录，软链 gateway `.venv`，真实跑 `utility -a`；断言首建、watcher 增量、`project_lookup`/`project_impact`。`KEEP_TEMP=1` 保留现场，`GATEWAY_REPO`/`PYTHON` 可覆盖路径，失败自动保留并打印日志尾部
- `e2e-settings.sh`：临时 `HOME` + `CFFIXED_USER_HOME` 跑真实二进制的 `settings-check --coverage --roundtrip --render`，断言默认配置键全覆盖、保存/备份/重载往返、嵌套未知键保留与可编辑映射删除生效、`agent-gateway.yaml` 同步、非法值拒绝写入、14 个分类离屏渲染 PNG 非空，并用 SHA-256 比对生产配置未变（`RENDER=0` 可跳过渲染）
- `check-dynamic-access.py`：扫描 `Sources/` 与 `Tests/` 的 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization`，读取 `dynamic-access-allowlist.txt`；白名单外新增命中失败，已接入 `run-tests.sh`
- `check-deps.py`：离线校验 `Package.swift` 与 `Package.resolved` 版本范围；`--outdated` 经 `git ls-remote` 对比 semver；`--audit` 查询 OSV `SwiftURL`；网络未知退出码 2，`.agent/profile.yaml` 的 `verify.outdated`/`verify.audit` 使用它
- `check-overfitting.py`：按仓库特征自动选择扫描 profile（utility / gateway），私有词表来自本机配置目录，gateway 模型名白名单来自该仓 `scripts/overfitting-whitelist.json`；`--repo` 可扫描其他仓
- 校验器实现放子包或 `contract_checks.py`；新增校验脚本同样建包，根部入口只做 import + `main()`
- 子包内路径常量：`SCRIPTS_DIR = dirname(dirname(__file__))`、`ROOT = dirname(SCRIPTS_DIR)`
- 引用 Python 源码的校验（`router_contract`、`config_parity`、web-search、向量缓存不变式）已随源码迁往 `agent-gateway` 仓的 `scripts/`
- `gen-l10n.py` 只写 `L10nKeys.swift`；Python 侧语言包由 agent-gateway 自持（`locales/*.json`），本仓不再生成
