# 项目状态

## 当前目标

2026-12-02 生产基线 1.2.59；当日项目审查（17 域）完成并关闭交付自检，本轮 P1/P2 整改已部署、提交并推送。

- 审查报告：`notes/Review/2026-12-02/`（17 域 + `16-上期遗留` 对账），窗口 2026-11-27 ~ 12-02，utility `c4fc988`、agent-gateway `fff2ab4`
- 本轮提交：utility `65f9aed`；agent-gateway `4083d21`、`e9b6a93`；跨仓文档改动见对应仓库日志

## 进行中

- 2026-12-02 审查遗留观察项：recall p95 4,144.73 ms（已加 `latency_ms.expand/gate`、`order` 埋点，下一期归因）；知识补货已上线 LLM 生成主题，待观察是否再空转；MCP RSS 2.45 GiB（用户暂不采样）；冷层 1,023 条空正文（用户暂不动）；RSS 285 条无 `created_at`；零调用工具 7 个。
- 待办：Dock 退出误报（进程 exit 0 后仍显示「在后台运行」，强制退出会丢 tmux 会话），用户暂不处理；`VM→宿主` 反向消息与 peers 仍未验。
- 换机迁移与首启引导：实现与隔离验证已完成（计划 `.agent/plans/2026-11-06-env-migration/`，T1–T11）。待用户 L3 仅剩「真实依赖安装与 Homebrew 拉起」；设置导出（2026-11-09 本机导出）、向导导入与外部路径改选（2026-11-10 VM 导入）已通过。
- 基座：`agent-vibe` 版本对齐 1.6.1；yjzt 各仓启动契约与规则 frontmatter 已按 seed 约定整改（见检查器 `check_agent_vibe.py`）。

## 最近完成（2026-12-16）

- 全部配置项接入可视化设置（计划 `.agent/plans/2026-12-16-settings-all-config.md`，未提交）：设置窗口改为侧边栏 14 分类 + 分组表单，覆盖 `default-config.yaml` 136 个叶子键；新增 `search` 配置模型、`SettingsCatalog`、可复用控件/列表/映射编辑器；`SettingsModel` 保存前清理空项并统一校验（端口/范围/热键/cron/必填/任务名唯一）；`ConfigManager.mergeUnknownKeys` 深合并未知键并排除可编辑映射；`settings-check --coverage --roundtrip --render` 与 `scripts/e2e-settings.sh` 隔离验证。审查 8 项发现全部修复；`swift build`、`run-tests.sh` 156 tests、l10n/契约检查、swift-format lint、e2e（136/136、roundtrip ok、14 渲染 PNG、生产配置 SHA-256 不变）通过。证据 L2；真实窗口交互与保存生效待用户 L3。
- 视觉整改（用户 7 条反馈）：排除应用改为 `SettingsAppList` 经 `NSOpenPanel` 选 `.app` 且无左列提示；`SettingsStringList` 占位符不再占左侧 label；文本域加内边距；项目图内置语言固定勾选展示不可删除；行/卡片/列表统一间距。`swift build`、158 tests、l10n、lint、e2e（136/136、roundtrip ok、14 渲染）通过；未提交。
- 设置文案用户化：新增 `SettingsHelpTip` 问号图标（悬浮 tooltip + 点击 popover）、`SettingsLabel`/`SettingsToggle`/`SettingsPicker`/`SettingsHelpHeader` 统一帮助入口；全部设置页字段改为用户可理解的标签并补 `help`/分组 `hint`；MCP 页重排为服务 / 笔记索引 / 语义向量模型 / 记忆保留与清理 / 检索加权 / 联想记忆 / 记忆图谱 v3 / 每日总结 / 同义词 / 工具默认值；暂存开关改为「拖出文件时允许移动原文件」并说明拖出后条目移除；`default-config.yaml` 与 README 双语同步。`l10n` 689 keys 0 警告、`swift build`、`run-tests.sh` 158 tests、`check-examples-parity`、`check-gateway-entries`、swift-format lint、`e2e-settings.sh`（136/136、roundtrip ok、14 渲染、生产配置未变）通过。修复帮助弹层过高：去掉 popover 内 `fixedSize(horizontal:false, vertical:true)` 并改为固定宽 300，真实设置视图中弹层尺寸由 350×1070 恢复为 350×95；`swift build`、158 tests、lint 复跑通过。证据 L2（离屏渲染目检与弹层窗口尺寸断言）；`?` 弹层真实点击与窗口交互待用户 L3。未提交。
- 设置项约束收敛（用户反馈「必须存在才能生效却允许随便输入」）：新增 `SettingsOptions` 定义受限选项；RSS 质量评分 `profile` 改为下拉（`default` + gateway `quality.profiles` 键）；`filterTypes` 改为 15 项复选框；`prompts.templates` 改为功能下拉（`translate`/`translate_auto`）；`mcp.toolDefaults` 改为工具/参数联动下拉（对齐 gateway `TOOL_ARG_DEFAULTS`）；翻译首/次语言禁 `auto`。`SettingsModel.validate` 对上述字段及 `brain.pairMode`、`quality.onError` 阻断保存，未知值给出错误；移除已废弃的 `settings.tool`/`settings.argument` 键。l10n 698 keys 0 警告、`swift build`、`run-tests.sh` 160 tests、lint、examples/entries、`e2e-settings.sh`（136/136、roundtrip ok、14 渲染、生产配置未变）通过；渲染图目检 RSS/MCP/翻译/提示词页。证据 L2；真实点击选择与保存待用户 L3。未提交。

## 最近完成（2026-12-15）

- 通用内容质量评分器与 RSS 接入（计划 `.agent/plans/2026-12-15-content-quality-scorer/`，未提交）：gateway 新增 `services/quality`、REST 三端点与 15 个 `QUALITY_*` 契约；utility 新增 `rss.daily.quality.*`、`replace` 流程、`rss_meta` 周刊分类与 `RSSQualitySelection`。
- 隔离模拟（process 级，fake LLM + 4 个公开 RSS）：articles=33 / filtered=15 / failed=1；dry-run 0 评分；同日重跑 cached=30；生产数据未变。发现并修复 gateway `extract_article` 未传 `include_links=True` 导致周刊拆解无外链。
- 未读窗口修复：`RSSManager.addIfNew` 将窗口外已解析日期新条目按已读入库并记日志；新增 `RSSWindowTests`；utility 123 tests、gateway 1064 tests、ruff 与 l10n 双检查通过。
- 文档与生产配置同步：utility README 双语补齐 quality 配置与窗口说明；gateway README 双语补齐质量评分配置/环境变量/配置段并更新 CLAUDE；`default-config.yaml` 的 `mode` 加引号避免 YAML 1.1 `off→false`；生产 `config.yaml` 已 migrate 补 8 个 quality 键且现有值零变化，dry-run missing=0。
- 待办：生产替换评估开启 `rss.daily.quality.mode: replace` 与真实模型 L3；提示词副本 `Sources/Gateway/prompts/` 打包时同步；两仓未提交，存量 6 条旧日期未读需单独标读。

## 最近完成（2026-12-11）

- 渲染抓取与 RSS 日报改版（计划 `.agent/plans/2026-12-11-render-fetch-and-rss-digest/`，未提交）：
  - 新增 `utility render`（`Sources/Render/OffscreenPageRenderer.swift` + `Sources/CLI/RenderCommand.swift`），离屏 WKWebView 执行 JS 后输出 HTML；宿主经 `GATEWAY_RENDER_PROVIDER` 注入 gateway（`baseEnvironment` 与 `taskEnvironmentOverrides` 两处）。
  - gateway `read_url` 新增 render tier，顺序 local → defuddle/jina → render；MCP 工具不暴露 `render`，仅 `/api/read` 接受。
  - `ReadResult` 补解 `tier/warnings/attempts/failure_kind/hint`；RSS 两阶段抓取（thin/失败后 `use_proxy+render`），失败条目独立输出；历史与重复链接完全不输出。
  - 日报新格式：主条目理由 + `markdown` 围栏正文，`## 已过滤条目` 与 `## 失败条目` 使用缩进引用；围栏按正文反引号自动加长，同日重跑兼容旧格式。
  - 清理：删除 `html_to_text`、`probeStatus`/`browserUserAgent`、`rss.filter_historical` 及无引用的渲染配置回退。
  - 验证：utility `swift build`、`scripts/run-tests.sh` 108 tests 与 l10n 双检查通过；`scripts/e2e-render-fetch.sh` 通过；gateway 1013 tests、ruff check/format 通过；端到端真实进程验证 `read_url(render=True)` 返回 `tier=render` 且正文含 JS 注入标记。证据 L2；真实 App 定时日报与 MCP 服务内调用待 L3。
- 下线知识卡片（计划 `.agent/plans/2026-12-11-remove-knowledge-cards/`）：删除 `Sources/Knowledge/` 四文件、菜单/热键/设置/归档/环境注入与 `knowledge` 配置段；数据导出不再包含 `knowledge.sqlite` 与 `liked` 外部角色；生产 `config.yaml` / `agent-gateway.yaml` 的 `knowledge` 段已备份后移除；`knowledge.sqlite` 按用户 13:52 追加指令移入 `~/.Trash/knowledge.sqlite.20261211_135302`（未物理销毁）。
- agent-gateway 同步删除 `services/knowledge/`、`knowledge_refill.py`、4 个 knowledge 提示词与 4 个测试；契约重新导出后 `entries.json` 无 `knowledgeRefill`、`env.json` 无 `KNOWLEDGE_*`。
- 两仓文档同步：README 双语、CLAUDE/AGENTS、`portability` / `python-layout` / `panel-ui` / `llm-and-prompts` 移除知识卡片残留；gateway README 双语与 CLAUDE 入口清单同步。
- 验证：`swift build`、`scripts/run-tests.sh` 103 tests 与 l10n/契约检查全过；gateway 1006 tests、ruff check/format 全过；契约二次导出与仓库逐字节一致。13:51 已部署 1.2.73，二进制与资源 bundle 无 knowledge 符号/提示词，MCP 与代理 Ready；菜单、`option+k`、设置三项 L3 待目检。被删文件已备入 `~/.Trash/{utility,agent-gateway}-knowledge-removal-20261211-1551/`。

## 最近完成（2026-12-08）

- RSS 日报输出改造（未提交）：未过滤条目改为 `## 标题` + `> 保留理由(≤50 字)` + `> 正文前 N 字`，正文压单行；过滤条目也输出标题译名。新增 `rss.daily.previewChars`（默认 800）、`rss_titles` 中英提示词补齐 prefilter 条目翻译；`rss_summary` 增 `keep_reason`，保留理由以正文为准、filter 兜底。旧归档不迁移，同日重跑旧格式按 legacy 渲染。
- 验证：`swift build` 通过；`bash scripts/run-tests.sh` 90 tests + 全部检查通过；新增 6 个渲染用例（新格式、round-trip、过滤翻译、正文截断、50 字截断）。证据 L2（渲染行为断言）；真实日报生成待 L3。

## 最近完成（2026-12-07）

- 审查遗留整改 T1-T12（计划 `.agent/plans/2026-12-07-review-followups/`，未提交）：翻译面板目标应用改为隐藏→可见时捕获；`TranslationRetryPolicy` 空输出先判可保留、代码与缩略语判据收紧；`Translator` 两条重试路径统一到可注入的 `runWithRetry`；RSS 抓取改为 `RSSFetchReport` + 单 feed 重试，全失败抛错退出 1、部分失败在日报首行标注；gateway 增加 402 余额告警（60 s 去重）、`promoted_rows`/`promoted_lead`、主题生成按实际调用扣预算、`skipped_dir` 诊断；supersede 图索引冲突记忆；seed `safety.md` 补 SEC-05/SEC-06；检查器覆盖 `.claude/rules` 行数（告警级）。
- 验证：utility `swift build` 与 85 tests 通过，l10n 双检查 0 告警；gateway 1005 tests 通过（必须用 `discover -s tests -t .`，否则先导入 venv 旧副本）、ruff check/format 通过。
- 独立审查（两个新上下文子代理）：两仓均判「可合并」，无阻塞；采纳 6 条：菜单栏 RSS 全失败告警、`parseStrict` 区分解析失败与空 feed、重试遇取消立即返回、方括号句不再误判可保留、402 日志去重加命名常量与截断标记、recall 响应透传 `promoted_lead`。
- 1.2.62 部署核验（10:48）：app 20M、资源 bundle 与两个语言文件齐全且含 `rss.digest_fetch_failed`；包内 wheel 与 `Sources/Gateway` 同 hash，wheel 内 6 个改动模块与仓库源文件、安装副本三方同 hash；MCP 10:48:51 初始化完成、8613/9001 健康 200；二进制含 `Unparseable feed` 与 `RSS fetch failed for all` 字符串。

## 最近完成（2026-12-04）

- 翻译 auto 模式原样返回修复：`Translator` 开启弱思考（`thinking: enabled` + `reasoning_effort: low`）；`translate_auto` 提示词改为按句子结构判断主体语言；新增 `TranslationRetryPolicy` 对空返回/原样结果按固定方向重试一次。`swift build`、`run-tests.sh` 72 tests、l10n 双检查全过；真实 API 失败样本 0/3 原样；用户 L3 验证通过（1.2.61）。
- 待观察：短词在思考模式下仍有约 10% 偶发空 content/原样，已由兜底覆盖；README 与 default-config 无需同步。

## 最近完成（2026-12-02）

- 1.2.59 部署核验：17:12 安装；MCP 与代理 17:12 重启，8613/9001 健康 200；venv 与随包 wheel 均含 `propose_topics`/`insert_topics`/`knowledge_topics` 提示词/`skip_dir`/`MAX_FILE_BYTES`/`latency_ms.order`/article 回退日志；L3 主题生成 14.6 秒返回 3 个合法主题。
- P1 recall 补齐计数：采集器新增 `retrieval.promoted_rate`（真实窗口 54.96% → triggered），`review_selftest` 14/14 通过。
- P1 知识补货：`knowledge_refill` 耗尽时用 LLM 生成新主题（中英提示词、`propose_topics`、`insert_topics`），gateway 998 tests 通过。
- P2：图索引 `SKIP_DIRS` 补构建产物、1 MB 上限覆盖四条读路径；`article.py` 回退 WARNING；`pipeline.py` 阶段埋点；RSS 判据按 `created_at` 窗口统计；`check_agent_vibe.py` detail 误报修复；`config.yaml` 死键清理与 `orphanSweep`/`excludeTags` 迁移。
- 跨仓文档：yjzt-app-framework 契约 655→167 行 + 12 个 `.agent/knowledge` 文件、7 个规则补 `paths`；yzjt-tms-ios 281→160 行 + 6 个知识文件；yjzt-wms-app `form-field-convention.md` 补 `paths`。

## 历史（2026-11-07 至 11-10，已归档）

- 工作区协议化（1.1.75）：文件树、编辑器、Git 面板与预览已随 2026-11-20 终端收敛删除，旧 L3 项失效；计划见 `.agent/plans/2026-11-05-workspace-protocol/`。
- 终端工作区（1.1.64）：布局与 tmux 会话保留；脏文档横幅、只读保存、删除后另存为等编辑器项已随收敛失效；计划见 `.agent/plans/2026-11-05-terminal-workspace/`。
- 首启 reranker 下载验证（2026-11-09，已提交 `0a0299d`）：L3 通过，模型 SHA256 与常量一致，`setup-check` 两项 ok。
- 1.2.7 向导修复（2026-11-10）：已随 1.2.7 发布；VM 导入 L3 通过。

## 最近完成（2026-11-25）

- 基座升级 seed 1.5.0 → 1.6.0（按 `agent-vibe/protocols/zh/upgrade-seeds.md`）：新增 `rules/testing.md` TST-10 与 `knowledge/interaction-observability.md`，`environment.md` 补 `## 反馈回路` 段，`profile.yaml` 升版。`verify-instantiation.sh` 剩 2 项既有缺口：`pre-commit` 用暂存 lint 而非全量 `swift-format lint`，与 profile 声明的 verify.format/lint 不一致，未改动。

## 最近完成（2026-11-23）

- 生产 1.2.40 部署核验（用户打包，15:16 安装 / 15:19 启动）：venv wheel 戳 15:19，安装版代码含 `thinking` 双形态、`tags`/`confidence` 白名单、`as_utc`、摘要继承 importance、`rerank_rescued` 降级、蓄水池抽样与 context 文案；应用包资源完整（`utility_utility.bundle`、Gateway wheel/prompts/契约、l10n）；`mcp.brain` 七键正确、网关 `memory.brain` 已写入；MCP 与 token proxy 分别监听 9001 / 8613。知识卡片最新仍为 10:25（部署前），补货实际产出待观察。
- `knowledge_expand` 空响应修复：根因是 MiMo OpenAI 端点的 `enable_thinking=false` 不生效，推理 token 占满 `max_tokens` 后返回空内容（`finish_reason=length`）；实测 `thinking={"type":"disabled"}` 才能关闭推理。改动 gateway `llm/client.py`，对所有 OpenAI 端点同时发送 `thinking=disabled` 与 `reasoning_effort=none`，新增 `tests/test_llm_body.py`；gateway 919 tests、ruff check/format 全过；真实提示词 1,485 字符 2 秒返回 concept（修复前约 60 秒后失败）。已随 1.2.40 生效。
- 生产 1.2.38：VERSION 已自增，`/Applications/Utility.app` 已安装；死代码清理提交 `bf8c33e`。
- 记忆写入巡检（近三天 478 条）：无 content_hash 重复，事实边 predicate 完整；`tags` / `confidence` 此前从未进入 `memory_nodes` 镜像（9,109 条全缺），已补 `link.py` 的 `node_meta` 白名单并加 LinkTest 回归（920 tests）；空 project 115 条（含 45 条 consolidation 汇总节点），空 type 151 条；context 非空率 89.7%，但按要素归类只有 18.0% 是情境/触发型，验证/基线类占 40.0%，且 28.9% 的 context 比 fact 本身更长；已收紧 `param.memory_context` 与 remember 描述为情境/背景口径并落 CLAUDE.md 不变量；空值集中在 consolidation 汇总节点。
- 2026-11-23 review 五项修复：冷层摘要继承源记忆最高 importance；naive 时间戳按本地时间解释、新写入带 UTC 时区；结果含 `rerank_rescued` 时状态强制 `weak_match`；自标定改均匀蓄水池抽样（上限 2000）；`default-config.yaml` 的 `brain` 移到 `mcp.brain`（宿主只解码该层级），`memory-brain.md` 补不变量。gateway 925 tests 与 ruff 全过；本仓 `swift build` 与 `run-tests.sh`（31 tests）全过；未提交。

## 最近完成（2026-11-22）

- 死代码清理（已提交 `bf8c33e`）：删除 `VSTheme` 4 个编辑器残留色、`PathRules.alwaysHiddenFileNames/isAlwaysHiddenFile`、`NotificationManager.canPost`、`ScrolledInputTextView.clearUndo`、`TerminalShell.homeDirectory`；同步移除无消费者的 `general.aiTimeout` / `AGENT_TIMEOUT` 链（配置项、设置项、Swift 注入、文案键、README、默认配置）。验证：`swift build`、`run-tests.sh`（31 tests）、`gen-l10n.py --check`、`check-l10n-contract.py` 全过。

## 最近完成（2026-11-20）

- 工作区收敛为纯终端布局：文件树、文件编辑器、Git 面板、Markdown/图片预览、语法高亮、草稿恢复全部删除（19 个源文件 + 2 个测试移入废纸篓），状态层只剩 `TerminalUIState`；布局为「工作区列表 + 主终端 + 子终端区域」，保留子终端底部分支状态栏与 `GitService.branch()`。CLI 只留 `--sessions/--dry-run/--roundtrip/--state/--reattach/--restore/--live`，删除 `workspace` 配置段与 54 个文案键（含文件菜单）。旧 `workspaces.json`（含 `ui`/`lastOpenedRelativePath`）仍可加载，写回时自然清除。验证：`swift build`、`run-tests.sh`（31 tests）、l10n 双检查通过；lume `utility-env` 隔离 HOME 启动 dev 构建，截图确认布局（`.agent/plans/2026-11-20-workspace-terminal-only/evidence/`），本机生产 `Utility.app` 与 tmux 会话未受影响。已随 1.2.34 部署并提交（`1f04ca0`）。

## 最近完成（2026-11-15）

- 知识库跑题卡：`cards.id=237`「健康检查」是医学体检内容，却挂在 Java 后端主题下。根因：`gather_evidence` 只按 concept 检索，`_matches` 只要求概念词出现，医学页面全部命中；`knowledge_card` 无「同名异义」判据。已把该卡 `status` 改 `removed`；gateway 提示词（中英）新增「资料属于其他领域同名概念时输出空 card」，`Sources/Gateway/prompts` 副本同步；空卡走既有 `CARD_FAIL`，concept 落 `failed`，新增回归测试。
- 工作区文件树：软链接条目此前在 `FileTreeScanner.children` 被整体跳过。现按链接目标类型显示（link 图标），目录链接展开时才扫描；`countFiles` 用解析路径去重防循环。用户部署 1.2.14 后报「软链下内容看不到」：`contentsOfDirectory(at: 软链目录)` 返回 nil，展开必须先用 `resolvingSymlinksInPath()` 枚举，子项 URL 再拼回软链路径。用户确认策略：目录可展开、保存写目标保留链接、链接条目用 link 图标。1.2.15 已重打包，包内 `workspace-check --tree` 对指向外部目录的软链返回 2（旧逻辑为 0）。
- 编辑器外部修改：新增当前文件 `DispatchSource` 监听（250ms 去抖，rename/delete 后重建），窗口内 agent 改文件不再等到切焦点才刷新；保存软链文件写目标、保留链接。
- 验证：`swift build`、`run-tests.sh`（20 tests）、`swift-format lint --strict`、gateway `test_knowledge_engine` 全过；L3 隔离实例（`CFFIXED_USER_HOME`）截图确认软链显示、编辑器自动更新。未提交，待用户授权。

## 最近完成（2026-11-06）

- 列表选择回归三项（用户报告并手测通过）：空白点击不再清选中（`PersistentSelectionTableView` / `FileOutlineView` 早退）；选中底色由 `PointerRowView.drawSelection` 自绘，焦点转到编辑器/终端后仍是强调蓝；选中行文字、图标与行内 `NSButton`（子终端 x）统一转白，取消时按基色还原。`swift build` 与 `run-tests.sh` 全过。

- 工作区协议化收尾：`SubTerminalPane`/`FileExplorerPane`/`GitPane`/`FileEditorPane`/`TerminalHostView` 全部实现 `WorkspacePanel`，控制器统一 `render` 分发；分支、git 状态、忽略集合改由控制器写快照
- 编辑器：脏状态改用 `savedText` 基线 + 150ms 重算 + 撤销通知；越界回原内容脏点消失（隔离实例实测）；预览模式、光标与滚动位置写入快照（200ms 去抖）
- 持久化：`workspaces.json` 升 v2，工作区带 `ui` 字段（页签/展开/光标/滚动/预览），首次写 v2 前复制 `.bak`；重启恢复实测通过
- 光标：根因与修法沉淀在 `cursor-evidence.md` 与 `workspace.md`「光标（手型）」一节
- 验证：`swift build`、`run-tests.sh`、`gen-l10n --check`、`check-l10n-contract` 全过；打包 `Utility-1.1.75.dmg`（app 20M / DMG 7.5M，资源 bundle 存在）
- 独立审查（新上下文子 agent + 本人复验）：1 阻断 + 6 应修；已修 1 阻断 + 4 应修，见 `tasks.md`「审查修复（2026-11-06）」；滚动恢复用隔离实例验证 `scrollY=3000` 往返保持

## 最近完成（2026-11-05）

- 工作区 T1：新增 `Sources/Workspace/{WorkspaceModel,WorkspaceStore,WorkspaceMigration}.swift` 与 `workspace-check` CLI；`StoredTerminalSession` 增加可选 `workspaceID`/`role`，`backend` 继续必写
- 配置：新增 `workspace` 段（`showHiddenFiles`/`maxFileSizeMB`/`imagePreviewMaxSizeMB`/`ignoredDirectories`），属性初值、解码兜底、`default-config.yaml` 三处一致
- 工作区 T2：新增 `WorkspaceManager`（会话编排、tmux 生命周期、双写持久化、恢复计划）与 `WorkspaceReattribution` / `WorkspaceRestorePlan`
- 工作区 T3：新增 `WorkspaceWindowController`、`WorkspaceSplitView`；`AppDelegate` 启动/热键/退出与 `MenuBarManager` 入口改接 `WorkspaceManager`；旧 `TerminalManager`/`TerminalWindowController` 保留待 L3 验收后移除
- 工作区 T4：新增 `WorkspaceSidebarView`（列表、新建、双击重命名、右键移除确认、路径缺失标红）
- 工作区 T5：新增 `TerminalHostView`、`SubTerminalPane`（主终端 + 底部子终端内容与竖向列表）
- 工作区 T6：新增 `Sources/Core/PathRules.swift`（`ScannerConfig` 改为复用）、`FileTreeModel`、`FileExplorerPane`、`WorkspaceActivityBar`；`workspace-check --tree` 统计忽略后的文件数
- 工作区 T7：新增 `FileDocument`、`FileEditorPane`、`LineNumberRulerView`；文件树双击打开、`lastOpenedRelativePath` 恢复；编辑器改为横向滚动并按需定位行号
- 布局再次校正：`rightPaneWidth` 580、`fileListWidth` 200、右栏最小 525，保证编辑器可用宽度；窗口截图确认行号与代码对齐
- 工作区 T8：新增 `EditorDraftStore`、`EditorDraftDiffWindow`；`FileDocument` 加保存/外部变更/内容哈希；编辑器加 ⌘S/另存为、未保存三选、冲突横幅、2 秒草稿快照；文件菜单与退出拦截接线
- 工作区 T8 验证：`workspace-check --save/--draft` 断言 BOM/CRLF、同 size+mtime 内容变化判冲突、删除判据、草稿隔离与淘汰；隔离实例截图确认恢复弹窗、⌘S 落盘清草稿、外部修改自动重载
- 布局调整（2026-11-05 用户反馈）：主终端区加宽，`rightPaneWidth` 默认 560→480 并由主区吸收窗口缩放；右侧改为文件区在上、子终端在下；子终端面板标题由「工作区」改为「终端」
- 文件树交互：单击文件夹行任意位置切换展开/收起（三角除外），列表滚动区上下留白 6/16
- 工作区 T9：新增 `SyntaxDefinitions`（12 种扩展名）与 `SyntaxHighlighter`（关键字/字符串/注释/数字）；编辑器取可见范围上下各 200 行，编辑 100ms、滚动 50ms 去抖，着色时挂起 undo，输入法预编辑跳过，超 1MB 或 2 万行降级纯文本；`workspace-check --highlight` 输出 token 统计与耗时
- 文件列表自动刷新：新增 `FileTreeWatcher`（FSEvents，400ms 去抖，过滤隐藏目录与忽略目录），只重扫受影响目录并复用节点对象保留展开状态
- 工作区 T10：新增 `ProcessRunner`（不经 shell、超时、2MB 输出上限）、`GitService`（isRepository/status/diff）、`GitStatusModel`（porcelain `-z` 解析与分组）、`GitPane`、`DiffView`；ActivityBar 切换到 Git 列表，保存后与手动刷新 400ms 去抖；`workspace-check --git` 输出分组统计
- 工作区 T11：抽出 `Components/MarkdownPreviewView`（知识面板改为复用，接口不变；CSP 只放行 `file:`/`data:` 图片与内联脚本）；新增 `ImagePreviewView`（ImageIO 最长边 4096、20MB 上限、后台解码）；编辑器 `.md` 默认源码，右上角浮动「预览/源码」切换，图片扩展名直接预览。修复 `ImagePreviewView` 未关闭 autoresizing 导致所有文件无法显示的布局冲突
- 工作区 T12：新增 `.claude/docs/architecture/workspace.md`（存储、迁移、会话、布局、文件树、编辑器、高亮、git、预览与已知限制）；`terminal.md` 指向该文档，`CLAUDE.md` 与 `AGENTS.md` 索引同步；README 中英文「终端工作区」段重写；`swift build`、`run-tests.sh`、l10n 双检查、`package-utility.sh` 全过，产物 `Utility-1.1.64.dmg`
- 打包产物启动验证：只读挂载 DMG，卷根为 `Utility.app` + `Applications` 软链，Info.plist 1.1.64，二进制 arm64 17.3MB；DMG 内二进制跑 `workspace-check --help` 输出含 `--highlight`/`--git`；隔离 HOME 启动 61 秒稳定（RSS 129MB，tmux 子进程已建，SIGTERM 正常退出无残留）。挂载点会有一条 `sandbox_extension_issue_file_to_process` 警告，不影响启动。窗口可见性未验证（`osascript` 无辅助功能权限），归入 L3 手测
- 文件树滚动最终修复（1.1.72/1.1.73，用户实测通过）：根因是 `outline`/`table`/`tableView` 作为 NSScrollView 的 documentView 时关闭了 `translatesAutoresizingMaskIntoConstraints`，Auto Layout 下没有高度约束，滚动视图每次布局都按可视区把内容压回（日志实测 832→694）。改回默认 autoresizing + `autoresizingMask = [.width]`；`refreshTreeScroll` 只做 `reflectScrolledClipView`；诊断日志已移除。坑写入 `workspace.md`
- 文件树滚动（1.1.70）：`refreshTreeScroll()` 立即刷新一次并在下一轮 runloop 再刷新一次，异步那次额外调用 `scrollView.tile()`；根因是 `reloadItem` 后 outline 自身布局未结束，同步刷新被随后布局覆盖，所以首次展开滚不动、折叠再展开才生效。`restoreExpansion` 改为每条路径只消费一次，避免空目录导致无限递归。`[Tree]` 诊断日志暂留
- 审查修复（1.1.68）：工作区恢复打开文件时不再抢终端焦点（`open(focus:)`）；`workspace-check --git` 遇 git 失败输出 `git: error` 并退出 1，`--tree` 对非目录同样报错；`reload(nil)` 清空 Git 面板与 model；重新加载与草稿恢复清空撤销栈；另存为删除旧路径草稿；Git 面板语言切换重建分组；`imagePreviewMaxSizeMB` 真正生效；git status 截断抛错、`capture` 区分 no-index 的退出码 1；`containsSkippedDir` 不再把文件名当目录名。新增：文件树展开状态按工作区保存并异步恢复；子项加载后 `noteNumberOfRowsChanged()` 刷新内容高度。活动栏图标间距 6→14
- 工作区 UI 返修（14 项）：`.DS_Store`/`.localized` 无论开关都隐藏；`OverlayScrollView` 子类在 `tile` 与加入窗口时强制 overlay + autohide；活动栏 Git 图标加红底数字角标（`GitPane.onCountChange`，超 99 为 `99+`）；编辑器改用独立 `NSUndoManager`（`EditorTextView` 覆写），打开文件清空撤销记录，`EditingShortcutRouter` 在 `canUndo` 为假时放行事件并加日志；Edit 菜单补 `Cmd+F` 查找
- 工作区 UI 返修（10 项）：单击文件直接打开编辑器（双击按同 URL 去重）；子终端区底部新增 22pt 状态栏 `WorkspaceStatusBar`，左侧显示 `git branch --show-current`（detached HEAD 回退短 hash），工作区切换与窗口重新成为 key 时刷新；`workspace-check --git` 增加 `branch:` 输出
- 工作区 UI 返修（8 项）：`workspace.showHiddenFiles` 默认改 `true` 并让 `FileTreeWatcher` 跟随同一开关过滤隐藏路径；编辑器标题与 Git diff 标题改只显示文件名（完整路径进 toolTip）；Git 列表行只显示文件名；文件树图标 14→16、行高 26、活动栏图标 18pt；Git 面板标题显示总数（>99 为 `99+`），三个分组可折叠且右侧显示本组数量；编辑器与 DiffView 补 `scrollerStyle = .overlay`；文件树点击不再限制 `clickCount == 1`，连点第二次可折叠；工作区与子会话切换后在下一轮 runloop 把焦点交给对应终端视图
- 验证：`swift build` 与 `run-tests.sh` 通过；隔离 HOME + 隔离 tmux 启动真实二进制，日志 `[Workspace] migrated sessions=...`、窗口 `became key responder=TerminalDropView`、两个 tmux 会话同时 attached；窗口级截图确认新布局；落盘 sidebar 220 / right 480 / sub 260；证据级别 L3（窗口截图 + 用户实测热键/关闭）

## 最近完成（2026-11-03）

- RSS：解析失败返回 nil 并记录 feed/原始串；落库统一 `RSSItem.unknownDate`；迁移 v3 清理 17 组重复链接
- 配置：用户 `config.yaml` 与 `default-config.yaml` 键集合对齐（121/121），删除 `project_search.limit`、`terminal.backend`
- 基座：`seed_version: 1.4.0`、`.githooks/{pre-commit,commit-msg}`、backlog/upgrades/plans 模板、`memory/INDEX.md`、4 条 `.claude/rules` 补 `paths:`、`AGENTS.md` 收缩到 116 行
- 清理：7 个 `.DS_Store` 与 0 B `deps.sqlite` 已移废纸篓

## 最近完成（2026-11-04）

- 解耦：项目图库改由 gateway 写入 `.agent-gateway/graph.sqlite`，Swift 删除 `GraphDatabase`，`GraphScanner` 只发 `sync` 与文件事件
- 配置：`GatewayConfigWriter` 生成 `agent-gateway.yaml`；env 改为 `GATEWAY_*`，旧 `UTILITY_*` 保留一个发布周期；`skillDedupEnabled` → `toolOutputDedup`
- 新增 `scripts/e2e-isolated.sh`：临时 HOME 跑真实 `utility -a`，断言首建 4 符号 / 2 边、watcher 增量到 6 符号、lookup / impact 命中
- 图库刷新：`GraphIndexerClient.launch()` 把项目根传给索引器；索引器启动后在 `.agent-gateway/indexer.json` 登记，退出时注销；e2e 增加 live/stopped 断言
- 1.1.48 部署：MCP `project_lookup` 缺失图库与旧图库都在 30 秒后重建，第二次查询命中；部署版索引器被连续 SIGTERM 时注销会被中断，下一次查询会清理
- 1.1.49 部署：安装包与随包 wheel 均含 `SIG_IGN` 修复；真实 `utility -a` 索引器登记 live，退出后直接为空；MCP 缺失图库 35 秒后重建并命中；旧 agent 会话 30624/30631 仍运行 1.1.48 索引器，重启会话后才会登记
- 1.1.50 部署：安装包与随包 wheel 含 TZ / Overflow / 延迟导入修复；索引器登记 UTC 时间、退出后为空；MCP 缺失图库 35 秒后重建并命中；旧 agent 会话 41753/41760 仍是 1.1.49 索引器，需重启
- GUI 化重构 L3 全部通过（1.1.59）：Dock 与三组主菜单、`Cmd+W` 驻留与 Dock 唤起、`Cmd+M`、`Cmd+H` 不自动恢复、设置保存与 `.bak`、`hideDockIcon` 热切换、面板键盘与 OCR ESC 退出（`.agent/plans/2026-11-04-gui-refactor/tasks.md`）

## 验证（2026-11-04）

- `swift build` 通过；`bash scripts/run-tests.sh` 全过；`bash scripts/e2e-isolated.sh` 连续两次通过
- 1.1.45 部署验证：wheel 安装、MCP/代理健康、`agent-gateway.yaml` 生成、查询链路均正常；全量 `sync` 因压缩 JS 重复 `sym_key` 失败
- 1.1.46 部署复验：wheel 含去重修复，含 `marked.umd.js` 的项目全量 sync 成功（248 符号/47 边）；MCP 查询正常；旧 `utility -a claude` 会话（4760/4766）仍待退出
- 重启新会话后：旧 4760/4766 已退出，新 `utility -a claude --resume`（18693）拉起索引器 18700，环境无 `PYTHONPATH`（wheel 模式）；图库 4546 符号，watcher 已产生 `index_file`，服务健康
- 本机遗留迁移：`config.yaml` 的 `skillDedupEnabled` 改为 `toolOutputDedup`；`deps.sqlite` 移入废纸篓；agent-gateway（210 文件/2970 符号）与 agent-vibe（空图）完成图库迁移；agent-gateway / yuanyxh.github.io / generate-app 的 note 缓存已复制，旧 `.utility` 全部保留
- 审查修复：`GatewayConfigWriter` 保留 `search` 段（隔离 HOME 验证 `parallel=true` 不丢）；gateway 侧修 WAL 迁移、扫描链合并、idle env、契约；两仓 526 例 + run-tests + e2e 全过
- 1.1.47 部署复验：生成配置含 `search.parallel=true` 与 idle=600；含 `build/` 的临时项目全量 sync 只收 2 文件；旧会话 18693/18700 仍在跑旧索引器（日志可见扫描 `Utility.app/`），重启会话后由新 SKIP_DIRS 排除
- 13:53 重启复验：新会话 30624 + 索引器 30631（wheel 模式），旧进程已退出；图库 118 文件/4547 符号；新 `ping` 之后无 `Utility.app/` 或 `build/` 索引记录
- 15:40 重启复验：旧 30624/30631 已退出；新会话 41753 + 索引器 41760，索引器命令带项目根；`indexer.json` 登记 live；`project_lookup` 后未生成 `refresh.lock`，说明活索引器跳过刷新
- 图库刷新：`swift build` 通过；`e2e-isolated.sh` 登记 live → stopped；`run-tests.sh` 全过；后台重建定时器由 gateway 集成测试覆盖（L2）
- 1.1.48 部署复验：安装 wheel 含 `indexer_marker.py` / `refresh.py`；MCP `project_lookup` 缺失图库第一次 error、35 秒后 ok；旧图库第一次 no_match、35 秒后命中 `added`；部署版索引器退出条目残留，下一次查询清理
- 1.1.49 部署复验：安装包与随包 wheel 含 `SIG_IGN`；真实 `utility -a` 登记 live、退出后为空；MCP 缺失图库 35 秒后重建并命中
- 1.1.50 部署复验：安装包与随包 wheel 含 TZ / Overflow / 延迟导入修复；索引器登记 UTC 时间、退出后为空；MCP 缺失图库 35 秒后重建并命中
- 证据级别：L3（真实部署 MCP + 30 秒刷新；真实二进制 + 隔离 HOME 登记 live/stopped）；GUI 面板未验证；旧 agent 会话 41753/41760 需重启才用 1.1.50 索引器
- 1.1.56 打包验证：`Info.plist` 无 `LSUIElement`、签名有效、资源 bundle 完整（18M）、二进制含新功能标记；DMG 根目录是 `Contents` 而非 `Utility.app`，拖拽安装不可用
- 打包脚本已修并验证：1.1.58 DMG 卷根为 `Utility.app` + `Applications` 软链，含 `Cmd+M` 修复；该包不含动态激活策略
- 动态激活策略 L3 通过（1.1.59）：`Cmd+W` 关窗 → `accessory mainWindowActive=false`，热键重开 → `regular mainWindowActive=true`；最小化无 `restoring after focus loss`；GUI 手测项全部完成，待提交

## 阻塞

- 无

## 验证（2026-11-03）

- `swift build` 通过；`bash scripts/run-tests.sh` 全过；`verify-instantiation.sh` 0 errors / 0 warnings
- 已部署 `/Applications/Utility.app` 1.1.42，二进制含新日志串
- 迁移 v3 已执行：`rss_item` 4795→4778，重复链接组 0
- `rss --fetch` 实测：新增 32 条；31 条 `GitHub Trending Weekly` 无日期条目按预期记日志并使用哨兵；重复组仍为 0
- 证据级别：L2（真实库迁移 + 抓取日志断言）；配置热重载与日报渲染待下次定时任务验证（L3 待验）

## 最近完成（2026-11-07）

- 审查修复 10 项：notes 内嵌 liked/RSS 路径随父目录平移；`external[].archivePath` 严格校验；Xcode CLT 降为可选；安装失败信息不再被清空；安装页展示 Homebrew 官方脚本；manifest 记录 gateway wheel 并在不一致时作废安装戳；staging 在重选/校验失败/关闭时清理；外部目标预检可写；venv 缺解释器先移废纸篓；导出中禁用取消。
- 验证：`swift build` 通过；`run-tests.sh` 6/6；`archive-check --roundtrip` 覆盖嵌套路径平移与伪造 manifest 拒绝；`setup-check` 六项通过；改动文件 `swift-format lint --strict` 0 告警。
- 待验：设置导出、向导导入、真实依赖安装与 L3 手测。
- 编译告警清零：`AppConfig` 标为 `@unchecked Sendable`（纯值类型快照），`SetupModel.loadConfig` / `ExportModel.estimate`、`size` 标 `nonisolated`，导出闭包统一 `[weak self]` 所有权；并发类告警 0。

## 基座升级（2026-11-08）

- seed_version 1.4.0 → 1.5.0：新增 `steward`/`sandbox` 技能、`.agent/agent-health.md` 基线、`.agent/sandbox.md`、`.agent/.maintenance-state`、维护钩子与 SessionStart 注册；profile 补 `maintenance_*` 与 `isolation_*`。
- `verify-instantiation.sh`：0 warnings；2 errors 为既有校验器限制（`.githooks/pre-commit` 通过 `scripts/lint-staged-swift.py` 执行格式检查，校验器只匹配字面命令），未改钩子。
- 未执行：首次 `steward` 体检；`sandbox` 尚未实际创建环境。
- `CommandRunner` 已删除并统一到 `ProcessRunner`；上文迁移记录中的同类描述仅作历史，以本条为准。

## 基座升级（2026-11-25）

- seed_version 1.6.0 → 1.6.1：新增 `UIX-05` 表单三态与 `UIX-06` 文案排版；更新 `DOC-13` 英文标点空格；`build`/`hunt`/`review` 补 1.6.0 回路要求；修复 pre-commit 未覆盖 `verify.format`/`verify.lint` 的既有校验失败。
- 验证：`verify-instantiation.sh` 0 errors / 0 warnings。

## 基座升级（2026-12-16）

- seed_version 1.6.1 → 1.7.1：新增规则 `.agent/rules/documentation-audience.md`（`DOC-15` 人类文档与 Agent 文档分工、`DOC-16` 共享事实单一权威源）；`documentation` 规则保持 113 行，避免 1.7.0 合并版 129 行超出 120 行预算。
- 验证：`verify-instantiation.sh` 0 errors / 0 warnings。
- 回退：按 git 历史回退本次文件并恢复 `seed_version: 1.6.1`。
