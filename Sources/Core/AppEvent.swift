import Foundation

/// Notification payload — the publisher builds title/body itself
struct NotificationPayload {
    let title: String
    let body: String
    var sessionID: String?
}

struct NetworkSpeedPayload {
    let up: String
    let down: String
}

/// App-level event keys; the payload type is part of each key.
enum AppEvent {
    static let configDidLoad = EventKey<Void>("app.configDidLoad")
    static let notify = EventKey<NotificationPayload>("app.notify")
    static let networkSpeedUpdated = EventKey<NetworkSpeedPayload>("app.networkSpeedUpdated")
    static let terminalOpenSession = EventKey<String>("app.terminalOpenSession")
    static let openConfigEditor = EventKey<Void>("app.openConfigEditor")
    static let configReloaded = EventKey<Void>("app.configReloaded")
    static let mcpStateChanged = EventKey<String>("app.mcpStateChanged")
    static let tokenProxyStateChanged = EventKey<String>("app.tokenProxyStateChanged")
}

/// Panel events — pub/sub keys with typed payloads.
enum PanelEvent {
    static let requestShow = EventKey<PanelShowRequest>("panel.requestShow")
    static let requestClose = EventKey<PanelProtocol>("panel.requestClose")
    static let requestPaste = EventKey<PanelProtocol>("panel.requestPaste")
}
