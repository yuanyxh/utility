# CLI reference

The Utility binary serves both as the GUI app and as a CLI: launched with arguments it runs a command; launched without arguments it starts the menu-bar app.

Builds live at `.build/debug/utility` or `.build/release/utility`; an installed package uses `/Applications/Utility.app/Contents/MacOS/utility`. Below, `utility` refers to that binary.

## Overview

```text
utility <subcommand> [options]
utility -a <agent command> [--dir <project directory>]
```

| Subcommand | Purpose |
| --- | --- |
| `rss` | Fetch feeds, manage unread items, build daily digests |
| `config` | Migrate config, merge newly added default keys |
| `graph` | Reconcile the project dependency graph |
| `render` | Render a web page offscreen and print HTML |
| `websearch` | Run a Google search through an offscreen browser and print JSON |
| `workspace` | Workspace service protocol and Mesh messages |
| `workspace-check` | Validate workspace model round-trip and restore plans |
| `archive-check` | Export, import, and validate user data archives |
| `setup-check` | Check dependency installation status |
| `settings-check` | Check Settings coverage and save round-trip |
| `-a` / `--agent` | Agent parasitic mode: start an agent and maintain the project graph |

## Agent mode

```bash
utility -a "claude -p 'analyze this module'"
utility --dir ~/projects/demo -a claude
```

- `-a` / `--agent`: the agent command to run
- `--dir`: project root, defaults to the current directory
- Syncs the project graph, watches file changes, and exports `MCP_PORT` and `MINO_BRAIN_MCP_PORT` to the agent subprocess
- Stops the watcher and indexer on exit

## Config: `config`

```bash
utility config --migrate --dry-run
utility config --migrate
```

| Option | Description |
| --- | --- |
| `--migrate` | Merge new default keys into `config.yaml` and rewrite scientific-notation scalars as decimals |
| `--dry-run` | Print changes without writing |

Prints `added <key>` lines and `missing=<count>`; writing creates `config.yaml.bak`.

## RSS: `rss`

```bash
utility rss --fetch
utility rss --unread
utility rss --mark-read <id>
utility rss --mark-all-read
utility rss --digest --fetch
utility rss --digest --date 2026-01-15
utility rss --dry-run
```

| Option | Description |
| --- | --- |
| `-f` / `--fetch` | Fetch all feeds and insert new items |
| `-l` / `--unread` | Print unread items as JSON |
| `-m` / `--mark-read <id>` | Mark one item read |
| `--mark-all-read` | Mark everything read |
| `--digest` | Build and archive the daily digest |
| `--date <YYYY-MM-DD>` | Digest date, defaults to today |
| `--dry-run` | Preview filtering only; no fetching, no file writes, no model calls |

When `--digest` and `--fetch` are combined, fetching is part of the digest flow. Failures exit with code 1 and print the reason to stderr.

## Project graph: `graph`

```bash
utility graph --sync
utility graph --sync --root ~/projects/demo
```

| Option | Description |
| --- | --- |
| `--sync` | Reconcile project file changes into the gateway graph database (required) |
| `--root <dir>` | Project root, defaults to the current directory |

Prints `files=<n> symbols=<n> edges=<n> elapsedMs=<ms>`.

## Web render: `render`

```bash
utility render --url "https://example.com/article"
utility render --url "https://example.com/article" --timeout 30 --max-chars 500000
```

| Option | Default | Description |
| --- | --- | --- |
| `--url <url>` | — | Absolute `http`/`https` URL to render (required) |
| `--timeout <seconds>` | `20` | Render timeout |
| `--max-chars <chars>` | `2000000` | Maximum HTML characters to emit |

Prints one JSON line; exit code 0 on success, 1 on failure.

## Web search: `websearch`

```bash
utility websearch --query "swift concurrency"
utility websearch --query "swift concurrency" --limit 5 --timeout 30
```

| Option | Default | Description |
| --- | --- | --- |
| `--query <text>` | — | Search query (required) |
| `--limit <count>` | `10` | Maximum results |
| `--timeout <seconds>` | `20` | Timeout |

Prints one JSON line. The MCP tool `websearch_engine` does **not** call this subcommand; it uses the gateway's built-in multi-engine search.

## Workspace: `workspace`

Manages Agent Mesh workspace service cards and messages:

```bash
utility workspace enable --workspace <id> --start-command 'claude --continue'
utility workspace disable --workspace <id>
utility workspace status
utility workspace list --json
utility workspace send --to <service id> --kind task --text 'check the tests'
utility workspace inbox --service <service id> --limit 20
```

| Subcommand | Options | Description |
| --- | --- | --- |
| `enable` | `--workspace <id>`, `--start-command <cmd>` | Register a workspace service card and watch its inbox |
| `disable` | `--workspace <id>` | Stop registration and watching |
| `status` | `--json` | Show local service status |
| `list` | `--json` | List all services including peers |
| `send` | `--to <id>`, `--kind <notify\|task\|reply>`, `--text <text>`, `--sender <id>`, `--reply-to <message id>` | Send a message |
| `inbox` | `--service <id>`, `--limit <count>` | Read delivered messages |

See [Workspace collaboration](guides/agent-mesh.md) for protocol semantics.

## Workspace check: `workspace-check`

```bash
utility workspace-check --state ~/.config/utility/workspaces.json
utility workspace-check --roundtrip ~/.config/utility/workspaces.json
utility workspace-check --restore ~/.config/utility/workspaces.json --live s1,s2
```

| Option | Description |
| --- | --- |
| `--state <file>` | Print workspace and session counts |
| `--roundtrip <file>` | Read and rewrite, verifying JSON round-trip equality |
| `--restore <file>` | Print the restore plan and which main terminals need rebuilding |
| `--live <ids>` | Comma-separated live tmux session ids used with `--restore` |

## Data archive: `archive-check`

```bash
utility archive-check --scopes
utility archive-check --export ~/Desktop/utility-backup.zip
utility archive-check --export backup.zip --scope config,memory --secrets
utility archive-check --import backup.zip --dry-run
utility archive-check --import backup.zip --remap notes=/path/to/notes --policy overwrite
utility archive-check --roundtrip
```

| Option | Description |
| --- | --- |
| `--root <dir>` | Config directory, defaults to `~/.config/utility` |
| `--scopes` | List selectable scopes and defaults |
| `--export <zip>` | Export to a ZIP |
| `--scope <list>` | Comma-separated scopes: `config`, `memory`, `local`, `terminal`, `notes`, `usage` |
| `--secrets` | Keep API keys when exporting |
| `--import <zip>` | Import from a ZIP |
| `--dry-run` | Validate import without writing |
| `--remap <role=path>` | Remap external directories, e.g. `notes=/path`; repeatable |
| `--qdrant-destination <dir>` | Destination for the Qdrant data directory |
| `--policy <skip\|overwrite>` | Conflict policy for existing files, default `skip` |
| `--roundtrip` | Export and import round-trip in a temporary directory |

## Setup check: `setup-check`

```bash
utility setup-check
utility setup-check --root ~/.config/utility
```

Prints statuses for `xcode`, `homebrew`, `python`, `tmux`, `gateway`, `embedder`, and `reranker` without launching the UI.

## Settings check: `settings-check`

```bash
utility settings-check --coverage
utility settings-check --coverage --roundtrip --render /tmp/settings-render
```

| Option | Description |
| --- | --- |
| `--coverage` | Check that every leaf key in the default config is covered by Settings |
| `--roundtrip` | Validate save, backup, and reload in the current config dir; requires HOME to differ from the system account HOME |
| `--render <dir>` | Offscreen-render every Settings category into PNGs |

`--coverage` and `--roundtrip` are meant for isolated checks via `scripts/e2e-settings.sh` with a temporary HOME.
