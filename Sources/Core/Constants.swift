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
        let override = (ProcessInfo.processInfo.environment["RERANK_MODEL_DIR"] ?? "")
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
    static let debugLog: String = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/utility")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return "\(NSHomeDirectory())/.cache/utility/debug.log"
    }()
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
    static let server = "agent_gateway.services.mcp.server"
    static let tokenProxy = "agent_gateway.services.proxy.token_proxy"
    static let summarize = "agent_gateway.services.summarize.summarize"
    static let graphIndexer = "agent_gateway.services.graph.indexer"
}

// MARK: - Python Subprocess Environment Variable Names

/// Environment variable names Swift injects into Python scripts (cross-language contract).
///
/// The same name has **two injection points**: `PythonScriptRunner.baseEnvironment()` (the common layer for all scripts)
/// and the inline cmd of `AppDelegate`'s internal tasks (`TaskExecConfig.toProcess()` sets no environment,
/// so the subprocess only inherits the App environment, and tasks must assemble it fully themselves). When literals are scattered, a rename is bound to miss one place,
/// and the symptom of a miss is the Python side reading an empty value and the feature silently degrading (e.g. `config.ai_api_key()` returns "",
/// and summary and embedding grind to a silent halt). Hence all cross-language env vars are registered here; env vars used only inside a single script are not included.
enum EnvKeys {
    /// Generic AI API key. AI text generation and vector embedding share the same key, decoupled from any specific provider,
    /// hence it is not named `DEEPSEEK_API_KEY` — switching providers requires no env var rename.
    static let aiAPIKey = "AI_API_KEY"

    /// Single LLM inference timeout (seconds, from `ai.llmTimeout`).
    /// Applies only to Python-side LLM calls.
    static let aiLLMTimeout = "AI_LLM_TIMEOUT"

    /// UI/prompt language (`zh-Hans` / `en`), from `general.language` (empty = system preference).
    /// The Python side uses this to pick prompts under `prompts/<lang>/` — same source of truth as `L10n.resolvedLanguage`.
    static let gatewayLang = "GATEWAY_LANG"

    /// Note scanning rules (JSON arrays), from `mcp.noteExcludeDirs` / `mcp.noteExtensions`.
    /// Both the MCP service and the scheduled summary read them, so they need two injection points.
    static let noteExcludeDirs = "NOTE_EXCLUDE_DIRS"
    static let noteExtensions = "NOTE_EXTENSIONS"

    /// Log rotation shared by Swift `debug.log` and every Python logger (`logging.*`).
    static let logMaxSize = "GATEWAY_LOG_MAX_SIZE"
    static let logBackupCount = "GATEWAY_LOG_BACKUP_COUNT"

    /// Memory write and consolidation budgets, from `mcp.memory*` (0 = feature off).
    static let memoryProtectImportance = "MEMORY_PROTECT_IMPORTANCE"
    static let memoryMaxContentChars = "MEMORY_MAX_CONTENT_CHARS"
    static let memoryMaxSummaries = "MEMORY_MAX_SUMMARIES"
    static let memoryMaxSummariesPerEpisode = "MEMORY_MAX_SUMMARIES_PER_EPISODE"

    /// Optional ranking signals, from `mcp.rankSignal*` (all zero = plain score order).
    static let rankSignalRecency = "RANK_SIGNAL_RECENCY"
    static let rankSignalAccess = "RANK_SIGNAL_ACCESS"
    static let rankSignalQuality = "RANK_SIGNAL_QUALITY"

    /// Memory neuron network, from `mcp.neuron*`; read by both the service and `.sh` tasks.
    static let neuronEnabled = "MEMORY_NEURON_ENABLED"
    static let neuronBuild = "MEMORY_NEURON_BUILD"
    static let neuronMaintenance = "MEMORY_NEURON_MAINTENANCE"
    static let neuronMaxDepth = "MEMORY_NEURON_MAX_DEPTH"
    static let neuronBeam = "MEMORY_NEURON_BEAM"
    static let neuronActivationFloor = "MEMORY_NEURON_ACTIVATION_FLOOR"
    static let neuronArchiveDays = "MEMORY_NEURON_ARCHIVE_DAYS"
    static let neuronTrashDays = "MEMORY_NEURON_TRASH_DAYS"
    static let neuronLlmPairs = "MEMORY_NEURON_LLM_PAIRS"
    static let neuronReviewConcurrency = "MEMORY_NEURON_REVIEW_CONCURRENCY"
    static let neuronOrphanSweep = "MEMORY_NEURON_ORPHAN_SWEEP"
    static let neuronOrphanLlmPairs = "MEMORY_NEURON_ORPHAN_LLM_PAIRS"

    /// Cross-encoder model directory; `RECALL_RERANK=0` disables re-ranking.
    static let rerankModelDir = "RERANK_MODEL_DIR"
    static let recallRerank = "RECALL_RERANK"

    /// Offscreen renderer command for the gateway `read_url` render tier (JSON).
    /// Injected by both the service process and `.sh` tasks.
    static let gatewayRenderProvider = "GATEWAY_RENDER_PROVIDER"
}
