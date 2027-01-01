# 决策记录

## 2026-10-29 终端后端只保留 tmux

**背景**：screen 4.00.03 缺少 bracketed paste、真彩与鼠标 copy-mode，为其维护了日志 tap、
0700 目录、`-X` 竞态处理与附着看门狗等补丁。

**决策**：删除 `ScreenBackend` / `LocalBackend` / `TerminalNotificationTap`，只保留 `TmuxBackend`；
tmux 未安装时窗口内提示 + 一次系统通知，不降级。

**理由**：补丁数量已超过底座本身的价值；tmux 原生覆盖滚轮、多行粘贴、真彩与 OSC 转发。

**影响**：`terminal.backend` 配置项删除；`terminal-sessions.json` 的 `backend` 字段保留并固定写 `tmux`。

## 2026-10-29 抽象随实现数量收缩

**决策**：删除 `TerminalBackend` 协议、`TerminalBackendKind` 枚举与 `TerminalBackends` 工厂，
`TmuxBackend` 成为唯一具体类型；`TerminalSession` 不再持有 backend。

**理由**：单实现抽象没有注入点，测试也无法替换，属于负债。

## 2026-10-29 验证证据分级

**决策**：采用 TST-07 三级证据（存在性 / 行为 / 端到端），汇报必须标注级别。

**理由**：当天曾把 `swift build` 通过、`strings` 命中与日志关键字当作「验证通过」，
但 UI 行为从未实测，导致用户承担了全部测试成本。

## 2026-10-29 基座补齐

**决策**：为 utility 生成 `.agent/` 基座，`quality.test_level = basic`。

**理由**：此前只有 `.claude/`，没有 lessons/status/environment 可沉淀，验证能力也无处声明。

## 2026-10-29 MCP 工具面收敛

**决策**：移除 `project_dependencies` / `project_exports` / `summarize` 三个 MCP 工具；`summarize` 只保留 REST；项目扫描完成后 best-effort 调用 `/api/project/notes/prewarm` 预热文档向量。

**理由**：前两者低频且可被 `project_search` / 读取替代；`summarize` 模型可直答，宿主业务仍走 REST；`project_notes` 首查冷启动曾达 58.5s，需要扫描后预热。

## 2026-10-29 project_notes 缓存陈旧与短段落丢失

**问题**：增量缓存只增不删，项目迁移后旧绝对路径残留 133 个文件、2728/5332 个分块（51%）；`_chunk_md_text` 逐段丢弃 <50 字段落，规则清单类文档 0 分块且每次重扫。

**决策**：扫描后删除不在当前扫描集合或不在项目根内的缓存行；连续短段落累积到阈值再成块，块索引统一重排。

**验证**：unittest 189 通过；真实缓存预热后 5332→2630 分块、173 文件、0 越界路径，`.agent/rules/engineering.md` 可被检索命中。

## 2026-11-03 RSS 未知日期与跨源去重

**决策**：解析失败统一存 `RSSItem.unknownDate`（1970-01-01）并记录 feed/原始串；入库按 `id` 或非空 `link` 去重；迁移 v3 清理历史重复链接，保留未读行或最早行。

**理由**：430 条非法日期（429 条 1970 + 1 条 0001）来自 epoch 回退；17 组重复链接是同文经不同 feed（HN 与原文源）以不同 guid 入库。日期不可回溯，只保留哨兵；跨源重复不应在日报中重复出现。

## 2026-11-06 换机迁移归档范围与导入策略

**决策**：导出包包含 `~/.config/utility` 核心数据与笔记整目录（知识卡、RSS 产出按目录去重）；SQLite 用 GRDB 在线备份；默认剥离所有 `apiKey`。导入默认恢复到原路径，路径缺失时由用户选新路径并改写 `mcp.knowledgeBasePath`、`knowledge.likedSaveDir`、`rss.daily.outputDir`；同名文件按角色选跳过或覆盖，覆盖前备份。

**理由**：文件直拷会带走 WAL、venv 与密钥；外部目录是用户可见数据，不能只迁数据库。导入限首启、`ConfigManager.load()` 之前执行，避免运行中替换数据库。Homebrew 缺失时打开 Terminal 执行官方脚本，因为 sudo 无 TTY 无法在 app 内完成。

**验证**：`archive-check --roundtrip` 覆盖导出、校验、导入、外部路径改写、密钥剥离、schema 拒绝与范围过滤；`run-tests.sh` 6/6 通过。

## 2026-11-07 迁移审查修复

**决策**：`external[].archivePath` 必须严格等于 `external/<role>`，`originalPath` 必须绝对；notes 重映射时按相对路径平移其内的 liked/RSS 显式路径；manifest 增加 `gatewayWheel`，与当前 wheel 不一致即移走安装戳；外部目标在替换核心文件前预检可写；校验失败或重选压缩包立即清理 staging。

**理由**：嵌套目录去重后原实现只改 notes 键，导入后配置仍指向旧路径；manifest 外部路径未校验可越界读取；安装失败信息被 `startCheck()` 清空；跨版本导入会保留旧 wheel。

**验证**：`archive-check --roundtrip` 新增嵌套路径与伪造 manifest 断言，`run-tests.sh` 6/6 通过。

## 2026-11-09 首启向导的默认配置与下载代理

**决策**：向导与 `setup-check` 读配置统一走 `ConfigManager.readConfigOrDefault`，config 缺失时回退打包的 `default-config.yaml`；`writeDefault` 改为直接拷贝模板；`SetupInstaller.downloadEnvironment` 在 `proxyEnabled=true` 或首启（无 config）时读取系统代理并注入 `HTTP(S)_PROXY`，curl 与 fastembed 共用。

**理由**：向导在 `ConfigManager.load()` 之前运行，新机器没有 config.yaml，解码空 `AppConfig()` 时 `mcp` 为 nil，reranker/embedder 只标 optional、永不进入安装列表；`writeDefault` 同样写空模型，生成的默认配置缺整个 `mcp` 段。首启下载还依赖代理，而模板 `proxyEnabled=false`，`launchctl setenv` 也不会进入 GUI app 环境，直连 HuggingFace 超时。

**验证**：config 缺失时 `setup-check` 由 optional 变 missing；无代理 curl 报 `(28) Timeout`，带 `127.0.0.1:7897` range 下载返回 206；`run-tests.sh` 9 个用例全过。L3 向导真机下载待用户完成。

## 2026-11-20 移除定时提醒（Notice）

**决策**：删除 `NoticeWatcher`、`NoticeStore`、`utility notice` 子命令，以及 `noticesDatabase`、归档范围、l10n 键与 `notices.sqlite` 数据文件。

**理由**：功能投放后三天日志 0 条，但常驻每 5 分钟轮询一次并占一个计时器。

**影响**：`utility notice` 命令消失；系统通知仍由 `NotificationManager` 承担。证据：`swift build`、`gen-l10n.py --check`（349 键）、`check-l10n-contract.py`、`utility --help` 无 notice 子命令。

## 2026-11-20 笔记向量按需预热与索引白名单

**决策**：`utility -a` 启动不再调用 `/api/project/notes/prewarm`；`FileWatcher` 只把 `ScannerConfig` 白名单内且是普通文件的路径发给 graphIndexer。

**理由**：启动预热让每次会话启动即单核满载 5~10 分钟，与 IDE 抢 P 核；Watcher 把目录与无 parser 路径当文件发送，两天产生 18582 次无效报错。

**验证**：新旧二进制同项目 A/B 对照（新无预热记录、旧 10:30:58 触发）；首次 `project_notes` 查询才触发后台嵌入；`swift build` 通过。

## 2026-11-20 首次 agent 体检修正范围

**决策**：应用记忆索引更正、backlog 归档、AGENTS 技能索引补齐、environment 重探测与体检记录；`yunxiao` MCP 明文 token 暂不改动；`status.md` 六段旧「进行中」只出方案并登记 todo-20261120-001。

**理由**：token 属用户级配置，改动会影响现有会话；status 段落含待用户 L3 项，直接删除会丢失待验信息。

## 2026-11-20 status.md 归档执行

**决策**：进行中只保留换机迁移与 GUI 化两项待 L3；工作区协议化、终端工作区、reranker 验证、1.2.7 向导修复转入历史段。

**依据**：代码核对确认文件树与编辑器已删除，相关 L3 失效；reranker 与 1.2.7 已有 L3 通过或发布证据。

## 2026-11-25 基座升级 1.6.0 → 1.6.1

- 背景：种子仓库发布 1.6.1。
- 决策：按 `protocols/zh/upgrade-seeds.md` 增量合并，不覆盖项目定制规则；pre-commit 注释补充 profile 全仓校验命令，实际仍由 lint-staged 对暂存文件执行。
- 落地：新增 `UIX-05` 表单三态与 `UIX-06` 文案排版；更新 `DOC-13` 英文标点空格；`build`/`hunt`/`review` 补 1.6.0 回路要求；修复 pre-commit 未覆盖 `verify.format`/`verify.lint` 的既有校验失败。
- 验证：`verify-instantiation.sh` 0 errors / 0 warnings。

## 2026-11-25 Agent Mesh 落地决策

- 分层：agent-gateway 提供网络层（文件注册表 + 目录投递 + peers 转发 + MCP `service_*`），utility 只做工作区适配；agent 始终连一个网关，网关即代理。
- 语义：不保投递、不重试；`target_offline` + `startable` 由调用方显式 `service_start`；control start 是唯一绕过存活门槛的消息。
- 验证中发现并修复：find 未解信封、peers 列表递归阻塞事件循环、启动竞态无重试、消费后卡在 `pending`、远程 `service_start` 不可达、过期卡对 peers 不可见。
- 跨机约束：peer `name` 必须等于对方 `gatewayId`；非本机来源必须 Bearer，token 为空一律拒绝。
- 待补：VM 无 tmux，`utility-env` 内 GUI 工作区注册未跑；VM→宿主反向消息未测（工作区网关无 mesh token）。

## 2026-11-25 Agent Mesh review 修复决策

- 启动语义采用状态驱动：工作区卡状态由主 tmux 会话存活派生，`service_start` 以 status 判定运行态，不只看心跳；用户确认。
- 修复范围：全部阻断 + 应修项；跨机 bind 非回环时强制 token 且 REST/MCP 一并校验。
- 关键修复：endpoint 限定 inbox 根、register/deregister 仅本机、心跳状态校验、远端错误码保留、control start 需 startable、事件循环禁同步 I/O、CLI 端口读 runtime 文件、App 合并磁盘 protocol、disable 真正停止注册与监听。
- 修复后复验：lume 真实 agent 端到端通过——远端注册 401、无 token 401、非法状态 400、endpoint 越界 invalid_card；`service_start` 对 ready 卡返回 already_running，对 offline 卡投递 control 并拉起工作区。

## 2026-11-26 启动命令配置项

- 新增 `workspace.agentCli` 作为全局默认启动命令；解析顺序：工作区 `protocol.startCommand` → `workspace.agentCli` → 无。会话创建与卡片 `start_command`/`startable` 共用同一解析。
- 理由：生产 10 张卡 `start_command` 全为空，`startable=false`，`service_start` 无法拉起任何工作区；逐工作区配置成本高。
- 验证：隔离 HOME 真实应用 + tmux，control start 后全局命令落盘 `AGENT_CLI_OK`；证据 `.agent/plans/archive/2026-11-25-agent-mesh/evidence/agent-cli-config.md`。

## 2026-11-29 下线 project_notes

**决策**：整条链移除 MCP 工具 `project_notes`（tool/schema/handler/默认值/文案）、`ProjectNotesArm`、`search_notes_*` 缓存与 REST `/api/project/notes/prewarm`；两仓文档同步。

**理由**：运行时的 notes 预热线程、笔记嵌入计算与缓存读写占用不可接受；该工具低频。

**影响**：项目 Markdown 失去向量语义检索，`recall` 的 `lexical_notes` 臂仅提供词法检索；`reranker`/`embedder` 仍被 `recall` 使用，常驻内存不因此释放。已落盘 `note_vectors.sqlite` 无读者，清理需另行确认。

## 2026-12-04 翻译 auto 模式修复决策

- 主修复：`Translator` 请求开启弱思考（`thinking: enabled` + `reasoning_effort: low`），保持 `temperature 0.1`；关闭思考是原样返回的主因。
- 提示词：`translate_auto` 改为按句子结构判断主体语言（混入术语不改变判定），明确短词/应答语必须翻译、禁止回答指令。
- 兜底：`TranslationRetryPolicy` 仅在输出为空或与可翻译输入相同时，按中英文侧固定方向重试一次；代码/URL/数字/单一大写缩写不重试，重试失败保留首次结果。
- 验证：`run-tests.sh` 72 tests；真实 API 失败样本 0/3 原样；用户 L3 验证通过（安装版 1.2.61）。

## 2026-12-11 下线知识卡片

**决策**：移除知识卡片功能的全部代码、配置、建表定义与两仓契约；生产 `config.yaml` / `agent-gateway.yaml` 的 `knowledge` 段备份后移除。`~/.config/utility/knowledge.sqlite` 按用户 13:52 追加指令移入废纸篓，未物理销毁。

**理由**：用户判定知识卡片的作用没有体现出来；随后追加要求删除该数据库文件。

**影响**：数据导出不再包含 `knowledge.sqlite` 与 `liked` 外部角色；`knowledge` 配置段、`option+k` 热键、知识面板与补货链路全部下线。回滚按 git 历史恢复；被删代码已备入 `~/.Trash/{utility,agent-gateway}-knowledge-removal-20261211-1551/`，数据库在 `~/.Trash/knowledge.sqlite.20261211_135302`。


## 2026-12-14 审查风险项修复

**决策**：按 2026-12-13 审查清单修复 fact 边端点、importance/title 溯源、RENDER_PROVIDER 契约、自检漂移与知识库残留；gateway 写入侧加回归测试，存量数据用 `repair_memory_graph.py` 治理。

**理由**：这些问题跨期重复出现，根因在写入路径无守卫、报告口径未区分默认值；修复必须可复测。

**影响**：`env.json` 增 `GATEWAY_RENDER_PROVIDER`（81 键）；知识库 WAL/SHM/旧日志与 Qdrant 旧集合移入 `~/.Trash/knowledge-residue-20261214/`；VERSION 1.2.75 提交。回滚按废纸篓备份与 git 历史。

## 2026-12-18 双仓清理：死代码、文档与 README

**决策**：移除零引用代码与资源：`MarkdownPreviewView` 与 `marked` 资源、`menubar-icon*`、`EventBus.unsubscribe/unsubscribeAll`、`PanelManager.hasVisiblePanel`、`PythonScriptRunner.runCaptureOutput` / `PythonProcessError`、`RSSDigestRender.summaryLine`、`GatewayEntry.astExtractor`、`scripts/memory-status-migrate.py`；`scanner.md` 移出，`design-notes.md` 归档到 `.agent/plans/legacy/`，架构文档与索引同步，README 双语重写。

**理由**：消除死代码、死文档与跨仓过期契约；文件按要求移入废纸篓；未做提交。

**影响**：`Sources/Gateway/entries.json` 去掉 `astExtractor`；`swift build`、`scripts/run-tests.sh`（165 tests）通过；兼容层未动。

**复核修正（2026-12-18）**：`EventBus.unsubscribe(_:id:)` / `unsubscribeAll(for:)` 属 2026-11-22 决策保留的预留 API，已恢复；`TodaySummary.cache_read_tokens`、`core/synonyms.py` 未动。

**兼容层移除（2026-12-18）**：按用户指令移除 gateway 旧 `config.yaml` / `UTILITY_*` / `.utility` 回退，utility `ScannerConfig` 去掉 `.utility/config.json` 回退；`scripts/run-tests.sh` 165 tests 通过。

## 2026-12-21 SwiftPM 依赖升级

**决策**：用户授权后分两批升级 `Package.resolved`：补丁批 GRDB.swift 7.12.0→7.12.1、SwiftTerm 1.99.2→1.99.6、swift-png 4.5.2→4.5.3；次要批 Yams 6.2.2→6.4.1。`Package.swift` 约束无需改动，未动 args-parser 1.8.2 与 h 1.0.1。

**理由**：OSV 无当前公告；逐项核查发布说明无影响本仓用法的破坏性变更（Yams 仅异常类型变化，SwiftTerm 签名变化仅影响未使用的 AppleTerminalView）。

**验证**：每批后 `swift build` 与 `bash scripts/run-tests.sh` 通过（203 tests，9/9 检查）；终端交互 L3 待验。回滚点：`git checkout -- Package.resolved && swift package resolve`。

## 2026-12-21 基座升级 1.8.0：共享权威与薄适配器

**决策**：按 `protocols/zh/upgrade-seeds.md` 从 1.7.3 升级到 1.8.0：旧 `agent.platform: claude-code` 迁移为单元素 `agent.platforms: [claude-code]`（不新增平台）；9 个路径规则权威正文由 `.claude/rules/<name>.md` 迁入 `.agent/rules/<name>.md`，`.claude/rules/<name>.md` 保留 `paths` 头部与指向权威文件的指针；7 个技能权威正文由 `.claude/skills/<name>/SKILL.md` 迁入 `.agent/skills/<name>/SKILL.md`（保留 `name`/`description` 头部与完整正文），平台入口改为同头部加指针；`.agent/rules/collaboration.md` 同步增补 COL-09。

**理由**：1.8.0 确立 `.agent/` 共享权威与平台薄入口，避免多平台分叉副本；项目为单平台 claude-code，按单元素列表迁移即可。

**冲突与跳过**：无同名规则或技能冲突，项目既有技能与路径规则正文完整保留；`protocols/zh/protocol.md` 属种子协议层，不复制进项目。

**生效范围与回退**：`.claude/rules/*` 与 `.claude/skills/*` 的平台入口改为指针，权威内容只在 `.agent/` 维护；回退依据为升级前提交 `a91311f`（恢复原 `.claude/rules` 与 `.claude/skills` 文件，移除新增 `.agent/rules/<9 个路径规则>.md` 与 `.agent/skills/`，写回 `seed_version: 1.7.3` 与 `agent.platform: claude-code`）。

## 2026-12-22 移除无消费者的 general.httpTimeout / general.httpRetryCount

**决策**：删除 `general.httpTimeout` 与 `general.httpRetryCount` 两个配置键及其默认模板、模型、设置目录/表单、校验、i18n、测试与文档引用；超时统一由 `agent-gateway.yaml llm.timeout` 与 Swift `ConfigDefaults.defaultAITimeout` 承担。

**理由**：用户明确要求移除；`SERVER_TIMEOUT` 注入已随 LLM 超时统一移除，`httpRetryCount` 早已无任何消费者，保留会让设置界面展示无效开关。

**影响与回退**：旧用户配置中的这两个键被 `YAMLDecoder` 忽略、不导致崩溃；设置覆盖从 127 降至 125 键。回退依据本轮 diff（恢复 default-config.yaml、ConfigTypes、SettingsCatalog/SettingsModel/表单、en/zh i18n 与 L10nKeys、测试与文档）。

## 2026-12-25 基座升级 1.10.0 → 1.12.0

**决策**：按 `protocols/zh/upgrade-seeds.md` 与 agent-vibe CHANGELOG 1.11.0/1.12.0 增量合并（来源 commit `041549b`）：新增 `debuggability` / `traceability` / `security-audit` 规则并升级 `observability` v2 与 `engineering` v4 的 ENG-09；同步 build/review/hunt/learn/steward 技能增量与 `interaction-observability` v2 知识副本、索引新增 traceability/security-audit；新增 `.agent/rule-constraints.md`、`.agent/upstream-sources.md`，`agent.research_review_days: 90`，`research.md` 补机器可读查询日期。

**冲突与取舍**：项目既有的技能裁剪全部保留（build 无分支预检与计划对账、learn 无代码健康扫描且只读 `engineering.md`、review 精简优先级条目、技能描述不含种子元数据），只合入 1.11/1.12 的增量条款；`vcs.md` 的 VCS-07 文件删除定制不变（种子为任务分支隔离，非本次变更）；知识索引沿用外部指针约定，只有 `interaction-observability.md` 保留本地副本；`operate`/`ship`/`init` 技能项目未启用，不新增。

**跳过与待办**：`protocols/`、`adapters`、种子元数据与种子仓库自检脚本不复制；`rule-constraints.md` 的 7 条纯文本例外登记到 `todo-20261225-001` 跟踪转程序化约束。

**生效范围与回退**：仅基座文件，无业务代码改动；回退依据本次 diff（恢复 `.agent` 与 `.claude` 原文件并写回 `seed_version: 1.10.0`、移除新增规则/约束/上游来源文件）。

## 多租户隔离加固（2026-12-26）

场景：多租户 Review 1-9 存在权限/管理入口/self/项目产物/进程/观测缺口，Review 10 要求桌面宿主保持本地单租户。
事实：token-proxy 锚定 local base 跳过 JWT、读权限复用删改权限、self 实体不含用户、项目图共享旧路径、worker 单进程承载全部租户、IPC/JWKS/观测跨租户共享。
决策：统一 `Principal.writable_scope_ids`（缺省仅个人、显式空/null 零写）、`core/access.py` 与限流、v13 owner 约束与可续跑迁移、promotion 仅 admin/local 且校验源读/目标写、项目状态按 `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/`、命名租户强制 JWT 且 local 模式拒绝、单租户 worker + supervisor 故障隔离、同名服务由 edge 共享连接池按租户上下文转发、观测按租户分片、桌面宿主只注入 local 租户身份。旧架构不做兼容回退，契约/文档/生成器同步。
适用范围：agent-gateway 全部角色与 utility 宿主注入；后续新增跨语言路径/契约需同步生成器与两仓副本。

## token-proxy local 模式 Authorization 头处理（2026-12-26）

场景：local base + 命名租户表时无 token 需 401，但任意非空 Authorization（garbage/伪造 Bearer）曾可绕过鉴权进入本地分支。
事实：`authenticate_request_with_context` 只在 config.mode == "jwt" 时检查 Bearer；local 模式直接 Principal.local。
决策：local 模式下任何非空 Authorization 一律 401 `unexpected_authorization`，并计入本租户 auth denied 指标；命名租户 local 模式启动即拒绝。
适用范围：edge/token-proxy/worker 共用认证入口。


## 2026-12-28 内部 AI 改为模型名 + 本地代理严格路由

**决策**：`ai` 只保留 `ai.model`/`ai.llmTimeout`，gateway `llm` 只保留 `llm.model`/`llm.timeout`；Python 内部 LLM 与 Swift 翻译统一 POST 本地 `http://127.0.0.1:<MODEL_PROXY_PORT>/raw/v1/chat/completions`，携带 `X-Gateway-Internal-Route: strict` 与运行时 `GATEWAY_INTERNAL_TOKEN`，提供方 URL/API key 只存在于 `modelProxy.providers`。严格路由未命中返回 400 `model_not_routed` 且不回退 `providers[0]`；内部令牌仅在回环来源匹配时绕过命名租户 JWT 并绑定 `x-tenant-id`，内部头不向上游转发。宿主 `minod`/`TokenProxyManager` 跨进程共享随机 token 与端口，启动/重载先代理后 MCP。协议转换的用量记账保留上游原始 usage（含 Anthropic cache 字段），客户端响应 usage 按目标协议语义转换；流式 Anthropic SSE 合并 `message_start`/`message_delta` usage。

**理由**：用户要求 AI 模型接口只填模型名、走代理路由匹配；避免上游地址/密钥散落宿主与网关配置，并保证转换后的成本核算与缓存字段保真。

**影响与回退**：移除 `ai.baseURL`/`ai.apiKey`、gateway `llm.baseURL`/`llm.apiKey`、`AI_API_KEY`、`SUMMARY_API_URL`，保存配置时清理旧键；契约/文档/i18n/默认模板同步。回退依据为两仓本轮 diff（恢复旧配置键、直连 LLM 客户端、代理协议转换与宿主注入逻辑）。

## 2026-12-31 两仓新增互操作性规则

**决策**：两仓新增 `.agent/rules/interoperability.md`（INT-01..INT-05）并接入核心约束、build/review 规则读取、路径规则入口与规则约束登记：受支持协议、格式与传输形态提供等价治理与观测能力；不得因结构未适配而整体旁路；新增或扩大旁路由用户决策并登记 `.agent/decisions.md`；协议改动须有跨协议行为回归守卫与双语文档同步。

**理由**：用户追问 Responses 客户端路径去重等 token 治理被 `skip_rewrites` 静默关闭的决策来源，确认无用户授权记录后要求把互操作性写入两仓规则。

**影响与回退**：新增规则文件、薄指针、约束登记与 backlog 待办 `todo-20261231-001`，不改业务代码；回退依据为本轮两仓 diff。

## 2027-01-01 推翻 wiki 猜词判据，改补热层/冷层到 wiki 的链路

**决策**：中转网关不靠硬编码词表猜内容语义，禁止按样本追加词表，只认明确状态字段与可机械核对的事实。根因是热层/冷层到 wiki 只有单向生成、没有迭代更新与失效/不可信传播：`agent-gateway/services/summarize/writer.py:_wiki_page_for` 把 `source=rel`、`confidence=1.0`、`status=ACTIVE` 写死，不传源记忆 ID 与上游状态，`services/memory/` 不写 wiki；热层 `superseded_by`/`disputed_by`/`processed` bit1 与冷层 `stale`/`source_memory_ids` 都传不到 wiki。推进顺序：现在补 P1 沉淀链路（写入带源记忆 ID 与明确状态、网关只认明确状态、删掉 `provenance.py:13-51,112,120,124,140`、`migrate_extracts.py:73-76,235`、`wiki_tools.py:43,46,448,625,672` 的猜词、`wiki_lint` 只报可机械核对的冲突、存量 796 页无源记忆 ID 标「来源不明」或仅用 git 提交补出处）；上游失效/争议/不可信的批量传播留到 P4 睡眠维护（周期扫描、可续跑、幂等）。`research.md:242` 双向流转与 `agent-gateway/.agent/decisions.md:168` 沉淀链路改接此前只落地了目录指向 `summarize/constants.py:29-30`，状态传播未做。

**理由**：用户指出「没有一套冷层、热层到 wiki 层的链路，包括记忆迭代更新、失效、不可信等等」，并逐条定性硬编码词表为严重架构错误。猜词判断错了不报错、悄悄压掉好内容或放行坏内容，且网关不耦合 agent，不能把语义判断交给 agent 或模型。

**影响与回退**：尚未改业务代码；生产 50 条 stale 由猜词判出，需保留 `.bak-wiki-provenance-*` 与 `.bak-wiki-claim-split-*` 可回滚。回退依据为 `agent-gateway/.agent/decisions.md:175` 与本条；恢复词表判据并重跑回填/拆分，或按本条落地链路后从备份恢复 wiki 与 `.wiki-cache` 重算状态。

## 2027-01-01 基座升级至 agent-vibe 1.13.0（融合增量，保留定制）

**决策**：`seed_version` 1.12.0 → 1.13.0；`.agent/rules/collaboration.md` 追加 COL-10 干净隔离审查；`.agent/skills/review/SKILL.md` 融合干净输入、收敛、轮次隔离三节与 description/目标/完成条件/禁止项增补。保留项目既有定制：review 规则读取含 `interoperability.md`、步骤与完成条件裁剪了分支基点与上报下界段；因上报下界段已裁剪，上游「同一上报下界」在收敛与轮次隔离中按本仓口径写为「同一判定口径」。跳过种子 frontmatter、协议层与适配器层，未改业务代码。

**理由**：1.13.0 上游仅改中英 collaboration 与 review 两个种子文件，按 `protocols/zh/upgrade-seeds.md` 项目已定制文件只融合增量、不覆盖；用户确认升级清单后执行。

**影响与回退**：回退依据为本轮 diff 与升级前清单，恢复 `.agent/rules/collaboration.md`、`.agent/skills/review/SKILL.md`、`.agent/profile.yaml` 的 `seed_version: 1.12.0` 与 `.agent/status.md` 对应记录；`verify-instantiation.sh` 1 warning 为版本提示，升级后消失。未提交推送。

## 2027-01-01 P3 分层规则与 wiki 三种检索模式收口

**决策**：规则仍由 `summary_rules.py` 从记忆沉淀，不改 LLM 抽取逻辑与 `MCP/Rules/*.md` 产物格式；规则文件、wiki 页与检索按 `authority`/`valid_from`/`valid_until` 三字段对齐，存量按固定默认值补齐；生产 `agent-gateway.yaml` 的 `memory.scopes` 显式配置 9 个层级并导入 7 份规则文件，检索支持 personal/authorized/global 三模式。代码未提交。

**理由**：用户拍板「全做 / 只接现有分层规则文件 / 存量按固定默认值补齐」，并追加「可观测、稳定、可调试、可扩展」四项硬性要求；生产规则层级原本只由 scope 表派生 3 档，与 7 份场景规则文件命名对不上，规则页无法生成，导入阶段用户明确指令「导进去！！」。该缺口不影响存量记忆检索与迁移，但规则本身在生产搜不到、不参与权威排序。

**影响与回退**：796 页存量迁移 0 错误、pending=0，新增 7 页 310 条规则 claim，缓存 7438 条，`wiki_lint` 0 冲突 0 过期；回退依据为 `.bak-p3-claim-authority-20270101204015-ada47ef1`、`.bak-p3-rules-scopes-20270101210535` 与两仓本轮 diff（utility 侧仅文档/status/decisions 记录，不改业务代码）。
