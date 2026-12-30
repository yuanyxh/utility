import Cocoa

@MainActor
final class WorkspaceWindowRouter {
    var onSelectWorkspace: ((String) -> Void)?
    var onCreateWorkspace: (([String]) -> Void)?
    var onRenameWorkspace: ((String, String) -> Void)?
    var onRemoveWorkspace: ((String) -> Void)?
    var onReorderWorkspace: (([String]) -> Void)?
    var onRefreshRequested: (() -> Void)?
    var onAddSubSession: (() -> Void)?
    var onSelectSubSession: ((String) -> Void)?
    var onCloseSubSession: ((String) -> Void)?
    var onLayoutChanged: ((WindowLayout) -> Void)?
    var stateProvider: () -> WorkspaceState = {
        WorkspaceState(document: WorkspaceDocument(), sessions: [], mainView: nil, subView: nil)
    }
    var restoreHandler: () -> Void = {}
    var mountHandler: () -> Void = {}
    var onWindowCreated: ((WorkspaceWindowController) -> Void)?
    var isTmuxAvailable: () -> Bool = { TmuxBackend.isAvailable() }

    weak var observer: WorkspaceStateObserving?
    private(set) var windowController: WorkspaceWindowController?

    var window: NSWindow? { windowController?.window }

    func ensureWindow() -> WorkspaceWindowController {
        if let windowController { return windowController }
        let controller = WorkspaceWindowController()
        controller.onSelectWorkspace = { [weak self] id in self?.onSelectWorkspace?(id) }
        controller.onCreateWorkspace = { [weak self] paths in self?.onCreateWorkspace?(paths) }
        controller.onRenameWorkspace = { [weak self] id, name in
            self?.onRenameWorkspace?(id, name)
        }
        controller.onRemoveWorkspace = { [weak self] id in self?.onRemoveWorkspace?(id) }
        controller.onReorderWorkspace = { [weak self] ids in self?.onReorderWorkspace?(ids) }
        controller.onRefreshRequested = { [weak self] in self?.onRefreshRequested?() }
        controller.onAddSubSession = { [weak self] in self?.onAddSubSession?() }
        controller.onSelectSubSession = { [weak self] id in self?.onSelectSubSession?(id) }
        controller.onCloseSubSession = { [weak self] id in self?.onCloseSubSession?(id) }
        controller.onLayoutChanged = { [weak self] layout in self?.onLayoutChanged?(layout) }
        controller.window?.layoutIfNeeded()
        observer = controller
        windowController = controller
        onWindowCreated?(controller)
        return controller
    }

    func showWindow() {
        AppActivation.setMainWindowActive(true)
        let controller = ensureWindow()
        controller.wantsVisible = true
        controller.window?.makeKeyAndOrderFront(nil)
        controller.window?.layoutIfNeeded()
        restoreHandler()
        var current = stateProvider()
        if current.mainSession == nil, isTmuxAvailable() {
            mountHandler()
            current = stateProvider()
        }
        controller.reload(state: current)
        if current.mainSession == nil, !isTmuxAvailable() {
            controller.showEmptyState(message: L10n.Terminal.tmuxMissingBody)
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        controller.focusTerminalIfNeeded()
    }

    func toggleWindow() {
        let controller = ensureWindow()
        guard let window = controller.window else { return }
        if window.isVisible, window.isKeyWindow {
            controller.wantsVisible = false
            debugLog(
                "[Workspace] window hidden by hotkey responder=\(String(describing: window.firstResponder))",
            )
            window.orderOut(nil)
            AppActivation.setMainWindowActive(false)
        } else {
            showWindow()
        }
    }
}
