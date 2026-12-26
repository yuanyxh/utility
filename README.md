# Utility

English | [简体中文](README.zh.md)

A macOS menu-bar tool with a built-in AI agent layer: clipboard history, translation, OCR capture, drag-and-drop staging, RSS digest, scheduled tasks, network monitor, terminal workspace, and a local AI capability layer backed by [agent-gateway](https://github.com/demo-user/agent-gateway).

The app is written in Swift + AppKit. All model calls, the MCP memory service, project graph indexing and HTTP proxying live in the Python `agent-gateway` package, which this app launches as subprocesses.

## Install

Requirements: macOS 14+, Swift 5.9+ (Xcode Command Line Tools). The AI layer additionally needs Python 3.12+ and tmux (`brew install tmux`) for the terminal workspace.

From source:

```bash
git clone https://github.com/demo-user/utility.git
cd utility
swift build -c release
.build/release/utility &
```

The Python layer comes from the sibling checkout `../agent-gateway/src/agent_gateway` in a plain `swift build`. A packaged app ships the gateway wheel and installs it into `~/.config/utility/mcp-venv` on first launch. To exercise the wheel path locally without packaging:

```bash
UTILITY_GATEWAY_USE_WHEEL=1 .build/debug/utility
```

Releases are built with `scripts/package-utility.sh` (see [Packaging](#packaging)).

## Quick start

| Hotkey | Action |
| --- | --- |
| `cmd+shift+c` | open clipboard history |
| `option+d` | translate the selected text |
| `option+s` | capture a screen region and translate it with OCR |
| `option+space` | show or hide the terminal workspace |
| drag to the bottom-left corner | stage a file, text selection, or URL |

The app runs as a regular app by default (Dock icon, main menu, terminal window as the main window). Setting `app.hideDockIcon: true` switches to a pure menu-bar app while the terminal window is closed.

> **Token-consuming defaults**: `mcp.summaryEnabled: true` runs the daily memory summary at `mcp.summaryHour` (default 17:00) and uses the configured model. Disable it in `~/.config/utility/config.yaml` if you do not want those calls. The model proxy and translation also call the model configured under `ai` / `modelProxy.providers`.

## Features

### Clipboard history

Text, files, images and HTML copied to the clipboard are recorded. `cmd+shift+c` opens the panel; `↑` / `↓` moves the selection, `Enter` pastes into the previous app and closes, `Esc` closes.

| Setting | Default | Purpose |
| --- | --- | --- |
| `clipboard.maxDays` | `3` | delete entries older than this many days |
| `clipboard.excludeApps` | `SecurityAgent`, `KeychainAccess` | apps never recorded from |
| `clipboard.hotkey` | `cmd+shift+c` | open the panel |
| `clipboard.pollInterval` | `0.3` | pasteboard poll interval in seconds |

### Translation and OCR capture

Translation requires `ai.apiKey`; OCR capture also requires Screen Recording permission.

| Action | Effect |
| --- | --- |
| `option+d` | translate the selection into the target language |
| `cmd+Enter` | translate the text typed in the panel |
| `Enter` / `Shift+Enter` / `Esc` | paste and close / newline / close |
| `option+s` | dim the screen, drag a rectangle, release to recognize and translate |

`translation.targetLang` accepts `auto`, which lets the model choose between `translation.firstLang` and `translation.secondLang`. Translation prompts are edited together with all other prompts under Settings → Prompts.

### Drag-and-drop staging

Drag a file, text selection or URL into the bottom-left staging window, then drag it out into any app. `stage.moveOnDragOut` controls whether dragging a file out may move the source file; the item is removed from the list after a successful drag-out.

### RSS and daily digest

| Command | Purpose |
| --- | --- |
| `utility rss --fetch` | pull new items from configured feeds |
| `utility rss --unread` | list unread items as JSON |
| `utility rss --mark-read <id>` | mark one item read |
| `utility rss --mark-all-read` | mark everything read |
| `utility rss --digest [--fetch]` | run the daily digest now |
| `utility rss --dry-run` | run filtering only and write nothing |
| `utility render --url <url>` | render a page through an offscreen WKWebView and print HTML |

The built-in daily digest runs as internal task `rss-daily` when `rss.daily.enabled: true`. One run fetches feeds, deduplicates by normalized URL, fetches and budget-degrades article bodies (local fetch → proxy → offscreen render), scores content through the gateway quality scorer, expands index pages (`kind=digest`) into linked articles, summarizes each kept item, and writes `<outputDir>/YYYY/<quarter>/YYYY-MM-DD.md`. The digest has three sections: kept articles (title, keep reason, Markdown-fenced body preview), filtered items grouped by reason, and failed items.

`rss.daily.filterTypes` contains custom filter texts passed to the scorer; an item is filtered when the scorer returns a matching entry in `types` backed by a verbatim body quote. Categories `media`, `document` and `other` are always filtered. Rows are deduplicated by URL only; already-archived links never reappear. Previews and titles already in the target language are left untranslated, and translations in the wrong language fall back to the original.

Key settings (full list in `default-config.yaml` and the settings window):

| Setting | Default | Purpose |
| --- | --- | --- |
| `rss.daily.enabled` | `false` | register the daily digest task |
| `rss.daily.cron` | `0 10 * * *` | 5-field cron; empty = manual only |
| `rss.daily.outputDir` | `""` | output root; empty = `<notes dir>/RSS` |
| `rss.daily.filterTypes` | `[]` | custom filter texts matched against scorer `types` |
| `rss.daily.quality.profile` | `default` | quality profile under `quality.profiles` in `agent-gateway.yaml` |
| `rss.daily.quality.threshold` | `60` | minimum score (0–100) to keep an item |
| `rss.daily.quality.onError` | `keep` | missing/failed score policy: `keep` or `filter` |

### Scheduled tasks

Tasks run from the menu bar or a 5-field cron trigger. `mode: manual` runs only on a menu click and clicking again kills the process; `mode: cron` also catches up after sleep.

```yaml
tasks:
  - name: daily report
    trigger: '0 10 * * *'
    exec: { type: sh, command: ~/scripts/daily-report.sh }
    enabled: true
    mode: cron
```

`exec.type` is one of `sh`, `js`, `shortcuts`, `py`, or a bare `shortcuts://` string.

### Network monitor

The menu bar shows upload/download throughput for physical interfaces (`0.00B` when offline). Hold `Cmd` and drag to reposition it.

### Terminal workspace

The workspace window combines a workspace list, a main terminal and a sub-terminal area. Sessions are managed by tmux through a private socket; they keep running after the app quits and reattach on the next open.

| Action | Effect |
| --- | --- |
| workspace list | switch, create, rename or remove workspaces |
| `+` in the sub-terminal panel | create a sub terminal |
| `×` on a row | close the session and end its process |
| `⌘←` / `⌘→` (+`⇧`) | jump to line start/end (and extend selection) |
| drag / scroll wheel | select text; the wheel still reaches TUIs that grab the mouse |
| notification click | open the session that emitted OSC 9 / 777 |

The status bar under the sub-terminals shows the current git branch. `terminal.alwaysOnTop: true` keeps the window above other apps' windows; hotkey and always-on-top changes require a restart.

### Menu bar

The status-bar menu provides Settings, Launch at Login, RSS (fetch / mark all read), MCP service status (running / restart / data path), Tasks, Clear Clipboard and Quit. The MCP and model proxy entries expose their own restart actions.

## The AI agent layer

The host starts the Python layer by module name from `agent-gateway` from a managed venv. See `agent-gateway` for the service internals; this repository owns the host-side wiring, prompt settings UI, and packaging.

```mermaid
flowchart TD
    App["Utility.app (Swift / AppKit)"] --> Proxy["Model proxy"]
    App --> MCP["MCP memory service"]
    App --> Graph["Project graph indexer"]
    Agent["Agent CLI"] --> Proxy
    Agent --> MCP
    MCP --> Memory["Hot / cold memory + memory graph"]
    MCP --> Project["graph.sqlite"]
```

### Model proxy

The token proxy forwards Anthropic and OpenAI protocol traffic with model routing, protocol conversion, usage recording and token governance.

```yaml
modelProxy:
  enabled: true
  providers:
    - name: example
      url: "https://api.example.com/anthropic"
      apiFormat: anthropic
      apiKey: "xxxx"
      models: [your-model]
```

Point the agent's base URL at `http://localhost:<port>/open/v1` (`/v1` is the protocol-native entry). `/raw/v1` is the transparent entry: it keeps provider routing but skips rule injection, tool-output deduplication, output trimming and response annotation.

Routing matches `body.model` against each provider's `models`; an exact match routes to that provider with the original model, then provider `aliases` are checked (the upstream model becomes the alias target), otherwise requests fall back to `providers[0]` with `models[0]`. `apiFormat` accepts `anthropic` or `openai`; requests are converted when the client format differs. An empty `apiKey` passes the client's key through.

| Setting | Default | Purpose |
| --- | --- | --- |
| `modelProxy.enabled` / `port` | `false` / `0` | start the proxy; `0` auto-picks a free port |
| `modelProxy.toolOutputDedup` | `true` | collapse byte-identical tool results into a short note |
| `modelProxy.outputFilter.enabled` | `true` | trim oversized shell output and minify JSON losslessly |
| `modelProxy.outputFilter.maxBytes` | `0` | only outputs above this size are trimmed (`0` = gateway default, lower than the former host default) |
| `modelProxy.responseAnnotationEnabled` | `true` | append a short line summarizing rewrites to final replies |
| `modelProxy.contextWarnTokens` | `0` | suggest a new session above this context size (`0` disables) |
| `modelProxy.classifierModel` | `""` | model for safety-classifier requests; required by Settings when the proxy is enabled (empty keeps the requested model) |
| `modelProxy.clientAccel` | `enabled: true` | allowlist of clients for the safety-classifier request profile |
| `modelProxy.clientText` | `replaceDefaults: false` | client-injected continuation/summary text and tags |
| `modelProxy.maxRestarts` / `restartDelayMs` | `3` / `2000` | restart policy |

Safety-classifier requests from allowlisted clients (non-streaming, no tools, ≤2 messages) skip every content rewrite (rule injection, tool-output dedup/compaction, note stripping, response annotation) and are rerouted to `modelProxy.classifierModel` so strict verdict output stays intact; the profile also raises `max_tokens` below 256 to 256 and normalizes a unique unambiguous `<severity>N</severity>` verdict on the response (unrepairable output passes through unchanged). Set `classifierModel` when enabling the proxy (Settings enforces it; the proxy refuses to start when it is empty).

### MCP memory service

The memory service exposes MCP tools over Streamable HTTP at `http://127.0.0.1:<port>`. Register it with an MCP client:

```bash
claude mcp add --transport http demo-mcp http://127.0.0.1:<port>
```

Memory is layered:

| Layer | Storage | Content | Lifecycle |
| --- | --- | --- | --- |
| hot | mem0 + local Qdrant | raw memory facts | managed by gateway archive/tier policy |
| cold | Qdrant collection `knowledge_base` | consolidated summaries | long-lived |
| notes | Markdown / text under the notes dir | sedimented documents | permanent |

Archived hot points are physically relocated to a sibling `<hot>_archive` Qdrant collection during the archive pass; `GET/POST /api/memories/archive` reports status and accepts `run`/`rollback`, and `memory_get` plus lifecycle operations read and move points across hot and archive.

The memory graph (`memory_graph.sqlite`) stores version chains, episode membership, mentions, fact edges, anchors and an associative network of weighted synapses; `recall` combines dense hot/cold search, a full-scan lexical memory arm and notes keyword fallback. Memory anchors promote durable entities and inject bounded fact profiles into `recall` and `anchor_get`.

Tools:

| Tool | Purpose |
| --- | --- |
| `remember` / `remember_batch` | write memories with fact, context, dimensions, importance and links |
| `recall` | layered retrieval with anchors, related items and candidates |
| `memory_get` / `memory_expand` | read one memory body; expand into associated records |
| `memory_graph` | follow version, episode, source, dispute, fact or synapse edges |
| `anchor_get` / `anchor_list` | read one anchor profile / list active anchors |
| `catch_up` | pull recent memories with pagination |
| `forget` / `set_memory_processed` | retire a memory / update processing bits |
| `project_lookup` / `project_impact` | code symbol lookup and multi-hop impact analysis |
| `websearch_engine` / `read_url` | multi-engine web search and page-to-Markdown reading |
| `tool_resource` | read companion resources of a skill |
| `service_*` (8 tools) | Agent Mesh service cards, messaging, inbox and start |

Each `.md` file (or directory containing `SKILL.md`) under `<notes dir>/MCP/Skills/` is also exposed as a tool. Directory skills may carry `references/`, `agents/` and `scripts/` read through `tool_resource`.

Notes directory layout (`mcp.knowledgeBasePath`, default `~/.config/utility/notes/`):

| Path | Meaning |
| --- | --- |
| `MCP/Skills/` | dynamic MCP tools |
| `Rules/` | norms extracted by the daily summary |
| `MCP/System_Prompts.md` | text injected into each turn's user message by the proxy |
| `Extracts/` | intermediate daily summary products |
| other `.md` | sedimented knowledge articles |

`examples/` ships a bilingual `System_Prompts.md` template under `en/` and `zh-Hans/`; copy it into the notes directory as a starting point.

Key settings (the full list and defaults are in `Sources/Resources/default-config.yaml` and the Settings window):

| Setting | Default | Purpose |
| --- | --- | --- |
| `mcp.enabled` / `port` | `true` / `0` | start the service; `0` auto-picks a free port |
| `mcp.knowledgeBasePath` / `qdrantPath` | `""` | notes dir and vector store; empty uses defaults |
| `mcp.embedderModel` / `embedderIdleUnloadSeconds` | `""` / `600` | embedding model; idle unload |
| `mcp.summaryEnabled` / `summaryHour` | `true` / `17` | daily summary schedule |
| `mcp.synonyms` | `{}` | user-defined search synonym expansion |
| `mcp.toolDefaults` | `{}` | empty = gateway built-in caps |
| `mcp.neuron.*` / `mcp.brain.*` | see template | associative network and memory brain switches |
| `search.runtime.timeoutSeconds` / `parallel` | `25` / `false` | web search cascade limits |

Restart the MCP service from the menu bar after changing `mcp.*`.

### Daily memory summary

`rss-daily` and the memory summary are separate internal tasks. The memory summary (`mcp.summaryEnabled`) runs at `mcp.summaryHour`, clusters recent memories, refines them into Markdown articles in the notes directory, extracts durable rules into `Rules/`, and commits the notes directory. Logs go to `~/.cache/utility/summarize.log`.

### Prompt system

Prompts are externalized to `agent-gateway`'s `prompts/<lang>/<feature>.md` files and exported to the host as `contracts/prompts.json` (28 prompts in 7 groups). Lookup order: `<config dir>/prompts/<feature>.md` (language-independent user override) → bundled `Gateway/prompts/<lang>/<feature>.md` (current language, falling back to `zh-Hans`) → L10n fallback for translation only. System prompts are not sent as `role=system`: the host and gateway fold system and content into a single user message (`---system_prompts` … `---system_prompts`, then `---content` … `---content`), keeping plain content when the system prompt is empty.

| Group | Features |
| --- | --- |
| `translation` | `translate`, `translate_auto` |
| `rss` | `rss_digest`, `rss_summary`, `rss_titles` |
| `memory_summary` | `aggregate`, `merge_cross_batch`, `extract_keywords`, `decide_merge`, `gen_new`, `gen_merge`, `extract_rules`, `prune_rules`, `quality_judge`, `quality_judge_user` |
| `memory_brain` | `entity_extract`, `fact_classify`, `entity_merge`, `contradiction`, `consolidate`, `neuron_link`, `replay_sequence`, `anchor_validate` |
| `memory_anchor` | `anchor_summary` |
| `quality` | `quality_score` |
| `other` | `usage_resolver`, `summarize_text`, `summarize_default_instruction` |

Settings → Prompts lists every prompt grouped by feature, prefilled with the current language's built-in body. A valid override shows a Customized badge, and Restore Default (shown as a bordered button when an override exists or the draft differs from the built-in body) moves the override to Trash. Saving validates placeholders and declared JSON output keys and writes `<config dir>/prompts/<feature>.md`. Swift-side prompts take effect on the next call; gateway-processed prompts take effect right after save through `POST /api/prompts/reload`, which clears the gateway process cache.

Legacy `translation.prompt` and `prompts.templates` keys are removed; the app reads prompt overrides only from `<config dir>/prompts/<feature>.md`.

### Project graph and agent mode

`utility -a "<command>" [--dir <dir>]` launches an Agent CLI with the project graph maintained by the gateway at `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/graph.sqlite` (local tenant root defaults to `~/.config/utility/`). The host starts the graph indexer, sends a `sync` reconciliation, mirrors file events through FSEvents, and exports `MCP_PORT` / `MINO_BRAIN_MCP_PORT` to the agent subprocess so `project_lookup` and `project_impact` can query it.

```bash
utility -a "claude -p 'analyze this module'"
utility --dir ~/myapp -a claude
utility graph --sync [--root <dir>]
```

`utility graph --sync` reconciles the graph without launching an agent. The graph schema, language parsers and refresh protocol live in `agent-gateway`.

### Workspace mesh

When the MCP service and a reachable gateway are available, each workspace registers a service card (`kind=workspace`) and refreshes its heartbeat every 30 seconds. Card status is `ready` only while the main tmux pane's foreground process matches the start command's first token; an empty shell is `offline`.

| Command | Purpose |
| --- | --- |
| `utility workspace enable --workspace <id> [--start-command <cmd>]` | register a workspace and watch its inbox |
| `utility workspace disable --workspace <id>` | stop registering and watching |
| `utility workspace status [--json]` / `list [--json]` | inspect cards |
| `utility workspace send --to <id> --kind notify --text <text>` | send a message |
| `utility workspace inbox --service <id> [--limit N]` | read delivered messages |

The start command resolves in order: workspace `protocol.startCommand` → `workspace.agentCli` → none. Only workspaces with a resolved command are startable. Messages of kind `task` / `reply` are typed into the target agent session as a single-line prompt; `notify` stays a system notification. The full protocol is documented in `.claude/docs/architecture/agent-mesh.md`.

## Migrating to another Mac

On the old Mac: Settings (`⌘,`) → Data & Migration → Export User Data…, choose categories and save the ZIP. API keys are stripped unless you enable "Include API keys". When memory is selected, `data/snapshots/memory/` carries the Qdrant hot, archive and cold snapshot (`agent-gateway/memory-snapshot/v1`), validated before the ZIP is written.

On the new Mac: the first launch opens the setup wizard. Choose the ZIP, keep each external directory at its original path or choose a new one (including `mcp.qdrantPath`), choose skip/overwrite for existing files, then check and install missing dependencies (Homebrew, Python 3.12+, tmux, gateway wheel, embedding and reranker models). Import validates the snapshot schema, embedder dimensions and point counts, then restores through the gateway `memorySnapshot` CLI or `/api/memory/snapshot/restore`; when the gateway is not installed yet, restore is retried after installation and failures block finishing the wizard.

Import backs up the current config to `~/.config/utility.backup-<timestamp>/`. Roll back with:

```bash
ditto ~/.config/utility.backup-<timestamp>/ ~/.config/utility/
```

## Paths

| Path | Default | Content | Setting |
| --- | --- | --- | --- |
| Config dir | `~/.config/utility/` | config and data root | — |
| User config | `~/.config/utility/config.yaml` | host configuration | — |
| Gateway config | `~/.config/utility/agent-gateway.yaml` | generated native config for the gateway | — |
| Python venv | `~/.config/utility/mcp-venv/` | installed gateway wheel and deps | — |
| Notes dir | `~/.config/utility/notes/` | sedimented articles, Skills, Rules | `mcp.knowledgeBasePath` |
| Vector store | `~/.config/utility/data/qdrant/` | hot / cold vectors | `mcp.qdrantPath` |
| App data | `~/.config/utility/data.sqlite` | clipboard, RSS, tasks | — |
| Memory graph | `~/.config/utility/memory_graph.sqlite` | graph, facts, anchors, synapses | — |
| Token usage | `~/.config/utility/token_usage.sqlite` | proxy accounting | — |
| Tool output | `~/.config/utility/tool_output.sqlite` | full tool-output log | — |
| Workspaces | `~/.config/utility/workspaces.json` | layout and workspace list | — |
| Model cache | `~/.cache/utility/fastembed/`, `~/.cache/utility/models/` | embedder and reranker | `mcp.fastembedCacheDir` |
| Logs | `~/.cache/utility/` | per-process logs | — |
| Project graph | `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/graph.sqlite` | symbol and call graph | — |

```bash
tail -f ~/.cache/utility/debug.log                               # host trace
tail -f ~/.cache/utility/token_proxy-token-proxy-local.log       # model proxy
tail -f ~/.cache/utility/server-gateway-edge-local.log           # gateway edge
tail -f ~/.cache/utility/server-memory-worker-local.log          # memory worker
tail -f ~/.cache/utility/server-scheduler-worker-local.log       # scheduler worker
tail -f ~/.cache/utility/summarize.log                           # daily summary
```

Multi-tenant logs are named by `GATEWAY_LOG_ROLE` and tenant suffix; the local tenant uses `local`.

## Configuration

`~/.config/utility/config.yaml` is written from `Sources/Resources/default-config.yaml` on first launch. `utility config --migrate [--dry-run]` merges newly added keys into an existing file, fixes scientific-notation scalars and keeps a `.bak` copy.

The Settings window (`⌘,`) exposes every key in `default-config.yaml` with a sidebar of 14 categories (Prompts edits prompt override files rather than `config.yaml`), grouped forms, list/map editors, inline help and validation before saving. **Settings → Open Config** edits the file in place; `⌘↩` validates and saves. Saving writes `config.yaml.bak` and regenerates `agent-gateway.yaml`. Changes to `mcp.*` or `modelProxy.*` need the matching service restarted from the menu bar.

| Section | Purpose |
| --- | --- |
| `app`, `notifications`, `general` | app behavior, launch, language, logging, system proxy |
| `ai` | OpenAI-compatible endpoint, key, model, timeout |
| `modelProxy` | proxy enable/port, providers, tool-output dedup, output filter, client tables |
| `mcp` | memory service, paths, retention, neuron network, summary, synonyms, tool defaults |
| `search` | web search runtime limits (`timeoutSeconds`, `parallel`, `concurrency`) |
| `graph` | project graph enable flag and language filter |
| `clipboard`, `translation`, `stage`, `terminal`, `workspace` | feature settings |
| `tasks`, `rss` | scheduled tasks, RSS feeds and daily digest |

```yaml
ai:
  baseURL: "https://api.example.com"
  apiKey: "sk-your-key"
  model: "your-model"
```

Project-level declarative configuration lives in `<project>/.agent-gateway/config.json`; per-tenant gateway graph state defaults to `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/` (relative-only `graph.stateDir`/`GATEWAY_PROJECT_DIR`, named tenants need matching `ownership.tenant`, old in-project `graph.sqlite` is not migrated): only v2 (`version: 2` + `graph.*`) is accepted, with `includes`/`excludes`/`languages` plus `project`, `ownership` and `memory` (`scope`/`retrievalMode`); v1 top-level keys are rejected; include/exclude use gitignore-style globs (`!` negation, trailing `/`, character classes), non-string language entries are ignored, and the workspace summary redacts emails/secret-like values. projects must be registered in the gateway tenant `projects.json` (the app mirrors local workspaces there on startup and workspace add/remove while preserving manual entries), and path escapes return `project_path_denied`. Providers may define `aliases` (alias → real model) to route requests when two upstreams share a model name; an alias match rewrites the upstream model to the target and is recorded as `route_reason=alias_match` with `requested_model` stored separately from the response model. The utility desktop app is the local single-tenant host: it injects only `GATEWAY_TENANT_ID=local`/root/user, never `GATEWAY_TENANTS`; multi-tenant JWT/members/supervisor deployment is standalone agent-gateway only.

## Packaging

```bash
SIGNING_IDENTITY=<cert name or SHA1> ./scripts/package-utility.sh
```

The script builds a clean release, syncs the gateway wheel, prompts and contracts, signs the binary, assembles `Utility.app` (including the resource bundle), signs and verifies the bundle, and produces `Utility-<version>.dmg`. `VERSION` is the single version source and is bumped each run. Gateway source comes from `GATEWAY_REPO` when set; otherwise the sibling `../agent-gateway` is used (auto-pulled when clean), or a managed shallow checkout is downloaded and updated at `~/.cache/utility/packaging/agent-gateway` (override with `GATEWAY_REMOTE`, `GATEWAY_REF`, `GATEWAY_CACHE`).

`SIGNING_IDENTITY` accepts a certificate name or SHA1 from `security find-identity -v -p codesigning`. A self-signed certificate works for local use; distribution needs a `Developer ID Application` certificate and notarization:

```bash
xcrun notarytool store-credentials "utility-notary" \
  --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"
xcrun notarytool submit Utility-<version>.dmg --keychain-profile utility-notary --wait
xcrun stapler staple Utility-<version>.dmg
```

## Development and verification

Architecture notes, module invariants and test commands live in `.claude/docs/architecture/` and `AGENTS.md`. The main gates are:

```bash
swift build
bash scripts/run-tests.sh
python3 scripts/gen-l10n.py --check
python3 scripts/check-l10n-contract.py
python3 scripts/check-dynamic-access.py
python3 scripts/check-contracts.py
python3 scripts/gen-contracts.py --check
python3 scripts/check-doc-contracts.py
python3 scripts/check-gateway-entries.py --entries ../agent-gateway/contracts/entries.json
bash scripts/e2e-isolated.sh
bash scripts/e2e-settings.sh
```

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| MCP service crashes or won't start | missing or broken Python venv | recreate `~/.config/utility/mcp-venv` or rerun the setup wizard; check `~/.cache/utility/server-<role>-<tenant>.log` |
| Proxy unreachable (`ECONNREFUSED`) | proxy disabled or wrong base URL | set `modelProxy.enabled: true`; confirm the client base URL uses the proxy port |
| OCR selects but returns nothing | Screen Recording permission missing | System Settings → Privacy & Security → Screen Recording → enable Utility, restart |
| Hotkeys do nothing | Accessibility permission missing or combo taken | grant Accessibility or rebind the hotkey |
| Memory service alive but requests time out | stale process holding the port | restart from the menu bar; check `lsof -nP -iTCP -sTCP:LISTEN` |
| Terminal window does nothing | tmux not installed | `brew install tmux`, then reopen the window |

## Tech stack

| Layer | Choice |
| --- | --- |
| Language | Swift 5.9+ (host), Python 3.12+ (`agent-gateway`) |
| UI | AppKit menu bar, `NSPanel`, SwiftUI settings |
| Storage | GRDB (SQLite), Qdrant (local vector store) |
| Config | Yams (YAML) |
| Hotkeys | Carbon `EventHotKey` |
| OCR | Vision (`VNRecognizeTextRequest`) |
| Terminal | SwiftTerm + tmux |
| Project graph | gateway tree-sitter indexer |
| CLI | swift-argument-parser |

## License

MIT — see [LICENSE](LICENSE).
