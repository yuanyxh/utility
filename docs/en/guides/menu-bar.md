# Menu bar and network speed

The menu bar item shows network speed and provides shortcuts to every feature.

## Network speed

- Two lines update every 2 seconds: `↑` upload and `↓` download
- Only the physical interface carrying the default route is counted, so VPN and container interfaces are not double-counted
- Shows `0.00B` when idle; units step through B / KB / MB / GB in base 1000
- Hold `Command` and drag to move the item within the menu bar (system behavior; position is remembered)

## Menu items

Click the speed area to open the menu:

| Item | Action |
| --- | --- |
| Settings… | Open Settings (`⌘,`) |
| Auto-start | Launch Utility at login |
| MCP Service | Shows service state; submenu offers Restart Service and Qdrant, notes, and model cache paths; shows Degraded/Crashed when abnormal |
| Model Proxy | Shows proxy state; switch the default upstream provider; shows today's token usage and request stats |
| Terminal | Open or front the terminal workspace |
| RSS | Shows unread count; submenu offers Fetch and All Read |
| Tasks | Lists every enabled task; click to run or terminate |
| Clear Board | Clear clipboard history |
| Quit | Gracefully stop Python subprocesses and quit (`⌘Q`) |

## App shape

| Key | Default | Behavior |
| --- | --- | --- |
| `app.hideDockIcon` | `false` | When `true`, closing the terminal window switches to a menu-bar-only app (no Dock icon or main menu); opening or minimizing the window returns to a regular app so the menu bar and `Cmd+Tab` work |
| `app.showTerminalOnLaunch` | `true` | Open the terminal workspace after launch |
| Auto-start (menu item) | — | Toggles launch at login |

By default Utility runs as a regular app with a Dock icon, main menu, and the terminal window as the main window. Clicking the Dock icon restores the terminal window or fronts an existing window.

## Language

The UI, prompt language, and MCP tool description language follow `general.language` (`zh`, `en`, or empty to follow the system). Switching language refreshes titles immediately without restarting.

## Quitting

`⌘Q` or Quit first stops the model proxy, MCP role processes, and the project graph indexer, waiting for children to exit before terminating. Running tmux terminal sessions are unaffected and can be restored on the next launch.
