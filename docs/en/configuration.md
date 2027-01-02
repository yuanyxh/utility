# Configuration reference

This page lists every Utility configuration key, its default, and common examples. Every key can be changed visually in Settings (`⌘,`) or by editing `~/.config/utility/config.yaml` directly.

## Config files and loading

- User config: `~/.config/utility/config.yaml`, generated from the built-in template on first launch
- Gateway config: `~/.config/utility/agent-gateway.yaml`, generated and written by the host from the relevant options; you normally never edit it manually
- Defaults live in `Sources/Resources/default-config.yaml`; user config only overrides them
- Saving in Settings rewrites the whole `config.yaml` and keeps `config.yaml.bak`; YAML comments are lost, unknown top-level keys are preserved
- After an upgrade, merge newly added keys and normalize scientific-notation scalars:

```bash
"$(swift build --show-bin-path)/utility" config --migrate --dry-run
"$(swift build --show-bin-path)/utility" config --migrate
```

## Settings window

The Settings sidebar has 15 categories covering every configuration key:

| Category | Config sections | Notes |
| --- | --- | --- |
| Application | `app` | App shape, launch behavior, notifications |
| General | `general`, `ai`, `notifications` | Language, system proxy, logs, model endpoint |
| Clipboard | `clipboard` | Retention, hotkey, polling, excluded apps |
| Translation | `translation` | Translation and OCR hotkeys, language direction |
| Stage | `stage` | Drag-out behavior |
| Terminal | `terminal` | Terminal window, sessions, appearance |
| Project Graph | `graph` | Indexing switch and languages |
| Web Search | `search` | Search timeout and concurrency |
| Model Proxy | `modelProxy` | Proxy, upstreams, routing, content governance |
| Safety Classifier | `modelProxy.classifierModel`, `modelProxy.classifierAdapters`, separate files | Classifier model, adapters, and YAML rules under `~/.config/utility/classifier/` |
| MCP Service | `mcp` | Memory, retrieval, neural network, summaries, paths |
| RSS | `rss` | Feeds, daily digest, quality scoring |
| Scheduled Tasks | `tasks` | Task list |
| Prompt Templates | Separate files | Edits `~/.config/utility/prompts/<feature>.md` |
| Data & Migration | — | Export user data |

The sidebar keeps 15 categories; long pages such as Model Proxy, Safety Classifier, MCP Service, RSS, and Prompt Templates keep primary options on the category page and move the rest into subpages under More Settings, with a back button at the top of each subpage.

Before saving, Settings validates ranges, ports, hotkey syntax, unique task names, providers, and quality settings; invalid values block the save.

Two pages write outside `config.yaml`: Prompt Templates writes override files, and the Rules subpage of Safety Classifier writes independent rule files and validates them against the gateway before saving.

## Application and general

| Key | Default | Description |
| --- | --- | --- |
| `app.hideDockIcon` | `false` | When `true`, the app switches to menu-bar-only once the terminal window closes; the Dock icon stays while the window is open |
| `app.showTerminalOnLaunch` | `true` | Open the terminal workspace after launch |
| `notifications.enabled` | `true` | Enable system notifications |
| `general.language` | `''` | UI and prompt language, `zh` or `en`; empty follows the system |
| `general.proxyEnabled` | `false` | Use macOS system network proxy settings |
| `general.logMaxSize` | `10485760` | Log rotation threshold in bytes |
| `general.logBackupCount` | `3` | Rotated backups kept per log file |

## AI model endpoint

`ai` configures the model name used by translation and the gateway's built-in AI features; requests are routed by model name through the local model proxy. Enable `modelProxy` and include the model in a provider's `models` or `aliases` before use.

| Key | Default | Description |
| --- | --- | --- |
| `ai.model` | `''` | Model name routed by the model proxy; must match a provider's `models` or `aliases` |
| `ai.llmTimeout` | `120` | Per-call LLM timeout in seconds; `0` or negative uses the built-in default |

Example:

```yaml
ai:
  model: 'your-model'
  llmTimeout: 120
```

## Model proxy

`modelProxy` configures the local reverse proxy. The provider list must not be empty, and `classifierModel` is required when the proxy is enabled.

| Key | Default | Description |
| --- | --- | --- |
| `modelProxy.enabled` | `false` | Start the model proxy |
| `modelProxy.port` | `0` | Listen port; `0` picks a free port, see `~/.config/utility/runtime/proxy.json` |
| `modelProxy.classifierModel` | `''` | Model for safety-classifier requests; required when enabled, otherwise the proxy refuses to start |
| `modelProxy.classifierAdapters` | Built-in Claude Code adapter | Safety-classifier adapter list; see below |
| `modelProxy.maxRestarts` | `3` | Maximum restarts after process crashes |
| `modelProxy.restartDelayMs` | `2000` | Delay before restart in milliseconds |
| `modelProxy.toolOutputDedup` | `true` | Collapse byte-identical repeated tool results into a short notice |
| `modelProxy.responseAnnotationEnabled` | `true` | Append one rewrite-summary line to final text replies |
| `modelProxy.strictRouting` | `false` | Strict routing: return a 400 error when the routed model matches no provider `aliases` or `models`, instead of falling back to `providers[0]` |
| `modelProxy.contextWarnTokens` | `0` | Suggest a new session when context tokens exceed this value; `0` disables |
| `modelProxy.outputFilter.enabled` | `true` | Trim long shell tool output and compress JSON |
| `modelProxy.outputFilter.maxBytes` | `0` | Trim only outputs larger than this; `0` uses the gateway default |
| `modelProxy.outputFilter.formatCompress` | `true` | Losslessly compress JSON output |
| `modelProxy.outputFilter.foldRepeatedLines` | `false` | Fold consecutive repeated lines (changes line count; off by default) |
| `modelProxy.outputFilter.bypassTools` | `[]` | Tool names excluded from output trimming |
| `modelProxy.outputFilter.shellTools` | `[]` | Additional shell-like tool names |
| `modelProxy.outputFilter.rules` | `[]` | Per-command trimming rules |
| `modelProxy.pricing.currencySymbol` | `¥` | Currency symbol shown with costs; must be one character |
| `modelProxy.pricing.models` | `[]` | Pricing formulas per upstream provider and actual model with `provider`, `model`, and `formula` fields; see [Model pricing](guides/model-pricing.md) |

Each entry in `modelProxy.providers` has these fields:

| Field | Description |
| --- | --- |
| `name` | Provider name |
| `url` | Upstream base URL |
| `apiFormat` | `anthropic`, `openai` or `responses` (OpenAI Responses API) |
| `apiKey` | Key substituted when forwarding; empty passes through the client key |
| `models` | Models supported by this provider |
| `aliases` | Optional alias → real model map; the real model must be in `models`; aliases take precedence over model names |

```yaml
modelProxy:
  enabled: true
  classifierModel: 'your-classifier-model'
  providers:
    - name: example
      url: 'https://api.example.com/anthropic'
      apiFormat: anthropic
      apiKey: 'sk-provider-key'
      models:
        - your-model
      aliases:
        example/your-model: your-model
```

`modelProxy.classifierAdapters` declares safety-classifier adapters; all adapters share the generic rules under `~/.config/utility/classifier/`. The bundled template includes a built-in Claude Code adapter that can be enabled or disabled in Settings, and custom adapters can be added. Fields:

| Field | Description |
| --- | --- |
| `id` | Unique identifier (lowercase letters, digits, `.`, `_`, `-`, at most 64 characters) |
| `name` | Display name |
| `builtin` | Built-in entry (cannot be deleted, can be disabled) |
| `enabled` | Whether the adapter is active |
| `apiFormat` | `anthropic` or `openai`; controls local response and rewritten request format |
| `clients` | Client matchers with `name`, `userAgentContains`, `headerPresent`; any UA substring and all headers must match |
| `request` | Request shape and adjustments: `bypassRewrites`, `rewritePrompt`, `localOnly`, `disableThinking`, `minMaxTokens`, `temperature`, `maxMessages`, `allowStream`, `allowTools` |

The `request` settings refine escalation behavior:

| Setting | Behavior |
| --- | --- |
| `rewritePrompt` | `false` sends the client's original request without the compact rewrite |
| `temperature` | Classifier sampling temperature (0 to 1, default `0`) |
| `localOnly` | `true` lets the local rule engine handle every matched request; unmatched, escalate/ask, missing-action, or engine-error cases return a block verdict with the default block category without calling an upstream model (default `false`) |
| `extract` | Action extraction: `messageRole`, `textBlockType`, `transcriptStartTag`, `transcriptEndTag`, `skipKeys` |
| `response` | Verdict parsing: `severityTag`, `categoryTag`, `thinkingTag`, `threshold`, `maxSeverity`, `categoryPattern`, `passStopReasons`, `refusalStopReason`, `defaultBlockCategory` |
| `rewriteInstruction` | Optional; overrides the escalation instruction, empty falls back to shared `rewrite.yaml` |

`modelProxy.clientText` registers client-injected continuation prompts, summary prefixes, and tags so they can be stripped from user input:

| Key | Default | Description |
| --- | --- | --- |
| `modelProxy.clientText.replaceDefaults` | `false` | When `true`, use only the lists below |
| `modelProxy.clientText.continuationPrefixes` | `[]` | Continuation prompt prefixes |
| `modelProxy.clientText.summaryPrefixes` | `[]` | Summary prefixes |
| `modelProxy.clientText.injectedTags` | `[]` | Client-injected tags |

See the [Model proxy guide](guides/model-proxy.md) for full usage and routing rules.

## MCP service

| Key | Default | Description |
| --- | --- | --- |
| `mcp.enabled` | `true` | Start the MCP memory service and workspace Mesh |
| `mcp.port` | `0` | Service port; `0` picks a free port, see `~/.config/utility/runtime/gateway-edge.json` |
| `mcp.qdrantPath` | `''` | Local Qdrant data directory; empty uses `~/.config/utility/data/qdrant/` |
| `mcp.knowledgeBasePath` | `''` | Notes directory; empty uses `~/.config/utility/notes/` |
| `mcp.noteExcludeDirs` | `[]` | Directory names or path fragments skipped during note scanning |
| `mcp.noteExtensions` | `[]` | Note extensions; empty uses the built-in generic set |
| `mcp.fastembedCacheDir` | `''` | Embedding model cache; empty uses `~/.cache/utility/fastembed/` |
| `mcp.embedderModel` | `''` | Embedding model name; empty uses the gateway default; changing it requires rebuilding vector data |
| `mcp.embedderIdleUnloadSeconds` | `600` | Unload the embedding model after this many idle seconds; `0` keeps it resident |
| `mcp.memoryProtectImportance` | `0` | Memories at or above this importance are never archived or superseded; `0` disables |
| `mcp.memoryMaxContentChars` | `0` | Soft character limit per memory; `0` unlimited |
| `mcp.memoryMaxSummaries` | `0` | Cap on active summaries before folding; `0` never folds |
| `mcp.memoryMaxSummariesPerEpisode` | `0` | Cap on summaries per episode; `0` never folds |
| `mcp.backupRetentionDays` | `5` | Days to keep program-created database backups before moving them to trash daily; `0` moves all on the next cleanup |
| `mcp.rankSignalRecency` | `0` | Recency ranking weight (0–1); `0` off |
| `mcp.rankSignalAccess` | `0` | Access-frequency ranking weight (0–1) |
| `mcp.rankSignalQuality` | `0` | Quality ranking weight (0–1) |
| `mcp.summaryEnabled` | `true` | Register the daily memory summary task |
| `mcp.summaryHour` | `17` | Hour of day for the daily summary (0–23) |
| `mcp.excludeTags` | `['consolidated']` | Tags excluded from sedimentation into the notes base |
| `mcp.synonyms` | `{}` | Query synonym expansion; matching keys append whitespace-separated terms |
| `mcp.toolDefaults` | `{}` | Incremental tool argument defaults, e.g. `recall: {limit: 6}` |
| `mcp.maxRestarts` | `3` | Maximum service process restarts |
| `mcp.restartDelayMs` | `2000` | Restart delay in milliseconds |

`mcp.neuron` controls the associative memory network:

| Key | Default | Description |
| --- | --- | --- |
| `mcp.neuron.enabled` | `true` | Enable associative recall and all network writes |
| `mcp.neuron.build` | `true` | Daily edge-building pass |
| `mcp.neuron.maintenance` | `true` | Maintenance pass |
| `mcp.neuron.maxDepth` | `3` | Spread depth |
| `mcp.neuron.beam` | `5` | Candidates kept per spread layer |
| `mcp.neuron.activationFloor` | See template | Activation floor; lower activations do not spread further |
| `mcp.neuron.archiveDays` | `180` | Days kept before archiving |
| `mcp.neuron.trashDays` | `30` | Days kept before trash |
| `mcp.neuron.llmPairs` | `100` | LLM review pairs for edge building |
| `mcp.neuron.reviewConcurrency` | `1` | Review concurrency |
| `mcp.neuron.orphanSweep` | `200` | Daily orphan sweep limit; `0` disables |
| `mcp.neuron.orphanLlmPairs` | `40` | LLM review pairs for orphan sweep |

`mcp.brain` holds gateway-native switches written to `agent-gateway.yaml`:

| Key | Default | Description |
| --- | --- | --- |
| `mcp.brain.pairMode` | `v3` | Memory pairing algorithm |
| `mcp.brain.sparseFloor` | `0.0` | Sparse-code similarity floor; `0` off |
| `mcp.brain.attractor` | `true` | Cluster related memories into topic clusters |
| `mcp.brain.forgetting` | `true` | Decay unused associations over time |
| `mcp.brain.buffer` | `true` | Buffer new memories before adding them to the graph |
| `mcp.brain.replay` | `true` | Periodically replay frequent associations |
| `mcp.brain.semantic` | `true` | Use vector semantic similarity for links |

Restart the MCP service from the menu bar after changing `mcp.*`. `mcp.enabled` gates the whole memory and Mesh chain.

## Web search and project graph

| Key | Default | Description |
| --- | --- | --- |
| `search.runtime.timeoutSeconds` | `25` | Total time limit for one search cascade, in seconds |
| `search.engines.adFilters` | 4 default ad-domain regexes | General URL filter regex array applied to all search engines |
| `read.minChars` | `200` | Minimum converted article characters; shorter bodies are discarded |
| `search.runtime.parallel` | `false` | Run search engines concurrently |
| `search.runtime.concurrency` | `4` | Maximum concurrent engines when parallel (1–8) |
| `graph.enabled` | `true` | Build the project graph in agent mode and workspaces |
| `graph.languages` | `[]` | Languages to index; empty uses all built-in parsers (swift, python, typescript, javascript, vue, java, kotlin, objc) |

## Clipboard, translation, and Stage

| Key | Default | Description |
| --- | --- | --- |
| `clipboard.maxDays` | `3` | Clipboard history retention in days |
| `clipboard.excludeApps` | `['SecurityAgent', 'KeychainAccess']` | Source apps never recorded |
| `clipboard.hotkey` | `cmd+shift+c` | Clipboard panel hotkey; restart required |
| `clipboard.pollInterval` | `0.3` | Pasteboard poll interval in seconds |
| `translation.hotkey` | `option+d` | Translate selected text hotkey; restart required |
| `translation.hotkeyOCR` | `option+s` | OCR capture hotkey; restart required |
| `translation.sourceLang` | `auto` | Source language; `auto` detects |
| `translation.targetLang` | `auto` | Target language; `auto` chooses between first and second |
| `translation.firstLang` | `zh` | First language for auto mode; cannot be `auto` |
| `translation.secondLang` | `en` | Second language for auto mode; cannot be `auto` |
| `stage.moveOnDragOut` | `true` | Allow moving source files when dragging out to Finder; `false` copies only |

## Scheduled tasks

`tasks` is an array of task objects:

| Field | Description |
| --- | --- |
| `name` | Unique task name |
| `trigger` | 5-field cron expression, e.g. `0 10 * * *` |
| `exec` | Execution content: a string to infer, or `{type, command}` |
| `enabled` | Whether enabled, default `true` |
| `mode` | `cron` (default) or `manual` (menu-triggered only) |

`exec.type` supports `sh` (`/bin/bash -c`), `js` (`osascript -l JavaScript`), `py` (`python3 -c`), and `shortcuts` (`shortcuts run <name>`).

String inference rules:

| Condition | Inferred `exec.type` |
| --- | --- |
| Ends in `.sh` or contains newlines | `sh` |
| Contains `Application(` or ends in `.js` | `js` |
| Contains `def ` or `import `, or ends in `.py` | `py` |
| Any other single line | `shortcuts` (shortcut name) |

```yaml
tasks:
  - name: daily-report
    trigger: '0 18 * * *'
    exec:
      type: sh
      command: /Users/example/scripts/daily-report.sh
    enabled: true
    mode: cron
  - name: open-shortcut
    trigger: '0 9 * * 1-5'
    exec: My Shortcut Name
    enabled: true
    mode: manual
```

See the [Scheduled tasks guide](guides/scheduled-tasks.md).

## Terminal and workspace

| Key | Default | Description |
| --- | --- | --- |
| `terminal.enabled` | `true` | Enable the terminal workspace |
| `terminal.hotkey` | `option+space` | Show/hide terminal window; restart required |
| `terminal.shell` | `''` | Shell executable; empty uses `$SHELL` |
| `terminal.workingDirectory` | `''` | Initial working directory; empty uses home |
| `terminal.fontSize` | `12` | Terminal font size |
| `terminal.maxSessions` | `20` | Maximum sessions |
| `terminal.restoreSessions` | `true` | Restore sessions after restart |
| `terminal.alwaysOnTop` | `false` | Keep the terminal window on top; restart required |
| `workspace.agentCli` | `''` | Agent command run when `service_start` launches a workspace, e.g. `/opt/homebrew/bin/claude --continue`; a workspace's own `protocol.startCommand` wins |

## RSS

| Key | Default | Description |
| --- | --- | --- |
| `rss.feeds` | `[]` | Feed list; each item has `name`, `url`, `tags` |
| `rss.daily.enabled` | `false` | Register the daily digest task |
| `rss.daily.cron` | `0 10 * * *` | 5-field cron; empty means manual only |
| `rss.daily.outputDir` | `''` | Digest output root; empty uses `<notes dir>/RSS` |
| `rss.daily.markRead` | `true` | Mark included items as read after the digest |
| `rss.daily.maxConcurrency` | `4` | Body fetch concurrency |
| `rss.daily.articleMaxChars` | `12000` | Per-article body budget in characters |
| `rss.daily.previewChars` | `800` | Preview truncation length in the digest |
| `rss.daily.filterBatch` | `40` | Pre-filter batch size |
| `rss.daily.summaryBatch` | `4` | Summary batch size |
| `rss.daily.maxAgeDays` | `7` | Only process items published in the last N days; `0` unlimited |
| `rss.daily.maxDigestLinks` | `10` | Maximum links expanded from an index page |
| `rss.daily.fetchTimeout` | `20` | Fetch timeout in seconds |
| `rss.daily.llmTimeout` | `120` | LLM timeout for the digest in seconds |
| `rss.daily.filterTypes` | `[]` | Custom filter type texts; matches are dropped |
| `rss.daily.quality.profile` | `default` | Quality scoring profile |
| `rss.daily.quality.threshold` | `60` | Minimum score (0–100) to keep an item |
| `rss.daily.quality.maxChars` | `12000` | Body characters sent to the scorer |
| `rss.daily.quality.timeout` | `180` | Scoring timeout in seconds |
| `rss.daily.quality.batchSize` | `20` | Scoring batch size |
| `rss.daily.quality.maxItems` | `0` | Per-run scoring cap; `0` unlimited |
| `rss.daily.quality.onError` | `keep` | Missing/failed score policy: `keep` or `filter` |

```yaml
rss:
  feeds:
    - name: Example Feed
      url: 'https://example.com/feed.xml'
      tags:
        - tech
  daily:
    enabled: true
    cron: '0 10 * * *'
    quality:
      threshold: 60
      onError: keep
```

See the [RSS digest guide](guides/rss.md).
