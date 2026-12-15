# RSS（采集 / 解析 / 日报）

> 从 `AGENTS.md` 分层迁出（2026-11-03），内容逐字保留，并补充 2026-11-03 的解析与去重约定。

## 内置日报

- 采集与编排同在宿主：`RSSManager.fetchAll()` 抓取，`RSSDigestService`（CLI `utility rss --digest`）跑完整日报，Python 侧不再有 `rss_daily`
- 日报由内部任务 `rss-daily` 驱动（`AppDelegate.updateRSSDailyTask()`），cmd 直接执行宿主二进制 `rss --digest --fetch`；`cron` 为空时注册 `manual` 模式；启用时直接 register，禁止先 unregister
- 抓正文与摘要走 gateway `/api/read`、`/api/summarize`；筛选、周刊拆解走 `/api/llm/chat`，提示词在 `Sources/Resources/prompts/<feature>.<lang>.md`（业务层持有，SwiftPM 会扁平化资源目录，语言写在文件名里）
- 筛选、摘要、过滤标题补翻、周刊拆解必须 `disableThinking` + `extra_body={"thinking":{"type":"disabled"}}`：不关闭思考会耗尽 `max_tokens`
- 正文预览翻译走翻译面板同款提示词，必须 `thinking: enabled` + `reasoning_effort: low`；关闭思考会让 auto 方向对短文本/中英混合原样返回
- LLM 只返回 JSON；标题格式、来源方括号、归档路径由 `RSSDigestRender` 确定性拼装
- 同一天重跑按去重键**追加**到当天归档（`mergeWithExisting`）：文章用 URL 归一化，过滤项用 URL（无 URL 时用标题）；空结果不会清空已有日报与过滤记录
- 单篇抓取/总结失败降级为「已过滤条目」，不中断整次日报

## 解析与去重（2026-11-07）

- 日期解析失败时 `parseDate` 返回 `nil`，记录 `feed` 与原始串，落库使用 `RSSItem.unknownDate` 哨兵并记 `dateKnown = false`
- item 级日期优先；item 缺日期或格式解析不了时回退到 channel 级 `pubDate` / `lastBuildDate` / `updated`（GitHub Trending 只在 channel 上给日期）。channel 值按「第一个能解析且晚于 `RSSItem.unknownDate` 的」取，空白、未知格式与占位日期都不会挡住后面的 `lastBuildDate`；item 原始串仍照常记 `unparseable pubDate` 日志
- 解析成功但早于或等于 1970 的占位日期（如 `0001-01-01`）同样按未知处理，避免新旧数据判定不一致
- `unread(maxAgeDays:)` 的发布时间窗把未知日期放行：`pub_date >= cutoff OR date_known = 0`
- 入库去重按 `id` 或非空 `link`：同一条目经不同 feed（如 HN 与原文源）以不同 guid 出现时只保留首次入库行
- 迁移 v3 一次性清理历史重复链接：同一 link 保留未读行，全部已读时保留最早行
- 迁移 v4 新增 `date_known` 列，并一次性把既有 `pub_date <= 1970-01-01` 的行标记为 0
- 历史未知日期条目无法回溯真实日期，仅以哨兵存储；判定统一看 `date_known = 0`
- 迁移 v5 新增 `created_at` 列记录插入时间：`date_known = 1` 的旧行回填为 `pub_date`，未知日期行保持 NULL；`RSSItem.createdAt` 为可选 `Date?`，读取 NULL 解回 `nil`，不改变 `unread()` 的日期窗判定

## 抓取失败与空内容（2026-12-07）

- `RSSManager.fetchAll()` 返回 `RSSFetchReport`（`inserted` / `succeeded` / `failedFeeds`），单 feed 失败重试 1 次、间隔 1 s，仍失败则计入 `failedFeeds`，不再静默丢弃
- 全部 feed 失败（`isTotalFailure`）时 `RSSDigestService.run` 抛 `RSSDigestError.fetchFailed`，命令退出 1，任务记 failed；只有部分失败时照常出报，首行标注失败数并记 WARNING
- 判据只看「成功数为 0」，不设失败率阈值，避免把日波动固化成常量
- 文案键 `rss.digest_fetch_failed`（`{failed:d}` / `{total:d}`）随 `gen-l10n.py` 生成，禁止手写

## 抓取阶梯与失败条目（2026-12-11）

- 正文抓取两轮：第一轮 `read_url(use_proxy:false, render:false)`；失败或 thin（正文 <200 字、`attempts` 含 `thin`、warnings 含 short/JavaScript）时第二轮 `read_url(use_proxy:true, render:true)`
- `read_url` 的 tier 顺序固定为 local → defuddle/jina → 宿主渲染；代理返回 thin 时继续渲染，渲染失败再回退代理结果
- 渲染由 `utility render` 子命令执行（隐藏 WKWebView，`Sources/Render/OffscreenPageRenderer.swift`），命令经 `GATEWAY_RENDER_PROVIDER` 注入 gateway，不接受模型直接调用
- 第二轮仍失败写入「失败条目」，按 error_code 归类：404/410 链接失效；401/403/429/登录壳 站点拒绝；network_* 网络失败；empty/thin 需要 JavaScript；其余内容无法获取
- 历史已收录、feed 内重复、周刊拆解出的重复链接直接跳过，不进入任何输出段落

## 输出格式（2026-12-11）

- 顶部 `# RSS 日报 — {day}`，块与块之间用 `---` 分隔
- 主条目：`## [标题(译名)](url)` + `> 保留理由`（≤50 字）+ 空行 + 以 ```markdown 围栏包裹的正文预览；正文含反引号时围栏自动加长（最长连续反引号 +1，最小 3）
- `## 已过滤条目`：`- [标题(译名)](url)` + 下一行缩进 `  > 过滤原因`；不再输出来源名
- `## 失败条目`：格式同已过滤区，引用行写失败类型；仅在有失败时输出
- 正文预览按 `rss.daily.previewChars` 截断（默认 800）；预览、标题、理由统一按 `translation.sourceLang` → `translation.firstLang` 翻译
- 保留理由优先取 `rss_summary.keep_reason`，`rss_filter` 兜底；过滤与失败条目标题由 `rss_titles` 批量补翻
- 同日重跑：`parseArticles` 支持新围栏格式与旧 blockquote 格式；`parseFiltered`/`parseFailed` 支持新旧列表格式；合并优先级 article > failed > filtered，按 URL 归一化去重
- 旧归档不迁移；旧版程序读到新格式时正文围栏被忽略，重跑会用新版本重写当天文件

## 质量评分接入（2026-12-15）

- `rss.daily.quality.mode`：`off`（默认，走原 `rss_filter`）/ `replace`（由 gateway `/api/quality/score_batch` 评分决定保留/过滤）
- replace 流程：`rss_meta` 批量识别 `kind` 与标题译名 → `expandDigests` 拆周刊外链 → 统一抓正文 → 按 `batchSize` 分批评分（总预算 `timeout`、最多 `maxItems` 条）→ `score >= threshold` 保留；结果缺失或失败按 `onError`（`keep` 默认放行，`filter` 记 `rss.filter_score_failed`）
- 周刊/汇总条目本身不评分，拆出的外链生成独立条目逐条评分；周刊页抓取失败或拆不出外链沿用现有已过滤原因
- `rss_meta` 整批缺失时按标题/来源关键词（weekly、newsletter、digest、roundup、status、周刊等）兜底识别周刊，避免把周刊索引页当作普通文章评分
- 全量评分失败且存在可评分正文时抛 `RSSDigestError.qualityUnavailable` 中止日报；replace 模式 `dryRun` 只做预筛计数，不抓正文不评分
- 过滤理由来自评分器 `reasons`（`reason_language` 跟随 `translation.firstLang`）；replace 模式不调用 `rss_filter`
- 回滚开关：`rss.daily.quality.mode: off`

## 窗口外新条目（2026-12-15）

- 抓取入库时，`date_known = 1` 且 `pub_date < now - maxAgeDays` 的新条目直接以已读状态入库并记日志（`maxAgeDays = 0` 或未知日期不处理）
- 目的：避免「今天新抓到但发布时间早于窗口」的条目永远不进日报、也不被 `markAsRead(items)` 消化而在未读计数中长期残留
- 判据统一由 `RSSManager.isOutsideDigestWindow(_:maxAgeDays:now:)` 提供，与 `unread(maxAgeDays:)` 的下界保持一致
