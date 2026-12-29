import Foundation

// MARK: - App Paths

enum AppPaths {
    /// ~/.config/utility/
    static let configDir: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/utility")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// ~/.config/utility/config.yaml
    static let configFile: URL = configDir.appendingPathComponent("config.yaml")

    /// ~/.config/utility/data.sqlite
    static let database: URL = configDir.appendingPathComponent("data.sqlite")

    /// ~/.cache/utility/clip/
    static let clipCacheDir: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/utility/clip")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// ~/.cache/utility/stage/
    static let stageCacheDir: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/utility/stage")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// ~/.cache/utility/
    static let cacheDir: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/utility")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// ~/.cache/utility/models/reranker；RERANK_MODEL_DIR 覆盖，旧目录布局作回退。
    static var rerankerModelDir: URL {
        let override = (ProcessInfo.processInfo.environment[EnvKeys.rerankModelDir] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty {
            return URL(
                fileURLWithPath: (override as NSString).expandingTildeInPath,
                isDirectory: true,
            )
        }
        let preferred = cacheDir.appendingPathComponent("models/reranker", isDirectory: true)
        if hasRerankerModel(preferred) { return preferred }
        let models = cacheDir.appendingPathComponent("models", isDirectory: true)
        let entries =
            ((try? FileManager.default.contentsOfDirectory(
                at: models, includingPropertiesForKeys: [.isDirectoryKey],
            )) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
        for entry in entries where hasRerankerModel(entry) { return entry }
        return preferred
    }

    static func hasRerankerModel(_ directory: URL) -> Bool {
        let tokenizer = directory.appendingPathComponent("tokenizer.json")
        let model = directory.appendingPathComponent("onnx/model_int8.onnx")
        return FileManager.default.fileExists(atPath: tokenizer.path)
            && FileManager.default.fileExists(atPath: model.path)
    }

    /// ~/.cache/utility/debug.log
    static let debugLog: String = cacheDir.appendingPathComponent("debug.log").path

    /// ~/.cache/utility/rss_daily.log
    static let rssLog: String = cacheDir.appendingPathComponent("rss_daily.log").path
}

// MARK: - UserDefaults Keys

enum UDKey {
    static let translationPanelOrigin = "translation_panel_origin"
}

// MARK: - Python Script Names

/// Python entry modules of the installed agent-gateway package.
///
/// The host no longer ships Python source: these are import paths resolved inside
/// the venv that holds the `agent-gateway` wheel.
enum GatewayEntry {
    static let gatewayEdge = "agent_gateway.services.edge.server"
    static let memoryWorker = "agent_gateway.services.memory.worker"
    static let schedulerWorker = "agent_gateway.services.scheduler.worker"
    static let tokenProxy = "agent_gateway.services.proxy.token_proxy"
    static let summarize = "agent_gateway.services.summarize.summarize"
    static let graphIndexer = "agent_gateway.services.graph.indexer"
    static let memorySnapshot = "agent_gateway.services.memory.snapshot"
}

// MARK: - Python Subprocess Environment Variable Names

/// Environment variable names Swift injects into Python scripts (cross-language contract).
///
/// The same name has **two injection points**: `PythonScriptRunner.baseEnvironment()` (the common layer for all scripts)
/// and the inline cmd of `AppDelegate`'s internal tasks (`TaskExecConfig.toProcess()` inherits the App
/// environment with `GATEWAY_TENANTS` stripped, and tasks inline the remaining overrides themselves). When literals are scattered, a rename is bound to miss one place,
/// and the symptom of a miss is the Python side reading an empty value and the feature silently degrading (e.g. the internal proxy token is missing and every LLM request fails authorization).
/// Hence all cross-language env vars are registered here; env vars used only inside a single script are not included.
enum EnvKeys {
    /// UI/prompt language (`zh-Hans` / `en`), from `general.language` (empty = system preference).
    static let gatewayLang = "GATEWAY_LANG"

    /// Cross-encoder model directory; `RECALL_RERANK=0` disables re-ranking.
    static let rerankModelDir = "RERANK_MODEL_DIR"
    static let recallRerank = "RECALL_RERANK"

    /// Offscreen renderer command for the gateway `read_url` render tier (JSON).
    static let gatewayRenderProvider = "GATEWAY_RENDER_PROVIDER"

    /// Runtime secret shared by host-spawned Python processes for internal proxy auth.
    static let gatewayInternalToken = "GATEWAY_INTERNAL_TOKEN"
}

/// Headers used on internal LLM requests routed through the local model proxy.
enum GatewayInternalProxy {
    static let tokenHeader = GatewayPromptContract.llmInternalTokenHeader
    static let routeHeader = GatewayPromptContract.llmInternalRouteHeader
    static let routeStrict = GatewayPromptContract.llmInternalRouteStrict
}
