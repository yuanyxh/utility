import Foundation

@MainActor
final class WorkspaceNotificationPresenter {
    typealias Publish = (_ title: String, _ body: String, _ sessionID: String?) -> Void

    var isSessionFocused: (String) -> Bool = { _ in false }
    var sessionTitle: (String) -> String = { _ in L10n.Terminal.notifyTitle }
    var publish: Publish = { title, body, sessionID in
        EventBus.shared.publish(
            AppEvent.notify,
            payload: NotificationPayload(title: title, body: body, sessionID: sessionID),
        )
    }

    private let now: () -> Date
    private var lastNotification: (sessionID: String, at: Date)?

    init(now: @escaping () -> Date = { Date() }) {
        self.now = now
    }

    func notify(title: String, body: String, sessionID: String? = nil) {
        publish(title, body, sessionID)
    }

    func handle(sessionID: String, title: String, body: String) {
        if isSessionFocused(sessionID) {
            debugLog("[Workspace] notify suppressed focused=true title=\(title)")
            return
        }
        let current = now()
        if let last = lastNotification, last.sessionID == sessionID,
            current.timeIntervalSince(last.at) < 3
        {
            debugLog("[Workspace] notify deduplicated title=\(title) body=\(body)")
            return
        }
        lastNotification = (sessionID, current)
        debugLog("[Workspace] notify delivered id=\(sessionID) title=\(title)")
        notify(
            title: title.isEmpty ? L10n.Terminal.notifyTitle : title,
            body: body.isEmpty
                ? L10n.Terminal.notifyBody(title: sessionTitle(sessionID))
                : body,
            sessionID: sessionID,
        )
    }

    func handle(session: TerminalSession, title: String, body: String) {
        handle(sessionID: session.id, title: title, body: body)
    }
}
