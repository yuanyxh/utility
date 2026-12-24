# 提示词模板可视化设置与统一管理协议 实施计划

**目标：** 将全部 25 个提示词纳入统一契约与分组可视化设置页，按组展示、默认填充当前语种、保存即生效，并移除旧的内联提示词配置。
**背景：** 当前仅 `translation.prompt` 与 `prompts.templates`（只允许 translate / translate_auto）可可视化配置；RSS 三个提示词只读内置文件，gateway 20 个提示词仅支持手工放 `~/.config/utility/prompts/<feature>.md`，且 `prompt_loader` 有进程内缓存，保存不会自动生效。
**架构：** gateway 以 front-matter `group` + `contracts/prompts.json` 导出完整清单并新增缓存失效 REST 接口；宿主新增 `PromptCatalog` 聚合清单、统一经 `PromptManager` 读写 `~/.config/utility/prompts/<feature>.md` 覆盖文件；设置页据清单分组渲染，保存后按 runtime 决定即时生效或调用 gateway 重载。
**技术栈：** Swift 6 / SwiftUI / AppKit / SwiftPM；Python 3 / agent-gateway（Starlette REST、unittest）；Yams。
**计划状态：** 已完成（用户批准后执行）
**依据：** 用户需求（2026-12-20）与已确认决策：全部 25 个直接可编辑；旧配置迁移后废弃；gateway 提示词保存后自动生效；`.claude/CLAUDE.md`、`.claude/docs/architecture/llm-and-prompts.md`、`.agent/plans/archive/2026-12-20-prompt-settings/tasks.md`。

## 非目标

- 不开放提示词语言目录的动态增删；语言集合仍由内置目录决定（`zh-Hans` 基线 + `en`）。
- 不把提示词改成 YAML/JSON 字符串存进 `config.yaml`；覆盖层唯一位置是 `~/.config/utility/prompts/<feature>.md`。
- 不改 gateway 提示词的业务判定逻辑，仅增加 `group` 元数据与缓存失效能力。
- 不做提示词版本历史/对比编辑器。

## 全局约束

- 提示词文件契约：front-matter `name`、`group`、`placeholders`、`json_keys`；`placeholders` 集合与正文 `{name}` 双向一致；渲染按名一次性替换。
- 内置模板在 agent-gateway 仓 `src/agent_gateway/prompts/<lang>/<feature>.md`；宿主 `Sources/Gateway/prompts/` 只是打包拷贝。
- 用户覆盖文件语言无关：`<configDir>/prompts/<feature>.md`，两侧候选顺序必须一致。
- 删除覆盖文件等删除操作移入废纸篓，禁止直接 `unlink`。
- 新增/修改/删除配置键必须同步 `default-config.yaml`、`ConfigTypes.swift`、`SettingsCatalog.swift`、设置表单、i18n、README、AGENTS.md、CLAUDE.md、`config.md`。
- 改 JSON 语言包后必须运行 `python3 scripts/gen-l10n.py` 并过 `--check` 与 `check-l10n-contract.py`。
- 提交需用户明确允许；本计划只批准实现与本地验证。

## 复杂度追踪

无。

## 假设

- 假设全部 gateway 提示词由 MCP server 长驻进程与 summarize 一次性子进程加载；保存后只需清 MCP server 进程内 `prompt_loader._cache`，summarize 每次新进程天然读取新文件。若存在其他长驻 gateway 进程加载提示词，需纳入重载清单。
- 假设 RSS 三个提示词迁入 gateway prompts 目录后，宿主可在开发态经 `GatewayResources` 读取同级仓源码、打包态读取 `Gateway/prompts/`。若不成立，保留 RSS 文件在宿主并补第二份清单来源。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 用 front-matter `group` + 导出 `contracts/prompts.json` 作为唯一清单协议 | 需给 25×2 个提示词文件加一行元数据；gateway 契约导出增加扫描逻辑 | 若存在不落文件、运行时生成的提示词，则改为注册表驱动 |
| RSS 三个提示词从宿主迁入 gateway prompts 目录 | 跨仓移动 6 个文件，宿主 `RSSPrompt` 删除 | 若 gateway 不应持有宿主业务提示词，则改由宿主维护本地清单并合并 |
| 覆盖层统一写 `~/.config/utility/prompts/<feature>.md` | 与旧 `translation.prompt`/`prompts.templates` 不兼容，需迁移 | 若迁移导致大量用户旧配置失效，则补充兼容读取窗口期 |
| gateway 保存后走 `/api/prompts/reload` 清缓存 | 需 gateway 新 REST 路由与宿主 MCPClient 调用 | 若无法新增路由，则退化为宿主 `MCPProcessManager.shared.forceRestart()` |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T4 | 统一清单契约可导出、两侧加载器只认覆盖文件、旧配置自动迁移，脚本与单测通过 |
| 完整版 | T5-T6 | 可视化设置页分组展示/编辑/校验/恢复默认/保存生效，文档与端到端校验通过 |
| 增强 | 后续 | 提示词差异对比、按组导入导出、批量恢复默认 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无覆盖目录） | 设置页展示当前语种内置正文；首次保存时创建 `<configDir>/prompts/` 与覆盖文件 |
| 有旧格式数据（`translation.prompt` 或 `prompts.templates`） | 应用启动加载配置前迁移：有效正文按 `PromptManager.saveOverride` 写覆盖文件；旧键从 config.yaml 删除并保留 `.bak`；非法正文记日志 `~/.cache/utility/prompt-migration.log` 后删除旧键 |
| 已有覆盖文件且旧内联值非空 | 旧内联优先级更高，先把既有覆盖文件移入废纸篓，再写入迁移值 |
| 覆盖文件解码/契约失败 | loader 记日志并回退内置模板；设置页显示覆盖文件无效的 danger 警告，允许修正或恢复默认 |
| 旧版本程序写回 | 旧版读取不到旧键即使用内置模板；不写坏覆盖文件（旧版不读覆盖文件对翻译仍按旧逻辑回退） |
| 旧版本读到新数据 | 旧版把 `prompts`/`translation.prompt` 视为未知键保留，不影响运行；恢复时把 `.bak` 复制回 `~/.config/utility/config.yaml` 并重启应用 |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 超限后续跑与完整性 | 验收基线 |
|---|---|---|---|---|
| 单个提示词覆盖文件 | 256 KB | 保存按钮禁用并显示 danger 警告 | 不截断，提示用户拆分或精简后重试 | 超限内容不写盘 |
| 清单契约加载 | 1 MB / 300 ms | 记错误并按空清单处理，设置页提示契约缺失 | 重新同步 `Gateway/prompts.json` 后刷新设置页 | 启动不被阻断 |
| gateway 缓存重载请求 | 5 s | 忽略失败并记日志，界面仍显示已保存 | 用户可手动重启 MCP 服务；下次调用前可重试 | 保存后不阻塞设置页 |
| 设置页全量提示词加载 | 25 个文件，单次主线程读盘 ≤ 50 ms | 异步加载并在完成前显示占位 | 加载完成后一次性发布状态 | 打开提示词页不卡顿 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/core/prompt_catalog.py` | 新建 | group 枚举与提示词清单收集/一致性校验 |
| `agent-gateway/src/agent_gateway/cli/contracts.py` | 修改 | 导出 `contracts/prompts.json` |
| `agent-gateway/src/agent_gateway/core/prompt_template.py` | 修改 | `PromptTemplate` 增加 `group` 字段（可选解析） |
| `agent-gateway/src/agent_gateway/core/prompt_loader.py` | 修改 | 新增 `clear_cache()` |
| `agent-gateway/src/agent_gateway/services/mcp/server_rest.py` | 修改 | 新增 `POST /api/prompts/reload` |
| `agent-gateway/src/agent_gateway/prompts/{zh-Hans,en}/*.md` | 修改 | front-matter 增加 `group`；接收迁入的 `rss_*.md` |
| `Sources/Resources/prompts/rss_*.<lang>.md` | 删除（迁出） | 迁入 gateway prompts |
| `Sources/Core/PromptCatalog.swift` | 新建 | 读取契约、分组、runtime、校验正文 |
| `Sources/Core/PromptManager.swift` | 修改 | 统一读写覆盖文件、内置模板读取、校验与恢复默认 |
| `Sources/Core/GatewayResources.swift` | 修改 | 新增 `contractPath(named:)` 解析 `prompts.json` |
| `Sources/Core/LegacyPromptMigration.swift` | 新建 | 旧内联配置迁移并清理 |
| `Sources/Core/ConfigTypes.swift` | 修改 | 移除 `PromptConfig` 与 `TranslationConfig.prompt` |
| `Sources/RSS/RSSDigestService.swift` | 修改 | 删除 `RSSPrompt`，改走 `PromptManager` |
| `Sources/App/Settings/SettingsPromptsView.swift` | 新建 | 分组提示词设置页与卡片 item |
| `Sources/App/Settings/PromptDraftStore.swift` | 新建 | 设置页草稿、校验、保存与恢复默认 |
| `Sources/App/SettingsView.swift` / `SettingsModel.swift` | 修改 | 接入提示词页草稿保存与重载 |
| `Sources/MCP/MCPClient.swift` | 修改 | 新增 `reloadPrompts()` |
| `scripts/check-prompts-contract.py` | 新建 | 宿主侧清单/分组/i18n 双向校验 |
| `scripts/run-tests.sh` / `scripts/package-utility.sh` | 修改 | 接入清单契约校验与打包断言 |
| `Sources/Resources/{zh-Hans,en}.json` | 修改 | 分组名、提示词名、校验警告文案；重新生成 L10nKeys |

## 依赖图

```mermaid
flowchart TD
    T1[任务 1 清单协议与提示词元数据] --> T3[任务 3 宿主 PromptCatalog 与统一加载]
    T2[任务 2 gateway 缓存重载接口] --> T5[任务 5 可视化设置页]
    T3 --> T4[任务 4 旧配置迁移与移除]
    T3 --> T5
    T4 --> T5
    T5 --> T6[任务 6 文档与全量验证]
```

## 任务

### 任务 1：gateway 提示词清单协议与分组元数据

**文件**

- 新建：`agent-gateway/src/agent_gateway/core/prompt_catalog.py`
- 修改：`agent-gateway/src/agent_gateway/core/prompt_template.py:34-76`
- 修改：`agent-gateway/src/agent_gateway/cli/contracts.py:130-176`
- 修改：`agent-gateway/src/agent_gateway/prompts/{zh-Hans,en}/*.md`（22 个原文件加 `group`，迁入 6 个 `rss_*.md`）
- 迁移：`Sources/Resources/prompts/rss_{digest,summary,titles}.{zh-Hans,en}.md` → gateway 同相对路径
- 测试：`agent-gateway/tests/test_prompt_contracts.py`
- 生成：`agent-gateway/contracts/prompts.json`

**接口**

- 消费：`parse_template(raw, feature, path) -> PromptTemplate`（新增 `group: str`）
- 产出：`collect_prompts(root: Path | None = None) -> list[dict]`；`prompts_contract() -> dict`；导出文件格式 `{"package":"agent-gateway","prompts":[{"key","group","placeholders","json_keys","languages"}]}`

**验收**

- [x] 25 个 feature 全部在 `contracts/prompts.json`，group 仅取 `translation|rss|memory_summary|memory_brain|quality`
- [x] 基线与 `en` 的 `placeholders`/`json_keys`/`group` 一致；缺基线、未知 group、无 group 文件均使导出失败
- [x] gateway 侧行为不变：现有提示词单测全过

**验证**

- 命令：`(cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && PYTHONPATH=src .venv/bin/agent-gateway --export-contracts --contracts-out contracts)`
- 期望：PASS；`contracts/prompts.json` 生成且含 25 项

**依赖 / 规模**：无 / M

- [x] 步骤 1：在 `prompt_template.py` 解析可选 `group` 并写入 `PromptTemplate.group`
- [x] 步骤 2：给 22 个原提示词 + 6 个迁入 RSS 提示词补 `group` front-matter
- [x] 步骤 3：实现 `prompt_catalog.collect_prompts` 与校验，接入 `cli/contracts.py` 导出 `prompts.json`
- [x] 步骤 4：补 `test_prompt_contracts.py` 双向完整性与 group 变异测试
- [x] 步骤 5：运行验证命令

### 任务 2：gateway 提示词缓存失效接口

**文件**

- 修改：`agent-gateway/src/agent_gateway/core/prompt_loader.py:158-190`
- 修改：`agent-gateway/src/agent_gateway/services/mcp/server_rest.py:186-200`
- 测试：`agent-gateway/tests/test_prompt_reload.py`（新建）

**接口**

- 产出：`prompt_loader.clear_cache() -> int`；`POST /api/prompts/reload` 返回 `{"ok": true, "cleared": <int>}`

**验收**

- [x] 修改覆盖文件后调用接口，下一次 `prompt_loader.prompt` 返回新内容
- [x] 接口失败不抛 500，返回 `{"ok": false, "error": ...}`

**验证**

- 命令：`(cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .)`
- 期望：PASS

**依赖 / 规模**：无 / S

- [x] 步骤 1：写失败测试：覆盖文件变更后缓存未失效
- [x] 步骤 2：实现 `clear_cache()` 与 `/api/prompts/reload` 路由
- [x] 步骤 3：运行测试确认通过

### 任务 3：宿主 PromptCatalog 与 PromptManager 统一加载/覆盖

**文件**

- 新建：`Sources/Core/PromptCatalog.swift`
- 修改：`Sources/Core/PromptManager.swift:35-140,149-192`
- 修改：`Sources/Core/GatewayResources.swift:70-100`
- 修改：`Sources/RSS/RSSDigestService.swift:745-752,1290-1331`
- 新建：`scripts/check-prompts-contract.py`
- 修改：`scripts/package-utility.sh:25-35`、`scripts/run-tests.sh`
- 测试：`Tests/UtilityTests/PromptCatalogTests.swift`（新建）、`Tests/UtilityTests/RSSDigestRenderTests.swift:230-265`

**接口**

- 消费：`Gateway/prompts.json`（开发态同级仓 `contracts/prompts.json`），`PromptManager.parseTemplate`
- 产出：
  - `PromptCatalogEntry { key, group, placeholders, jsonKeys, languages }`
  - `PromptGroup { id, order, runtime: .swift|.gateway, titleKey }`
  - `PromptCatalog.shared.entries/groups(for:)`
  - `PromptManager.shared.builtinBody(for:language:) -> String?`
  - `PromptManager.shared.validate(feature:body:) -> [PromptValidationIssue]`
  - `PromptManager.shared.saveOverride(feature:body:) throws`、`removeOverride(feature:) throws`（可注入 trash 闭包）
  - `PromptManager.shared.prompt(for:variables:)` 保留签名，移除 `prompts.templates` 分支

**验收**

- [x] 契约中 25 个 key 全部可按 group 取出；未知 group 记日志并归入兜底组
- [x] 保存覆盖文件写入 `~/.config/utility/prompts/<feature>.md` 且 front-matter 通过 `parseTemplate`；恢复默认调用移入废纸篓并回退内置
- [x] `RSSDigestService` 三个 feature 可通过覆盖文件替换（单测断言覆盖生效）
- [x] `check-prompts-contract.py` 校验契约 key 与 group 在 L10n 中均有文案，缺失返回非零

**验证**

- 命令：`swift build && swift test --filter PromptCatalogTests && python3 scripts/check-prompts-contract.py --contract Sources/Gateway/prompts.json`
- 期望：构建通过；测试 PASS；契约脚本退出码 0

**依赖 / 规模**：T1 / M

- [x] 步骤 1：写 `PromptCatalogTests` 覆盖解析、分组、校验三类错误、保存/恢复默认 roundtrip
- [x] 步骤 2：实现 `GatewayResources.contractPath(named:)` 与 `PromptCatalog`
- [x] 步骤 3：扩展 `PromptManager` 的 builtin/override/validate/save/remove API，移除 templates 分支
- [x] 步骤 4：`RSSDigestService` 改走 `PromptManager`，删 `RSSPrompt`，同步测试
- [x] 步骤 5：实现 `check-prompts-contract.py` 并接入 `run-tests.sh`、`package-utility.sh` 硬断言
- [x] 步骤 6：运行验证命令

### 任务 4：旧配置迁移并移除内联模板键

**文件**

- 新建：`Sources/Core/LegacyPromptMigration.swift`
- 修改：`Sources/Core/ConfigManager.swift:30-115`（`load()` 入口与 `dynamicMapPaths`）
- 修改：`Sources/Core/ConfigTypes.swift:36,58,717-732,845-853`
- 修改：`Sources/Resources/default-config.yaml:285-320`
- 修改：`Sources/App/SettingsCatalog.swift:31,159`
- 修改：`Sources/App/SettingsModel.swift:135-165,350-365,404-460`
- 修改：`Sources/App/Settings/SettingsBasicViews.swift:180-184`
- 修改：`Sources/App/Settings/SettingsTasksView.swift:116-133`
- 修改：`Sources/App/Settings/SettingsComponents.swift:779-875`、`SettingsOptions.swift:6`
- 修改：`Sources/CLI/SettingsCheckCommand.swift:270,404,454`
- 测试：`Tests/UtilityTests/SettingsModelTests.swift`、新建 `LegacyPromptMigrationTests.swift`

**接口**

- 消费：`PromptManager.shared.validate/saveOverride`、`AppPaths.configDir`
- 产出：`LegacyPromptMigration.migrate(configFile:overrideDir:trash:) -> MigrationReport`

**验收**

- [x] 含 `translation.prompt`/`prompts.templates` 的配置在加载前生成对应覆盖文件、旧键从 config.yaml 移除且保留 `.bak`
- [x] 已存在覆盖文件时旧文件移入废纸篓，不直接删除；非法旧正文记日志并移除旧键
- [x] `SettingsCatalog` 覆盖校验仍通过，仓库内不再引用 `prompts.templates`/`translation.prompt`

**验证**

- 命令：`swift build && swift test && bash scripts/e2e-settings.sh`
- 期望：全部 PASS；`e2e-settings.sh` 的覆盖数与配置往返通过

**依赖 / 规模**：T3 / M

- [x] 步骤 1：写迁移测试（正常迁移、冲突移废纸篓、非法正文、幂等）
- [x] 步骤 2：实现 `LegacyPromptMigration` 并在 `ConfigManager.load()` 入口调用
- [x] 步骤 3：移除旧模型字段、设置控件、校验与默认配置段
- [x] 步骤 4：同步 `SettingsCheckCommand` 与 `SettingsModelTests`
- [x] 步骤 5：运行验证命令

### 任务 5：提示词模板分组可视化设置页

**文件**

- 新建：`Sources/App/Settings/PromptDraftStore.swift`
- 新建：`Sources/App/Settings/SettingsPromptsView.swift`
- 修改：`Sources/App/SettingsView.swift:61-150`
- 修改：`Sources/App/SettingsModel.swift:26-85`
- 修改：`Sources/MCP/MCPClient.swift:35-90`
- 修改：`Sources/Resources/zh-Hans.json`、`Sources/Resources/en.json`
- 生成：`Sources/Core/L10nKeys.swift`（`python3 scripts/gen-l10n.py`）
- 测试：`Tests/UtilityTests/SettingsModelTests.swift`、`SettingsCheckCommand.swift`、`scripts/e2e-settings.sh`

**接口**

- 消费：`PromptCatalog.shared`、`PromptManager` 校验/保存 API、`MCPClient.shared.reloadPrompts()`
- 产出：`PromptDraftStore`（`load()`, `items`, `validateAll()`, `applyChanges() -> ApplyResult`）；`MCPClient.reloadPrompts() async`

**验收**

- [x] 设置页按组渲染全部 25 个 item：上方 key（含本地化名称），下方文本域，默认填当前语种内置正文；已有覆盖显示已自定义与恢复默认
- [x] 空内容、缺必需占位符、出现未声明占位符、缺少声明的 JSON 输出键、超 256 KB 时文本域下方显示红色 danger 文案且禁止保存
- [x] 保存后覆盖文件落盘；Swift runtime 提示词立即生效；gateway runtime 提示词触发 `/api/prompts/reload`

**验证**

- 命令：`python3 scripts/gen-l10n.py && swift build && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh`
- 期望：`gen-l10n --check`、`check-l10n-contract.py`、`check-prompts-contract.py`、单测与离屏渲染全通过

**依赖 / 规模**：T2、T3、T4 / L（拆为 5a 草稿与校验、5b 视图与保存接线两个批次执行）

- [x] 步骤 1：补中英文分组名、提示词名、校验文案并重新生成 L10nKeys
- [x] 步骤 2：实现 `PromptDraftStore`（加载、草稿、校验、保存/恢复默认、语言切换仅刷新未修改项）
- [x] 步骤 3：实现 `SettingsPromptsView` 分组卡片与 item 视图，替换旧 `SettingsPromptTemplatesEditor`
- [x] 步骤 4：`SettingsModel.save()` 接入草稿校验与落盘；`reloadFromDisk()` 同步重载；`MCPClient.reloadPrompts()` 保存后调用
- [x] 步骤 5：补单测与离屏渲染检查，运行验证命令

### 任务 6：文档同步与双仓回归

**文件**

- 修改：`README.md`、`README.zh.md`、`AGENTS.md`、`.claude/CLAUDE.md`、`.claude/docs/architecture/llm-and-prompts.md`、`.claude/docs/architecture/config.md`、`.claude/docs/architecture/build.md`
- 修改：`agent-gateway/README.md`、`agent-gateway/README.zh.md`、`agent-gateway/CLAUDE.md`

**接口**

- 消费：前序任务产出与验证命令
- 产出：契约文档（prompts.json 字段、group 取值、runtime 映射、迁移与缓存重载说明）

**验收**

- [x] 两仓文档与实现一致：25 个提示词、分组、覆盖文件位置、旧键已移除、gateway 保存重载链路
- [x] `python3 scripts/check-overfitting.py` 与双仓测试全通过

**验证**

- 命令：`(cd ../agent-gateway && PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t . && ruff check src tests scripts)`；`python3 scripts/check-overfitting.py && bash scripts/run-tests.sh && bash scripts/e2e-settings.sh`
- 期望：全部退出码 0

**依赖 / 规模**：T1-T5 / M

- [x] 步骤 1：同步两仓提示词系统、配置键与架构文档
- [x] 步骤 2：运行双仓回归与过拟合检查，记录 L1/L2 证据，L3 待用户实测

## 检查点

### 检查点 A（T1-T2 后）

- [x] gateway 单测通过
- [x] `contracts/prompts.json` 与 prompts 目录双向一致

### 检查点 B（T3-T4 后）

- [x] `swift build` 与宿主单测通过
- [x] `check-prompts-contract.py` 通过；旧配置迁移测试覆盖正常/冲突/非法/幂等
- [x] `e2e-settings.sh` 通过

### 检查点 C（T5-T6 后）

- [x] 提示词设置页离屏渲染通过，25 个 item 分组齐全
- [x] 保存覆盖文件与 `/api/prompts/reload` 联调通过（L2）
- [x] 两仓文档同步，`check-overfitting.py` 通过

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 契约文件缺失或损坏 | 记录错误，设置页提示不可用；不崩溃 | T3 |
| 覆盖文件无效（占位符不符/非 UTF-8） | loader 回退内置并记日志；设置页显示 danger 并可恢复默认 | T3/T5 |
| 正文为空或仅空白 | 禁止保存，显示 danger | T5 |
| 旧配置与既有覆盖文件同时存在 | 既有覆盖移入废纸篓，写入旧值，旧键清理 | T4 |
| 保存 gateway 提示词时 MCP 未运行 | 覆盖文件落盘成功，重载请求跳过并记日志；下次启动生效 | T5 |
| 切换语言时存在未保存草稿 | 未修改项刷新为新语种默认；已修改草稿保留 | T5 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 提示词文件加 `group` 导致严格解析器拒绝 | 高 | 先让两侧解析器忽略未知键并加测试 | `git -C agent-gateway revert <T1 commit>` 并重导 `contracts/prompts.json` |
| RSS 提示词迁移后开发态读不到 | 中 | 打包脚本与 `GatewayResources` 增加存在性硬断言 | 将 `Sources/Resources/prompts/rss_*` 从 git 历史恢复到 `Sources/Resources/prompts/`，恢复 `RSSPrompt` 后重建 |
| 旧配置迁移丢失用户自定义提示词 | 高 | 迁移前写 `.bak`；非法值写日志；冲突覆盖文件移废纸篓 | `cp ~/.config/utility/config.yaml.bak ~/.config/utility/config.yaml` 并重启应用；从废纸篓恢复覆盖文件 |
| gateway 缓存重载失败导致保存未生效 | 中 | 5 s 超时、失败记日志；手动菜单“重启 MCP 服务” | 点击菜单重启 MCP 服务；`MCPProcessManager.shared.forceRestart()` |
| 设置页 25 个文本域卡顿 | 低 | 异步加载、按分组懒渲染 | 回退到仅渲染当前分组并重新 `swift build` |

## 开放问题

- 无。用户已确认：全部 25 个直接可编辑；旧配置迁移后废弃；gateway 提示词保存后自动生效。

## 批准记录

- 状态：已批准并完成
- 批准人：用户
- 批准时间：2026-12-20
