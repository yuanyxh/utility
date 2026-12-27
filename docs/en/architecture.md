# Architecture

Utility consists of a Swift host app and the standalone Python capability layer `agent-gateway`. The host owns the desktop experience, system integration, local storage, and process supervision; the capability layer owns model calls, the MCP service, memory and retrieval, the project graph, web reading, and proxy forwarding.

```mermaid
flowchart TD
    App["Utility.app (Swift / AppKit)"] --> Proxy["Model proxy (proxy)"]
    App --> Edge["Gateway edge (gateway-edge)"]
    App --> Workers["memory-worker / scheduler-worker"]
    App --> Graph["Project graph indexer"]
    Agent["Agent client"] --> Proxy
    Agent --> Edge
    Edge --> Workers
    Workers --> Memory["Qdrant + memory_graph.sqlite"]
    Workers --> Notes["Notes directory"]
    Graph --> ProjectGraph["graph.sqlite"]
```

## Host app

### Layers

| Directory | Responsibility |
| --- | --- |
| `Sources/Core/` | Shared contracts and infrastructure (Foundation, GRDB, Yams, CryptoKit, SystemConfiguration); UI frameworks forbidden (`scripts/check-architecture.py`) |
| `Sources/Platform/` | View-free platform adapters and UI contracts: paste, selected text, hotkeys, pasteboard types, panel protocol, window positioning |
| `Sources/App/` | App assembly and UI: entry point, menu bar, Settings, setup wizard, export sheet |
| Domain directories | `Workspace/`, `Terminal/`, `Clipboard/`, `Translation/`, `Stage/`, `Task/`, `RSS/`, `MCP/`, `Scanner/`, `Render/`, etc. own their logic and views |

### Core mechanisms

- **EventBus**: typed event bus (`EventKey<Payload>`); modules never hold direct references to each other for cross-module communication
- **Panel stack**: floating panels such as Clipboard and Translation publish show/close events to `PanelManager`; Stage is not part of the stack
- **Configuration**: `ConfigManager` loads and hot-reloads `config.yaml`; Settings covers every key and rewrites YAML on save while regenerating `agent-gateway.yaml`
- **Storage**: GRDB (SQLite) stores clipboard, RSS, task state, and usage; `workspaces.json` uses a file lock for serialized writes
- **Terminal**: SwiftTerm for rendering, tmux on a private socket for sessions
- **Hotkeys**: Carbon global hotkeys registered at launch
- **i18n**: `Sources/Resources/<lang>.json` is the single source; generated `L10nKeys.swift` provides typed accessors

## AI capability layer

All Python code lives in the `agent-gateway` repository, distributed as a bundled wheel and installed into `~/.config/utility/mcp-venv` on first launch. The host starts these processes by module name:

| Role | Responsibility |
| --- | --- |
| `memory-worker` | Memory writes, retrieval, anchors, snapshots, archiving; IPC over a Unix socket |
| `scheduler-worker` | Lease scheduling and scheduled task state |
| `gateway-edge` | Exposes MCP (Streamable HTTP at `/mcp`), REST `/api/*`, and Mesh `/mesh/*`; handles stateless capabilities and forwards memory requests to the worker |
| `proxy` | Model proxy: routing, protocol conversion, content governance, usage recording |
| `graph-indexer` | Project symbol and call graph indexing |
| `summarize` | Daily memory summary (invoked by the scheduled task) |

`GatewayProcessSupervisor` starts roles in the order `memory-worker → scheduler-worker → gateway-edge`; each role restarts independently after crashes, and app shutdown waits for all roles to exit. `PythonDaemon` handles health probes, restarts, and logs; port probing is cached and explicitly configured ports win.

### Development vs packaged

- In development, a sibling `../agent-gateway` supplies `src/agent_gateway` and prompts
- The packaged app uses the bundled wheel and `Sources/Gateway/prompts/`
- `UTILITY_GATEWAY_USE_WHEEL=1` forces the installed wheel, for verifying the packaged path locally

## Cross-repository contracts

See [Cross-repository contracts](contracts.md) for the full contract list, generated files, and sync workflow. Protocols and data structures are exported by `agent-gateway`; the host only consumes and validates:

| Content | Notes |
| --- | --- |
| Contract files | 17 JSON contracts under `Sources/Gateway/`, byte-for-byte copies from the gateway repo |
| Swift constants | Produced by 8 generators in `scripts/gen-contracts.py`; generated files are never edited by hand |
| Validation | `scripts/check-contracts.py` validates all consumers; `scripts/gen-contracts.py --check` validates generated output |
| Prompts | `contracts/prompts.json` declares 28 prompts in 7 groups; Settings renders and validates from it |
| Data files | `contracts/data.json` declares persistent files; `ArchiveScope` stays consistent in both directions |
| Observability | `contracts/observability.json` freezes 8 log channels with events, fields, and privacy rules |

Contract change flow: update and export in `agent-gateway`, sync to `Sources/Gateway/`, run generators and checkers, then update these docs and configuration.

## Example data flows

### One `recall`

1. An agent client calls `recall` on `http://127.0.0.1:<port>/mcp`
2. `gateway-edge` resolves tenant and request, then forwards over IPC to `memory-worker`
3. The worker retrieves hot, cold, and notes in parallel, applies calibrated score floors, cross-encoder reranking, and lexical rescue
4. It injects anchor profiles and related items, returning results, candidates, and trace information

### One model request

1. The client sends a request to `http://127.0.0.1:<port>/open/v1/...`
2. `proxy` detects protocol and request profile, applying rule injection, tool output dedup, and output slimming as configured
3. It selects the provider by `body.model`, maps the path, converts protocol if needed, and forwards upstream
4. It records usage and tool output, appends the response annotation when applicable, and returns to the client

## Further reading

- Per-feature guides: [Feature guides](README.md#feature-guides)
- Development and verification: [Development](development.md)
- Module-level invariants and implementation details live in `.claude/docs/architecture/` for agents maintaining the code
