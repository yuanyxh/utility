# RSS 日报

RSS 功能抓取订阅源、读取文章正文、按质量评分筛选、生成摘要，并把当日结果归档为 Markdown 日报。

## 配置订阅源

在设置 → RSS → 订阅源中添加，或直接编辑配置：

```yaml
rss:
  feeds:
    - name: Example Tech
      url: 'https://example.com/feed.xml'
      tags:
        - tech
    - name: Another Blog
      url: 'https://blog.example.org/atom.xml'
  daily:
    enabled: true
    cron: '0 10 * * *'
    outputDir: ''        # 空串使用 <笔记目录>/RSS
```

每个订阅源包含名称 `name`、地址 `url` 与可选标签 `tags`。编辑后保存设置即可生效。

## 命令行操作

```bash
utility rss --fetch                 # 抓取新条目
utility rss --unread                # 输出未读条目 JSON
utility rss --mark-read <id>        # 标记单条已读
utility rss --mark-all-read         # 全部已读
utility rss --digest --fetch        # 立即抓取并生成当天日报
utility rss --digest --date 2026-01-15
utility rss --dry-run               # 只做筛选预演，不写文件
```

菜单栏的 RSS 子菜单提供「抓取 RSS」与「全部已读」，菜单标题显示未读数。

## 日报流程

启用 `rss.daily.enabled` 后，应用注册内置任务 `rss-daily`，按 `rss.daily.cron` 运行。一次运行依次执行：

1. 抓取全部订阅源，按归一化 URL 去重入库；只处理最近 `rss.daily.maxAgeDays` 天内发布的条目
2. 正文抓取采用阶梯策略：本地抓取优先；内容过短或失败时再尝试代理与离屏渲染
3. 调用 gateway 质量评分（`/api/quality/score_batch`）判断条目去留：
   - 返回 `kind=digest` 的索引页会拆出外链，作为独立条目重新抓取并评分
   - `score >= rss.daily.quality.threshold` 的条目保留
   - `category` 为 `media`、`document`、`other` 的条目一律过滤
   - `rss.daily.filterTypes` 中的自定义文本命中（需正文逐字引文）时过滤
   - 评分缺失或失败时按 `onError` 处理：默认 `keep` 放行，`filter` 过滤
4. 为保留条目生成摘要、标题翻译与正文预览翻译
5. 写入 `<outputDir>/YYYY/<quarter>/YYYY-MM-DD.md`；默认 `rss.daily.markRead: true` 会把已收录条目标记为已读

同一天重跑会按 URL 归一化合并到已有日报，不会清空已有内容。

## 日报格式

日报顶部为 `# RSS 日报 — YYYY-MM-DD`，包含三类段落：

````markdown
# RSS 日报 — 2026-01-15

## [Example Title(示例标题)](https://example.com/post)

> 保留理由：文章给出了可复现的性能分析过程与数据。

```markdown
正文预览（由 rss.daily.previewChars 控制长度）...
```

---

## 已过滤条目

### 内容过短

- [Spam Post](https://example.com/spam)

## 失败条目

- [Paywalled Post](https://example.com/paywall)
  > paywall
````

失败条目按原因归类（链接失效、付费墙、站点拒绝、网络失败、内容过短、内容不完整等），不会中断整次日报。若全部订阅源均抓取失败，命令以退出码 1 结束并在通知中报告；部分订阅源失败仍会写出日报，但命令同样以退出码 1 结束并上报失败 feed 数量。

## 配置项

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `rss.daily.enabled` | `false` | 注册每日日报任务 |
| `rss.daily.cron` | `0 10 * * *` | 5 段 Cron；空串表示只能手动 |
| `rss.daily.outputDir` | `''` | 日报输出目录；空串使用 `<笔记目录>/RSS` |
| `rss.daily.markRead` | `true` | 完成后标记已收录条目为已读 |
| `rss.daily.maxConcurrency` | `4` | 正文并发抓取数 |
| `rss.daily.articleMaxChars` | `12000` | 单篇正文预算 |
| `rss.daily.previewChars` | `800` | 预览长度 |
| `rss.daily.filterBatch` | `40` | 预筛批大小 |
| `rss.daily.summaryBatch` | `4` | 摘要批大小 |
| `rss.daily.maxAgeDays` | `7` | 只看最近 N 天的条目；`0` 不限 |
| `rss.daily.maxDigestLinks` | `10` | 索引页最多展开外链数 |
| `rss.daily.fetchTimeout` | `20` | 抓取超时（秒） |
| `rss.daily.llmTimeout` | `120` | LLM 调用超时（秒） |
| `rss.daily.filterTypes` | `[]` | 自定义过滤类型文本 |
| `rss.daily.quality.profile` | `default` | 质量评分 profile |
| `rss.daily.quality.threshold` | `60` | 保留阈值（0–100） |
| `rss.daily.quality.maxChars` | `12000` | 送评分正文上限 |
| `rss.daily.quality.timeout` | `180` | 评分超时（秒） |
| `rss.daily.quality.batchSize` | `20` | 评分批大小 |
| `rss.daily.quality.maxItems` | `0` | 单次评分条数上限；`0` 不限 |
| `rss.daily.quality.onError` | `keep` | 评分失败策略：`keep` 或 `filter` |

## 自定义过滤类型

`rss.daily.filterTypes` 接受任意自定义文本，会原样进入质量评分提示词；只有评分器给出对应类型并附带正文逐字引文时才会过滤该条目：

```yaml
rss:
  daily:
    filterTypes:
      - 招聘信息
      - 产品发布软文
```

## 提示词

日报使用 `rss` 分组的 `rss_digest`、`rss_summary`、`rss_titles` 提示词，以及 `quality` 分组的 `quality_score`。可在设置 → 提示词模板中修改，详见[提示词模板](prompts.md)。

## 排查

| 现象 | 处理 |
| --- | --- |
| 没有生成日报 | 确认已开启 `rss.daily.enabled` 并配置了订阅源；查看通知或运行 `utility rss --digest --fetch` 观察错误 |
| 条目被大量过滤 | 查看日报「已过滤条目」中的原因；可降低 `rss.daily.quality.threshold` 或调整 `filterTypes` |
| 抓取失败 | 检查网络与订阅源地址；命令行模式会输出具体错误；查看 `~/.cache/utility/rss_daily.log` |
| 日报未标记已读 | 确认 `rss.daily.markRead: true`，以及 `maxAgeDays` 覆盖该条目的发布时间 |
