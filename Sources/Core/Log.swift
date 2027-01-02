import Foundation

/// Runtime debug log — written to ~/.cache/utility/debug.log
/// Used to record operation trace info during APP runtime
/// Rotate by size: when it exceeds DebugLogRotate.maxSize, debug.log → debug.log.1,
/// older backups shift down in turn, keeping at most DebugLogRotate.backupCount copies
public func debugLog(_ msg: String) {
    appendLog(msg, path: AppPaths.debugLog)
}

/// RSS fetch/digest log — written to ~/.cache/utility/rss_daily.log with the same rotation policy.
public func rssLog(_ msg: String) {
    appendLog(msg, path: AppPaths.rssLog)
}

private func appendLog(_ msg: String, path: String) {
    guard !isTestProcess else { return }
    DebugLogRotate.lock.lock()
    defer { DebugLogRotate.lock.unlock() }

    rotateIfNeeded(logPath: path)
    let line = "[\(DebugLogRotate.timestamp(Date()))] \(msg)\n"
    if let data = line.data(using: .utf8) {
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}

private var isTestProcess: Bool {
    let env = ProcessInfo.processInfo.environment
    if env["XCTestConfigurationFilePath"] != nil
        || env["XCTestBundlePath"] != nil
        || env["XCTestSessionIdentifier"] != nil
    {
        return true
    }
    if NSClassFromString("XCTestCase") != nil { return true }
    let process = ProcessInfo.processInfo.processName
    return process.hasSuffix("PackageTests")
        || Bundle.main.bundlePath.hasSuffix(".xctest")
}

// MARK: - Size Rotation

private enum DebugLogRotate {
    /// File-size threshold (bytes) that triggers rotation, read from config
    static var maxSize: UInt64 {
        let configured = ConfigManager.shared.config.general.logMaxSize
        return configured > 0 ? UInt64(configured) : 10 * 1024 * 1024
    }

    /// Number of backups kept (debug.log.1 ~ debug.log.N); the oldest backup number N is deleted
    static var backupCount: Int {
        let configured = ConfigManager.shared.config.general.logBackupCount
        return configured > 0 ? configured : 3
    }

    /// Serialize "rotate + write" to avoid multi-threaded race conditions
    static let lock = NSLock()

    static func timestamp(_ date: Date) -> String {
        GatewayClock.timestamp(date)
    }
}

/// Rotate when a log exceeds the threshold: delete the oldest backup, shift the remaining backups down, current log becomes .1
private func rotateIfNeeded(logPath: String) {
    let fm = FileManager.default

    let size = (try? fm.attributesOfItem(atPath: logPath)[.size] as? UInt64) ?? 0
    guard size >= DebugLogRotate.maxSize else { return }

    let oldest = URL(fileURLWithPath: backupPath(DebugLogRotate.backupCount, logPath: logPath))
    if fm.fileExists(atPath: oldest.path) {
        try? fm.trashItem(at: oldest, resultingItemURL: nil)
    }

    for i in stride(from: DebugLogRotate.backupCount - 1, through: 1, by: -1) {
        let from = backupPath(i, logPath: logPath)
        if fm.fileExists(atPath: from) {
            try? fm.moveItem(atPath: from, toPath: backupPath(i + 1, logPath: logPath))
        }
    }

    if fm.fileExists(atPath: logPath) {
        try? fm.moveItem(atPath: logPath, toPath: backupPath(1, logPath: logPath))
    }
}

private func backupPath(_ i: Int, logPath: String) -> String {
    "\(logPath).\(i)"
}
