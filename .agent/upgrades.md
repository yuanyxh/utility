# 依赖升级

最近扫描：2026-12-24（`python3 scripts/check-deps.py --outdated` / `--audit`：6 个锁定包无过时版本、OSV 无告警；2026-12-21 首轮扫描与升级见下表）
命令：`python3 scripts/check-deps.py --outdated` / `--audit`（内部 `git ls-remote --tags --refs <repo>` 与 OSV `SwiftURL`）；SwiftPM 无内置 outdated / audit 子命令
范围：`Package.resolved` 中的直接依赖、传递依赖与工具链

## 候选项

| 包或运行时 | 当前到最新 | 变更类型 | 推荐 |
| --- | --- | --- | --- |
| GRDB.swift | 7.12.0 到 v7.12.1 | patch | 已升级 2026-12-21（补丁批）；读重入检查优化与只读模式中断处理 |
| Yams | 6.2.2 到 6.4.1 | minor | 已升级 2026-12-21（minor 批）；锚点冲突修复、`decodeAll`、libyaml 0.2.7；深层嵌套错误类型由 `parser` 改为 `scanner` |
| SwiftTerm | 1.99.2 到 v1.99.6 | patch | 已升级 2026-12-21（补丁批）；含链接查找崩溃修复与性能改动，终端交互回归待 L3 确认 |
| swift-argument-parser | 1.8.2 到 1.8.2 | 已最新 | 无需动作 |
| swift-png（传递） | 4.5.2 到 4.5.3 | patch | 已升级 2026-12-21（补丁批）；32 位 LZ77 陷阱修复 |
| h（传递） | 1.0.1 到 1.0.1 | 已最新 | 无需动作 |
| Swift 工具链 | 6.4.4（已安装），tools-version 5.9 | 已最新 | 无需动作 |

OSV 审计：六个包当前锁定版本均无已知公告。

破坏性核查（2026-12-21）：GRDB 7.12.1、swift-png 4.5.3 仅补丁修复无 API 破坏；Yams 6.4.0 的 Breaking 仅 Bazel 8，6.4.1 把过深嵌套的异常从 `YamlError.parser` 改为 `YamlError.scanner`，本仓只用 `YAMLDecoder`/`load`/`dump` 且不匹配该错误类型；SwiftTerm 1.99.4 调整 `AppleTerminalView.setCursorColor` 签名，本仓只用 `LocalProcessTerminalView`/`TerminalView`，不受影响，升后需终端回归。

## 决策

| 日期 | 事项 | 决策 | 依据 |
| --- | --- | --- | --- |
| 2026-11-23 | 四项直接依赖扫描 | 仅 SwiftTerm 有 patch，暂不单独升级；下次构建/发布一并验证 | 其余已最新，patch 无安全公告驱动 |
| 2026-12-21 | 依赖重新盘点（含传递依赖） | 用户确认：patch 批（GRDB 7.12.1 + SwiftTerm 1.99.6 + swift-png 4.5.3）与 Yams 6.4.1 分开升级 | 无安全公告；manifest 的 `from:` 已允许新版本，无需改 Package.swift |
| 2026-12-21 | 用户授权后升级 Swift 依赖 | 已执行：补丁批（GRDB 7.12.1 + SwiftTerm 1.99.6 + swift-png 4.5.3）→ Yams 6.4.1；每批后 `swift build` 与 `bash scripts/run-tests.sh` 均通过（203 tests，9/9 检查）；回滚点为 `git checkout -- Package.resolved && swift package resolve` | 破坏性核查无源码改动需求；终端/SwiftTerm 交互 L3 未执行 |
| 2026-12-21 | 部署 1.3.12 后核查生产 venv | 已直接升级生产 venv 50 个包到 gateway 已测版本（保留 protobuf 6.33.6/tokenizers 0.23.3），jusText 移入 `~/.Trash/justext-prod-removal-20261221-1147/`；`pip check`、导入与隔离 `--check` 通过；需重启 Utility 与所有 `utility -a` 会话生效，下次打包自动刷新 constraints | 包内旧 constraints 与新 wheel 的 tree-sitter 0.27 约束冲突，导致部署时约束安装失败回退无约束安装 |

## 规则

- 记录扫描命令与日期；不得把记忆中的版本当作当前版本。
- 优先检查安全修复；高危公告不得静默延后。
- 一次只推荐一批升级；主要版本必须附风险说明并取得用户确认。
- 已采纳的推荐进入计划或待办；本文件只记录候选项与决策，不记录执行步骤。
- 每批升级后与发布前重新扫描。
