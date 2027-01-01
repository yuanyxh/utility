# Files, directories, and environment variables

This page lists where Utility keeps configuration, data, caches, and logs for backup, debugging, and cleanup.

## Config and data

Root: `~/.config/utility/`

| Path | Contents |
| --- | --- |
| `config.yaml` | Host user configuration, generated on first launch |
| `agent-gateway.yaml` | Gateway-native configuration generated or maintained by the host |
| `classifier/` | Optional generic safety classifier rule directory (`commands/`, `shapes/`, `policy/`, `providers.yaml`, `rewrite.yaml`); see [Safety classifier rules](../guides/local-classifier.md) |
| `mcp-venv/` | The `agent-gateway` wheel and Python dependencies installed on first launch |
| `notes/` | Notes directory: `MCP/Skills/`, `MCP/System_Prompts.md`, `wiki/` (daily summary output and `Rules/` rule sources), etc.; `Extracts/` and `MCP/Rules/` are retired |
| `data/qdrant/` | Local Qdrant vector store (hot and cold layers); override with `mcp.qdrantPath` |
| `data.sqlite` | Host data: clipboard, RSS, task state |
| `memory_graph.sqlite` | Memory graph, facts, anchors, neural network synapses |
| `token_usage.sqlite` | Model proxy usage records |
| `tool_output.sqlite` | Tool output log captured by the model proxy |
| `workspaces.json` | Workspace list, layout, and protocol config |
| `projects.json` | Project registry (auto-populated from workspaces) used by graph query allowlists |
| `terminal-sessions.json` | Terminal session metadata |
| `retrieval_thresholds.json` | Auto-calibrated retrieval score floors |
| `prompts/` | User prompt overrides `<feature>.md` |
| `runtime/*.json` | Running service state (`gateway-edge.json`, `proxy.json`, `memory-worker.json`, `scheduler-worker.json`) |
| `run/` | Worker Unix sockets and runtime locks |
| `mesh/` | Service cards and inbox data (default location) |
| `trace/` | Retrieval and debug traces |

For backup or migration, use the export feature in [Data migration](../guides/migration.md) instead of archiving `mcp-venv/` and live sockets. Legacy `Extracts/` migration creates a `.bak-extracts-migration-<timestamp>-<random-suffix>` backup in the notes root and keeps source files; move them to the trash only after reviewing the validation report. To roll back, stop the service first, restore `Extracts/` from that backup, move `wiki/` and `_ports/` to the trash, and return to the currently deployed baseline (without discarding the proxy interoperability fix); see [AI memory](../guides/ai-memory.md#notes-directory).

## Project graph

| Path | Contents |
| --- | --- |
| `<config dir>/projects/<sha256(realpath(project root))[:16]>/graph.sqlite` | Project dependency graph |
| `graph.log` in the same directory | Gateway index log (JSON Lines) |
| `refresh.lock` in the same directory | Background refresh lock |
| `~/Library/Logs/Utility/graph.log` | Host-side graph event log |

## Cache and models

| Path | Contents | Override |
| --- | --- | --- |
| `~/.cache/utility/fastembed/` | Embedding model cache | `mcp.fastembedCacheDir` |
| `~/.cache/utility/models/reranker/` | Cross-encoder reranker model | `RERANK_MODEL_DIR` |
| `~/.cache/utility/clip/` | Clipboard image cache | — |
| `~/.cache/utility/stage/` | Stage file cache | — |
| `~/.cache/utility/packaging/` | Gateway repo clone cached by the packaging script | `GATEWAY_CACHE` |

Model caches can be deleted and re-downloaded on demand.

## Logs

Logs live in `~/.cache/utility/` and rotate by size (`general.logMaxSize`, `general.logBackupCount`):

| File | Source |
| --- | --- |
| `debug.log` | Host runtime log and Swift `[llm]` structured logs |
| `rss_daily.log` | RSS fetch and digest log |
| `server-gateway-edge-local.log` | Gateway edge process |
| `server-memory-worker-local.log` | Memory worker |
| `server-scheduler-worker-local.log` | Scheduler worker |
| `server-token-proxy-local.log` | Model proxy service process |
| `token_proxy-token-proxy-local.log` | Model proxy request and routing log |
| `llm_client-gateway-edge-local.log`, `llm_client-memory-worker-local.log` | Python-side structured LLM call logs |
| `summarize.log` | Daily memory summary task |
| `quality-gateway-edge-local.log` | Content quality scoring |

Role logs follow `<logger>-<role>-<tenant>.log`; the local tenant suffix is `local`. Common commands:

```bash
tail -f ~/.cache/utility/debug.log
tail -f ~/.cache/utility/rss_daily.log
tail -f ~/.cache/utility/server-gateway-edge-local.log
tail -f ~/.cache/utility/token_proxy-token-proxy-local.log
```

## Environment variables

| Variable | Purpose |
| --- | --- |
| `UTILITY_GATEWAY_USE_WHEEL=1` | In development, skip sibling `PYTHONPATH` and use the wheel in `~/.config/utility/mcp-venv` |
| `UTILITY_GATEWAY_URL` | Overrides the gateway URL for the `utility workspace` subcommands (debugging) |
| `RERANK_MODEL_DIR` | Override the reranker model directory |
| `RECALL_RERANK=0` | Disable recall cross-encoder reranking |
| `SIGNING_IDENTITY` | Code-signing identity for the packaging script |
| `GATEWAY_REPO` | `agent-gateway` repository path used when packaging |
| `GATEWAY_REF`, `GATEWAY_REMOTE` | Ref and remote used when packaging clones the gateway |
| `GATEWAY_CACHE` | Packaging cache directory |
| `RENDER=0` | Skip offscreen rendering in `scripts/e2e-settings.sh` |
| `KEEP_TEMP=1` | Keep temporary directories from isolated verification scripts |
| `PYTHON` | Python interpreter used by isolated verification scripts |

Environment variables the host injects into Python subprocesses (`GATEWAY_HOME`, `GATEWAY_CACHE`, `GATEWAY_LANG`, `GATEWAY_TENANT_ID`, `MCP_PORT`, `MODEL_PROXY_PORT`, and others) are managed automatically.

You do not need to set them in your shell. The cross-language environment contract pins the full list.
