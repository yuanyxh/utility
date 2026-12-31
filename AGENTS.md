# AGENTS.md — Utility

> 启动契约：只放常驻约束、加载策略与入口索引；实现细节与不变量在链接文档里，不在此复制。
> **必须基于事实而不是猜测**

## 项目概述

**utility** — macOS 菜单栏工具（Swift + AppKit + SPM）。宿主负责终端工作区、剪贴板历史、翻译与 OCR、Stage 暂存、RSS 日报、定时任务、模型代理、项目图、Agent Mesh 与设置界面；模型调用、MCP 记忆、检索与 HTTP 代理由独立仓 `agent-gateway` 提供，宿主按角色拉起 Python 子进程。功能清单与模块概览见 [`.claude/docs/architecture/overview.md`](.claude/docs/architecture/overview.md)。

- 面向人的文档（安装、配置、使用、开发、排障）在 [`docs/zh/`](docs/zh/README.md) 与 [`docs/en/`](docs/en/README.md)；根目录 `README.md` / `README.zh.md` 只是总纲入口
- 本仓不包含 Python 源码，禁止在本仓新增服务端、Agent 或移动端代码

## 开始任何任务前

1. 读一次 `.agent/status.md` 的当前目标与阻塞；有链接计划时先读该计划。不要遍历 `.agent/`。
2. 按下方加载策略取用本次任务命中的内容，未命中的不读。
3. 修改某个模块前，先读「模块文档索引」里对应的架构文档。
4. 技术选型、升级或引入依赖前，读 `.agent/research.md` 与 `.agent/upgrades.md`。

## 常驻约束

<!-- core:start -->
1. **提交时机**：用户明确测试通过后才提交；只提交暂存区（`git commit` 不加 `-a`）。提交、推送、合并与改写历史均需用户明确授权。
2. **删除与不可逆操作**：删除优先移入废纸篓；不可逆、产生费用、涉及隐私或目标冲突时先暂停确认。
3. **事实优先**：代码、测试、日志与官方资料高于记忆和猜测；Bug 修复先复现再定位，禁止猜测修改；看不懂先查 `git log`，仍不明问用户。
4. **小步聚焦**：大改动先确认方案；一个提交只做一件事，信息格式 `类型(范围): 摘要`。
5. **私人信息与过拟合**：真实私人信息、个人路径与生产样本不得写入跟踪文件、文档或提交记录；改动须通过 `python3 scripts/check-overfitting.py`。
6. **用户修正优先**：记忆、规则与用户当次修正冲突时停止确认，旧条目标记 superseded。
7. **设计原则**：最小暴露、视图与逻辑解耦、跨模块走 EventBus、核心逻辑可无头调用、复用优先于重复。
8. **类型化边界**：跨语言 JSON/YAML 与未知键树统一 `ConfigValue`/`Codable`，生产与测试禁止新增 `[String: Any]`、`as? [String: Any]` 与 `JSONSerialization`。
9. **配置同步**：新增或修改配置键必须在同一次改动同步默认模板、模型与解码、设置界面与 i18n、文档；详见 `.agent/rules/config-settings-sync.md`。
10. **文档同步**：任何逻辑改动（命令、路径、配置、接口、行为）必须检查文档，并在同一次改动内新增或修改对应文档；面向人的文档在 `docs/zh/` 与 `docs/en/` 中英文同步，只写用户视角行为与公开入口、禁止罗列内部表/列/字段（DOC-10），提交前跑 `python3 scripts/check-docs.py`。
11. **架构升级一次到位**：不降级、不保留旧实现、不做兼容回退、不加开关或配置项。
12. **完成前验证**：声称完成前实跑对应命令并给退出码；证据分级（L1 存在性 / L2 行为 / L3 端到端）见 `.agent/rules/testing.md`。
13. **互操作性（INT-01..INT-05）**：每一项受支持的协议、格式与传输形态（直通、双向转换、流式/非流式）提供等价的治理与观测能力；禁止因结构未适配而整体旁路，例外须用户决策并登记；详见 `.agent/rules/interoperability.md`。
<!-- core:end -->

## 加载策略

| 内容 | 触发 | 位置 |
| --- | --- | --- |
| 本契约与常驻约束 | 每次会话 | 平台自动加载（Claude Code 经 `.claude/CLAUDE.md` 入口） |
| 当前目标与阻塞 | 每次任务开始 | `.agent/status.md` |
| 模块实现细节与不变量 | 修改对应模块 | `.claude/docs/architecture/` |
| 领域关注点 | 涉及 macOS / 终端集成 | `.agent/domains/` |
| 规则（权威正文） | 命中主题 | `.agent/rules/`；路径规则入口 `.claude/rules/` |
| 技能 | 命中触发条件 | `.agent/skills/<name>/SKILL.md`；入口 `.claude/skills/` |
| 任务计划 | 恢复当前任务 | `.agent/plans/` |
| 未排期工作 | 选择下一项任务 | `.agent/backlog.md` |
| 依赖升级 | 升级或发布 | `.agent/upgrades.md` |
| 历史依据与复盘 | 需要历史或教训 | `.agent/decisions.md`、`.agent/lessons.md` |
| 环境与验证入口 | 安装、构建失败 | `.agent/environment.md` |
| 技术选型结论 | 选型、升级、新依赖 | `.agent/research.md` |
| 跨会话结论 | 需要长期事实 | `.agent/memory/INDEX.md` |

## 模块文档索引

修改对应模块前必读；模块内「不变量」优先于历史说明与过时记录。

| 模块 | 文档 |
| --- | --- |
| 组件总览 / 并发 / 内存基线 | `.claude/docs/architecture/overview.md` |
| 面板 / EventBus / 热键 / Stage / OCR | `.claude/docs/architecture/panel-ui.md` |
| 多终端（tmux / SwiftTerm） | `.claude/docs/architecture/terminal.md` |
| 终端工作区 / 布局 / 会话恢复 | `.claude/docs/architecture/workspace.md` |
| 配置加载（Yams / decodeIfPresent） | `.claude/docs/architecture/config.md` |
| 跨仓契约与全局协议（宿主消费端） | `.claude/docs/architecture/contracts.md` |
| 构建、验证与 scripts 目录 | `.claude/docs/architecture/build.md` |
| Python 运行时 / 守护 / 日志 | `.claude/docs/architecture/python-runtime.md` |
| Python 层位置 / 模块入口 / wheel | `.claude/docs/architecture/python-layout.md` |
| Token Proxy | `.claude/docs/architecture/token-proxy.md` |
| LLM 调用与提示词 | `.claude/docs/architecture/llm-and-prompts.md` |
| MCP 服务（edge / worker 多角色） | `.claude/docs/architecture/mcp-server.md` |
| Agent Mesh / 服务卡 / 工作区协议 | `.claude/docs/architecture/agent-mesh.md` |
| RSS 采集 / 解析 / 日报 | `.claude/docs/architecture/rss.md` |
| 项目依赖图 graph.sqlite | `.claude/docs/architecture/project-graph.md` |
| 检索性能约定 | `.claude/docs/architecture/retrieval.md` |
| 记忆神经网 / 锚点与摘要 | `.claude/docs/architecture/memory-brain.md` |
| 换机迁移 / 数据归档 / 首启引导 | `.claude/docs/architecture/portability.md` |

## 技能索引

| 技能 | 触发 |
| --- | --- |
| `build` | 实现需求、继续开发、修复小问题 |
| `review` | 审查变更、合并前检查 |
| `hunt` | 报错、崩溃、回归 |
| `learn` | 沉淀经验、复盘 |
| `upgrade` | 依赖与运行时升级 |
| `sandbox` | 端到端验证、隔离环境、沙箱 |
| `steward` | agent 体检、环境检查、资产腐化 |

## 工作循环

计划 → 实现 → 自测 → 审查 → 对账 → 更新状态 → 发布 → 观察。多步骤任务写入 `.agent/plans/`，逐步更新证据；未排期工作写入 `.agent/backlog.md`。

## 维护约定

修复、发布、重构或用户纠正后运行 `learn` 沉淀可复用教训；体检报告过期或增删 agent 资产前运行 `steward`；集成与端到端验证前用 `sandbox` 建立一次性环境并禁用生产凭据与数据。

## 验证命令

| 用途 | 命令 |
| --- | --- |
| 构建 | `swift build` |
| 格式化 / 静态检查 | `xcrun swift-format lint --recursive --configuration .swift-format Sources` |
| 测试与契约 | `bash scripts/run-tests.sh` |
| 文档检查（链接 / 双语 / 结构） | `python3 scripts/check-docs.py` |
| 文档计数门禁 | `python3 scripts/check-doc-contracts.py` |
| 过拟合门 | `python3 scripts/check-overfitting.py` |
| i18n | `python3 scripts/gen-l10n.py --check` 与 `python3 scripts/check-l10n-contract.py` |
| 动态访问门禁 | `python3 scripts/check-dynamic-access.py` |
| 入口与提示词契约 | `python3 scripts/check-gateway-entries.py --entries ../agent-gateway/contracts/entries.json`、`python3 scripts/check-prompts-contract.py --contract ../agent-gateway/contracts/prompts.json` |
| 隔离 E2E | `bash scripts/e2e-isolated.sh`（临时 HOME） |
| 设置隔离 E2E | `bash scripts/e2e-settings.sh`（临时 HOME） |
| 打包 | `SIGNING_IDENTITY=<sha1> bash scripts/package-utility.sh` |

完整命令、打包与踩坑见 `.claude/docs/architecture/build.md`。Python 侧验证在 `agent-gateway` 仓内执行。

## 提交规范

- 一个提交只做一件事；信息格式 `类型(范围): 摘要`，类型限定 feat / fix / refactor / test / docs / chore / perf / build。
- 提交、推送、合并与改写历史均需用户明确授权；未授权时只给建议与命令。
- 不提交生成物、依赖目录、本地配置、凭据与验证数据。

## 断点规则

只在四种情况暂停：不可逆操作、产生费用、涉及隐私或合规、目标冲突。其余按默认值推进并记入 `.agent/decisions.md`。

## 未来规划与仓边界

- Python 能力层在独立仓 `agent-gateway`（随 app 分发 wheel，首启装 venv）；服务端与 RN/Expo 在独立 workspace 仓
- Orchestrate 代码已移除，设计沉淀见 `.agent/plans/legacy/`
- 当前目标与进度只看 `.agent/status.md`
