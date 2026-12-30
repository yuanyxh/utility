# Development

For people developing and packaging Utility. Before editing code, read `AGENTS.md` and the relevant module doc under `.claude/docs/architecture/`.

## Setup

- macOS 14+, Xcode Command Line Tools (Swift 5.9+)
- Python 3.12+ and tmux to run the AI layer and terminal
- Optional: check out `agent-gateway` next to this repo; development mode uses its Python source directly

## Build and run

```bash
# Debug build
swift build
.build/debug/utility

# Release build
swift build -c release
.build/release/utility

# Query the product directory (never hardcode build paths in scripts)
swift build -c debug --show-bin-path
```

If the resource bundle is missing the app fails at launch (`unable to find bundle named utility_utility`), so build scripts fail hard when resource directories are absent.

Verify a change made it into the binary:

```bash
strings .build/debug/utility | grep <keyword>
```

## Tests and quality gates

Common checks:

```bash
swift build
xcrun swift-format lint --recursive --configuration .swift-format Sources
bash scripts/run-tests.sh
bash scripts/e2e-isolated.sh
bash scripts/e2e-settings.sh
```

`scripts/run-tests.sh` runs:

1. Examples parity (`check-examples-parity.py`)
2. Generated i18n check (`gen-l10n.py --check`)
3. i18n contract (`check-l10n-contract.py`)
4. Architecture, contracts, and docs (`check-architecture.py`, `check-contracts.py`, `gen-contracts.py --check`, `check-api-paths.py`, `check-doc-contracts.py`, `check-docs.py` and its tests)
5. Workspace model check (`utility workspace-check`)
6. Archive and setup checks (`utility archive-check --roundtrip`, `setup-check`)
7. Swift unit tests (`swift test`)
8. Dynamic access gate (`check-dynamic-access.py`)
9. Overfitting gate (`check-overfitting.py`)

Isolated scripts use a temporary `HOME` and `CFFIXED_USER_HOME` and never touch real config:

- `bash scripts/e2e-isolated.sh`: runs `utility -a` under a temporary HOME and verifies first-time graph building, watcher increments, and `project_lookup` / `project_impact`
- `bash scripts/e2e-settings.sh`: runs `settings-check --coverage --roundtrip --render`, asserting config coverage, save round-trip, unknown-key preservation, and invalid-value rejection.

  It also renders all 15 categories and 20 subpages offscreen (35 PNGs), then compares production config hashes to confirm it was untouched.

## Contract synchronization

Cross-repository contracts are defined and exported by `agent-gateway`:

```bash
python3 scripts/check-contracts.py
python3 scripts/gen-contracts.py --check
python3 scripts/check-gateway-entries.py --entries ../agent-gateway/contracts/entries.json
python3 scripts/check-prompts-contract.py --contract ../agent-gateway/contracts/prompts.json
python3 scripts/check-data-contract.py --contract ../agent-gateway/contracts/data.json
```

- Change order: modify and `--export-contracts` in gateway → copy contracts to `Sources/Gateway/` → run the matching generator → run checks
- Never edit `Sources/Gateway/` copies or generated Swift constants by hand
- New or changed config keys must update `default-config.yaml`, `ConfigTypes`, `SettingsCatalog`, Settings forms, i18n, and docs (`docs/zh/configuration.md`, `docs/en/configuration.md`, `.claude/docs/architecture/config.md`); see `.agent/rules/config-settings-sync.md`

## i18n and prompts

To change UI text:

1. Edit `Sources/Resources/zh-Hans.json` and `Sources/Resources/en.json`
2. Run `python3 scripts/gen-l10n.py` to regenerate `L10nKeys.swift`
3. Run `python3 scripts/gen-l10n.py --check` and `python3 scripts/check-l10n-contract.py`

Placeholders support only `{name}`, `{name:d}`, and `{name:.Nf}`. Prompt files are maintained in the gateway repo and copied to `Sources/Gateway/prompts/` during packaging; run `check-prompts-contract.py` after changes.

## Writing docs

- Human docs are mirrored between `docs/zh/` and `docs/en/` with identical file names
- When adding or renaming a doc, update both language trees and links in both READMEs
- After changes, run:

```bash
python3 scripts/check-docs.py
python3 scripts/check-doc-contracts.py
```

`check-docs.py` validates relative links, bilingual mirror completeness, a single H1 per file, and fenced code languages, and rejects non-allowlisted underscore identifiers in human docs.

`check-doc-contracts.py` validates contract counts in managed docs (prompts, groups, contracts, generators, schema version, channels).

## Packaging and release

```bash
SIGNING_IDENTITY=<certificate name or SHA1> bash scripts/package-utility.sh
```

The script:

1. Runs `swift build -c release` and requires the resource bundle to exist
2. Locates gateway source: explicit `GATEWAY_REPO` → sibling `../agent-gateway` (auto fast-forward when clean) → clone/update in `GATEWAY_CACHE`
3. Copies the wheel, prompts, and contracts into the resource bundle and removes `__pycache__`
4. Signs the binary and resources, assembles `Utility.app`, and verifies the signature
5. Builds `Utility-<version>.dmg` with `diskutil image create` and mounts it to confirm the app exists at the volume root

`VERSION` is the single version source; each run bumps the patch version. For distribution, sign with Developer ID and notarize:

```bash
xcrun notarytool store-credentials "utility-notary" \
  --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"
xcrun notarytool submit Utility-<version>.dmg --keychain-profile utility-notary --wait
xcrun stapler staple Utility-<version>.dmg
```

## Contributing

1. Read `AGENTS.md` and the relevant module docs at the repository root to confirm scope and invariants
2. Create a branch from the main branch and keep changes small; for cross-repository protocol changes, update and export in `agent-gateway` first, then sync contracts (see [Cross-repository contracts](contracts.md))
3. For any logic change, check and update docs: `docs/zh/` and `docs/en/` are mirrored by file name, and changing either language requires syncing the other
4. Run `bash scripts/run-tests.sh` locally; run `bash scripts/e2e-settings.sh` or `bash scripts/e2e-isolated.sh` as needed for configuration, UI, or end-to-end paths
5. Use `type(scope): summary` commit messages; commit only staged files and get explicit approval before pushing or merging
6. List the changes, verification commands with exit codes, and real unresolved limits in the change description

## Dependency audit

```bash
python3 scripts/check-deps.py
python3 scripts/check-deps.py --outdated
python3 scripts/check-deps.py --audit
```

`--outdated` and `--audit` require network access and exit with code 2 when unreachable.
