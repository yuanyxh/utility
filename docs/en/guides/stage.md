# Stage

Stage is a small always-present window at the bottom-left corner of the screen for staging files, text, or links and dragging them into any app.

## Usage

1. Drag a file, selected text, link, or image from Finder, a browser, or any app
2. Drop it onto the Stage window at the bottom-left corner; the item is added to the list
3. Drag any item from Stage into a target app (Finder, editor, chat window, etc.)
4. After a successful drag-out the item is removed from the list; click Clear at the top-right to empty the list

Supported drop content: files and folders (multi-select becomes one batch), images, web HTML, and plain text.

## Drag-out behavior

| Key | Default | Description |
| --- | --- | --- |
| `stage.moveOnDragOut` | `true` | Allow Finder to move the source file on drag-out; `false` copies only |

Either way, the item is removed from the Stage list after a successful drag-out.

## Example

```yaml
stage:
  moveOnDragOut: false
```

## Notes

- Stage is not part of the floating panel stack and never steals focus
- Drag detection uses a global mouse event monitor rather than window drag callbacks, so dragging from any app works
- Staged items stay local and never go through the network
