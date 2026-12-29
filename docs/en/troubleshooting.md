# Troubleshooting

This page lists common symptoms, causes, and fixes. Start by checking logs (see [Files and logs](reference/files-and-logs.md)):

```bash
tail -n 100 ~/.cache/utility/debug.log
tail -n 100 ~/.cache/utility/server-gateway-edge-local.log
tail -n 100 ~/.cache/utility/server-memory-worker-local.log
```

## Install and first launch

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| App crashes at launch with `unable to find bundle named utility_utility` | Resource bundle missing from the package | Repackage with `package-utility.sh`; confirm `utility_utility.bundle` exists under `swift build --show-bin-path` |
| Setup wizard reports missing dependencies | Homebrew / Python 3.12+ / tmux not installed | Install from the wizard; Homebrew runs in Terminal, then click Recheck |
| MCP unavailable after first launch | Wheel installation failed | Check the menu bar MCP state and `~/.cache/utility/debug.log`; move a corrupted `~/.config/utility/mcp-venv` to the Trash and restart |
| Model download fails | Network unreachable or proxy not applied | Enable system proxy in Settings and retry the wizard, or prepare the model cache directory manually |

## Hotkeys, permissions, and panels

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Hotkey does nothing | Missing Accessibility permission, conflict, or unapplied change | Grant Accessibility permission; choose another combination; restart the app after changing hotkeys |
| OCR selects but returns nothing | Missing Screen Recording permission | System Settings → Privacy & Security → Screen Recording → enable Utility → restart |
| Translation panel says "No model configured" | `ai.model` unset | Fill in the model name in Settings → General and save |
| Translation panel says "Enable the model proxy first" | The model proxy is disabled | Enable the model proxy and configure a provider for the model |
| `option+space` does not open the terminal | Conflict with input methods or the space key | Change the terminal hotkey in Settings and restart |
| Hotkey fails to parse after editing | Unsupported key or wrong format | Use `cmd`/`option`/`shift`/`ctrl` plus a letter or common symbol, e.g. `option+t` |

## Terminal workspace

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Window says tmux is missing | tmux not installed | `brew install tmux`, then reopen the terminal window |
| Terminal unresponsive or no restored sessions | tmux session issue | Run `tmux -L utility ls`; close and recreate the session if needed |
| Window bounces back after losing focus | Automatic restore in menu-bar-only mode | Regular mode does not auto-restore; menu-bar-only mode restores to avoid being covered |
| Window hides while typing | Global `option+space` conflicts with input methods | Choose another hotkey and restart |

## MCP and AI capabilities

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Menu shows MCP Degraded/Crashed | A role process exited | Menu bar → MCP Service → Restart Service; read `server-memory-worker-local.log`, `server-scheduler-worker-local.log`, `server-gateway-edge-local.log` |
| Service alive but requests time out | Old process holds the port or a process is stuck | Restart the service; check `lsof -nP -iTCP -sTCP:LISTEN` |
| Client cannot connect to MCP | Wrong port/address or path | Read `port` from `~/.config/utility/runtime/gateway-edge.json` and use `http://127.0.0.1:<port>/mcp` |
| MCP config change has no effect | Saved config without restarting | Menu bar → MCP Service → Restart Service |
| Retrieval quality dropped | Embedding model changed without rebuilding vectors/centroids | Switch back to the old model, or back up and rebuild with the gateway repo scripts |
| Want to disable recall reranking | — | Set `RECALL_RERANK=0` and restart the MCP service |

## Model proxy

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Menu shows proxy Disabled | Not enabled or `providers` empty | Set `modelProxy.enabled: true` and configure at least one provider |
| Menu shows Crashed or startup fails | `classifierModel` missing | Fill the classifier model in Settings when enabling the proxy |
| Client reports connection refused | Proxy not running or wrong port | Confirm Running; read `port` from `~/.config/utility/runtime/proxy.json` and update the client base URL |
| Upstream returns 4xx/5xx | Wrong provider URL, key, or protocol | Check `url`, `apiFormat`, `apiKey`, and `models`; read `token_proxy-token-proxy-local.log` |
| Third-party model missing from picker | Claude Code filters `/v1/models` results | Type `/model <name>` directly |
| Reply has no annotation | `/raw`, classifier requests, tool-call turns, or single JSON object replies | Expected; also check `responseAnnotationEnabled` is `true` |

## RSS and scheduled tasks

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Scheduled task never fires | Disabled, manual mode, or invalid cron | Check `enabled`, `mode`, and the 5-field cron; confirm the app is running |
| Task reports `command not found` | GUI `PATH` lacks Homebrew and similar | Use full paths in commands/scripts or export `PATH` in the script |
| No RSS digest | No feeds or toggle off | Set `rss.daily.enabled: true` and add `rss.feeds`; run `utility rss --digest --fetch` to see errors |
| Many RSS items filtered | Below quality threshold | Check grouped reasons in the digest; adjust `rss.daily.quality.threshold` or `filterTypes` |
| All feeds fail | Network or feed outage | Check network and proxy; exit code 1 prints the reason to stderr |
| Some feeds fail | One or more feeds are temporarily unavailable | The digest is still written with failed counts in a notice block below the title; exit code 1 marks the task failed and notifies; check `~/.cache/utility/rss_daily.log` |

## Data and migration

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Import rejected: snapshot missing or incomplete | Memory scope not exported or snapshot validation failed | Re-export on the source machine with memory selected and let the export finish |
| Import rejected: embedding model mismatch | Target config uses a different embedding model | Switch to the matching model or re-export the snapshot |
| External directories missing after import | Target paths do not exist | Choose destinations during import (`--remap notes=...`) or in the wizard |
| Export aborted | Size, file count, or time limit exceeded | Narrow scopes (e.g. drop `usage`) and retry |
| YAML comments lost after saving Settings | Settings rewrites the whole config | Edit `config.yaml` directly and validate/save via Open Config to keep comments |

## Diagnostic commands

```bash
cat ~/.config/utility/runtime/gateway-edge.json
cat ~/.config/utility/runtime/proxy.json
curl http://127.0.0.1:9001/health
curl http://127.0.0.1:8613/health
lsof -nP -iTCP -sTCP:LISTEN | head
"$(swift build --show-bin-path)/utility" setup-check
```

For deeper investigation, collect the role logs from `~/Library/Logs/Utility/` and `~/.cache/utility/` along with reproduction steps and relevant config snippets (never include API keys).
