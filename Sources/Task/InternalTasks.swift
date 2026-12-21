import Foundation

/// Built-in scheduled tasks owned by the host scheduler.
enum InternalTasks {
    static let summaryName = "mcp-summary"
    static let rssDailyName = "rss-daily"

    static func summaryTask(hour: Int, serverURL: String) -> TaskConfig {
        let command = PythonScriptRunner.shellCommand(
            entry: GatewayEntry.summarize,
            environmentOverrides: PythonScriptRunner.taskEnvironmentOverrides(
                memoryServerURL: serverURL,
            ),
        )
        return TaskConfig(
            name: summaryName,
            trigger: "0 \(hour) * * *",
            exec: .sh(command),
            enabled: true,
            mode: .cron,
        )
    }

    static func rssDailyTask(executable: String, cron: String) -> TaskConfig {
        let normalized = cron.trimmingCharacters(in: .whitespacesAndNewlines)
        let command = "\(PythonScriptRunner.shellQuote(executable)) rss --digest --fetch"
        return TaskConfig(
            name: rssDailyName,
            trigger: normalized,
            exec: .sh(command),
            enabled: true,
            mode: normalized.isEmpty ? .manual : .cron,
        )
    }

    static func syncSummary() {
        guard let mcp = ConfigManager.shared.config.mcp,
            mcp.summaryEnabled,
            mcp.enabled,
            PythonScriptRunner.isGatewayAvailable
        else {
            TaskScheduler.shared.unregisterInternalTask(named: summaryName)
            debugLog("[MCP] Summary task disabled or unavailable")
            return
        }
        let task = summaryTask(
            hour: mcp.summaryHour,
            serverURL: HTTP.localBaseURL(port: MCPProcessManager.shared.currentPort),
        )
        TaskScheduler.shared.registerInternalTask(task)
        debugLog("[MCP] Summary task registered (cron: \(task.trigger))")
    }

    static func syncRSSDaily() {
        let daily = ConfigManager.shared.config.rss.daily
        guard daily.enabled, PythonScriptRunner.isGatewayAvailable else {
            TaskScheduler.shared.unregisterInternalTask(named: rssDailyName)
            debugLog("[RSS] Daily task disabled or unavailable")
            return
        }
        guard let executable = Bundle.main.executablePath else {
            TaskScheduler.shared.unregisterInternalTask(named: rssDailyName)
            debugLog("[RSS] executable path unavailable, daily task disabled")
            return
        }
        let task = rssDailyTask(executable: executable, cron: daily.cron)
        TaskScheduler.shared.registerInternalTask(task)
        debugLog(
            "[RSS] Daily task registered (\(task.mode == .manual ? "manual" : "cron: \(task.trigger)"))"
        )
    }
}
