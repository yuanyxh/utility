# AI memory and MCP

Utility ships a local MCP service that gives agent clients memory write and retrieval, memory anchors, the memory graph, web search and reading, project symbol graphs, and workspace collaboration tools. The server code lives in the `agent-gateway` repository; common data stays on this machine.

## Start and connect

`mcp.enabled: true` by default. After launch the app starts services in order `memory-worker → scheduler-worker → gateway-edge`, shown in menu bar → MCP Service. An available port is picked starting at `9001`; the actual port is written to the runtime file:

```bash
cat ~/.config/utility/runtime/gateway-edge.json
curl http://127.0.0.1:9001/health
```

Point an MCP client at the service (Streamable HTTP, path `/mcp`):

```bash
claude mcp add --transport http utility-memory http://127.0.0.1:9001/mcp
```

Replace `9001` with `port` from the runtime file if different. After changing `mcp.*`, restart via menu bar → MCP Service → Restart Service.

## Memory layers

| Layer | Storage | Content |
| --- | --- | --- |
| Hot | mem0 + local Qdrant | Raw memory items: retrievable, supersedable, archivable |
| Cold | Qdrant consolidated collection | Consolidated summaries |
| Notes | Markdown and text files in the notes directory | Distilled articles, rules, and skills |

- Superseding a memory writes the new one first and then soft-marks the old one as `superseded`; history is not deleted
- The archive pass physically moves archived hot-layer points into `<hot>_archive` in the same store
- The memory graph lives in `~/.config/utility/memory_graph.sqlite`, holding version chains, episode groups, fact edges, anchors, and the associative neural network
- Memory anchors promote entities with long-term evidence (including cross-language normalized self anchors) and inject a bounded factual profile in `recall` and `anchor_get`

## Tools

| Tool | Purpose |
| --- | --- |
| `remember` / `remember_batch` | Write one or many memories |
| `recall` | Layered retrieval of memories, anchors, and related items |
| `memory_get` / `memory_expand` | Read one memory in full; expand along the neural network |
| `memory_graph` | Query version, episode, source, contradiction, fact, or synapse edges |
| `anchor_get` / `anchor_list` | Read one anchor profile / list active anchors |
| `catch_up` | Page through recent memories and progress |
| `forget` / `set_memory_processed` | Retire memories / update processed bits |
| `project_lookup` / `project_impact` | Find project symbols and multi-hop impact |
| `websearch_engine` / `read_url` | Multi-engine web search / page to Markdown |
| `tool_resource` | Read a skill's attached references or scripts |
| `service_list`, `service_send`, `service_inbox`, `service_start`, `service_heartbeat`, `service_probe`, `service_register`, `service_deregister` | Workspace Mesh cards and messages |

### Examples

`remember` writes a memory with context:

```json
{
  "content": "The project uses SwiftPM and releases with package-utility.sh",
  "context": "Confirmed while checking the build script",
  "importance": 7,
  "tags": ["build", "release"]
}
```

`recall` searches by keywords or a semantic description (`keywords` is the primary query, `query` optional):

```json
{
  "keywords": ["release", "packaging"],
  "query": "which script builds a release",
  "limit": 6
}
```

`recall` separates confirmed results, candidates, and anchor information, and reports when nothing was found or evidence is weak. `websearch_engine` and `read_url` results carry a correlatable request identifier for log lookup.

### Memory network and retrieval

- Memories are grouped into neurons by episode; daily tasks build weighted synapses; retrieval spreads the graph and uses attractors for related context. Configure under `mcp.neuron.*` and `mcp.brain.*`
- `recall` enables local cross-encoder reranking by default; if the model is missing it falls back to fused ranking without breaking retrieval
- Retrieval uses lexical and semantic paths; the synonym table comes only from `mcp.synonyms` with no built-in vocabulary

## Notes directory

The notes directory is set by `mcp.knowledgeBasePath`, defaulting to `~/.config/utility/notes/`:

| Path | Meaning |
| --- | --- |
| `MCP/Skills/` | Dynamic MCP tools: each `.md` or directory containing `SKILL.md` registers as a tool |
| `MCP/System_Prompts.md` | Rule text injected by the model proxy into every real user message |
| `wiki/Rules/` | Rule sources `norms_*.rules` and compiled rule pages `norms_*.md` from the daily summary; legacy `MCP/Rules/` is retired |
| `wiki/` | Daily summary output: distilled articles by topic subdirectory and intermediate artifacts; `Extracts/` is retired |
| Other `*.md` | Distilled knowledge articles indexed by note retrieval |

The legacy `Extracts/` directory is retired. Migration first creates a whole-directory backup `.bak-extracts-migration-<timestamp>-<random-suffix>` inside the notes root, then validates and migrates legacy content into `wiki/` in batches and writes a validation report; source files are kept, and the old `Extracts/` is moved to the trash only after manual review of that report. Provenance comes first from explicit in-document attribution, then from the notes repository commit history; a page is marked stale and excluded from search only when both are missing or the text explicitly declares the current content untrustworthy, while corrected historical review notes do not block retrieval. To roll back, stop the service first, restore `Extracts/` from the backup, move `wiki/` and `_ports/` to the trash, and return to the currently deployed baseline (without discarding the proxy interoperability fix) before starting the host; the older version scans `wiki/` and treats page frontmatter as note body, so stopping the service is a prerequisite.

`examples/zh-Hans/MCP/` and `examples/en/MCP/` provide `System_Prompts.md` and sample skills (`check`, `health`, `hunt`, `skill-creator`, `think`, `ui`) to copy as a starting point.

Directory skills may contain `references/`, `agents/`, and `scripts/`, read by agents through `tool_resource`. Scan scope and extensions are controlled by `mcp.noteExcludeDirs` and `mcp.noteExtensions`.

## Daily memory summary

With `mcp.enabled` and `mcp.summaryEnabled` both true, the built-in `mcp-summary` task runs daily at `mcp.summaryHour` (default 17:00):

1. Clusters recent memories
2. Filters low-quality content and distills Markdown articles into the notes directory
3. Extracts lasting rules into `wiki/Rules/norms_*.rules` and compiles rule pages
4. Records the last run time and status; logs go to `~/.cache/utility/summarize.log`

Memories carrying tags in `mcp.excludeTags` (default `consolidated`) are not sedimented again, avoiding summary-of-summary loops. Repeated triggers on the same day respect a 6-hour gap. Manual trigger: menu bar → Tasks → `mcp-summary`.

## Key configuration

See the [Configuration reference](../configuration.md#mcp-service) for every key. Common MCP settings:

```yaml
mcp:
  enabled: true
  port: 0
  knowledgeBasePath: ''
  qdrantPath: ''
  embedderModel: ''
  summaryEnabled: true
  summaryHour: 17
  synonyms:
    'release deploy': 'publish ship'
  toolDefaults:
    recall:
      limit: 6
```

- `mcp.synonyms`: when a query matches a key, its whitespace-separated values are added to the search terms; restart the service to apply
- `mcp.toolDefaults`: incremental overrides of tool argument defaults (the built-in table lives in the gateway repo); restart to apply
- `mcp.embedderModel`: after changing the embedding model, rebuild existing vectors and centroids or retrieval quality degrades; back up first and follow the maintenance scripts in the gateway repo

## Health checks and logs

```bash
cat ~/.config/utility/runtime/gateway-edge.json
curl http://127.0.0.1:9001/health
tail -f ~/.cache/utility/server-gateway-edge-local.log
tail -f ~/.cache/utility/server-memory-worker-local.log
tail -f ~/.cache/utility/server-scheduler-worker-local.log
```

If the service is down, read these logs first. If the venv is corrupted, move `~/.config/utility/mcp-venv` to the Trash and restart the app so it reinstalls the bundled wheel.
