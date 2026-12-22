import Foundation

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
            let root = try? ConfigValue.loadJSONOrYAML(text),
            let profiles = root["quality"]?["profiles"],
            case .object(let map) = profiles
        else { return names }
        let extras = map.keys.filter { !$0.isEmpty && $0 != "default" }.sorted()
        names.append(contentsOf: extras)
        return names
    }
}
