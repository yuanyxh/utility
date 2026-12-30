# Installation and quick start

This guide is for first-time Utility users. It covers requirements, install methods, first launch, and a minimal configuration. By the end you will have a working menu-bar app, terminal workspace, and optional AI features.

## Requirements

| Dependency | Requirement | Purpose |
| --- | --- | --- |
| macOS | 14 or later | Run the app |
| Xcode Command Line Tools | Provides Swift 5.9+ and `swift` | Build from source |
| Python | 3.12 or later | Run the `agent-gateway` capability layer |
| tmux | Any version | Terminal workspace and session persistence |
| Homebrew | Optional | Setup wizard installs missing dependencies |
| OpenAI-compatible model endpoint | Optional | Translation, OCR translation, memory summaries, RSS digest |

macOS may ask for these permissions:

- **Screen Recording**: OCR needs to capture screen regions
- **Accessibility**: reading selected text from other apps
- **Notifications**: task completion, messages, and background events

## Install methods

### Option 1: Download the DMG (recommended)

Download `Utility-<version>.dmg` from Releases, open it, and drag `Utility.app` into Applications. On first launch the packaged app installs its bundled `agent-gateway` wheel into `~/.config/utility/mcp-venv`.

### Option 2: Build from source

```bash
git clone https://github.com/demo-user/utility.git
cd utility
swift build -c release
.build/release/utility &
```

When running from a source build:

- If a sibling checkout `../agent-gateway` exists, the AI layer uses its `src/agent_gateway` source via `PYTHONPATH`, so Python edits take effect immediately
- Set `UTILITY_GATEWAY_USE_WHEEL=1` to use the wheel installed in `~/.config/utility/mcp-venv` instead, which lets you verify the packaged path locally:

```bash
UTILITY_GATEWAY_USE_WHEEL=1 .build/debug/utility
```

### Option 3: Package it yourself

```bash
SIGNING_IDENTITY=<certificate name or SHA1> bash scripts/package-utility.sh
```

The script runs a clean release build, syncs the gateway wheel and contract resources, signs the binary, and produces `Utility-<version>.dmg`.

`VERSION` is the single version source; each package run increments the patch number. If `SIGNING_IDENTITY` is unset the script asks for a signing identity. See [Development](development.md) for packaging details and notarization.

## First launch

When `~/.config/utility/config.yaml` does not exist, the setup wizard opens with four steps: import configuration → check dependencies → install dependencies → done.

1. **Import configuration**: skip, or choose a ZIP exported from an old machine (see [Data migration](guides/migration.md)), optionally remap external directories and pick a conflict policy
2. **Check dependencies**: Xcode Command Line Tools (optional), Homebrew, Python 3.12+, tmux, gateway wheel and Python dependencies, embedding model, reranker model
3. **Install dependencies**: after confirmation, missing items are installed in order. Homebrew runs its official script in Terminal; other steps run in the app and print `[Setup]` logs
4. **Done**: configuration and dependencies are ready

After first launch the app installs the bundled wheel into `~/.config/utility/mcp-venv`, then starts services in order `memory-worker → scheduler-worker → gateway-edge`. The model proxy is off by default and starts its own process when enabled.

## Minimal configuration

Press `⌘,` to open Settings, or edit `~/.config/utility/config.yaml` directly:

```yaml
# Direct model endpoint used by translation, OCR translation, and daily memory summaries
ai:
  baseURL: 'https://api.example.com'
  apiKey: 'sk-your-key'
  model: 'your-model'

# Terminal workspace (enabled by default; requires tmux)
terminal:
  enabled: true
  hotkey: option+space

# MCP memory service (enabled by default)
mcp:
  enabled: true
  port: 0            # 0 = pick a free port automatically
```

After changing `mcp.*` or `modelProxy.*`, use Restart Service in the matching menu-bar menu. After changing hotkeys or `terminal.alwaysOnTop`, restart the app.

To route model traffic through the local proxy, see [Model proxy](guides/model-proxy.md).

## Verify the installation

1. Network speed appears in the menu bar, and the menu shows the MCP service as Running
2. Run the CLI check:

```bash
"$(swift build --show-bin-path)/utility" setup-check
```

It prints the status of `xcode`, `homebrew`, `python`, `tmux`, `gateway`, `embedder`, and `reranker`.

3. Check the gateway edge port and health:

```bash
cat ~/.config/utility/runtime/gateway-edge.json
curl http://127.0.0.1:9001/health
```

Use the `port` recorded in the runtime file; by default an available port is picked starting at `9001`.

## Default hotkeys

| Hotkey | Action | Config key |
| --- | --- | --- |
| `cmd+shift+c` | Clipboard history | `clipboard.hotkey` |
| `option+d` | Translate selected text | `translation.hotkey` |
| `option+s` | OCR a screen region and translate | `translation.hotkeyOCR` |
| `option+space` | Show or hide terminal workspace | `terminal.hotkey` |

Hotkeys combine modifiers (`cmd`, `option`, `shift`, `ctrl`) with one letter or common symbol, e.g. `cmd+shift+v` or `option+t`. Hotkeys register only at launch; restart the app after changing them.

## Next steps

- Browse [Feature guides](README.md#feature-guides)
- Tune every option in the [Configuration reference](configuration.md)
- Connect AI clients with [AI memory and MCP](guides/ai-memory.md) and [Model proxy](guides/model-proxy.md)
- See [Troubleshooting](troubleshooting.md) when something fails
