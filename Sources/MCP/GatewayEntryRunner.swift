import Foundation

/// Runs one-shot gateway entry modules and parses their JSON result line.
struct GatewayEntryRunResult {
    let exitCode: Int32
    let stdout: String
    let stderr: String
    let payload: ConfigValue?

    var ok: Bool { exitCode == 0 && payload?["ok"] != .bool(false) }
    var errorCode: String? { payload?[ProtocolConventions.Envelope.errorCode]?.stringValue }
    var detail: String? { GatewayErrorEnvelope.message(from: payload ?? .null) }
}

enum GatewayEntryRunner {
    static func runSync(
        entry: String,
        arguments: [String],
        timeout: TimeInterval,
        environmentOverrides: [String: String] = [:],
    ) -> GatewayEntryRunResult {
        let command =
            [PythonScriptRunner.pythonVenvPath, "-c", PythonScriptRunner.bootstrapCode(for: entry)]
            + arguments
        let result = ProcessRunner.runSync(
            command,
            timeout: timeout,
            environment: PythonScriptRunner.environment(overrides: environmentOverrides),
        )
        let payload = parsePayload(stdout: result.stdout, stderr: result.stderr)
        return GatewayEntryRunResult(
            exitCode: result.exitCode,
            stdout: result.stdout,
            stderr: result.stderr,
            payload: payload,
        )
    }

    static func parsePayload(stdout: String, stderr: String) -> ConfigValue? {
        for text in [stdout, stderr] {
            if let payload = parseJSONObject(in: text) {
                return payload
            }
        }
        return nil
    }

    private static func parseJSONObject(in text: String) -> ConfigValue? {
        let lines = text.split(separator: "\n").reversed()
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"), trimmed.hasSuffix("}"),
                let data = trimmed.data(using: .utf8),
                let object = try? ConfigValue.loadJSON(data),
                object.objectValue != nil
            else { continue }
            return object
        }
        return nil
    }
}
