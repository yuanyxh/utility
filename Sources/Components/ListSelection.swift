import Cocoa

/// Ignores clicks on empty list space; AppKit would otherwise clear the selection
/// while the store-backed selection state stays unchanged, so the row lost its style.
class PersistentSelectionTableView: NSTableView {
    var dragImageBuilder: ((Int, NSPoint, NSSize) -> NSImage?)?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard row(at: point) >= 0 else { return }
        super.mouseDown(with: event)
    }

    /// View-based cells with custom subviews do not supply a drag image by default.
    override func dragImageForRows(
        with dragRows: IndexSet, tableColumns: [NSTableColumn], event dragEvent: NSEvent,
        offset dragImageOffset: UnsafeMutablePointer<NSPoint>,
    ) -> NSImage {
        guard dragRows.count == 1, let row = dragRows.first, let builder = dragImageBuilder
        else {
            return super.dragImageForRows(
                with: dragRows, tableColumns: tableColumns, event: dragEvent,
                offset: dragImageOffset,
            )
        }
        let click = convert(dragEvent.locationInWindow, from: nil)
        let rowFrame = rect(ofRow: row)
        let localY = isFlipped ? click.y - rowFrame.minY : rowFrame.maxY - click.y
        let local = NSPoint(
            x: min(max(click.x - rowFrame.minX, 0), rowFrame.width),
            y: min(max(localY, 0), rowFrame.height),
        )
        guard let image = builder(row, local, rowFrame.size) else {
            return super.dragImageForRows(
                with: dragRows, tableColumns: tableColumns, event: dragEvent,
                offset: dragImageOffset,
            )
        }
        dragImageOffset.pointee = .zero
        return image
    }
}
