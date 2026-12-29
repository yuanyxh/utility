# RSS（采集 / 解析 / 日报）

> 从 `AGENTS.md` 分层迁出（2026-11-03），内容逐字保留，并补充 2026-11-03 的解析与去重约定。

## 内置日报

- 采集与编排同在宿主：`RSSManager.fetchAll()` 抓取，`RSSDigestService`（CLI `utility rss --digest`）跑完整日报，Python 侧不再有 `rss_daily`
- 日报由内部任务 `rss-daily` 驱动（`InternalTasks.syncRSSDaily()`），cmd 直接执行宿主二进制 `rss --digest --fetch`；`cron` 为空时注册 `manual` 模式；启用时直接 register，禁止先 unregister
- 抓正文走 gateway `/api/read`，质量评分类走 `/api/quality/score_batch`，摘要、索引页拆解、标题补翻走 `/api/llm/chat`；提示词在 gateway 仓 `prompts/<lang>/<feature>.md`（`rss` 分组：`rss_digest`/`rss_summary`/`rss_titles`），打包时拷入 `Sources/Gateway/prompts/`，设置页可覆盖到 `<配置目录>/prompts/<feature>.md`
- 摘要、标题补翻、索引页拆解必须 `disableThinking` + `extra_body={"thinking":{"type":"disabled"}}`：不关闭思考会耗尽 `max_tokens`
- 正文预览翻译走翻译面板同款提示词，必须 `thinking: enabled` + `reasoning_effort: low`；关闭思考会让 auto 方向对短文本/中英混合原样返回
- LLM 只返回 JSON；标题格式、来源方括号、归档路径由 `RSSDigestRender` 确定性拼装
- 同一天重跑按去重键**追加**到当天归档（`mergeWithExisting`）：文章用 URL 归一化，过滤项用 URL（无 URL 时用标题）；空结果不会清空已有日报与过滤记录
- 抓取失败进入「失败条目」；摘要失败重试后仍缺失则保留正文预览，不归入已过滤；不中断整次日报

## 解析与去重（2026-11-07）

- 日期解析失败时 `parseDate` 返回 `nil`，记录 `feed` 与原始串，落库使用 `RSSItem.unknownDate` 哨兵并记 `dateKnown = false`
- item 级日期优先；item 缺日期或格式解析不了时回退到 channel 级 `pubDate` / `lastBuildDate` / `updated`（GitHub Trending 只在 channel 上给日期）。channel 值按「第一个能解析且晚于 `RSSItem.unknownDate` 的」取，空白、未知格式与占位日期都不会挡住后面的 `lastBuildDate`；item 原始串仍照常记 `unparseable pubDate` 日志
- 解析成功但早于或等于 1970 的占位日期（如 `0001-01-01`）同样按未知处理，避免新旧数据判定不一致
- `unread(maxAgeDays:)` 的发布时间窗把未知日期放行：`pub_date >= cutoff OR date_known = 0`
- 入库去重按 `id` 或 `normalizeURL` 归一化后的非空 `link`：仅 scheme/host 小写、去 fragment 与路径尾斜杠，path/query 大小写保持敏感
- 迁移 v3 一次性清理历史重复链接：同一 link 保留未读行，全部已读时保留最早行
- 迁移 v4 新增 `date_known` 列，并一次性把既有 `pub_date <= 1970-01-01` 的行标记为 0
- 历史未知日期条目无法回溯真实日期，仅以哨兵存储；判定统一看 `date_known = 0`
- 迁移 v5 新增 `created_at` 列记录插入时间：`date_known = 1` 的旧行回填为 `pub_date`，未知日期行保持 NULL；`RSSItem.createdAt` 为可选 `Date?`，读取 NULL 解回 `nil`，不改变 `unread()` 的日期窗判定
- 迁移 v6 按 `normalizeURL` 清理重复链接（保留未读行，全部已读保留最早行，空 link 不参与）；迁移 v7 按同 feed 最早 `created_at` 回填 NULL 值

## 抓取失败与空内容（2026-12-07）

- `RSSManager.fetchAll()` 返回 `RSSFetchReport`（`inserted` / `succeeded` / `failedFeeds`），单 feed 失败重试 1 次、间隔 1 s，仍失败则计入 `failedFeeds`，不再静默丢弃
- 全部 feed 失败（`isTotalFailure`）时 `RSSDigestService.run` 抛 `RSSDigestError.fetchFailed`，命令退出 1，任务记 failed；部分失败仍写日报并在标题下方提示块标注失败数，写完后抛 `partialFetchFailed`，命令退出 1，任务记 failed 并触发通知
- 不设失败率阈值：只要有 feed 失败就上报，避免把日波动固化成常量
- RSS 抓取与日报日志写 `~/.cache/utility/rss_daily.log`（与 debug.log 相同的轮转策略）；任务调度器记录的任务成功/失败摘要仍写 `debug.log`
- 文案键 `rss.digest_fetch_failed`（`{failed:d}` / `{total:d}`）随 `gen-l10n.py` 生成，禁止手写

## 抓取阶梯与失败条目（2026-12-11）

- 正文抓取两轮：第一轮 `read_url(use_proxy:false, render:false)`；失败或 thin（正文 <200 字或该页最终 `attempts` 的 `status=thin`）时第二轮 `read_url(use_proxy:true, render:true)`
- `read_url` 的 tier 顺序固定为 local → defuddle/jina → 宿主渲染；代理返回 thin 时继续渲染，渲染失败再回退代理结果
- 渲染由 `utility render` 子命令执行（隐藏 WKWebView，`Sources/Render/OffscreenPageRenderer.swift`），命令经 `GATEWAY_RENDER_PROVIDER` 注入 gateway，不接受模型直接调用
- 第二轮仍失败写入「失败条目」，按 failure_kind/error_code 归类：404/410 链接失效；paywall 付费墙限制（gateway 识别订阅/登录壳与 HTTP 402）；401/403/429/登录壳 站点拒绝；network_* 网络失败；too_short/empty/thin 内容过短；truncated 内容不完整；其余内容无法获取
- 历史已收录、feed 内重复、索引页拆解出的重复链接直接跳过，不进入任何输出段落；只按 URL 去重，不做同事件语义去重
- LWN 403 响应体为「Subscription required / subscribers only」，gateway `http._request` 读取 403 响应体命中付费墙标记后抛 `Paywall`，归类为 paywall 而非 TLS/反爬；TLS/网络错误仍由 `http.get_text` 重试与代理/渲染兜底处理

## 输出格式（2026-12-11）

- 顶部 `# RSS 日报 — {day}`，块与块之间用 `---` 分隔
- 主条目：`## [标题(译名)](url)` + `> 保留理由`+ 空行 + 以 ```markdown 围栏包裹的正文预览；正文含反引号时围栏自动加长（最长连续反引号 +1，最小 3）；预览截断落在未闭合 Markdown 链接目标内时丢弃链接语法只保留文本
- `## 已过滤条目`：按过滤原因分组的连续区块，`### {过滤原因}` + 空行 + `- [标题(译名)](url)`（组内不加空行，组间空行，组序按首次出现）；不再输出来源名与行内原因
- `## 失败条目`：`- [标题(译名)](url)` + 下一行缩进 `  > 失败类型`；仅在有失败时输出
- 正文预览按 `rss.daily.previewChars` 截断（默认 800）；预览、标题、理由统一按 `translation.sourceLang` → `translation.firstLang` 翻译；预览与标题翻译前经 `TextLanguage` 判断，已是目标语言则跳过，译文语言不符目标语言时回退原文（auto 源语言解析为检测到的实际语言）
- 保留理由优先取 `rss_summary.keep_reason`，缺失时回退质量评分首条 `reasons`；文章、过滤与失败条目标题由 `rss_titles` 批量补翻
- 同日重跑：`parseArticles` 支持新围栏格式与旧 blockquote 格式；`parseFiltered` 支持分组 `###` 标题与旧行内 `  > 原因` 两种列表格式，`parseFailed` 支持新旧列表格式；合并后重新按原因分组渲染；合并优先级 article > failed > filtered，按 URL 归一化去重
- 旧归档不迁移；旧版程序读到新格式时正文围栏被忽略，重跑会用新版本重写当天文件

## 质量评分接入（2026-12-15）

- 质量评分是 RSS 日报唯一的筛选路径：由 gateway `/api/quality/score_batch` 评分决定保留/过滤；原 `rss_filter` 路径、提示词与专用原因文案已移除
- 流程：全部候选先抓正文并预算降级 → 按 `batchSize` 分批评分（总预算 `timeout`、`maxItems` 条上限（0 = 不限，默认），请求携带 `filter_types`）→ 评分器返回 `kind`；`digest` 条目拆出外链后抓正文并再次评分 → `score >= threshold` 保留；结果缺失或失败按 `onError`（`keep` 默认放行，`filter` 记 `rss.filter_score_failed`）
- 正文超预算时宿主记录并随评分项传 `truncated=true`；gateway 将 `truncated` 作为规则信号交给提示词，禁止模型因截断或节选扣分
- 类型过滤统一使用质量评分返回的 `types`：`filterTypes` 每项是自定义文本，配置原样进入评分提示词并仅在命中且给出正文逐字引文时原样写入 `types`，评分后按归一化文本匹配过滤；过滤原因只显示配置的原样文本（不再附质量分），没有枚举、别名表或白名单校验
- `category` 过滤覆盖 `media` / `document` / `other`；`other` 包括仓库主页、PR 页、工具页、列表页与流水账式结果页，理由为 `rss.filter_other`
- 阈值过滤理由按稳定信号映射：`too_short` / `reference_like` / `little_prose` / `non_article_form` / `gate_incomplete` 对应固定文案，其余显示 `rss.filter_low_quality`；不再用 `deduction` / `reasons` 作为分组标题，也不再显示质量分
- 索引/汇总页由评分器依据页面结构返回 `kind=digest`（不依赖标题/来源关键词，日报/周报/月报/年报一致），拆出的外链生成独立条目逐条评分；拆不出外链记 `rss.filter_digest_no_links`
- 已移除 `RSSPreclassifier` / `RSSFilterType`：内容形态与过滤类型统一由评分器判定，`rss_digest` 提示词不限定发布周期
- 全量评分失败且存在可评分正文时抛 `RSSDigestError.qualityUnavailable` 中止日报；`dryRun` 只做预筛计数，不抓正文不评分
- 旧配置中的 `rss.daily.quality.mode` 键解码时忽略

## 内容类别与过滤（2026-12-16）

- 质量评分器在 `dimensions`/`reasons`/`deduction` 之外返回 `kind`（`article` / `digest`）、`category`（`text` / `media` / `document` / `other`）、`form`（`article` / `announcement` / `reference` / `news_brief` / `aggregation` / `other`）、`gates` 与 `evidence`，`types` 只包含已配置过滤类型命中项（需正文逐字引文）；缓存与接口响应一并保留
- `gateway` 校验：`deduction` 为必填字符串；`form` 与 `gates` 字段必须完整，任一真门槛必须有可在正文逐字匹配的 `evidence` 引文（缺失或改写时该门槛不成立并重试）；`type_checks` 必须覆盖请求配置的全部过滤类型，`type_hits` 中的类型与正文引文必须与真值一一对应，缺失、多余或引文无法匹配按 `invalid_response` 重试
- `rss.daily.filterTypes` 为任意自定义文本列表，设置页使用通用列表编辑器；评分请求携带该列表，命中后按大小写/空白归一化匹配过滤
- `RSSQualitySelection.hardType` 按 `types` 匹配任意已配置文本并在阈值判定前过滤
- `RSSQualitySelection.excludedCategory` 识别 `media`、`document`、`other`，在分数阈值判定前一律过滤，原因文案 `rss.filter_media` / `rss.filter_document` / `rss.filter_other`
- 同事件不做语义去重，去重仅按归一化 URL 判断

## 正文预算、摘要与 JSON 抢救（2026-12-16）

- `RSSBodyBudget.fit` 按 `articleMaxChars` 单篇预算处理正文；超预算依次降级：1) 压缩多余空行与空格；2) 按 Markdown 去除代码块/链接/图片；3) 保留各层级标题及其后 200 字；4) 保留开头、中段、结尾并用 `rss.body_omitted` 明确标注省略字数
- 抓取正文请求 `max_chars=0` 取完整正文后由宿主执行预算降级，避免 gateway 简单截断丢失中段与结尾
- 质量评分使用原始正文按 `quality.maxChars` 截取并传 `truncated`，不走 `RSSBodyBudget.fit` 的代码块/图片剥离，避免预算降级拉低深度文章评分；摘要与预览仍用预算降级后的正文
- 正文过短（<200 字）、结构化 `failure_kind`/`error_code` 表示付费墙、或 `truncated` 为真/正文过短时进入「失败条目」，不进入主列表；不再匹配 warnings 文本，只按最终 tier 结果判定 thin 不看过往 attempts
- 摘要缺失时 `summarizeChunk` 对缺失条目（含单条）做二分/单条重试（depth 上限 2）；仍缺失则降级保留正文预览与质量评分理由，不归入已过滤
- JSON 抢救从固定 `items`/`links` 扩展为任意顶层数组字段：截断响应只保留语法完整对象，缺失条目由重试补齐；测试见 `RSSDigestServiceJSONTests`
- Clash 代理组切换配置与 `RSSClashSwitcher` 已移除，旧配置中的 `clash` 键解码时忽略

## 窗口外新条目（2026-12-15）

- 抓取入库时，`date_known = 1` 且 `pub_date < now - maxAgeDays` 的新条目直接以已读状态入库并记日志（`maxAgeDays = 0` 或未知日期不处理）
- 目的：避免「今天新抓到但发布时间早于窗口」的条目永远不进日报、也不被 `markAsRead(items)` 消化而在未读计数中长期残留
- 判据统一由 `RSSManager.isOutsideDigestWindow(_:maxAgeDays:now:)` 提供，与 `unread(maxAgeDays:)` 的下界保持一致

## 质量判别收紧（2026-12-19）

- 结构硬门槛在 gateway `rules` 引擎按原始正文确定性计算，先于 LLM 短路：`too_short`（`minChars`）、`reference_like`（代码/表格/链接占比 ≥ `referenceRatio` 且连续正文占比 < `referenceProseCeiling`）、`little_prose`（成段正文 < `minProseChars` 或占比 < `minProseRatio`）。命中时 score=0 并带对应 signal，仓库说明/README、大纲与列表堆砌不再依赖模型主观打分
- LLM 评分改为证据约束的形态与门槛判定：`form`（`article`/`announcement`/`reference`/`news_brief`/`aggregation`/`other`）、`gates`（`analysis`/`mechanism`/`evidence`/`value`）与 `evidence` 逐字引文；引文必须能在正文中逐字匹配（`missing`/改写即该门槛不成立，真门槛缺引文时重试一次，末次仍缺按不成立计）
- 最终分数由 gateway 程序化计算：非 `article` 形态封顶 `nonArticleCap`（默认 45）并带 `non_article_form`；`article` 形态已验证门槛少于 3 项封顶 `gateDeficientCap`（默认 55），少于 4 项带 `gate_incomplete`；`types` 只接受配置过滤类型且同样需要正文逐字引文
- utility 过滤原因改为稳定信号映射：`too_short`/`little_prose`/`reference_like`/`non_article_form`/`gate_incomplete` 分别映射到固定文案，类型过滤直接显示配置文本，阈值过滤统一显示 `rss.filter_low_quality`；不再把 LLM `deduction` 作为分组标题，也不再出现 `类型（质量分 N）` 分组
- 提示词副本同步：`Sources/Gateway/prompts/{zh-Hans,en}/quality_score.md`
