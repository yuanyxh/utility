# Project graph

The project graph indexes symbols and call relationships in a repository as SQLite, powering the MCP tools `project_lookup` and `project_impact`. Agents can look up definitions, callers, and callees before editing instead of relying on text search alone.

## Start agent mode

```bash
utility -a "claude -p 'analyze this module'" --dir ~/projects/demo
utility --dir ~/projects/demo -a claude
```

What happens:

1. Sync the project graph (a full rebuild on first use or engine-version change)
2. Start a file watcher that incrementally mirrors edits into the graph
3. Start the agent subprocess and export `MCP_PORT` and `MINO_BRAIN_MCP_PORT`
4. Stop the watcher and indexer when the agent exits

Reconcile the graph without starting an agent:

```bash
utility graph --sync --root ~/projects/demo
```

## Project registration

`project_lookup`, `project_impact`, and graph building only accept registered projects:

- Adding a directory as a workspace in Utility registers it in `~/.config/utility/projects.json` automatically
- You can also edit `~/.config/utility/projects.json` manually

```json
{
  "tenant_id": "local",
  "projects": [
    {
      "project_id": "demo",
      "root": "/Users/example/projects/demo",
      "tenant_id": "local"
    }
  ]
}
```

Unregistered paths, relative paths, `..`, or symlink escapes are rejected.

## Project declaration config

Create `.agent-gateway/config.json` in the project root to override index scope, languages, and project metadata. Only v2 (`version: 2`) is accepted:

```json
{
  "version": 2,
  "project": {
    "id": "demo",
    "name": "Demo"
  },
  "ownership": {
    "tenant": "local",
    "organization": "Example Org",
    "department": "Platform",
    "owner": "example-owner"
  },
  "memory": {
    "scope": "personal",
    "retrievalMode": "personal"
  },
  "graph": {
    "includes": ["src/**"],
    "excludes": ["**/*.gen.py", "vendor/**"],
    "languages": ["swift", "python"]
  }
}
```

| Field | Description |
| --- | --- |
| `graph.includes` | gitignore-style globs to include; empty includes everything |
| `graph.excludes` | Globs to exclude; supports `!` negation, trailing `/`, and character classes |
| `graph.languages` | Languages to index; empty means all built-in parsers |
| `project.id` / `project.name` | Project identifier and display name |
| `ownership.*` | Ownership metadata; the workspace sidebar shows only a redacted summary |
| `memory.scope` | Default project scope; invalid values make the whole project config fall back to defaults |
| `memory.retrievalMode` | `personal`, `authorized`, or `global`, default `personal` |

Config changes hot-reload; non-string language entries are ignored. Missing `version: 2` or any other version treats the file as absent.

## Supported languages

Built-in parsers cover `swift`, `python`, `typescript`, `javascript`, `vue`, `java`, `kotlin`, and `objc`. Narrow the set via `graph.languages` or the project config.

## Data and log locations

| Content | Path |
| --- | --- |
| Project graph | `<config dir>/projects/<sha256(realpath(project root))[:16]>/graph.sqlite` |
| Index log | `graph.log` in the same directory (JSON Lines) |
| Refresh lock | `refresh.lock` in the same directory |
| Host graph log | `~/Library/Logs/Utility/graph.log` |

The config dir defaults to `~/.config/utility`. Legacy in-project `.agent-gateway/graph.sqlite` files are not migrated; the graph is rebuilt at the new path.

## Query tools

### `project_lookup`

Finds a symbol or file and returns its definition with one-hop caller context.

```json
{
  "project_id": "demo",
  "query": "PackageManager",
  "kind": "class",
  "limit": 20
}
```

- Provide either `project_id` or `path` (a registered project root)
- Omitting `query` while passing `file_path` lists files; omitting both returns a graph overview
- Results return definition locations and call relationships for symbols or files, with callers expandable on demand

### `project_impact`

Finds callers and callees of a symbol, `Class.method`, file, or `file:<path>` across multiple hops.

```json
{
  "project_id": "demo",
  "target": "PackageManager.build",
  "direction": "callers",
  "depth": 2,
  "limit": 30
}
```

- `direction`: `callers` (default), `callees`, or `both`
- `depth`: maximum hops, default 2
- `includeStale`: include edges marked stale after file changes

Queries trigger background refresh: if no live indexer exists, the first query returns current graph results and schedules a background rebuild 30 seconds later; the next query sees fresh data. Queries never block on scanning.

## Configuration

| Key | Default | Description |
| --- | --- | --- |
| `graph.enabled` | `true` | Enable the project graph |
| `graph.languages` | `[]` | Global index languages; empty uses all built-in parsers |

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| Tool reports the project path is rejected | Ensure the project is registered as a workspace or manually in `projects.json`; the path must be canonical and absolute |
| Query results look stale | Confirm agent mode or `utility graph --sync` has run; check `graph.log` in the project state directory |
| A language is not indexed | Check `graph.languages` and the project config, and confirm the extensions are supported |
| Graph is skipped | Ensure the gateway is available and `graph.enabled: true`; without the gateway the agent still starts but no graph is built |
