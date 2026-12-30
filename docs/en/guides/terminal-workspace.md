# Terminal workspace

The terminal workspace has a workspace list on the left, a main terminal, and a multi-session sub-terminal area. All sessions are managed by tmux over a private socket, so they keep running after the app quits and reattach automatically next time.

## Prerequisites

Install tmux:

```bash
brew install tmux
```

Without tmux, opening the terminal window shows an empty-state message and sends one system notification.

## Show and hide

- Press `option+space` (`terminal.hotkey`) to show or hide the terminal window
- Or choose Terminal from the menu bar
- Opens automatically on launch by default (`app.showTerminalOnLaunch: true`)
- With `app.hideDockIcon: true`, the app hides its Dock icon and becomes menu-bar-only after the terminal window closes; while a window is open the Dock icon and `Cmd+Tab` remain available

## Workspaces

A workspace groups terminal sessions and has its own working directory.

| Action | How |
| --- | --- |
| Switch workspace | Click in the workspace list on the left |
| Create workspace | "New Workspace" at the bottom of the list; you can pick several directories at once |
| Rename | Choose Rename in the workspace list |
| Remove | Choose Remove; ends that workspace's terminal sessions without deleting files on disk |
| Reorder | Drag items in the workspace list |
| Online status | A green dot appears on the right of a workspace row while its main terminal foreground process is the configured Agent CLI command |
| New sub-terminal | `+` in the sub-terminal area |
| Close sub-terminal | `×` on a sub-terminal row; ends its process |

The same directory cannot be added twice. Workspaces and layout are stored in `~/.config/utility/workspaces.json`; session metadata is stored in `~/.config/utility/terminal-sessions.json`.

A workspace's project path is registered automatically in `~/.config/utility/projects.json` on launch, first load, and workspace add/remove, for use by the project graph and `project_lookup` / `project_impact`.

## Terminal interaction

| Action | Effect |
| --- | --- |
| `⌘←` / `⌘→` | Move to line start / end |
| `⇧⌘←` / `⇧⌘→` | Move and extend selection |
| Drag mouse | Local text selection |
| Scroll wheel | Enters tmux copy-mode in a plain shell; full-screen TUIs receive mouse wheel events |
| Click notification | Opens the session that emitted it |

The sub-terminal status bar shows the current git branch; in detached HEAD it shows the short commit hash, refreshed on workspace switch and window focus.

## Notifications

The terminal only shows a system notification for explicit notification signals (OSC 9 / 777) from programs; it never guesses task completion from quiet output:

- At most one notification per session every 3 seconds
- A notification is suppressed only when the emitting session itself has focus
- Sessions not mounted in the current window still emit notifications while running in the background over a tmux pipe

## Session restore

- Quitting the app detaches from tmux; sessions keep running in the background
- On restart the app restores from `terminal-sessions.json` and live sessions; a missing main terminal is recreated, sub-terminals reattach in saved order
- Set `terminal.restoreSessions: false` to disable restoring

## Configuration

| Key | Default | Description |
| --- | --- | --- |
| `terminal.enabled` | `true` | Enable the terminal workspace |
| `terminal.hotkey` | `option+space` | Show/hide hotkey; restart required |
| `terminal.shell` | `''` | Shell executable; empty uses `$SHELL` |
| `terminal.workingDirectory` | `''` | Initial directory; empty uses home |
| `terminal.fontSize` | `12` | Font size |
| `terminal.maxSessions` | `20` | Maximum sessions |
| `terminal.restoreSessions` | `true` | Restore sessions on restart |
| `terminal.alwaysOnTop` | `false` | Keep the terminal window above others; restart required |
| `workspace.agentCli` | `''` | Agent command run by Mesh `service_start` |

## Working with Agent Mesh

After enabling the workspace protocol, each workspace registers as a service card so other workspaces or remote agents can deliver tasks and start a session:

```bash
utility workspace enable --workspace <id> --start-command '/opt/homebrew/bin/claude --continue'
```

The start command runs only when remotely starting a new session; clicking a workspace locally always opens a plain shell. See [Workspace collaboration](agent-mesh.md).

## FAQ

| Symptom | Cause and fix |
| --- | --- |
| Window says tmux is missing | Install tmux and reopen the terminal window |
| Window hides while typing | `option+space` may conflict with input methods or the space key; choose another hotkey in Settings and restart |
| Terminal window gets covered | Enable `terminal.alwaysOnTop` and restart |
| All windows disappear after closing the terminal | Expected when `app.hideDockIcon: true`; press the hotkey or click the Dock icon to restore |
