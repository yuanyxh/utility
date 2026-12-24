import Foundation

@MainActor
final class WorkspaceProtocolWatcher {
    private let controller: WorkspaceDocumentController
    private let interval: TimeInterval
    private var timer: Timer?

    var onChanged: (() -> Void)?

    init(controller: WorkspaceDocumentController, interval: TimeInterval = 2) {
        self.controller = controller
        self.interval = interval
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) {
            [weak self] _ in
            Task { @MainActor in self?.pollNow() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func pollNow() {
        if controller.reloadProtocols() {
            onChanged?()
        }
    }
}
