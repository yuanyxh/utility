# Scheduled tasks

Tasks can run on a cron schedule or be triggered manually from the menu bar. Define them in the `tasks` array of `config.yaml`, or edit them in Settings → Scheduled Tasks.

## Task fields

| Field | Description |
| --- | --- |
| `name` | Unique, non-empty task name |
| `trigger` | 5-field cron expression: minute hour day month weekday, e.g. `0 10 * * *` |
| `exec` | Execution content, see execution types |
| `enabled` | Whether enabled, default `true`; disabled tasks can still be run manually |
| `mode` | `cron` (default, runs on schedule and catches up missed runs) or `manual` (menu-triggered only) |

Cron uses the system local timezone. On launch or wake from sleep, the scheduler catches up missed `cron` triggers.

## Execution types

`exec` can be an object `{type, command}` or a string that gets inferred.

| Type | Actual invocation |
| --- | --- |
| `sh` | `/bin/bash -c <command>` |
| `js` | `/usr/bin/osascript -l JavaScript -e <command>` |
| `py` | `/usr/bin/env python3 -c <command>` |
| `shortcuts` | `/usr/bin/shortcuts run <command>` (`command` is the shortcut name) |

String inference rules:

- Ends with `.sh` or contains newlines: `sh`
- Ends with `.js` or contains `Application(`: `js`
- Ends with `.py` or contains `def `, `import `: `py`
- Any other single-line string: `shortcuts` (shortcut name)

Prefer the explicit `{type, command}` form for paths and complex commands.

## Examples

Run a script every day at 18:00:

```yaml
tasks:
  - name: daily-report
    trigger: '0 18 * * *'
    exec:
      type: sh
      command: /Users/example/scripts/daily-report.sh
    enabled: true
    mode: cron
```

Run a shortcut on weekdays at 09:00:

```yaml
tasks:
  - name: morning-shortcut
    trigger: '0 9 * * 1-5'
    exec:
      type: shortcuts
      command: Morning Setup
    enabled: true
    mode: cron
```

A manual-only cleanup task:

```yaml
tasks:
  - name: cleanup-temp
    trigger: ''
    exec:
      type: sh
      command: rm -rf /tmp/example-*
    enabled: true
    mode: manual
```

## Manual runs

Menu bar → Tasks lists every enabled task, including built-in tasks:

- Click a task name to run it
- Click the same running task again to terminate its process
- On completion a success or failure notification appears; failures include an error summary

## Built-in tasks

Built-in tasks are not listed under `tasks`; their feature toggles control them:

| Task | Condition | Behavior |
| --- | --- | --- |
| `mcp-summary` | `mcp.enabled` and `mcp.summaryEnabled` | Runs the daily memory summary at `mcp.summaryHour`; log in `~/.cache/utility/summarize.log` |
| `rss-daily` | `rss.daily.enabled` | Runs `utility rss --digest --fetch` on `rss.daily.cron`; empty cron means manual only |

## Environment and PATH notes

- Task processes inherit the GUI environment Utility launched with; `PATH` does not include Homebrew and similar directories. Use **full paths** for external executables (e.g. `/opt/homebrew/bin/claude`) or set `PATH` at the top of your script
- `sh` tasks do not inherit private environment variables of the MCP or proxy processes; pass explicit parameters or configuration when calling model services
- Task run state is stored in `~/.config/utility/data.sqlite` for catch-up decisions and menu status

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| Task never fires | Confirm `enabled: true`, `mode: cron`, a valid 5-field cron, and that the app is running |
| Task reports `command not found` | Use full paths or export `PATH` in the script |
| Task fires repeatedly at once | Check for duplicate user and built-in task names |
