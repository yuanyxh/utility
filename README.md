# Utility

English | [简体中文](README.zh.md)

A macOS menu-bar productivity tool with a terminal workspace, clipboard history, translation and OCR, drag-and-drop staging, RSS digests, scheduled tasks, a local model proxy, and AI memory. The app is written in Swift and AppKit. Model calls, MCP memory, retrieval, the project graph, and HTTP proxying are provided by the standalone Python capability layer [agent-gateway](https://github.com/demo-user/agent-gateway), which the app supervises as role-based subprocesses.

## Highlights

- **Terminal workspace**: tmux-backed multi-session terminal; sessions keep running after the app quits
- **Clipboard history**: text, files, images, and rich text; recall with a hotkey and paste back into the previous app
- **Translation and OCR**: translate selected text or a screen region, with editable prompts
- **Stage**: drop files, text, or links onto a small window at the bottom-left corner, then drag them into any app
- **RSS digest**: fetch feeds, read article bodies, score quality, summarize, and archive Markdown reports
- **Scheduled tasks**: 5-field cron triggers for shell, JavaScript, Python, or Shortcuts
- **Model proxy**: local reverse proxy with usage tracking, model routing, and token governance
- **AI memory and project graph**: MCP tools for memory, retrieval, web reading, project symbol graphs, and agent collaboration
- **Menu bar**: live network speed, service status, tasks, and RSS shortcuts

## Requirements

- macOS 14 or later
- Swift 5.9+ (Xcode Command Line Tools) to build from source
- Python 3.12+ for the AI layer; `tmux` for the terminal workspace
- An OpenAI-compatible model endpoint for translation and OCR; Screen Recording permission for OCR, Accessibility permission for selected-text translation

## Install

Download the DMG from Releases and drag `Utility.app` into Applications, or build from source:

```bash
git clone https://github.com/demo-user/utility.git
cd utility
swift build -c release
.build/release/utility &
```

On first launch, the setup wizard helps you import existing data and check or install missing dependencies. See [Installation and quick start](docs/en/getting-started.md) for all install paths, packaging, and permissions.

## Quick start

| Default hotkey | Action |
| --- | --- |
| `cmd+shift+c` | Open clipboard history |
| `option+d` | Translate selected text |
| `option+s` | OCR a screen region and translate it |
| `option+space` | Show or hide the terminal workspace |

Drag files, selected text, or links onto the Stage window at the bottom-left corner to stage them. Hotkeys are editable in Settings; restart the app after changing them.

## Configuration

User configuration lives in `~/.config/utility/config.yaml` and is generated on first launch. Press `⌘,` to change every option visually in Settings, or edit the YAML directly via General → Open Config. See the [Configuration reference](docs/en/configuration.md) for every key, default, and example.

## Documentation

| Document | Contents |
| --- | --- |
| [Documentation home](docs/en/README.md) | Entry point for all docs |
| [Installation and quick start](docs/en/getting-started.md) | Environment, install, first launch, first config |
| [Configuration reference](docs/en/configuration.md) | All configuration keys and defaults |
| [CLI reference](docs/en/cli.md) | `utility` subcommands and examples |
| [Feature guides](docs/en/README.md#feature-guides) | Detailed usage and examples for each feature |
| [Files and logs](docs/en/reference/files-and-logs.md) | Data, cache, and log locations |
| [Architecture](docs/en/architecture.md) | Host and AI capability layer |
| [Cross-repository contracts](docs/en/contracts.md) | Contract list, generated files, sync workflow |
| [Development](docs/en/development.md) | Build, tests, packaging, contracts |
| [Troubleshooting](docs/en/troubleshooting.md) | Common issues and fixes |

## License

MIT, see [LICENSE](LICENSE).
