# 教训记录

## 代理指标不是验证结论（2026-10-29）

构建成功、产物含符号、日志出现关键字只证明代码存在。真实交互未跑过时，不得说「验证通过」，
必须标注证据级别并列出待验项。

## 报告措辞要与证据对齐（2026-10-29）

「部署验证通过」实际只验了产物与进程，标题却给了通过印象。结论先行写清验证范围，
未验部分单独列节，不埋在末尾。

## 无法驱动 UI 时要先造入口（2026-10-29）

app 没有 CLI/URL scheme 等可脚本化入口时，自动化验证从第一轮就不可能。应在基座阶段声明
驱动方式；缺失时先补入口，再谈修复。

## 持久化字段删除要双向验证（2026-10-29）

删 `StoredTerminalSession.backend` 只验证了「新读旧」（忽略多余键），没验证「旧读新」：
旧版把它当必填，缺键会让整数组解码失败、静默丢会话。删除持久化字段前先查旧代码如何解码。

## 单实现抽象应收缩而非保留（2026-10-29）

三个后端时协议合理；只剩一个时协议、枚举、工厂都是负债，应在同一次改动里删除。

## 副作用不要藏在解析函数里（2026-10-29）

`resolvedBackend()` 内弹通知，最后只能靠布尔标记去重。解析返回结果，提示由调用方决定。

## agent TUI 不会因 send-keys 的换行而提交（2026-11-27）

`tmux send-keys -t <session> "<text>" Enter` 在 claude 这类 TUI 里会把换行当成粘贴内容，文本停在输入框不提交。必须先单独发送文本，再补两次 `Enter`（间隔 150 ms）。只有 pane 内出现回答才算提交成功。

## 强制退出会连带清理 tmux 会话（2026-11-27）

退出后 Dock 若仍显示「在后台运行」而被强制退出，系统会清理该应用拉起的 tmux server，工作区会话与 agent 进程一并丢失；重启按旧 session id 重建，但 TUI 进程是新的。排查退出异常时未取证不要反复强制退出。

## 机制先分清再开药方（2026-10-29）

「滚不动」对应三种不同机制（alternate buffer、WheelReportBudget、allowMouseReporting），
一刀切修法会修好一个、弄坏两个。

## 验证环境要可恢复（2026-10-29）

移走 tmux 做缺失测试前，先确认 tmux server 不依赖二进制，测完立即还原并核对版本；
并行会话可能同时改动环境，双开时不要做破坏性实验。

## 调试日志字段要前置布置（2026-10-29）

`became/resigned key`、`frontmost`、`newKey` 等字段应在改代码前就布好，
否则每轮都要改日志 → 打包 → 重新部署。

## 选中态是状态，不是视图属性（2026-11-06）

列表选中来自快照时，视图层不能再让 AppKit 自行清空：`allowsEmptySelection = true` 下点空白会 deselect，
回调里 `row == -1` 提前 return，界面与状态就此分叉。空白点击一律在视图层拦住（`PersistentSelectionTableView`），
旧侧栏用 `allowsEmptySelection = false` 修过同一问题，新列表重写时又退回去了。

## 焦点转移会改选中底色（2026-11-06）

选行后把 first responder 交给编辑器/终端，AppKit 默认按「非强调」画选中，蓝色立刻变灰。
列表选中要稳定就得在行视图里自己画（`PointerRowView.drawSelection`），只在窗口失焦时才降级。

## GUI app 看不到 launchctl setenv 的变量（2026-11-09）

`launchctl setenv HTTPS_PROXY …` 之后启动的 utility.app，`ps eww` 里仍然没有任何代理变量。
给 GUI 子进程配网络代理不能靠 shell/launchd 环境，必须在代码里显式注入，或读 `SCDynamicStoreCopyProxies`。

## 向导只在 config.yaml 不存在时出现（2026-11-09）

`AppDelegate` 用「配置文件缺失」判定首启。移走模型目录后普通重启不会弹向导，
想复验安装步骤必须同时移走 `config.yaml`，且要在 app 退出状态下移——运行中的 app 会立刻把模板写回去。

## 默认配置不要用空模型编码（2026-11-09）

`YAMLEncoder().encode(AppConfig())` 会把 `mcp`（Optional，默认 nil）整段省略，
新机器拿到的 config 没有 MCP 段，功能默认关闭。默认值应复用仓库里的 `default-config.yaml` 模板。

## 同名异义概念要按主题域校验证据（2026-11-15）

知识卡「健康检查」在 Java 后端主题下被写成医学体检：`gather_evidence` 只按 concept 检索，
`_matches` 只要求概念词出现，医学页面全部通过。检索词扩展解决不了同名异义，
生成提示词必须显式要求核对「资料是否属于主题领域」，不符时输出空卡（走既有 `CARD_FAIL`）。

## 软链接是条目，不是要过滤的类型（2026-11-15）

`FileTreeScanner` 用 `isSymbolicLink` 直接 `continue`，整个文件列表看不到链接。
「不跟随」应指不自动递归：条目照常显示，目录链接按目标类型判 `isDirectory`、展开时才扫描；
`countFiles` 必须用 `resolvingSymlinksInPath` 去重防循环；保存软链文件要写解析后的目标，否则原子替换会把链接本身换掉。

## 窗口内外部修改需要文件监听（2026-11-15）

编辑器只在应用激活、窗口成为 key、切换文件与保存前做外部修改检测，
用户在窗口里的终端跑 agent 改文件时应用一直 active，永远不会触发。
当前文件要挂 `DispatchSource`（250ms 去抖）；原子替换会产生 rename，事件后必须按当前 URL 重建监听。

## GUI 隔离要用 CFFIXED_USER_HOME（2026-11-15）

`HOME=... ./utility` 对 `FileManager.homeDirectoryForCurrentUser` 与 `NSHomeDirectory()` 都无效，
隔离实例会直接读写真实 `~/.config/utility`，把 `workspaces.json` / `terminal-sessions.json` 的会话 id 改掉。
GUI 冒烟必须用 `CFFIXED_USER_HOME`，并用 `TMUX_TMPDIR` 隔离 socket；启动后先确认配置目录写到了隔离 HOME 再继续。

## tmux 的 OSC 转发依赖客户端挂载（2026-11-25）

`terminal.md` 曾据 tmux 3.8 实测禁用 `pipe-pane`，但实测只在会话 attach 时成立：切换工作区会 detach
并 terminate 客户端，未挂载会话里的 OSC 777 没有接收方，通知整条链路静默丢失。
判断通知源是否完备要看最坏路径——未挂载会话用 `pipe-pane` 写日志并增量解析 OSC，挂载时关闭 tap，
不能只依据当前挂载会话的实测就宣布单一来源足够。

## 翻译原样返回先查思考模式（2026-12-04）

`translate_auto` 在 `thinking: disabled` 下会让 mimo 对短词（完成/成功/好的）与中英混合句直接返回原文；
temperature 0.1→0.65、把提示词注入 user 消息都压不住（顽固样本 3/3 原样）。
开启 `thinking: enabled` + `reasoning_effort: low` 后同一批样本 0/3 原样；提示词负责方向判据，兜底只重试一次。


## 设置界面覆盖配置要防静默丢数据（2026-12-16）

配置模型新增字段或保存整份 YAML 时，先核对三类丢失路径：未建模但模板存在的键（`search.runtime`、
`excludeTags` 曾未解码/未建模）、可选段解码失败回退默认值覆盖原文件、未知嵌套键被顶层合并丢弃。
解决：设置路径清单与 `default-config.yaml` 叶子键做覆盖断言；可选段用容错 `decodeOr` 且默认值与模板对齐；
未知键深合并时排除可在 UI 删除的动态映射（`synonyms`/`toolDefaults`；`prompts.templates` 已随提示词覆盖文件迁移移除）；
隔离验证落在临时 `HOME` + `CFFIXED_USER_HOME`，并先断言与账户 HOME 不同。

## 质量评分的输入与缓存键（2026-12-17）

场景：RSS 质量判别器 2026-12-17 误判排查与修复。
事实：用 `RSSBodyBudget.fit` 降级后的正文送评分，代码块/链接被剥离导致 chrome 等长文从 16976 字降到 3115 字并被扣分；
质量标签 `shallow` 与 90.7 分矛盾且被配满 15 类的 `filterTypes` 在阈值前硬否决；`truncated` 信号参与提示词却未进 gateway 缓存键。
决策：评分用原始正文按 `quality.maxChars` 截取并显式传 `truncated`，摘要/预览才用预算降级；形式类标签才在阈值前硬否决，
发布/声明/安全/过浅不独立否决；影响提示词或结果的信号（含 `truncated`）必须进入缓存键。
适用范围：utility RSS 质量评分链与 agent-gateway quality 服务。

## 稳定运行的数据修补不能只靠手动脚本（2026-12-21）

场景：生产 `anchor_worthy` 出现 NULL 后只提供手动 `backfill_memory_facts.py --rejudge-anchors`。
事实：`backfill_memory_facts.py` 无任何调度调用方，仅 CLI `run` 触发 `_run_rejudge_anchors`；
现有 `consolidation_scheduler` 只跑 daily/weekly 维护；`.agent/decisions.md` 2026-12-19
将「NULL 只告警统计不自动回填」记为 Agent D3 决定，依据 review 报告，无用户批准记录。
决策：需要持续稳定的数据修补必须有自动、可重试、有界的后台机制并记录失败与指标；
默认行为、后台自动化与成本支出必须先取得用户确认，不得由 Agent 以 D3 自行拍板。
适用范围：utility 与 agent-gateway 的记忆维护、回填脚本和后台调度设计。

## 分类器响应守卫的日志与重试边界（2026-12-24）

场景：安全分类器偶发空/无标签响应导致 Claude Code 拦截。
事实：guard 只解析单 text block 时会静默透传空 content/多块响应；形态日志若直接转 float，超长数字会变 `Infinity` 产生非法 JSON；先 prepare 响应头则无法重试上游。
决策：非流式守卫/重试响应先读 body 判定再 prepare；日志只记形态摘要并过滤非有限值、截断类型单值；重试预算与 503/连接重试分开计数，单次重试后交 guard 保持 fail-closed。首次被丢弃响应的 usage 仍不记账，作为已知边界。
适用范围：agent-gateway token proxy 的分类器守卫与非流式重试链。

## 健康契约按角色区分字段（2026-12-24）

场景：1.3.35 部署后 token-proxy 连续被 watchdog 判 unhealthy，重启 3 次达到上限 crashed。
事实：`contracts/conventions.json` 中 proxy `/health` 只承诺 `status`，mcp/mesh 才有 `ready`；
Swift `isHealthyBody` 统一强制 `ready == true`，导致 token-proxy 的 `{"status":"ok"}` 恒判失败。
决策：健康解析把 `ready` 当作可选字段，出现时非 `true` 才拒绝；`status` 必须为 `ok`。
适用范围：utility PythonDaemon/TokenProxy 健康检查与各角色 `/health` 契约。

## 端到端必须经 utility 应用全路径（2026-12-26）

场景：多租户阶段 4 经过多轮 review 与 VM E2E 后，1.3.38 部署仍出现三处崩溃。
事实：VM E2E 直跑 Python 且用小型隔离库；Swift 单测 stub 不校验 `principal`/`scope` 与真实 Timer；迁移只测 1-2 行，未覆盖生产约 40 万行旧数据，也未从打包产物启动真实宿主守护。
决策：端到端必须由真实打包产物经 utility 应用启动，覆盖宿主守护、跨语言 IPC/UDS/HTTP、全部 Python 角色、wheel 安装、真实配置与数据规模、重启恢复；直跑 Python、stub、小样本库只算 L1/L2。
适用范围：两仓集成、多租户、迁移、守护与部署验证。

## 多租户加固复核需同时核对跨语言契约生成源与文档路径（2026-12-26）

场景：多租户加固功能测试与多轮 Review 通过后，最终文档/契约复核仍发现项目图状态路径在 README、源码注释、契约源、utility 副本与 `.agent/memory/INDEX.md` 多处残留旧 `<project>/.agent-gateway/...` 表述，以及 `graph-protocol` 生成器仍从 `state_dir.files.project_config` 取声明配置。
事实：契约 JSON 是生成产物，只改 JSON 会在下次导出/生成时丢失；声明配置实际位于项目根，状态文件位于租户状态目录，两者不能混在同一 files 清单。
决策：涉及路径/字段语义迁移时，必须从 gateway 契约生成源改起，重导 `contracts/`、逐字节同步 utility `Sources/Gateway/`、更新 utility 生成器与断言，再用两仓 grep（排除“旧项目不迁移”历史说明）与生成校验闭环。
适用范围：两仓契约、路径迁移、文档同步与 Review 验收。


## 协议转换记账保留上游原始 usage（2026-12-28）

场景：OpenAI↔Anthropic 转换后把扁平化的客户端 usage 传给用量解析器，导致 cache 字段丢失、解析路径协议不匹配时记成 0。
事实：转换响应会按目标协议改变字段语义（Anthropic `input_tokens` 不含 cached，OpenAI `prompt_tokens` 含 cached）；Anthropic SSE 的 input/cache 在 `message_start.message.usage`，output 在 `message_delta.usage`。
决策：成本核算统一记录上游原始响应/流转换器 `record_body()` 的原始 usage；转换响应面向客户端再做语义转换；SSE 合并所有 chunk 的 usage；解析器缓存路径全 0 时按响应标准字段兜底并防 `_ask_model` 重入。
适用范围：token-proxy 双向协议转换、流式转换与用量/费用统计。

## 「research 最近内容」指项目研究文件（2026-12-31）

场景：用户问「research 最近内容」时，先返回了记忆库中的调研条目，被纠正为「错误，research.md」。
事实：该指代指向 `utility/.agent/research.md` 的最近章节，不是记忆库 research 类记录，也不是其他仓的调研目录。
决策：遇到该指代直接读取 `utility/.agent/research.md` 最近章节；跨仓同时存在同名目录时先按当前项目主文件确认。
适用范围：utility 研究结论查询与状态对齐。

## 缓存命中率按上游格式与总输入口径统计（2026-12-31）

场景：按客户端 `api_format` 混算不同上游提供方的缓存命中率，且把响应与数据库的 `input_tokens` 相加，读数偏差 1.8–3.2 个百分点。
事实：`api_usage.api_format` 记录客户端格式而非上游格式；Anthropic 上游按 `cache_read/input_tokens`，OpenAI/Responses 上游按 `cache_read/(input+cache_read)`；数据库 `input_tokens` 为总输入（含 cache_read），响应 `usage.input_tokens` 为未缓存部分。
决策：先按上游提供方分组再套对应公式，禁止把数据库与响应口径相加；统计前确认 `requested_model` 与部署时间边界。
适用范围：token-proxy 用量、缓存命中率与延迟统计。
