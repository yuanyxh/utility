import Cocoa

@MainActor
final class WorkspaceSidebarView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private static let rowPasteboardType = NSPasteboard.PasteboardType("utility.workspace-row")

    var onSelect: ((String) -> Void)?
    var onCreate: (() -> Void)?
    var onRename: ((String, String) -> Void)?
    var onRemove: ((String) -> Void)?
    var onReorder: (([String]) -> Void)?

    private let titleLabel = NSTextField(labelWithString: "")
    private let addButton = PointerButton()
    private let tableView = PersistentSelectionTableView()
    private let scrollView = OverlayScrollView()
    private var workspaces: [Workspace] = []
    private var selectedID: String?
    private var onlineWorkspaceIDs: Set<String> = []
    private var isUpdatingSelection = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = VSTheme.sidebarBackground.cgColor
        setup()
        NotificationCenter.default.addObserver(
            self, selector: #selector(onLanguageChanged),
            name: L10n.languageDidChange, object: nil,
        )
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(onWindowKeyChanged(_:)), name: name, object: nil,
            )
        }
    }

    required init?(coder _: NSCoder) {
        nil
    }

    func reload(
        workspaces: [Workspace], selectedID: String?, onlineWorkspaceIDs: Set<String>,
    ) {
        self.workspaces = workspaces
        self.selectedID = selectedID
        self.onlineWorkspaceIDs = onlineWorkspaceIDs
        isUpdatingSelection = true
        tableView.reloadData()
        if let selectedID, let index = workspaces.firstIndex(where: { $0.id == selectedID }) {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            tableView.scrollRowToVisible(index)
        } else {
            tableView.deselectAll(nil)
        }
        isUpdatingSelection = false
        refreshVisibleRowStyles()
    }

    // MARK: - UI

    private func setup() {
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = VSTheme.text
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addButton.image = NSImage(
            systemSymbolName: "plus", accessibilityDescription: L10n.Workspace.create,
        )
        addButton.contentTintColor = VSTheme.text
        addButton.isBordered = false
        addButton.target = self
        addButton.action = #selector(newWorkspace)
        addButton.translatesAutoresizingMaskIntoConstraints = false

        let column = NSTableColumn(identifier: .init("workspace"))
        column.width = 220
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 52
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.focusRingType = .none
        tableView.intercellSpacing = .zero
        tableView.allowsEmptySelection = false
        tableView.selectionHighlightStyle = .none
        tableView.registerForDraggedTypes([Self.rowPasteboardType])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        tableView.draggingDestinationFeedbackStyle = .gap
        tableView.dragImageBuilder = { [weak self] row, click, size in
            guard let self, self.workspaces.indices.contains(row) else { return nil }
            return self.dragImage(for: self.workspaces[row], click: click, size: size)
        }
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(renameClicked)
        tableView.translatesAutoresizingMaskIntoConstraints = false

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(addButton)
        addSubview(scrollView)

        NSLayoutConstraint.activate([
            addButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            addButton.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            addButton.widthAnchor.constraint(equalToConstant: 20),
            addButton.heightAnchor.constraint(equalToConstant: 20),

            titleLabel.leadingAnchor.constraint(equalTo: addButton.trailingAnchor, constant: 6),
            titleLabel.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: addButton.bottomAnchor, constant: 8),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        onLanguageChanged()
    }

    @objc private func onLanguageChanged() {
        titleLabel.stringValue = L10n.Workspace.title
        addButton.toolTip = L10n.Workspace.create
        tableView.reloadData()
        refreshVisibleRowStyles()
    }

    @objc private func onWindowKeyChanged(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === self.window else { return }
        for row in 0..<workspaces.count {
            tableView.rowView(atRow: row, makeIfNecessary: false)?.needsDisplay = true
        }
    }

    private func refreshVisibleRowStyles() {
        for row in 0..<workspaces.count {
            guard
                let rowView = tableView.rowView(atRow: row, makeIfNecessary: false)
                    as? WorkspaceTableRowView
            else { continue }
            let workspace = workspaces[row]
            let selected = workspace.id == selectedID
            rowView.configure(selected: selected)
            guard
                let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false)
                    as? WorkspaceRowView
            else { continue }
            cell.configure(
                with: workspace, selected: selected,
                online: onlineWorkspaceIDs.contains(workspace.id),
            )
        }
    }

    private func dragImage(for workspace: Workspace, click: NSPoint, size: NSSize) -> NSImage {
        let width = max(size.width, 1)
        let height = max(size.height, 1)
        let anchor = NSPoint(
            x: min(max(click.x, 0), width),
            y: min(max(click.y, 0), height),
        )
        let imageWidth = max(width, 2 * max(anchor.x, width - anchor.x))
        let imageHeight = max(height, 2 * max(anchor.y, height - anchor.y))
        let content = WorkspaceRowFormatter.content(for: workspace)
        let online = onlineWorkspaceIDs.contains(workspace.id)
        return NSImage(
            size: NSSize(width: imageWidth, height: imageHeight), flipped: true,
        ) { _ in
            let rowRect = NSRect(
                x: imageWidth / 2 - anchor.x, y: imageHeight / 2 - anchor.y,
                width: width, height: height,
            )
            VSTheme.selectionActive.withAlphaComponent(0.96).setFill()
            NSBezierPath(
                roundedRect: rowRect.insetBy(dx: 6, dy: 2), xRadius: 4, yRadius: 4,
            ).fill()

            let dotSize: CGFloat = 8
            let trailingInset: CGFloat = 12
            let textRight = rowRect.maxX - trailingInset - dotSize - 8
            let textWidth = max(textRight - (rowRect.minX + 12), 0)
            let nameStyle = NSMutableParagraphStyle()
            nameStyle.lineBreakMode = .byTruncatingTail
            let pathStyle = NSMutableParagraphStyle()
            pathStyle.lineBreakMode = .byTruncatingMiddle
            (content.name as NSString).draw(
                in: NSRect(
                    x: rowRect.minX + 12, y: rowRect.minY + 9,
                    width: textWidth, height: 16,
                ),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                    .foregroundColor: VSTheme.selectionText,
                    .paragraphStyle: nameStyle,
                ],
            )
            (content.path as NSString).draw(
                in: NSRect(
                    x: rowRect.minX + 12, y: rowRect.minY + 27,
                    width: textWidth, height: 14,
                ),
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .foregroundColor: VSTheme.selectionText,
                    .paragraphStyle: pathStyle,
                ],
            )
            if online {
                let dotRect = NSRect(
                    x: rowRect.maxX - trailingInset - dotSize,
                    y: rowRect.midY - dotSize / 2,
                    width: dotSize, height: dotSize,
                )
                VSTheme.success.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            }
            return true
        }
    }

    // MARK: - Actions

    @objc private func newWorkspace() {
        onCreate?()
    }

    @objc private func renameClicked() {
        let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        guard workspaces.indices.contains(row) else { return }
        promptRename(workspaces[row])
    }

    @objc private func renameFromMenu() {
        guard workspaces.indices.contains(tableView.selectedRow) else { return }
        promptRename(workspaces[tableView.selectedRow])
    }

    @objc private func removeFromMenu() {
        guard workspaces.indices.contains(tableView.selectedRow) else { return }
        confirmRemove(workspaces[tableView.selectedRow])
    }

    private func promptRename(_ workspace: Workspace) {
        let alert = NSAlert()
        alert.messageText = L10n.Workspace.renameTitle
        alert.addButton(withTitle: L10n.Workspace.rename)
        alert.addButton(withTitle: L10n.Workspace.cancel)
        let field = NSTextField(string: workspace.name)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        onRename?(workspace.id, name)
    }

    private func confirmRemove(_ workspace: Workspace) {
        let count = (workspace.mainSessionID == nil ? 0 : 1) + workspace.subSessionIDs.count
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.Workspace.removeConfirmTitle
        alert.informativeText = L10n.Workspace.removeConfirmBody(count: count)
        alert.addButton(withTitle: L10n.Workspace.remove)
        alert.addButton(withTitle: L10n.Workspace.cancel)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        onRemove?(workspace.id)
    }

    // MARK: - Context menu

    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        let rename = NSMenuItem(
            title: L10n.Workspace.rename, action: #selector(renameFromMenu), keyEquivalent: "",
        )
        rename.target = self
        menu.addItem(rename)
        let remove = NSMenuItem(
            title: L10n.Workspace.remove, action: #selector(removeFromMenu), keyEquivalent: "",
        )
        remove.target = self
        menu.addItem(remove)
        return menu
    }()

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = tableView.row(at: tableView.convert(point, from: self))
        guard row >= 0 else { return nil }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        return contextMenu
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in _: NSTableView) -> Int {
        workspaces.count
    }

    func tableView(
        _ tableView: NSTableView, viewFor _: NSTableColumn?, row: Int,
    ) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("workspace-row")
        let rowView =
            tableView.makeView(withIdentifier: identifier, owner: self)
            as? WorkspaceRowView ?? WorkspaceRowView()
        rowView.identifier = identifier
        let workspace = workspaces[row]
        rowView.configure(
            with: workspace,
            selected: workspace.id == selectedID,
            online: onlineWorkspaceIDs.contains(workspace.id),
        )
        return rowView
    }

    func tableView(_: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        guard workspaces.indices.contains(row) else { return nil }
        let rowView = WorkspaceTableRowView()
        rowView.configure(selected: workspaces[row].id == selectedID)
        return rowView
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !isUpdatingSelection else { return }
        let row = tableView.selectedRow
        if workspaces.indices.contains(row) {
            let id = workspaces[row].id
            guard id != selectedID else { return }
            onSelect?(id)
        } else {
            restoreStateSelection()
        }
    }

    private func restoreStateSelection() {
        guard let selectedID,
            let index = workspaces.firstIndex(where: { $0.id == selectedID })
        else { return }
        isUpdatingSelection = true
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        isUpdatingSelection = false
    }

    // MARK: - Drag reorder

    func tableView(_: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard workspaces.indices.contains(row) else { return nil }
        let item = NSPasteboardItem()
        item.setString(workspaces[row].id, forType: Self.rowPasteboardType)
        return item
    }

    func tableView(
        _ tableView: NSTableView, draggingSession session: NSDraggingSession,
        willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet,
    ) {
        guard let window = tableView.window, let row = rowIndexes.first,
            workspaces.indices.contains(row)
        else { return }
        let point = tableView.convert(
            window.convertPoint(fromScreen: screenPoint), from: nil,
        )
        let rowFrame = tableView.rect(ofRow: row)
        let localY = tableView.isFlipped ? point.y - rowFrame.minY : rowFrame.maxY - point.y
        let click = NSPoint(
            x: min(max(point.x - rowFrame.minX, 0), rowFrame.width),
            y: min(max(localY, 0), rowFrame.height),
        )
        let image = dragImage(for: workspaces[row], click: click, size: rowFrame.size)
        let frame = NSRect(
            x: point.x - image.size.width / 2, y: point.y - image.size.height / 2,
            width: image.size.width, height: image.size.height,
        )
        session.enumerateDraggingItems(
            options: [], for: tableView, classes: [NSPasteboardItem.self], searchOptions: [:],
        ) { item, _, _ in
            item.setDraggingFrame(frame, contents: image)
        }
    }

    func tableView(
        _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation,
    ) -> NSDragOperation {
        guard info.draggingSource as? NSTableView === tableView,
            info.draggingPasteboard.string(forType: Self.rowPasteboardType) != nil
        else { return [] }
        if dropOperation == .on {
            tableView.setDropRow(row, dropOperation: .above)
        }
        return .move
    }

    func tableView(
        _: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
        dropOperation _: NSTableView.DropOperation,
    ) -> Bool {
        guard let id = info.draggingPasteboard.string(forType: Self.rowPasteboardType),
            let sourceIndex = workspaces.firstIndex(where: { $0.id == id })
        else { return false }
        var target = row
        if sourceIndex < target { target -= 1 }
        guard target != sourceIndex, let onReorder else { return false }
        var ordered = workspaces
        let moved = ordered.remove(at: sourceIndex)
        ordered.insert(moved, at: min(max(target, 0), ordered.count))
        onReorder(ordered.map(\.id))
        return true
    }
}

// MARK: - Row chrome

@MainActor
private final class WorkspaceTableRowView: PointerRowView {
    private var isBoundSelected = false

    override var isSelectionHighlighted: Bool { isBoundSelected }

    func configure(selected: Bool) {
        isBoundSelected = selected
        needsDisplay = true
        reapplySelectionStyle()
    }

    override func drawSelection(in _: NSRect) {}

    override func drawBackground(in _: NSRect) {
        guard isBoundSelected else { return }
        let color =
            window?.isKeyWindow == true
            ? VSTheme.selectionActive : VSTheme.selectionInactive
        color.setFill()
        NSBezierPath(
            roundedRect: bounds.insetBy(dx: 6, dy: 2), xRadius: 4, yRadius: 4,
        ).fill()
    }
}

@MainActor
private final class WorkspaceRowView: NSTableCellView {
    private let nameLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")
    private let statusDot = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        nameLabel.font = .systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = VSTheme.text
        nameLabel.lineBreakMode = .byTruncatingTail
        pathLabel.font = .systemFont(ofSize: 11)
        pathLabel.textColor = VSTheme.secondaryText
        pathLabel.lineBreakMode = .byTruncatingMiddle

        statusDot.wantsLayer = true
        statusDot.layer?.backgroundColor = VSTheme.success.cgColor
        statusDot.layer?.cornerRadius = 4
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.isHidden = true

        for label in [nameLabel, pathLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        addSubview(statusDot)
        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: statusDot.leadingAnchor, constant: -8,
            ),
            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 9),

            pathLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            pathLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: statusDot.leadingAnchor, constant: -8,
            ),
            pathLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),

            statusDot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            statusDot.centerYAnchor.constraint(equalTo: centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 8),
            statusDot.heightAnchor.constraint(equalToConstant: 8),
        ])
    }

    required init?(coder _: NSCoder) {
        nil
    }

    func configure(with workspace: Workspace, selected: Bool, online: Bool) {
        let content = WorkspaceRowFormatter.content(for: workspace)
        nameLabel.stringValue = content.name
        pathLabel.stringValue = content.path
        pathLabel.toolTip = content.path
        if selected {
            nameLabel.textColor = VSTheme.selectionText
            pathLabel.textColor = VSTheme.selectionText
        } else {
            nameLabel.textColor = VSTheme.text
            pathLabel.textColor = content.exists ? VSTheme.secondaryText : VSTheme.error
        }
        statusDot.isHidden = !online
    }
}

private enum WorkspaceRowFormatter {
    static func content(for workspace: Workspace) -> (name: String, path: String, exists: Bool) {
        let projectSummary = ScannerConfig(projectPath: workspace.path).projectSummary
        let basePath = workspace.path
        let path = projectSummary.isEmpty ? basePath : "\(basePath) · \(projectSummary)"
        return (
            name: workspace.name,
            path: path,
            exists: FileManager.default.fileExists(atPath: basePath),
        )
    }
}
