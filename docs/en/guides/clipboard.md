# Clipboard history

Utility records copied text, files, images, and rich HTML in the background, and lets you recall and paste them with a global hotkey.

## Usage

1. Press `cmd+shift+c` (configurable via `clipboard.hotkey`) to open the clipboard panel
2. The panel appears near the mouse's screen quadrant, with the newest item at the top
3. Use `↑` / `↓` to select an item and press `Enter` to paste it into the app that was active before the panel opened and close it
4. Press `Esc` to close

After a paste, that item moves to the top of the list.

## What gets recorded

| Copied content | How it is stored |
| --- | --- |
| Plain text | Text content and source app |
| Files or folders | Paths; copying several files is stored as one batch |
| Images (copy image in a browser, screenshots, etc.) | Saved as a PNG file and stored by path |
| Rich web text (HTML) | HTML plus a plain-text preview |

Content copied from excluded apps is ignored. `SecurityAgent` and `KeychainAccess` are excluded by default; add more via Settings → Clipboard using the app picker.

## Configuration

| Key | Default | Description |
| --- | --- | --- |
| `clipboard.maxDays` | `3` | Entries older than this many days are purged |
| `clipboard.excludeApps` | `['SecurityAgent', 'KeychainAccess']` | Source apps never recorded |
| `clipboard.hotkey` | `cmd+shift+c` | Panel hotkey; restart required |
| `clipboard.pollInterval` | `0.3` | Pasteboard poll interval in seconds |

Example:

```yaml
clipboard:
  maxDays: 7
  excludeApps:
    - SecurityAgent
    - KeychainAccess
    - 1Password
  hotkey: option+v
```

## Notes

- The panel and history live in the local database `~/.config/utility/data.sqlite`; image files are in `~/.cache/utility/clip/`
- Menu bar → Clear Board clears the history
- History is never uploaded automatically; data leaves the machine only when you paste it or use an AI feature
- Restart the app after changing the hotkey
