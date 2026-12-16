import Foundation
import Yams

/// Constrained option sets for settings fields that must match known names.
enum SettingsOptions {
    static let promptFeatures = ["translate", "translate_auto"]

    static let brainPairModes = ["v3", "v2"]

    static let qualityOnError = ["keep", "filter"]

    /// Mirrors `TOOL_ARG_DEFAULTS` in agent-gateway; keep in sync with its contract.
    static let toolDefaultArgs: [String: [String]] = [
        "recall": ["limit"],
        "catch_up": ["limit", "max_chars"],
        "project_lookup": ["limit"],
        "project_impact": ["limit", "depth"],
        "websearch_engine": ["limit", "fetch_top", "max_chars"],
        "read_url": ["max_chars"],
    ]

    static var toolNames: [String] {
        ["recall", "catch_up", "project_lookup", "project_impact", "websearch_engine", "read_url"]
    }

    static var qualityProfileNames: [String] {
        qualityProfileNames(in: GatewayConfigWriter.activeConfigFile)
    }

    /// Built-in `default` plus profile keys under `quality.profiles` in the gateway config.
    static func qualityProfileNames(in file: URL) -> [String] {
        var names = ["default"]
        guard let text = try? String(contentsOf: file, encoding: .utf8),
            let root = try? Yams.load(yaml: text) as? [String: Any],
            let quality = root["quality"] as? [String: Any],
            let profiles = quality["profiles"] as? [String: Any]
        else { return names }
        let extras = profiles.keys.filter { !$0.isEmpty && $0 != "default" }.sorted()
        names.append(contentsOf: extras)
        return names
    }
}
