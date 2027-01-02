import Foundation

private struct IncomingNotification: Decodable {
    let title: String
    let body: String
    let dedupKey: String?

    enum CodingKeys: String, CodingKey {
        case title
        case body
        case dedupKey = "dedup_key"
    }
}

private struct MeshEnvelope: Decodable {
    let payload: IncomingNotification
}

/// Polls mesh notification inbox files and forwards them through AppEvent.notify.
final class MeshNotificationBridge {
    private let inboxURL: URL
    private let trashURL: URL?
    private let interval: TimeInterval
    private let eventBus: EventBus
    private let publish: (NotificationPayload) -> Void
    private var timer: DispatchSourceTimer?
    private var seenKeys: Set<String> = []
    private let lock = NSLock()

    init(
        inboxURL: URL? = nil,
        trashURL: URL? = nil,
        interval: TimeInterval = 2.0,
        eventBus: EventBus = .shared,
        publish: ((NotificationPayload) -> Void)? = nil,
    ) {
        self.inboxURL =
            inboxURL
            ?? AppPaths.configDir
            .appendingPathComponent("mesh/inbox/utility-notifier", isDirectory: true)
        self.trashURL = trashURL
        self.interval = max(0.2, interval)
        self.eventBus = eventBus
        self.publish =
            publish ?? { payload in
                eventBus.publish(AppEvent.notify, payload: payload)
            }
    }

    func start() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        source.schedule(deadline: .now() + interval, repeating: interval)
        source.setEventHandler { [weak self] in
            self?.pollOnce()
        }
        timer = source
        source.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    @discardableResult
    func pollOnce() -> Int {
        let fm = FileManager.default
        guard
            let entries = try? fm.contentsOfDirectory(
                at: inboxURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )
        else { return 0 }
        let files = entries.filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var handled = 0
        let decoder = JSONDecoder()
        for file in files {
            guard let data = try? Data(contentsOf: file),
                let notification = (try? decoder.decode(MeshEnvelope.self, from: data))?.payload
                    ?? (try? decoder.decode(IncomingNotification.self, from: data))
            else {
                moveToTrash(file)
                handled += 1
                continue
            }
            let key = notification.dedupKey ?? ""
            let shouldPublish: Bool = lock.withLock {
                if key.isEmpty { return true }
                return seenKeys.insert(key).inserted
            }
            if shouldPublish {
                publish(NotificationPayload(title: notification.title, body: notification.body))
            }
            moveToTrash(file)
            handled += 1
        }
        return handled
    }

    private func moveToTrash(_ file: URL) {
        let fm = FileManager.default
        if let trashURL {
            let target = trashURL.appendingPathComponent(
                "\(Int(Date().timeIntervalSince1970 * 1000))-\(file.lastPathComponent)")
            try? fm.createDirectory(at: trashURL, withIntermediateDirectories: true)
            try? fm.moveItem(at: file, to: target)
            return
        }
        do {
            _ = try fm.trashItem(at: file, resultingItemURL: nil)
        } catch {
            debugLog("[MeshNotify] move to trash failed: \(error.localizedDescription)")
        }
    }
}
