# Utility Documentation

## Getting started

| Document | Audience | Contents |
| --- | --- | --- |
| [Installation and quick start](getting-started.md) | First-time users | Requirements, install methods, setup wizard, first configuration, verification |
| [Configuration reference](configuration.md) | Adjusting behavior | Every configuration key, default, the Settings window, and examples |
| [CLI reference](cli.md) | Scripts and automation | All `utility` subcommands and options |

## Feature guides

| Feature | Document | Summary |
| --- | --- | --- |
| Menu bar and network speed | [guides/menu-bar.md](guides/menu-bar.md) | Menu entry points, service status, network speed, launch at login |
| Clipboard history | [guides/clipboard.md](guides/clipboard.md) | Record copied content and paste it back with a hotkey |
| Translation and OCR | [guides/translation-ocr.md](guides/translation-ocr.md) | Translate selected text or a screen region |
| Stage | [guides/stage.md](guides/stage.md) | Bottom-left staging window; drag in and out |
| Terminal workspace | [guides/terminal-workspace.md](guides/terminal-workspace.md) | tmux sessions, workspaces, sub-terminals, shortcuts |
| Scheduled tasks | [guides/scheduled-tasks.md](guides/scheduled-tasks.md) | Cron tasks, execution types, built-in tasks |
| RSS digest | [guides/rss.md](guides/rss.md) | Feed fetching, quality scoring, summaries, archiving |
| Model proxy | [guides/model-proxy.md](guides/model-proxy.md) | Local proxy, model routing, token governance, usage |
| Claude safety classifier | [guides/local-classifier.md](guides/local-classifier.md) | Custom local decision rules for Claude Code safety-classifier requests, conditions, and example configuration |
| Model pricing | [guides/model-pricing.md](guides/model-pricing.md) | Per-model pricing formulas, daily usage and cost, response note cost |
| AI memory and MCP | [guides/ai-memory.md](guides/ai-memory.md) | Connect MCP clients, memory tools, notes, daily summary |
| Project graph | [guides/project-graph.md](guides/project-graph.md) | Agent-mode indexing and symbol query tools |
| Workspace collaboration (Mesh) | [guides/agent-mesh.md](guides/agent-mesh.md) | Service cards, message delivery, remote agent start |
| Prompt templates | [guides/prompts.md](guides/prompts.md) | Override built-in prompts and reset defaults |
| Data migration | [guides/migration.md](guides/migration.md) | Export, import, moving machines, rollback |

## Reference and development

| Document | Contents |
| --- | --- |
| [Files and logs](reference/files-and-logs.md) | Config, data, cache, logs, and environment variables |
| [Architecture](architecture.md) | Swift host, Python capability layer, processes, contracts |
| [Cross-repository contracts](contracts.md) | Contract list, host consumption, generated files, sync workflow |
| [Development](development.md) | Build, tests, packaging, contracts, docs checks |
| [Troubleshooting](troubleshooting.md) | Common symptoms, causes, and fixes |

## Related

- [Project overview README](../../README.md)
- [License](../../LICENSE)
- [Installation and quick start](getting-started.md)
- [Architecture](architecture.md)
- [Cross-repository contracts](contracts.md)
