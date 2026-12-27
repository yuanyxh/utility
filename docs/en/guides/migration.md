# Data migration and backup

Utility can pack configuration, databases, memory, notes, and terminal workspaces into a single ZIP for backup or moving to a new Mac.

## Export user data

Option 1: Settings (`⌘,`) → Data & Migration → Export User Data…, pick scopes, and save the ZIP.

Option 2: command line:

```bash
utility archive-check --scopes
utility archive-check --export ~/Desktop/utility-backup.zip
utility archive-check --export backup.zip --scope config,memory,local,terminal,notes
utility archive-check --export backup.zip --secrets
```

Available scopes:

| Scope | Contents | Selected by default |
| --- | --- | --- |
| `config` | `config.yaml`, `agent-gateway.yaml`, `projects.json`, `prompts/`, `retrieval_thresholds.json` | Yes |
| `memory` | Memory store and Qdrant snapshot (hot, archive, cold layers) | Yes |
| `local` | Clipboard, Stage, and other local data | Yes |
| `terminal` | Terminal workspaces and session metadata | Yes |
| `notes` | Notes directory and RSS output directory | Yes |
| `usage` | Usage and tool-output databases (large) | No |

- API keys are omitted by default; Include API Keys keeps `apiKey` values in plaintext, so store the archive carefully
- With `memory`, a Qdrant memory snapshot (`agent-gateway/memory-snapshot/v1`) is generated and validated before export; an incomplete snapshot aborts the export rather than producing a partial archive
- The archive contains `manifest.json` with format version, app version, scopes, per-file SHA-256 hashes, and external directory records

## Import and moving machines

Choose the ZIP in the first-launch Import Configuration step, or import from Settings or the CLI:

```bash
utility archive-check --import backup.zip --dry-run
utility archive-check --import backup.zip
utility archive-check --import backup.zip --policy overwrite --remap notes=/path/to/notes --qdrant-destination /path/to/qdrant
```

Import flow:

1. Extract to a temporary directory and verify `manifest.json` and all file hashes
2. Validate the memory snapshot: completeness, embedding model identity, collection point counts and shards; mismatches reject the import with a localized error
3. Compare SQLite table sets; a mismatch rejects the import and lists differing tables
4. Back up the current config to `~/.config/utility.backup-<timestamp>/`
5. Replace core files, copy external directories (notes and RSS output) using the conflict policy (`skip` default or `overwrite`)
6. Restore the Qdrant memory snapshot; if the gateway is not installed yet, retry after installation finishes

External directories default to their recorded paths and can be remapped; only `mcp.knowledgeBasePath` and `rss.daily.outputDir` are rewritten. Choose a new Qdrant destination during import to update both `config.yaml` and `agent-gateway.yaml`.

If an import fails, the wizard rolls back to the pre-import state and shows the backup location.

## First-launch wizard

On a new machine the setup wizard runs in order:

1. **Import configuration**: choose a ZIP or skip
2. **Check dependencies**: Xcode Command Line Tools (optional), Homebrew, Python 3.12+, tmux, gateway wheel and Python dependencies, embedding model, reranker model
3. **Install dependencies**: after confirmation; Homebrew runs its official script in Terminal, other steps run in the app and log `[Setup]`
4. **Done**

## Rollback

The import backup lives in `~/.config/utility.backup-<yyyyMMddHHmmss>`:

```bash
ditto ~/.config/utility.backup-<timestamp>/ ~/.config/utility/
```

External directories can be restored from `<backup>/external-<role>/`. Temporary import staging is cleaned up automatically.

## Limits

| Item | Limit | Behavior when exceeded |
| --- | --- | --- |
| Export archive size | 8 GB | Abort; no partial ZIP |
| File count | 100,000 | Abort with a request to narrow scopes |
| Total export time | 600 s | Abort and keep logs |
| Single SQLite backup | 120 s | Abort the whole export |
| Extract and validation time | 300 s | Abort import and keep staging |
| Model downloads | 1800 s | Kill the process and mark failed without blocking launch |

## Related commands

```bash
utility archive-check --roundtrip     # export/import round-trip in a temporary directory
utility setup-check                   # check dependency status
```

Full archive format and safety constraints are in `.claude/docs/architecture/portability.md`.
