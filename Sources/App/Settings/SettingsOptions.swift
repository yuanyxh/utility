import Foundation
import Yams

/// Constrained option sets for settings fields that must match known names.
enum SettingsOptions {
    static let brainPairModes = ["v3", "v2"]

    static let qualityOnError = ["keep", "filter"]

    static let toolDefaultArgs: [String: [String]] = GatewayToolCatalog.defaultArgs

    static var toolNames: [String] {
        GatewayToolCatalog.configurableTools
    }

    static var qualityProfileNames: [String] {
        qualityProfileNames(in: GatewayConfigWriter.fileURL)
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
