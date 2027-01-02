import Carbon
import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate, @unchecked Sendable {
    private let menuBar = MenuBarManager()
    private let meshNotificationBridge = MeshNotificationBridge()
    private let hotkeyManager = HotkeyManager.shared
    let clipboardPanel = ClipboardPanelController()
    lazy var translationPanel = TranslationPanelController()
    private let stageWindow = StageWindowController()

    private let terminationLock = NSLock()
    private var terminateRequested = false
    private var terminationAllowed = false

    /// True from the first quit request until the process exits; blocks restarting children.
    private var isTerminating: Bool {
        terminationLock.lock()
        defer { terminationLock.unlock() }
        return terminateRequested
    }

    func applicationDidFinishLaunching(_: Notification) {
        debugLog("[Utility] Starting up...")
        #if DEBUG
            CursorTrace.installIfRequested()
        #endif

        if !FileManager.default.fileExists(atPath: AppPaths.configFile.path) {
            MainActor.assumeIsolated {
                NSApp.setActivationPolicy(.regular)
                SetupWindowController.shared.runFirstLaunch()
            }
        }

        do { try ConfigManager.shared.load() } catch {
            EventBus.shared.publish(
                AppEvent.notify,
                payload: NotificationPayload(
                    title: L10n.Notify.configLoadFailed, body: error.localizedDescription,
                ))
        }
        if let document = try? WorkspaceStore().load() {
            do {
                try WorkspaceProjectRegistry().sync(workspaces: document.workspaces)
            } catch {
                debugLog("[Workspace] project registry sync failed: \(error.localizedDescription)")
            }
        }
        applyActivationPolicy()
        MainActor.assumeIsolated { AppMainMenu.install() }
        do { try AppDatabase.shared.setup() } catch {
            EventBus.shared.publish(
                AppEvent.notify,
                payload: NotificationPayload(
                    title: L10n.Notify.dbInitFailed, body: error.localizedDescription,
                ))
        }

        NotificationManager.shared.requestAuthorization()
        meshNotificationBridge.start()

        // Force-initialize PanelManager (registers EventBus subscriptions)
        _ = PanelManager.shared
        KeyDispatcher.shared.start()
        MainActor.assumeIsolated {
            EditingShortcutRouter.install()
        }
        TaskScheduler.shared.start()

        // Subscribe to config reload to re-evaluate the MCP service + summary task
        EventBus.shared.subscribe(AppEvent.configDidLoad) { [weak self] in
            self?.onConfigReloaded()
        }

        GatewayResources.logResolution()
        // Everything below shells out to the gateway: install the bundled wheel first
        // (no-op after the first launch of a given version).
        GatewayInstaller.ensureInstalled { [weak self] in
            guard let self, !self.isTerminating else { return }
            let finish = {
                self.startTokenProxy()
                self.startMCPService()
                InternalTasks.syncRSSDaily()
            }
            if MemorySnapshotService.hasPending(configDir: AppPaths.configDir) {
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        _ = try MemorySnapshotService.restorePendingIfNeeded(
                            configDir: AppPaths.configDir,
                            config: ConfigManager.shared.config,
                            log: { debugLog($0) },
                        )
                    } catch {
                        debugLog("[Snapshot] pending restore failed: \(error.localizedDescription)")
                        EventBus.shared.publish(
                            AppEvent.notify,
                            payload: NotificationPayload(
                                title: L10n.Notify.configLoadFailed,
                                body: error.localizedDescription,
                            ),
                        )
                    }
                    DispatchQueue.main.async(execute: finish)
                }
            } else {
                finish()
            }
        }

        registerAllHotkeys()
        installEventHandler()

        if ConfigManager.shared.config.app.showTerminalOnLaunch,
            ConfigManager.shared.config.terminal.enabled
        {
            MainActor.assumeIsolated { WorkspaceCoordinator.shared.showWindow() }
        }

        debugLog("[Utility] Ready")
    }

    /// Stop the children in the background and keep the main thread free: the blocking
    /// `stopAndWait` used to freeze the UI until the SIGTERM grace period expired.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        terminationLock.lock()
        let alreadyAsked = terminateRequested
        terminateRequested = true
        let alreadyReplied = terminationAllowed
        terminationLock.unlock()
        debugLog("[Shutdown] shouldTerminate requested repeated=\(alreadyAsked)")
        // A repeated request rides the pending shutdown; once replied there is nobody left to
        // answer, so quit immediately instead of waiting for a reply that will never come.
        guard !alreadyAsked else {
            debugLog("[Shutdown] shouldTerminate repeated replied=\(alreadyReplied)")
            return alreadyReplied ? .terminateNow : .terminateLater
        }

        for window in sender.windows {
            window.orderOut(nil)
        }
        debugLog("[Shutdown] windows hidden")
        let group = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: group) {
            MCPProcessManager.shared.stopAndWait()
            debugLog("[Shutdown] mcp stopped")
        }
        DispatchQueue.global(qos: .userInitiated).async(group: group) {
            TokenProxyManager.shared.stopAndWait()
            debugLog("[Shutdown] proxy stopped")
        }
        group.notify(queue: .global(qos: .userInitiated)) { [weak self] in
            debugLog("[Shutdown] children stopped")
            self?.replyTermination()
        }
        // A child that never dies must not keep the app alive past the shutdown budget.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 6) { [weak self] in
            debugLog("[Shutdown] budget expired")
            self?.replyTermination()
        }
        return .terminateLater
    }

    private func replyTermination() {
        terminationLock.lock()
        let alreadyReplied = terminationAllowed
        terminationAllowed = true
        terminationLock.unlock()
        debugLog("[Shutdown] reply already=\(alreadyReplied)")
        guard !alreadyReplied else { return }
        DispatchQueue.main.async {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
    }

    func applicationWillTerminate(_: Notification) {
        debugLog("[Shutdown] willTerminate")
        meshNotificationBridge.stop()
        menuBar.terminateAllTasks()
        debugLog("[Shutdown] menu tasks terminated")
        MainActor.assumeIsolated {
            WorkspaceCoordinator.shared.shutdown()
        }
        debugLog("[Shutdown] willTerminate done")
    }

    /// Start MCP Python server if enabled in config.
    private func startMCPService() {
        guard !isTerminating else { return }
        guard ConfigManager.shared.config.mcp?.enabled ?? false else {
            debugLog("[MCP] Disabled by config")
            return
        }
        debugLog("[MCP] Starting service...")
        MCPProcessManager.shared.start()
        InternalTasks.syncSummary()
    }

    /// Start the Token proxy monitor
    private func startTokenProxy() {
        guard !isTerminating else { return }
        guard ConfigManager.shared.config.modelProxy?.enabled ?? false else {
            debugLog("[TokenProxy] Disabled by config")
            return
        }
        debugLog("[TokenProxy] Starting service...")
        TokenProxyManager.shared.start()
    }

    /// Config reload: re-evaluate the MCP service + summary task + Token proxy
    /// Regardless of enabled/disabled or whether the config changed, re-establish state from the current config.
    private func onConfigReloaded() {
        guard !isTerminating else { return }
        let mcpConfig = ConfigManager.shared.config.mcp

        // Token proxy first: internal LLM calls from gateway workers route through it.
        let proxyEnabled = ConfigManager.shared.config.modelProxy?.enabled ?? false
        if proxyEnabled {
            debugLog("[TokenProxy] Restarting with new config...")
            TokenProxyManager.shared.forceRestart()
        } else {
            TokenProxyManager.shared.stop()
        }

        if mcpConfig?.enabled == false {
            // enabled→disabled: stop the service + clear the summary task
            debugLog("[MCP] Disabled by config reload, stopping...")
            MCPProcessManager.shared.stop()
            TaskScheduler.shared.unregisterInternalTask(named: "mcp-summary")
        } else {
            // enabled and the config may have changed: force restart; all new config (port/qdrantPath, etc.)
            // is read in real time in PythonScriptRunner.baseEnvironment() + serverEnvironment
            debugLog("[MCP] Restarting with new config...")
            MCPProcessManager.shared.forceRestart()
            InternalTasks.syncSummary()
        }

        // RSS daily: re-evaluate the built-in task against the new config
        InternalTasks.syncRSSDaily()

        // App shape: hideDockIcon takes effect without a restart
        applyActivationPolicy()
    }

    /// Delegates to `AppActivation`, which keeps the app regular while the main window is open.
    private func applyActivationPolicy() {
        MainActor.assumeIsolated { AppActivation.apply() }
    }

    /// Dock icon click: bring the main window back when nothing is visible.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        MainActor.assumeIsolated {
            if ConfigManager.shared.config.terminal.enabled {
                WorkspaceCoordinator.shared.showWindow()
            } else if let window = AppWindowRegistry.frontmostWindow {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }

    private func registerAllHotkeys() {
        let config = ConfigManager.shared.config

        hotkeyManager.register(hotkey: config.clipboard.hotkey, id: "clip") { [weak self] in
            guard let self else { return }
            EventBus.shared.publish(
                PanelEvent.requestShow, payload: PanelShowRequest(panel: clipboardPanel))
        }

        hotkeyManager.register(hotkey: config.translation.hotkey, id: "tran") { [weak self] in
            guard let self else { return }
            EventBus.shared.publish(
                PanelEvent.requestShow, payload: PanelShowRequest(panel: translationPanel))
        }

        if config.terminal.enabled {
            hotkeyManager.register(hotkey: config.terminal.hotkey, id: "term") {
                Task { @MainActor in
                    WorkspaceCoordinator.shared.toggleWindow()
                }
            }
        }

        hotkeyManager.register(hotkey: config.translation.hotkeyOCR, id: "ocrt") { [weak self] in
            guard let self else { return }
            Task {
                if let text = await OCRService.selectAndRecognize() {
                    await MainActor.run {
                        EventBus.shared.publish(
                            PanelEvent.requestShow,
                            payload: PanelShowRequest(
                                panel: self.translationPanel,
                                context: PanelShowContext(text: text),
                            ),
                        )
                    }
                }
            }
        }
    }

    private func installEventHandler() {
        let eventSpec = [
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed),
            )
        ]
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, _ -> OSStatus in
                let handled = HotkeyManager.shared.handleEvent(event: event)
                return handled ? OSStatus(noErr) : OSStatus(eventNotHandledErr)
            },
            1, eventSpec, nil, nil,
        )
    }
}
