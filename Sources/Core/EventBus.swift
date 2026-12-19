import Foundation

/// Typed publish-subscribe key. The payload type is part of the API, so a
/// publisher and subscriber for the same event cannot disagree on its shape.
public struct EventKey<Payload> {
    public let name: String

    public init(_ name: String) {
        self.name = name
    }
}

/// Publish-subscribe bus keyed by `EventKey`. Thread-safe; handlers run synchronously
/// on the publishing thread.
public final class EventBus {
    public static let shared = EventBus()

    private var handlers: [String: [(id: AnyHashable, handler: (Any) -> Void)]] = [:]
    private let lock = NSLock()

    private init() {}

    @discardableResult
    public func subscribe<Payload>(
        _ key: EventKey<Payload>,
        id: AnyHashable = UUID(),
        handler: @escaping (Payload) -> Void,
    ) -> AnyHashable {
        lock.lock()
        defer { lock.unlock() }
        handlers[key.name, default: []].append(
            (
                id: id,
                handler: { payload in
                    guard let typed = payload as? Payload else { return }
                    handler(typed)
                }
            ))
        return id
    }

    public func unsubscribe<Payload>(_ key: EventKey<Payload>, id: AnyHashable) {
        lock.lock()
        defer { lock.unlock() }
        handlers[key.name]?.removeAll { $0.id == id }
    }

    public func unsubscribeAll<Payload>(for key: EventKey<Payload>) {
        lock.lock()
        defer { lock.unlock() }
        handlers[key.name] = nil
    }

    public func publish<Payload>(_ key: EventKey<Payload>, payload: Payload) {
        lock.lock()
        let subs = handlers[key.name] ?? []
        lock.unlock()
        for sub in subs {
            sub.handler(payload)
        }
    }
}

extension EventBus {
    @discardableResult
    public func subscribe(
        _ key: EventKey<Void>,
        id: AnyHashable = UUID(),
        handler: @escaping () -> Void,
    ) -> AnyHashable {
        subscribe(key, id: id) { (_: Void) in handler() }
    }

    public func publish(_ key: EventKey<Void>) {
        publish(key, payload: ())
    }
}
