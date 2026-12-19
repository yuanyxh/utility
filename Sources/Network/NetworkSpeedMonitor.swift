import Darwin
import Foundation

/// Poll active network interface traffic and compute upload/download speed.
final class NetworkSpeedMonitor {
    static let shared = NetworkSpeedMonitor()

    private var timer: DispatchSourceTimer?
    private var previous: (rx: UInt64, tx: UInt64)?
    private var defaultInterface: String?
    private var routeCheckedAt: TimeInterval = 0
    private let queue = DispatchQueue(label: "utility.network-monitor", qos: .utility)

    private init() {}

    // MARK: - Lifecycle

    func start() {
        stop()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 2.0)
        t.setEventHandler { [weak self] in
            self?.poll()
        }
        t.resume()
        timer = t
    }

    func stop() {
        timer?.cancel()
        timer = nil
        previous = nil
    }

    // MARK: - Poll

    private func poll() {
        guard let current = interfaceBytes() else { return }
        defer { previous = current }

        guard let prev = previous else { return }

        let down = current.rx > prev.rx ? current.rx - prev.rx : 0
        let up = current.tx > prev.tx ? current.tx - prev.tx : 0

        let upText = format(up)
        let downText = format(down)
        DispatchQueue.main.async {
            EventBus.shared.publish(
                AppEvent.networkSpeedUpdated,
                payload: NetworkSpeedPayload(up: upText, down: downText),
            )
        }
    }

    // MARK: - Formatting

    private func format(_ bytes: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var index = 0
        while value >= 1000, index < units.count - 1 {
            value /= 1000
            index += 1
        }
        return String(format: "%.2f%@", value, units[index])
    }

    // MARK: - getifaddrs

    /// Bytes on the interface carrying the default route, so tunnels are not double-counted.
    private func interfaceBytes() -> (rx: UInt64, tx: UInt64)? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        let now = Date().timeIntervalSince1970
        if now - routeCheckedAt > 15 {
            defaultInterface = Self.defaultRouteInterface()
            routeCheckedAt = now
        }
        guard let wanted = defaultInterface else { return nil }

        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            guard String(cString: ptr.pointee.ifa_name) == wanted else { continue }
            guard let rawAddr = ptr.pointee.ifa_addr, rawAddr.pointee.sa_family == UInt8(AF_LINK),
                let data = ptr.pointee.ifa_data
            else { continue }
            let ifd = data.assumingMemoryBound(to: if_data.self).pointee
            return (UInt64(ifd.ifi_ibytes), UInt64(ifd.ifi_obytes))
        }
        return nil
    }

    private static func defaultRouteInterface() -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/sbin/route")
        task.arguments = ["-n", "get", "default"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("interface:") {
                return trimmed.dropFirst("interface:".count)
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
