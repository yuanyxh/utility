# 全部配置项接入可视化设置 实施计划

**目标：** `config.yaml` 的全部配置项都能在设置窗口中以可视化控件查看与修改，保存后经既有 `ConfigManager.apply` 落盘并生效。
**架构：** 设置窗口改为侧边栏分类 + 分组表单；新增可复用控件（清除按钮文本、数字、列表、映射、复杂对象编辑器）；为未建模的 `search` 段补 Swift 配置模型；保存前统一校验与空列表清理。
**计划状态：** 已完成（用户 2026-12-16 /goal 指令；审查修复与隔离端到端验证通过，未提交）
**依据：** 用户 2026-12-16 需求；现状 `Sources/App/SettingsView.swift:1-238`、`Sources/App/SettingsModel.swift:1-114`、`Sources/Core/ConfigTypes.swift:1-937`、`Sources/Resources/default-config.yaml:1-391`、`.claude/docs/architecture/config.md`、`panel-ui.md`。
**既有约束：** 配置默认值三处一致；YAML 键名必须与属性名一致；i18n 只走 `Sources/Resources/<lang>.json` 并重生成 `L10nKeys.swift`；不改动工作区已有未提交的 RSS 质量评分改动；不提交。

## 范围

覆盖 `default-config.yaml` 全部 136 个叶子配置项：
- 标量/布尔/枚举：逐项 `Toggle` / `TextField` / `Picker` / 数字框
- 字符串数组：列表编辑器（增删改）
- 映射：`synonyms`、`prompts.templates`、`toolDefaults`
- 对象数组：`rss.feeds`、`modelProxy.providers`、`modelProxy.outputFilter.rules`、`modelProxy.clientAccel.clients`、`tasks`

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `Sources/Core/ConfigTypes.swift` | 修改 | `AppConfig` 增加 `search` 段模型；`TaskExecConfig` 增加编辑用 type/command 访问器 |
| `Sources/App/SettingsModel.swift` | 修改 | 可选段绑定助手、完整校验、保存前清理空字符串列表 |
| `Sources/App/SettingsCatalog.swift` | 新建 | 配置路径清单（与测试/CLI 覆盖校验共用） |
| `Sources/App/Settings/SettingsComponents.swift` | 新建 | 可复用表单控件与列表/映射编辑器 |
| `Sources/App/Settings/SettingsBasicViews.swift` | 新建 | 应用、通用、AI、剪贴板、翻译、暂存、终端、工作区、项目图、搜索 |
| `Sources/App/Settings/SettingsMCPView.swift` | 新建 | MCP 段全部字段 |
| `Sources/App/Settings/SettingsProxyView.swift` | 新建 | 模型代理段（提供方、输出瘦身规则、客户端表） |
| `Sources/App/Settings/SettingsRSSView.swift` | 新建 | RSS 订阅源、日报与质量评分 |
| `Sources/App/Settings/SettingsTasksView.swift` | 新建 | 定时任务与提示词模板 |
| `Sources/App/SettingsView.swift` | 重写 | 侧边栏分类导航 + 底部操作栏 |
| `Sources/App/SettingsWindowController.swift` | 修改 | 窗口尺寸适配新布局 |
| `Sources/CLI/SettingsCheckCommand.swift` | 新建 | 隔离 HOME 下覆盖校验与保存/重载往返验证 |
| `Sources/CLI/UtilityCLI.swift` | 修改 | 注册 `settings-check` 子命令 |
| `Sources/Resources/zh-Hans.json` / `en.json` | 修改 | 新增字段标签、分组与通用控件文案 |
| `Sources/Core/L10nKeys.swift` | 生成 | `scripts/gen-l10n.py` 重新生成 |
| `Tests/UtilityTests/SettingsModelTests.swift` | 新建 | 校验、清理、保存往返与覆盖测试 |
| `scripts/e2e-settings.sh` | 新建 | 临时 HOME 跑真实二进制 `settings-check` 并断言生产配置未变 |
| `.claude/docs/architecture/config.md` | 修改 | 记录设置界面覆盖与 `search` 模型 |

## 任务

### 任务 1：配置模型与覆盖清单

- 修改 `Sources/Core/ConfigTypes.swift`：新增 `SearchConfig` / `SearchRuntimeConfig` 并接入 `AppConfig` 解码与默认值（timeoutSeconds=25、parallel=false、concurrency=4，与 `default-config.yaml` 一致）；`TaskExecConfig` 增加 `typeName` / `commandText` / `init(typeName:command:)` 供编辑器使用。
- 新建 `Sources/App/SettingsCatalog.swift`：列出全部配置路径（集合键如 `mcp.synonyms` 可覆盖子树）。
- 新建 `Tests/UtilityTests/SettingsModelTests.swift`：模板叶子键全部被清单覆盖；`search` 解码非默认值；保存往返保留全部段与未知顶层键。

### 任务 2：可复用控件与列表/映射编辑器

- 新建 `Sources/App/Settings/SettingsComponents.swift`：带清除按钮的文本/密码/数字字段、`SettingsStringList`、`SettingsMapEditor`、`SettingsToolDefaultsEditor`、`SettingsCard` 容器。
- i18n 基础键：`settings.clear/add/remove/add_item/empty_list/empty_entries/key/value/...`。

### 任务 3：设置模型校验与绑定助手

- 修改 `Sources/App/SettingsModel.swift`：新增 `mcpBinding(_:)`、`proxyBinding(_:)` 等可选段绑定；`validate()` 覆盖端口、范围、热键、必填项与重复任务名；`prepareForSave()` 清理各字符串数组空项。
- 测试 `SettingsModelTests`：非法端口/负数/越界/非法热键/重复任务名/空 feed 报错；空列表项被清理。

### 任务 4：全部分类表单

- 重写 `Sources/App/SettingsView.swift` 为侧边栏导航 + `Form` 详情 + 保留底部操作栏与导出入口。
- 新增 5 个表单文件覆盖全部 136 项，数组/映射使用任务 2 控件。
- 修改 `SettingsWindowController.swift` 窗口尺寸（1040×720，最小 860×560）。
- 新增中英文字段与分组文案，运行 `scripts/gen-l10n.py`。

### 任务 5：隔离验证与文档

- 新增 `Sources/CLI/SettingsCheckCommand.swift` 并注册到 `UtilityCLI`。
- 新增 `scripts/e2e-settings.sh`：临时 `HOME` + `CFFIXED_USER_HOME` 运行真实二进制 `settings-check`，校验覆盖、保存往返、非法值拒绝与生产 `~/.config/utility` 不变。
- 更新 `config.md` 与 README 设置说明（如涉及）。
- 验证命令：
  - `swift build`
  - `bash scripts/run-tests.sh`
  - `python3 scripts/gen-l10n.py --check && python3 scripts/check-l10n-contract.py`
  - `bash scripts/e2e-settings.sh`
  - `xcrun swift-format lint --recursive --configuration .swift-format Sources`

## 风险与回滚

| 风险 | 缓解 | 回滚 |
|---|---|---|
| 新增 `search` 模型与既有未知键合并冲突 | 默认值与模板一致；测试覆盖未知顶层键保留 | 移除 `AppConfig.search` 字段并还原 `ConfigTypes.swift` |
| 保存时丢失未识别的顶层键 | 沿用 `mergedWithUnknownKeys` | 已有单测保护 |
| 缺失/解码失败的 `mcp`/`modelProxy` 段被默认值覆盖 | 未编辑时保持 `nil`，`apply` 的未知键合并保留原段 | 不自动写回空段 |
| 大量 i18n 键遗漏导致检查失败 | 生成前跑 `gen-l10n.py --check` + 契约检查 | 还原 JSON 重新生成 |

## 验收

- [x] `default-config.yaml` 全部叶子键在设置界面有对应控件（覆盖测试 + `settings-check --coverage` 通过：136/136）
- [x] 保存/重载往返保留全部配置值与未知顶层键，`.bak` 备份生成（嵌套未知键保留、可编辑映射删除生效）
- [x] 非法值被拒绝且不覆盖配置文件（含端口/范围/热键/cron/必填项）
- [x] 隔离 HOME 端到端脚本通过，生产配置未变化（含 14 分类离屏渲染 PNG 非空、生产配置 SHA-256 不变）
