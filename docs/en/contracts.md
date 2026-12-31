# Cross-repository contracts

The Utility host and the Python capability layer `agent-gateway` collaborate through JSON contracts. Contracts are defined and exported by `agent-gateway`; this repository keeps copies, generates Swift constants, and validates its own consumers. This repository never edits the contracts directly.

## Contract list

`Sources/Gateway/` holds 18 contract files, matching `manifest.json`:

| Contract | File | Host usage |
| --- | --- | --- |
| `env` | `env.json` | Environment variable names used to launch Python subprocesses |
| `entries` | `entries.json` | Module entry points (worker, edge, proxy, summarize, graph indexer, snapshot) |
| `graph` | `graph.json` | Project graph protocol, language support, and state constants |
| `data` | `data.json` | Persistent data file list and schema migration table |
| `prompts` | `prompts.json` | Prompt catalog, languages, groups, and fingerprints |
| `conventions` | `conventions.json` | Protocol version, error codes, and cross-repository constants |
| `config` | `config.json` | Configuration keys, writable scope, environment mapping, and defaults |
| `api` | `api.json` | REST, Mesh, and proxy routes, methods, error codes, and health endpoints |
| `tools` | `tools.json` | MCP tool names, input schemas, and error codes |
| `graph-protocol` | `graph-protocol.json` | Graph query and indexing protocol, state directory, and path resolution rules |
| `runtime` | `runtime.json` | Runtime state file fields and service port conventions |
| `memory` | `memory.json` | Memory schema version, snapshot validation fields, and memory constants |
| `proxy` | `proxy.json` | Model proxy routes, protocol conversion, usage, and configuration fields |
| `quality` | `quality.json` | Content quality scoring input, output, form enums, and log fields |
| `summarize` | `summarize.json` | Daily summary configuration, pipeline stages, and error fields |
| `mesh` | `mesh.json` | Mesh cards, messages, routes, error codes, and status mapping |
| `observability` | `observability.json` | Log channels, event fields, privacy rules, and trace vocabulary |
| `storage` | `storage.json` | Storage domain types, capability ports, budget policy, diagnostics, and event registration |

Every file carries `contract_version: 1` at the top level; the host fails immediately on a version mismatch or missing file and performs no compatibility fallback.

## How the host uses contracts

- `scripts/gen-contracts.py` contains 8 generators that produce Swift constants under `Sources/Core/` (configuration schema, tool catalog, protocol constants, domain constants, prompt groups, memory and runtime contracts, and more)
- Business code only references generated constants and never hardcodes gateway file names, error codes, routes, or service names
- `contracts/prompts.json` declares 28 prompts in 7 groups; Settings uses it to render and validate prompt templates and to build resource copies
- `contracts/data.json` declares persistent files and archive scope; `ArchiveScope` stays consistent in both directions
- `contracts/observability.json` freezes 8 log channels with events, fields, and privacy rules

Generated files and `Sources/Gateway/*.json` copies must never be edited by hand; change the source in `agent-gateway`, export it, and then sync this repository.

## Sync workflow

1. Change the implementation and contract sources in `agent-gateway`, then export and validate there
2. Copy `agent-gateway/contracts/*.json` into this repository's `Sources/Gateway/`
3. Run the corresponding generators to rebuild Swift constants
4. Update affected configuration, Settings UI, i18n, and documentation (`docs/zh/configuration.md`, `docs/en/configuration.md`, and any other docs covered by contract counts)
5. Run the validation commands and the full test suite

## Validation commands

```bash
python3 scripts/check-contracts.py
python3 scripts/gen-contracts.py --check
python3 scripts/check-gateway-entries.py --entries ../agent-gateway/contracts/entries.json
python3 scripts/check-prompts-contract.py --contract ../agent-gateway/contracts/prompts.json
python3 scripts/check-data-contract.py --contract ../agent-gateway/contracts/data.json
python3 scripts/check-doc-contracts.py
bash scripts/run-tests.sh
```

## Notes

- Contract copies must match the gateway repository byte for byte; when they differ, fix the source and re-sync instead of editing local copies or generated files
- When adding or changing configuration keys, update the default template, configuration models, Settings UI, i18n, and the human configuration reference in the same change
- Contract changes that touch configuration must also run `bash scripts/e2e-settings.sh`
- After changing the prompt contract, sync the `Sources/Gateway/prompts/` resource copies and run `check-prompts-contract.py`
