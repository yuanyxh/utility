# RSS digest

RSS support fetches feeds, reads article bodies, filters by quality scoring, generates summaries, and archives each day's result as a Markdown digest.

## Configure feeds

Add feeds in Settings → RSS → Feeds, or edit the configuration:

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
    outputDir: ''        # empty uses <notes dir>/RSS
```

Each feed has a name, URL, and optional tags. Save Settings to apply changes.

## Command line

```bash
utility rss --fetch                 # fetch new items
utility rss --unread                # print unread items as JSON
utility rss --mark-read <id>        # mark one item read
utility rss --mark-all-read         # mark all read
utility rss --digest --fetch        # fetch and build today's digest now
utility rss --digest --date 2026-01-15
utility rss --dry-run               # preview filtering only, no writes
```

The menu bar RSS submenu offers "Fetch" and "All Read", and the title shows the unread count.

## Digest pipeline

With `rss.daily.enabled`, the app registers the built-in `rss-daily` task on `rss.daily.cron`. One run:

1. Fetches all feeds, deduplicates by normalized URL, and only keeps items published within `rss.daily.maxAgeDays`
2. Reads article bodies in tiers: local fetch first, then proxy and offscreen render when content is thin or fetching fails
3. Calls gateway quality scoring (`/api/quality/score_batch`) to decide keep/filter:
   - Index pages returned as `kind=digest` are expanded into linked articles, fetched, and scored individually
   - Items with `score >= rss.daily.quality.threshold` are kept
   - Items with `category` `media`, `document`, or `other` are always filtered
   - Any text in `rss.daily.filterTypes` that the scorer matches (with a verbatim body quote) filters the item
   - Missing or failed scores follow `onError`: `keep` (default) lets them through, `filter` drops them
4. Generates summaries, title translations, and preview translations for kept items
5. Writes `<outputDir>/YYYY/<quarter>/YYYY-MM-DD.md`; with `rss.daily.markRead: true` included items are marked read

Re-running on the same day merges into the existing digest by normalized URL and never clears previous entries.

## Digest format

The top line is `# RSS 日报 — YYYY-MM-DD` (the localized title is used in the app). A digest has up to three sections:

````markdown
# RSS 日报 — 2026-01-15

## [Example Title(Translated Title)](https://example.com/post)

> Keep reason: the post provides a reproducible performance analysis.

```markdown
Body preview (truncated by rss.daily.previewChars)...
```

---

## 已过滤条目

### 内容过短

- [Spam Post](https://example.com/spam)

## 失败条目

- [Paywalled Post](https://example.com/paywall)
  > paywall
````

Failed items are grouped by reason (dead link, paywall, site rejection, network failure, too short, incomplete, etc.) and never abort the whole digest. If every feed fails, the command exits with code 1 and reports the failure in a notification. If only some feeds fail, the digest is still written, but the command also exits with code 1 and reports the failed feed count.

## Configuration

| Key | Default | Description |
| --- | --- | --- |
| `rss.daily.enabled` | `false` | Register the daily digest task |
| `rss.daily.cron` | `0 10 * * *` | 5-field cron; empty means manual only |
| `rss.daily.outputDir` | `''` | Digest output directory; empty uses `<notes dir>/RSS` |
| `rss.daily.markRead` | `true` | Mark included items read after the digest |
| `rss.daily.maxConcurrency` | `4` | Concurrent body fetches |
| `rss.daily.articleMaxChars` | `12000` | Per-article body budget |
| `rss.daily.previewChars` | `800` | Preview length |
| `rss.daily.filterBatch` | `40` | Pre-filter batch size |
| `rss.daily.summaryBatch` | `4` | Summary batch size |
| `rss.daily.maxAgeDays` | `7` | Only items from the last N days; `0` unlimited |
| `rss.daily.maxDigestLinks` | `10` | Maximum links expanded from an index page |
| `rss.daily.fetchTimeout` | `20` | Fetch timeout in seconds |
| `rss.daily.llmTimeout` | `120` | LLM timeout in seconds |
| `rss.daily.filterTypes` | `[]` | Custom filter type texts |
| `rss.daily.quality.profile` | `default` | Quality scoring profile |
| `rss.daily.quality.threshold` | `60` | Keep threshold (0–100) |
| `rss.daily.quality.maxChars` | `12000` | Body characters sent to the scorer |
| `rss.daily.quality.timeout` | `180` | Scoring timeout in seconds |
| `rss.daily.quality.batchSize` | `20` | Scoring batch size |
| `rss.daily.quality.maxItems` | `0` | Per-run scoring cap; `0` unlimited |
| `rss.daily.quality.onError` | `keep` | Missing/failed score policy: `keep` or `filter` |

## Custom filter types

`rss.daily.filterTypes` accepts arbitrary custom text, passed verbatim into the scoring prompt. An item is filtered only when the scorer returns that type with a verbatim quote from the body:

```yaml
rss:
  daily:
    filterTypes:
      - recruiting posts
      - product launch fluff
```

## Prompts

The digest uses the `rss` group prompts `rss_digest`, `rss_summary`, `rss_titles`, plus `quality_score` from the `quality` group. Edit them in Settings → Prompt Templates; see [Prompt templates](prompts.md).

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| No digest is generated | Ensure `rss.daily.enabled` is on and feeds are configured; check notifications or run `utility rss --digest --fetch` |
| Too many items are filtered | Read the grouped reasons in the digest; lower `rss.daily.quality.threshold` or adjust `filterTypes` |
| Fetching fails | Check the network and feed URLs; the CLI prints the concrete error; check `~/.cache/utility/rss_daily.log` |
| Items are not marked read | Ensure `rss.daily.markRead: true` and that `maxAgeDays` covers the publication date |
