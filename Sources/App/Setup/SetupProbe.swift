import Foundation

enum SetupItemID: String, CaseIterable, Sendable {
    case xcodeCLT
    case homebrew
    case python
    case tmux
    case gateway
    case embedder
    case reranker
}

enum SetupState: Equatable, Sendable {
    case ok
    case missing
    case optional
    case failed(String)
}

struct SetupItem: Identifiable, Equatable, Sendable {
    var id: SetupItemID
    var state: SetupState
    var version: String?
    var path: String?
    var detail: String?
    var isRequired: Bool
}

/// Checks the tools the Python layer and the terminal need before first launch.
enum SetupProbe {
    static let minimumPython = (3, 12)

    static func check(config: AppConfig, configDir _: URL) -> [SetupItem] {
        [
            xcodeItem(),
            homebrewItem(),
            pythonItem(),
            tmuxItem(config: config),
            gatewayItem(),
            embedderItem(config: config),
            rerankerItem(config: config),
        ]
    }

    static func rerankerModelDirectory() -> URL {
        AppPaths.rerankerModelDir
    }

    private static func rerankerItem(config: AppConfig) -> SetupItem {
        let required = config.mcp?.enabled == true
        let directory = rerankerModelDirectory()
        let tokenizer = directory.appendingPathComponent("tokenizer.json")
        let model = directory.appendingPathComponent("onnx/model_int8.onnx")
        let version = directory.lastPathComponent
        if FileManager.default.fileExists(atPath: tokenizer.path),
            FileManager.default.fileExists(atPath: model.path)
        {
            return SetupItem(
                id: .reranker,
                state: .ok,
                version: version,
                path: directory.path,
                isRequired: false,
            )
        }
        return SetupItem(
            id: .reranker,
            state: required ? .missing : .optional,
            version: version,
            path: directory.path,
            detail: required
                ? L10n.Setup.rerankerDownloadHint
                : L10n.Setup.mcpDisabledHint,
            isRequired: false,
        )
    }

    static func embedderCacheDirectory(config: AppConfig) -> URL {
        let raw = (config.mcp?.fastembedCacheDir ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/utility/fastembed", isDirectory: true)
    }

    static func embedderModelName(config: AppConfig) -> String {
        (config.mcp?.embedderModel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func defaultEmbedderModel() -> String? {
        guard let url = Bundle.module.url(forResource: "model-sources", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let embedder = root["embedder"] as? [String: Any],
            let model = embedder["defaultModel"] as? String,
            !model.isEmpty
        else { return nil }
        return model
    }

    static func embedderModelDirectory(config: AppConfig) -> URL {
        let cache = embedderCacheDirectory(config: config)
        let configured = embedderModelName(config: config)
        let name = configured.isEmpty ? (Self.defaultEmbedderModel() ?? "") : configured
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: cache.path)) ?? []
        if name.isEmpty {
            return cache.appendingPathComponent("models--unconfigured", isDirectory: true)
        }
        let exact = cache.appendingPathComponent(
            "models--\(name.replacingOccurrences(of: "/", with: "--"))",
            isDirectory: true,
        )
        if FileManager.default.fileExists(atPath: exact.path) { return exact }
        let leaf = (name.split(separator: "/").last.map(String.init) ?? name).lowercased()
        for entry in entries where entry.hasPrefix("models--") {
            let directoryLeaf = (entry.split(separator: "--").last.map(String.init) ?? entry)
                .lowercased()
            if directoryLeaf == leaf || directoryLeaf == "\(leaf)-onnx" {
                return cache.appendingPathComponent(entry, isDirectory: true)
            }
        }
        return exact
    }

    private static func containsModelFile(_ directory: URL) -> Bool {
        guard
            let enumerator = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: [.isRegularFileKey],
            )
        else { return false }
        for case let file as URL in enumerator {
            if ["onnx", "bin", "safetensors"].contains(file.pathExtension.lowercased()) {
                return true
            }
        }
        return false
    }

    private static func xcodeItem() -> SetupItem {
        if let path = EnvironmentProbe.xcodeCLTPath() {
            return SetupItem(
                id: .xcodeCLT,
                state: .ok,
                version: nil,
                path: path,
                detail: nil,
                isRequired: true,
            )
        }
        return SetupItem(
            id: .xcodeCLT,
            state: .optional,
            detail: "The Homebrew installer also installs the command line tools",
            isRequired: false,
        )
    }

    private static func homebrewItem() -> SetupItem {
        if let path = EnvironmentProbe.homebrewPath() {
            return SetupItem(
                id: .homebrew,
                state: .ok,
                version: EnvironmentProbe.version(of: path),
                path: path,
                isRequired: true,
            )
        }
        return SetupItem(id: .homebrew, state: .missing, isRequired: true)
    }

    private static func pythonItem() -> SetupItem {
        if let resolution = EnvironmentProbe.resolvePython(atLeast: minimumPython) {
            return SetupItem(
                id: .python,
                state: .ok,
                version: resolution.version,
                path: resolution.path,
                isRequired: true,
            )
        }
        return SetupItem(id: .python, state: .missing, isRequired: true)
    }

    private static func tmuxItem(config: AppConfig) -> SetupItem {
        let required = config.terminal.enabled
        if let path = EnvironmentProbe.tmuxPath() {
            return SetupItem(
                id: .tmux,
                state: .ok,
                version: EnvironmentProbe.version(of: path, arguments: ["-V"]),
                path: path,
                isRequired: required,
            )
        }
        return SetupItem(
            id: .tmux,
            state: required ? .missing : .optional,
            detail: required ? nil : "The terminal is disabled in Settings",
            isRequired: required,
        )
    }

    private static func gatewayItem() -> SetupItem {
        let wheel = GatewayResources.bundledWheel()
        let name = wheel.map { ($0 as NSString).lastPathComponent }
        if GatewayInstaller.isInstalled {
            return SetupItem(
                id: .gateway,
                state: .ok,
                version: name,
                path: PythonScriptRunner.venvDir,
                isRequired: true,
            )
        }
        return SetupItem(
            id: .gateway,
            state: .missing,
            version: name,
            path: PythonScriptRunner.venvDir,
            isRequired: true,
        )
    }

    private static func embedderItem(config: AppConfig) -> SetupItem {
        let required = config.mcp?.enabled == true
        let directory = embedderModelDirectory(config: config)
        let name = embedderModelName(config: config)
        let version = name.isEmpty ? directory.lastPathComponent : name
        let installed =
            name.isEmpty
            ? directory.lastPathComponent.hasPrefix("models--")
                && directory.lastPathComponent != "models--unconfigured"
            : FileManager.default.fileExists(atPath: directory.path)
        if installed {
            return SetupItem(
                id: .embedder,
                state: .ok,
                version: version,
                path: directory.path,
                isRequired: required,
            )
        }
        return SetupItem(
            id: .embedder,
            state: required ? .missing : .optional,
            version: version,
            path: directory.path,
            detail: required ? "Downloaded on first use" : "MCP is disabled in Settings",
            isRequired: required,
        )
    }
}
