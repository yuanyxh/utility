import Cocoa

/// Global panel manager — the hub, the only place that calls a panel's showPanel/closePanel
/// Receives requestShow/requestClose/requestPaste events via pub/sub
public final class PanelManager {
    public static let shared = PanelManager()

    private var stack: [PanelProtocol] = []
    private var observers: [String: [NSObjectProtocol]] = [:]
    private let lock = NSLock()

    private init() {
        EventBus.shared.subscribe(PanelEvent.requestShow) { [weak self] payload in
            let dict = payload as? [String: Any]
            let panel = dict?["panel"] as? PanelProtocol ?? payload as? PanelProtocol
            guard let self, let panel else { return }
            onRequestShow(panel, context: dict)
        }
        EventBus.shared.subscribe(PanelEvent.requestClose) { [weak self] payload in
            guard let self, let panel = payload as? PanelProtocol else { return }
            onRequestClose(panel)
        }
        EventBus.shared.subscribe(PanelEvent.requestPaste) { [weak self] payload in
            guard let self, let panel = payload as? PanelProtocol else { return }
            onRequestPaste(panel)
        }
    }

    // MARK: - Request handlers

    private func onRequestShow(_ panel: PanelProtocol, context: [String: Any]?) {
        lock.lock()
        stack.removeAll { $0.panelID == panel.panelID }
        stack.append(panel)
        lock.unlock()

        if let window = panel.panelWindow {
            observe(window: window, for: panel.panelID)
        }
        panel.showPanel(context: context)
    }

    private func onRequestClose(_ panel: PanelProtocol) {
        let target = externalRestoreTarget(panel)
        remove(panel.panelID)
        if let target {
            // Activate first so no workspace window grabs key while the panel goes away.
            restore(to: target)
            panel.closePanel()
            return
        }
        panel.closePanel()
        hideIfEmpty()
    }

    private func onRequestPaste(_ panel: PanelProtocol) {
        let target = externalRestoreTarget(panel)
        lock.lock()
        let idx = stack.firstIndex(where: { $0.panelID == panel.panelID })
        let nextPanel: PanelProtocol? = (idx ?? 0) > 0 ? stack[(idx ?? 0) - 1] : nil
        lock.unlock()

        remove(panel.panelID)
        if let target {
            restore(to: target)
            panel.closePanel()
            schedulePaste(attempts: 9)
            return
        }
        panel.closePanel()
        if nextPanel != nil {
            cgEventPaste()
            hideIfEmpty()
        } else {
            finishPaste()
        }
    }

    /// The app that opened the panel, when it is not utility itself.
    private func externalRestoreTarget(_ panel: PanelProtocol) -> NSRunningApplication? {
        guard let app = panel.restoreTargetApplication, !app.isTerminated else {
            return nil
        }
        return app
    }

    private func restore(to app: NSRunningApplication) {
        _ = app.activate(options: [])
    }

    /// Paste into the tool window when staying in-app, else into the previous app.
    private func finishPaste() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if AppWindowRegistry.hasVisibleWindow, NSApplication.shared.isActive,
                    let target = AppWindowRegistry.frontmostWindow
                {
                    target.makeKeyAndOrderFront(nil)
                    // firstResponder may not handle paste: (terminal, web view);
                    // sendAction to it raises unrecognized selector, so walk the chain.
                    let paste = #selector(NSText.paste(_:))
                    if target.firstResponder?.tryToPerform(paste, with: nil) == true { return }
                    _ = NSApp.sendAction(paste, to: nil, from: nil)
                    return
                }
                if !AppWindowRegistry.hasVisibleWindow {
                    NSApplication.shared.hide(nil)
                }
                schedulePaste(attempts: 9)
            }
        }
    }

    // MARK: - State

    /// 是否有面板正在显示 —— 定时自动弹前用它避开「用户正在用的面板」。
    var hasVisiblePanel: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stack.contains { $0.isPanelVisible }
    }

    // MARK: - Internal

    private func remove(_ panelID: String) {
        unobserve(panelID)
        lock.lock()
        stack.removeAll { $0.panelID == panelID }
        lock.unlock()
    }

    private func hideIfEmpty() {
        lock.lock()
        let empty = stack.isEmpty
        lock.unlock()
        guard empty else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                // Keep persistent tool windows visible; hiding would take them
                // away when paste targets the previous app.
                if AppWindowRegistry.hasVisibleWindow {
                    if NSApplication.shared.isActive {
                        AppWindowRegistry.frontmostWindow?.makeKeyAndOrderFront(nil)
                    }
                    return
                }
                NSApplication.shared.hide(nil)
            }
        }
    }

    // MARK: - Window focus tracking

    private func observe(window: NSWindow, for panelID: String) {
        unobserve(panelID)
        let becomeKey = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window, queue: .main,
        ) { [weak self] _ in
            self?.lock.lock()
            if let i = self?.stack.firstIndex(where: { $0.panelID == panelID }) {
                let p = self?.stack.remove(at: i)
                if let p { self?.stack.append(p) }
            }
            self?.lock.unlock()
        }
        let resignKey = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: window, queue: .main,
        ) { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async {
                let keyWin = NSApplication.shared.keyWindow
                self.lock.lock()
                let ours = self.stack.contains { $0.panelWindow === keyWin }
                self.lock.unlock()
                if !ours {
                    self.lock.lock()
                    let closable = self.stack.filter(\.closesOnResignKey)
                    self.lock.unlock()
                    for panel in closable {
                        self.remove(panel.panelID)
                        panel.closePanel()
                    }
                    self.hideIfEmpty()
                }
            }
        }
        observers[panelID] = [becomeKey, resignKey]
    }

    private func unobserve(_ panelID: String) {
        for o in observers.removeValue(forKey: panelID) ?? [] {
            NotificationCenter.default.removeObserver(o)
        }
    }

    // MARK: - KeyDispatcher

    func dispatchKey(_ event: NSEvent) -> Bool {
        lock.lock()
        let panels = stack.reversed().filter(\.isPanelVisible)
        lock.unlock()
        for panel in panels {
            if panel.handleKeyEvent(event) {
                return true
            }
        }
        return false
    }
}
