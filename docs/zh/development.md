# 开发指南

面向参与 Utility 开发与打包的读者。修改代码前建议先阅读仓库内的 `AGENTS.md` 以及 `.claude/docs/architecture/` 中对应模块文档。

## 环境准备

- macOS 14+、Xcode Command Line Tools（Swift 5.9+）
- Python 3.12+ 与 tmux（运行 AI 层与终端时需要）
- 可选：同级目录检出 `agent-gateway` 仓，开发态会直接使用其 Python 源码

## 构建与运行

```bash
# 调试构建
swift build
.build/debug/utility

# 发布构建
swift build -c release
.build/release/utility

# 查询产物目录（脚本中不要硬编码构建目录）
swift build -c debug --show-bin-path
```

资源 bundle 缺失时应用启动会失败（`unable to find bundle named utility_utility`），因此构建脚本对资源目录一律硬失败。

验证改动是否进入二进制：

```bash
strings .build/debug/utility | grep <关键字>
```

## 测试与质量门

常用检查：

```bash
swift build
xcrun swift-format lint --recursive --configuration .swift-format Sources
bash scripts/run-tests.sh
bash scripts/e2e-isolated.sh
bash scripts/e2e-settings.sh
```

`scripts/run-tests.sh` 依次执行：

1. 示例一致性（`check-examples-parity.py`）
2. i18n 生成文件校验（`gen-l10n.py --check`）
3. i18n 契约（`check-l10n-contract.py`）
4. 架构、契约、文档检查（`check-architecture.py`、`check-contracts.py`、`gen-contracts.py --check`、`check-api-paths.py`、`check-doc-contracts.py`、`check-docs.py` 及其测试）
5. 工作区模型检查（`utility workspace-check`）
6. 归档与依赖检查（`utility archive-check --roundtrip`、`setup-check`）
7. Swift 单元测试（`swift test`）
8. 动态访问门禁（`check-dynamic-access.py`）
9. 过拟合门（`check-overfitting.py`）

隔离验证脚本使用临时 `HOME` 与 `CFFIXED_USER_HOME`，不会触碰真实配置：

- `bash scripts/e2e-isolated.sh`：临时 HOME 中运行 `utility -a`，验证首次建图、watcher 增量与 `project_lookup` / `project_impact`
- `bash scripts/e2e-settings.sh`：运行 `settings-check --coverage --roundtrip --render`，断言配置覆盖、保存往返、未知键保留、非法值拒绝与 15 个分类及 20 个子页离屏渲染（共 35 张 PNG），并比对生产配置未被修改

## 契约同步

跨仓契约由 `agent-gateway` 定义并导出：

```bash
python3 scripts/check-contracts.py
python3 scripts/gen-contracts.py --check
python3 scripts/check-gateway-entries.py --entries ../agent-gateway/contracts/entries.json
python3 scripts/check-prompts-contract.py --contract ../agent-gateway/contracts/prompts.json
python3 scripts/check-data-contract.py --contract ../agent-gateway/contracts/data.json
```

- 上下游变更顺序：gateway 修改并 `--export-contracts` → 复制契约到 `Sources/Gateway/` → 运行对应生成器 → 运行校验
- `Sources/Gateway/` 副本与生成的 Swift 常量禁止手改
- 新增/修改配置键需同步 `default-config.yaml`、`ConfigTypes`、`SettingsCatalog`、设置表单、i18n、文档（`docs/zh/configuration.md`、`docs/en/configuration.md`、`.claude/docs/architecture/config.md`），见 `.agent/rules/config-settings-sync.md`

## i18n 与提示词

修改界面文案：

1. 编辑 `Sources/Resources/zh-Hans.json` 与 `Sources/Resources/en.json`
2. 运行 `python3 scripts/gen-l10n.py` 重新生成 `L10nKeys.swift`
3. 运行 `python3 scripts/gen-l10n.py --check` 与 `python3 scripts/check-l10n-contract.py`

占位符只支持 `{name}`、`{name:d}`、`{name:.Nf}`。提示词文件由 gateway 仓维护并随打包同步到 `Sources/Gateway/prompts/`，修改提示词后运行 `check-prompts-contract.py`。

## 文档开发

- 面向人的文档中英对称：`docs/zh/` 与 `docs/en/` 文件同名镜像
- 新增或改名文档时同时更新两个语言目录与两侧 README 的链接
- 修改后运行：

```bash
python3 scripts/check-docs.py
python3 scripts/check-doc-contracts.py
```

`check-docs.py` 校验相对链接可达、双语镜像完整、单个一级标题、代码块语言标注，并禁止面向人的文档出现未列入公开白名单的下划线内部字段；`check-doc-contracts.py` 校验受管文档中的契约计数（提示词、分组、契约、生成器、schema 版本、渠道数）。

## 打包与发布

```bash
SIGNING_IDENTITY=<证书名或 SHA1> bash scripts/package-utility.sh
```

脚本执行：

1. `swift build -c release`，并校验资源 bundle 存在
2. 定位 gateway 源码：`GATEWAY_REPO` 显式路径 → 同级 `../agent-gateway`（干净时自动快进）→ `GATEWAY_CACHE` 自动克隆/更新
3. 同步 wheel、提示词与契约资源到资源 bundle，清理 `__pycache__`
4. 签名二进制与资源，组装 `Utility.app`，校验签名
5. 用 `diskutil image create` 生成 `Utility-<版本>.dmg`，并挂载校验卷根存在应用

`VERSION` 是唯一版本来源，每次打包自动递增 patch 版本。对外分发时用 Developer ID 签名并公证：

```bash
xcrun notarytool store-credentials "utility-notary" \
  --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"
xcrun notarytool submit Utility-<版本>.dmg --keychain-profile utility-notary --wait
xcrun stapler staple Utility-<版本>.dmg
```

## 贡献流程

1. 在仓库根目录阅读 `AGENTS.md` 与对应模块文档，确认改动范围与不变量
2. 从主分支创建分支，小步修改；涉及跨仓协议时先在 `agent-gateway` 变更并同步契约（见[跨仓契约](contracts.md)）
3. 任何逻辑改动检查并同步文档：`docs/zh/` 与 `docs/en/` 同名镜像，修改任一语言同步另一语言
4. 本地运行 `bash scripts/run-tests.sh`；涉及配置、界面或端到端路径时按需运行 `bash scripts/e2e-settings.sh`、`bash scripts/e2e-isolated.sh`
5. 提交使用 `类型(范围): 摘要` 格式；只提交暂存区，推送或合并前取得明确授权
6. 在变更说明中列出改动内容、验证命令与退出码、实际未解决的边界

## 依赖审计

```bash
python3 scripts/check-deps.py
python3 scripts/check-deps.py --outdated
python3 scripts/check-deps.py --audit
```

`--outdated` 与 `--audit` 需要网络；网络不可达时返回退出码 2。
