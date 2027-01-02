import Foundation

// MARK: - Config Defaults

/// Config defaults shared across types (single source of truth).
///
/// When the same default appears both as a "property initial value" and as a
/// "decoding fallback", changing one place while missing the other produces a
/// "YAML sets one default, absence yields another" behavioral split; `OpenAIClient`'s fallback is a third place. Hence centralized here, all three referencing the constants.
enum ConfigDefaults {
    /// AI client request timeout (seconds) — fallback when `OpenAIClient` is built
    /// without an explicit timeout.
    ///
    /// Not the same as `ai.llmTimeout` (Python-side single LLM inference timeout,
    /// written as gateway `llm.timeout`).
    static let defaultAITimeout: TimeInterval = 120

    /// Single LLM inference timeout (seconds) — default for `ai.llmTimeout`.
    ///
    /// Shared by the Python-side LLM call sites (summary / aggregation / rule extraction).
    /// `0` or a negative value = use this default (following `OpenAIClient.init`'s `timeout > 0` convention).
    static let llmTimeout: TimeInterval = 120
}

// MARK: - Root Config

/// Value-only snapshot: all stored properties are value types, safe to copy across queues.
public struct AppConfig: Codable, @unchecked Sendable {
    var general: GeneralConfig = .init()
    var ai: AIConfig = .init()
    var clipboard: ClipboardConfig = .init()
    var translation: TranslationConfig = .init()
    var stage: StageConfig = .init()
    var rss: RSSConfig = .init()
    var tasks: [TaskConfig] = []
    var notifications: NotificationConfig = .init()
    var mcp: MCPConfig? = nil
    var modelProxy: ModelProxyConfig? = nil
    var terminal: TerminalConfig = .init()
    var workspace: WorkspaceConfig = .init()
    var graph: GraphConfig = .init()
    var app: AppBehaviorConfig = .init()
    var search: SearchConfig = .init()
    var read: ReadConfig = .init()

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        general = (try? c.decode(GeneralConfig.self, forKey: .general)) ?? .init()
        ai = (try? c.decode(AIConfig.self, forKey: .ai)) ?? .init()
        clipboard = (try? c.decode(ClipboardConfig.self, forKey: .clipboard)) ?? .init()
        translation = (try? c.decode(TranslationConfig.self, forKey: .translation)) ?? .init()
        stage = (try? c.decode(StageConfig.self, forKey: .stage)) ?? .init()
        rss = (try? c.decode(RSSConfig.self, forKey: .rss)) ?? .init()
        tasks = (try? c.decode([TaskConfig].self, forKey: .tasks)) ?? []
        notifications = (try? c.decode(NotificationConfig.self, forKey: .notifications)) ?? .init()
        mcp = try? c.decodeIfPresent(MCPConfig.self, forKey: .mcp)
        modelProxy = try? c.decodeIfPresent(ModelProxyConfig.self, forKey: .modelProxy)
        terminal = (try? c.decodeIfPresent(TerminalConfig.self, forKey: .terminal)) ?? .init()
        workspace = (try? c.decodeIfPresent(WorkspaceConfig.self, forKey: .workspace)) ?? .init()
        graph = (try? c.decodeIfPresent(GraphConfig.self, forKey: .graph)) ?? .init()
        app = (try? c.decodeIfPresent(AppBehaviorConfig.self, forKey: .app)) ?? .init()
        search = (try? c.decodeIfPresent(SearchConfig.self, forKey: .search)) ?? .init()
        read = (try? c.decodeIfPresent(ReadConfig.self, forKey: .read)) ?? .init()
    }
}

// MARK: - Web read

public struct ReadConfig: Codable {
    var minChars: Int = 200

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minChars = decodeOr(c, .minChars, 200)
    }
}

// MARK: - Web search

public struct SearchConfig: Codable {
    var runtime: SearchRuntimeConfig = .init()
    var engines: SearchEnginesConfig = .init()

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runtime = (try? c.decodeIfPresent(SearchRuntimeConfig.self, forKey: .runtime)) ?? .init()
        engines = (try? c.decodeIfPresent(SearchEnginesConfig.self, forKey: .engines)) ?? .init()
    }
}

public struct SearchEnginesConfig: Codable {
    var adFilters: [String] = SearchEnginesConfig.defaultAdFilters

    static let defaultAdFilters = [
        #"baidu\.php"#,
        #"e\.baidu\.com"#,
        #"nourl\.ubs\.baidu\.com"#,
        #"recommend_list\.baidu\.com"#,
    ]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        adFilters = decodeOr(c, .adFilters, Self.defaultAdFilters)
    }
}

public struct SearchRuntimeConfig: Codable {
    var timeoutSeconds: Double = 25
    var parallel: Bool = false
    var concurrency: Int = 4

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        timeoutSeconds =
            (try? c.decodeIfPresent(Double.self, forKey: .timeoutSeconds)) ?? 25
        parallel = (try? c.decodeIfPresent(Bool.self, forKey: .parallel)) ?? false
        concurrency = (try? c.decodeIfPresent(Int.self, forKey: .concurrency)) ?? 4
    }
}

// MARK: - Project graph

public struct GraphConfig: Codable {
    /// Enable graph building in agent mode.
    var enabled: Bool = true
    /// Empty = all built-in parsers.
    var languages: [String] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        languages = try c.decodeIfPresent([String].self, forKey: .languages) ?? []
    }
}

// MARK: - Terminal

public struct TerminalConfig: Codable {
    var enabled: Bool = true
    var hotkey: String = "option+space"
    /// Empty = $SHELL
    var shell: String = ""
    /// Empty = home directory
    var workingDirectory: String = ""
    var fontSize: Double = 12
    var maxSessions: Int = 20
    var restoreSessions: Bool = true
    /// Keep the window above other apps' windows instead of a normal level.
    var alwaysOnTop: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? "option+space"
        shell = try c.decodeIfPresent(String.self, forKey: .shell) ?? ""
        workingDirectory = try c.decodeIfPresent(String.self, forKey: .workingDirectory) ?? ""
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 12
        maxSessions = try c.decodeIfPresent(Int.self, forKey: .maxSessions) ?? 20
        restoreSessions = try c.decodeIfPresent(Bool.self, forKey: .restoreSessions) ?? true
        alwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? false
    }
}

// MARK: - Workspace

/// Workspace defaults (config.yaml `workspace`).
public struct WorkspaceConfig: Codable {
    /// Command run when a workspace main session is created; per-workspace
    /// protocol.startCommand wins. Empty disables the fallback.
    var agentCli: String = ""

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agentCli = try c.decodeIfPresent(String.self, forKey: .agentCli) ?? ""
    }
}

// MARK: - MCP

public struct MCPConfig: Codable {
    var enabled: Bool = true
    /// Local MCP service port, 0 = auto-detect an available port
    var port: Int = 0

    // Data storage paths (empty string = not configured, derived under ~/.config/utility/)
    var qdrantPath: String = ""
    var knowledgeBasePath: String = ""

    /// Note scanning: directory names skipped at any depth. Empty = skip nothing (no built-in list).
    var noteExcludeDirs: [String] = []
    /// Note scanning: file extensions. Empty = the built-in generic set.
    var noteExtensions: [String] = []

    /// fastembed model cache (empty string = not configured, uses ~/.cache/utility/fastembed/)
    var fastembedCacheDir: String = ""
    /// Empty string = use the built-in default model
    var embedderModel: String = ""
    /// Release the embedding model after this many idle seconds (0 = keep resident)
    var embedderIdleUnloadSeconds: Int = 600

    /// Importance at or above which contradiction checks and archiving skip a memory (0 = disabled)
    var memoryProtectImportance: Int = 0
    /// Soft limit on one memory's length in characters (0 = unlimited, warning only)
    var memoryMaxContentChars: Int = 0
    /// Global cap on active consolidation summaries (0 = no folding)
    var memoryMaxSummaries: Int = 0
    /// Per-episode cap on active consolidation summaries (0 = no folding)
    var memoryMaxSummariesPerEpisode: Int = 0
    /// Days to keep program-created snapshot backups before moving them to trash (0 = clean on next run)
    var backupRetentionDays: Int = 5

    /// Optional ranking signals blended into retrieval order; all zero = plain score order
    var rankSignalRecency: Double = 0
    var rankSignalAccess: Double = 0
    var rankSignalQuality: Double = 0

    // Memory neuron network (groups, synapses, spreading activation, tiered lifecycle)
    var neuron: NeuronConfig = NeuronConfig()
    // Gateway-native v3 switches; the host only persists them for `agent-gateway.yaml`
    var brain: BrainConfig = BrainConfig()

    // Daily summary
    var summaryEnabled: Bool = true
    var summaryHour: Int = 17

    /// Tags to exclude from summaries (skip memories containing these tags)
    var excludeTags: [String] = ["consolidated"]

    /// User-defined retrieval synonym table (query term → expanded terms); no built-in table.
    var synonyms: [String: String] = [:]

    /// Tool argument defaults (tool name → args name → default value, **incremental**: same name overrides built-in).
    /// The built-in table lives in the agent-gateway repo's `core/tool_defaults.py`; these defaults directly determine each
    /// tool call's return volume, i.e. token consumption, hence exposed as configuration rather than a code constant.
    var toolDefaults: [String: [String: Int]] = [:]

    // Process supervision
    var maxRestarts: Int = 3
    var restartDelayMs: Int = 2000

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = decodeOr(c, .enabled, true)
        port = decodeOr(c, .port, 0)
        qdrantPath = decodeOr(c, .qdrantPath, "")
        knowledgeBasePath = decodeOr(c, .knowledgeBasePath, "")
        noteExcludeDirs = decodeOr(c, .noteExcludeDirs, [String]())
        noteExtensions = decodeOr(c, .noteExtensions, [String]())
        fastembedCacheDir = decodeOr(c, .fastembedCacheDir, "")
        embedderModel = decodeOr(c, .embedderModel, "")
        embedderIdleUnloadSeconds = decodeOr(c, .embedderIdleUnloadSeconds, 600)
        memoryProtectImportance = decodeOr(c, .memoryProtectImportance, 0)
        memoryMaxContentChars = decodeOr(c, .memoryMaxContentChars, 0)
        memoryMaxSummaries = decodeOr(c, .memoryMaxSummaries, 0)
        memoryMaxSummariesPerEpisode = decodeOr(c, .memoryMaxSummariesPerEpisode, 0)
        backupRetentionDays = decodeOr(c, .backupRetentionDays, 5)
        rankSignalRecency = decodeOr(c, .rankSignalRecency, 0)
        rankSignalAccess = decodeOr(c, .rankSignalAccess, 0)
        rankSignalQuality = decodeOr(c, .rankSignalQuality, 0)
        neuron = decodeOr(c, .neuron, NeuronConfig())
        brain = decodeOr(c, .brain, BrainConfig())
        summaryEnabled = decodeOr(c, .summaryEnabled, true)
        summaryHour = decodeOr(c, .summaryHour, 17)
        excludeTags = decodeOr(c, .excludeTags, ["consolidated"])
        synonyms = decodeOr(c, .synonyms, [String: String]())
        toolDefaults = decodeOr(c, .toolDefaults, [String: [String: Int]]())
        maxRestarts = decodeOr(c, .maxRestarts, 3)
        restartDelayMs = decodeOr(c, .restartDelayMs, 2000)
    }
}

/// Gateway-native v3 pair/replay switches; defaults match `agent-gateway` behaviour.
public struct BrainConfig: Codable {
    var pairMode: String = "v3"
    var sparseFloor: Double = 0
    var attractor: Bool = true
    var forgetting: Bool = true
    var buffer: Bool = true
    var replay: Bool = true
    var semantic: Bool = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pairMode = decodeOr(c, .pairMode, "v3")
        sparseFloor = decodeOr(c, .sparseFloor, 0)
        attractor = decodeOr(c, .attractor, true)
        forgetting = decodeOr(c, .forgetting, true)
        buffer = decodeOr(c, .buffer, true)
        replay = decodeOr(c, .replay, true)
        semantic = decodeOr(c, .semantic, true)
    }
}

/// Memory neuron network: groups, synapses, spreading activation and tiered lifecycle.
public struct NeuronConfig: Codable {
    var enabled: Bool = true
    var build: Bool = true
    var maintenance: Bool = true
    var maxDepth: Int = 3
    var beam: Int = 5
    var activationFloor: Double = 0.15
    var archiveDays: Int = 180
    var trashDays: Int = 30
    var llmPairs: Int = 100
    var reviewConcurrency: Int = 1
    var orphanSweep: Int = 200
    var orphanLlmPairs: Int = 40

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = decodeOr(c, .enabled, true)
        build = decodeOr(c, .build, true)
        maintenance = decodeOr(c, .maintenance, true)
        maxDepth = decodeOr(c, .maxDepth, 3)
        beam = decodeOr(c, .beam, 5)
        activationFloor = decodeOr(c, .activationFloor, 0.15)
        archiveDays = decodeOr(c, .archiveDays, 180)
        trashDays = decodeOr(c, .trashDays, 30)
        llmPairs = decodeOr(c, .llmPairs, 100)
        reviewConcurrency = decodeOr(c, .reviewConcurrency, 1)
        orphanSweep = decodeOr(c, .orphanSweep, 200)
        orphanLlmPairs = decodeOr(c, .orphanLlmPairs, 40)
    }
}

// MARK: - General

public struct GeneralConfig: Codable {
    var language: String = ""

    /// Whether to enable the system proxy. When enabled, the macOS system proxy settings are read automatically
    var proxyEnabled: Bool = false

    /// Logging configuration
    /// Maximum log file size (bytes), 0 = unlimited
    var logMaxSize: Int = 10 * 1024 * 1024
    /// Number of log backups
    var logBackupCount: Int = 3

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? ""
        proxyEnabled = try c.decodeIfPresent(Bool.self, forKey: .proxyEnabled) ?? false
        logMaxSize = try c.decodeIfPresent(Int.self, forKey: .logMaxSize) ?? 10 * 1024 * 1024
        logBackupCount = try c.decodeIfPresent(Int.self, forKey: .logBackupCount) ?? 3
    }
}

// MARK: - AI

public struct AIConfig: Codable {
    /// Model name routed by the local model proxy (models or aliases table).
    var model: String = ""

    /// Single LLM inference timeout (seconds). 0 or negative = use default (see `ConfigDefaults.llmTimeout`).
    ///
    /// Written as gateway `llm.timeout`; shared by the Python-side LLM call sites. Independent
    /// from the Swift-side request timeout: the semantics and magnitude differ.
    var llmTimeout: TimeInterval = ConfigDefaults.llmTimeout

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        llmTimeout =
            try c.decodeIfPresent(TimeInterval.self, forKey: .llmTimeout)
            ?? ConfigDefaults.llmTimeout
    }
}

// MARK: - Model Proxy

public enum ProxyAPIFormat: String, Codable {
    case anthropic
    case openai
    case responses
}

public enum ClassifierAPIFormat: String, Codable {
    case anthropic
    case openai
}

/// A single upstream provider. The model name list is what the /model selector
/// offers (an exact match on body.model routes to this provider).
public struct ProviderConfig: Codable {
    var name: String = ""
    var url: String = ""  // Upstream API address (the provider's own format endpoint)
    var apiFormat: ProxyAPIFormat = .anthropic  // anthropic | openai | responses
    var apiKey: String = ""  // Provider key substituted when forwarding; if empty, pass through the client key
    var models: [String] = []
    /// Optional `alias -> real model` mappings served by this provider.
    var aliases: [String: String] = [:]

    private enum CodingKeys: String, CodingKey {
        case name, url, apiFormat, apiKey, models, aliases
    }

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = decodeOr(c, .name, "")
        url = decodeOr(c, .url, "")
        apiFormat = decodeOr(c, .apiFormat, ProxyAPIFormat.anthropic)
        apiKey = decodeOr(c, .apiKey, "")
        models = decodeOr(c, .models, [String]())
        aliases = decodeOr(c, .aliases, [String: String]())
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(url, forKey: .url)
        try c.encode(apiFormat, forKey: .apiFormat)
        try c.encode(apiKey, forKey: .apiKey)
        try c.encode(models, forKey: .models)
        if !aliases.isEmpty { try c.encode(aliases, forKey: .aliases) }
    }
}

public struct ModelProxyConfig: Codable {
    var enabled: Bool = false
    /// Local proxy listen port, 0 = auto-detect an available port
    var port: Int = 0
    /// providers routing table; the first is used as the fallback (when no model matches)
    var providers: [ProviderConfig] = []
    /// Max restart count after the proxy process crashes (same meaning as the mcp section)
    var maxRestarts: Int = 3
    /// Milliseconds to wait before restarting after a crash (same meaning as the mcp section)
    var restartDelayMs: Int = 2000
    /// Identical tool_result dedup: the second and later byte-identical copies become a short notice (on by default)
    var toolOutputDedup: Bool = true
    /// Append "what the proxy rewrote this round" at the end of the response (on by default)
    var responseAnnotationEnabled: Bool = true
    /// Strict routing: unmatched model/alias returns 400 instead of falling back to providers[0]
    var strictRouting: Bool = false
    /// Context-size threshold in tokens: above it the appended line suggests starting a new session (0 = never suggest)
    var contextWarnTokens: Int = 0
    /// Model override for safety-classifier requests (empty = keep the requested model)
    var classifierModel: String = ""
    /// Shell tool output slimming: trim head/tail of overly long output + lossless JSON minify (on by default)
    var outputFilter: OutputFilterConfig = OutputFilterConfig()
    /// Per-model cost calculation rules used by daily usage reporting and the response note
    var pricing: ModelPricingConfig = ModelPricingConfig()

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = decodeOr(c, .enabled, false)
        port = decodeOr(c, .port, 0)
        providers = decodeOr(c, .providers, [ProviderConfig]())
        maxRestarts = decodeOr(c, .maxRestarts, 3)
        restartDelayMs = decodeOr(c, .restartDelayMs, 2000)
        toolOutputDedup = decodeOr(c, .toolOutputDedup, true)
        responseAnnotationEnabled = decodeOr(c, .responseAnnotationEnabled, true)
        strictRouting = decodeOr(c, .strictRouting, false)
        contextWarnTokens = decodeOr(c, .contextWarnTokens, 0)
        classifierModel = decodeOr(c, .classifierModel, "")
        outputFilter = decodeOr(c, .outputFilter, OutputFilterConfig())
        pricing = decodeOr(c, .pricing, ModelPricingConfig())
        classifierAdapters = decodeOr(c, .classifierAdapters, [ClassifierAdapterConfig]())
        clientText = try? c.decodeIfPresent(ClientTextConfig.self, forKey: .clientText)
    }

    /// Safety-classifier adapters (config.yaml `modelProxy.classifierAdapters`); all share the rule directory.
    var classifierAdapters: [ClassifierAdapterConfig] = []
    /// Client-injected text/tag table (optional; defaults to built-in when absent, config is **incremental**)
    var clientText: ClientTextConfig?
}

/// A client-identity allowlist entry for a safety-classifier adapter.
///
/// Client identity is not a protocol fact; every match condition is declared by config.
public struct ClientMatcherConfig: Codable {
    /// Client name (used only in logs to distinguish matches)
    var name: String = ""
    /// Substrings the UA must contain (any one match suffices)
    var userAgentContains: [String] = []
    /// Request header names that must exist (all must exist to match)
    var headerPresent: [String] = []

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = decodeOr(c, .name, "")
        userAgentContains = decodeOr(c, .userAgentContains, [String]())
        headerPresent = decodeOr(c, .headerPresent, [String]())
    }

    enum CodingKeys: String, CodingKey {
        case name, userAgentContains, headerPresent
    }
}

/// Request-shape policy for one classifier adapter.
public struct AdapterRequestConfig: Codable {
    var bypassRewrites: Bool = true
    var rewritePrompt: Bool = true
    var localOnly: Bool = false
    var disableThinking: Bool = true
    var minMaxTokens: Int = 0
    var temperature: Double = 0.0
    var maxMessages: Int = 2
    var allowStream: Bool = false
    var allowTools: Bool = false

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bypassRewrites = decodeOr(c, .bypassRewrites, true)
        rewritePrompt = decodeOr(c, .rewritePrompt, true)
        localOnly = decodeOr(c, .localOnly, false)
        disableThinking = decodeOr(c, .disableThinking, true)
        minMaxTokens = decodeOr(c, .minMaxTokens, 0)
        temperature = decodeOr(c, .temperature, 0.0)
        maxMessages = decodeOr(c, .maxMessages, 2)
        allowStream = decodeOr(c, .allowStream, false)
        allowTools = decodeOr(c, .allowTools, false)
    }

    enum CodingKeys: String, CodingKey {
        case bypassRewrites, rewritePrompt, localOnly, disableThinking, minMaxTokens, temperature
        case maxMessages, allowStream, allowTools
    }
}

/// Transcript extraction settings for one classifier adapter.
public struct AdapterExtractConfig: Codable {
    var messageRole: String = "user"
    var textBlockType: String = "text"
    var transcriptStartTag: String = "<transcript>"
    var transcriptEndTag: String = "</transcript>"
    var skipKeys: [String] = ["user"]

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        messageRole = decodeOr(c, .messageRole, "user")
        textBlockType = decodeOr(c, .textBlockType, "text")
        transcriptStartTag = decodeOr(c, .transcriptStartTag, "<transcript>")
        transcriptEndTag = decodeOr(c, .transcriptEndTag, "</transcript>")
        skipKeys = decodeOr(c, .skipKeys, ["user"])
    }

    enum CodingKeys: String, CodingKey {
        case messageRole, textBlockType, transcriptStartTag, transcriptEndTag, skipKeys
    }
}

/// Verdict-tag settings for one classifier adapter.
public struct AdapterResponseConfig: Codable {
    var severityTag: String = "severity"
    var categoryTag: String = "category"
    var thinkingTag: String = "thinking"
    var threshold: Int = 50
    var maxSeverity: Int = 100
    var categoryPattern: String = "[A-Za-z0-9 &_-]{1,64}"
    var passStopReasons: [String] = ["end_turn", "stop_sequence"]
    var refusalStopReason: String = "refusal"
    var defaultBlockCategory: String = "Blocked"

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        severityTag = decodeOr(c, .severityTag, "severity")
        categoryTag = decodeOr(c, .categoryTag, "category")
        thinkingTag = decodeOr(c, .thinkingTag, "thinking")
        threshold = decodeOr(c, .threshold, 50)
        maxSeverity = decodeOr(c, .maxSeverity, 100)
        categoryPattern = decodeOr(c, .categoryPattern, "[A-Za-z0-9 &_-]{1,64}")
        passStopReasons = decodeOr(c, .passStopReasons, ["end_turn", "stop_sequence"])
        refusalStopReason = decodeOr(c, .refusalStopReason, "refusal")
        defaultBlockCategory = decodeOr(c, .defaultBlockCategory, "Blocked")
    }

    enum CodingKeys: String, CodingKey {
        case severityTag, categoryTag, thinkingTag, threshold, maxSeverity
        case categoryPattern, passStopReasons, refusalStopReason, defaultBlockCategory
    }
}

/// One safety-classifier adapter (`modelProxy.classifierAdapters[]`).
public struct ClassifierAdapterConfig: Codable {
    var id: String = ""
    var name: String = ""
    var builtin: Bool = false
    var enabled: Bool = true
    var apiFormat: ClassifierAPIFormat = .anthropic
    var clients: [ClientMatcherConfig] = []
    var request: AdapterRequestConfig = AdapterRequestConfig()
    var extract: AdapterExtractConfig = AdapterExtractConfig()
    var response: AdapterResponseConfig = AdapterResponseConfig()
    var rewriteInstruction: String = ""

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = decodeOr(c, .id, "")
        name = decodeOr(c, .name, "")
        builtin = decodeOr(c, .builtin, false)
        enabled = decodeOr(c, .enabled, true)
        apiFormat = decodeOr(c, .apiFormat, ClassifierAPIFormat.anthropic)
        clients = decodeOr(c, .clients, [ClientMatcherConfig]())
        request = decodeOr(c, .request, AdapterRequestConfig())
        extract = decodeOr(c, .extract, AdapterExtractConfig())
        response = decodeOr(c, .response, AdapterResponseConfig())
        let responseKeys = try? c.nestedContainer(
            keyedBy: AdapterResponseConfig.CodingKeys.self, forKey: .response
        )
        if apiFormat == .openai {
            if responseKeys?.contains(.passStopReasons) != true {
                response.passStopReasons = ["stop"]
            }
            if responseKeys?.contains(.refusalStopReason) != true {
                response.refusalStopReason = "content_filter"
            }
        }
        rewriteInstruction = decodeOr(c, .rewriteInstruction, "")
    }

    enum CodingKeys: String, CodingKey {
        case id, name, builtin, enabled, apiFormat, clients
        case request, extract, response, rewriteInstruction
    }
}

/// Client-injected text/tag table (config.yaml `modelProxy.clientText`).
///
/// Continuation prompts, summary prefixes and client tags vary by client version and differ across clients, hence a configurable table;
/// config is **incremental** (defaults first, config after), avoiding silently wiping the other defaults by writing just one field.
public struct ClientTextConfig: Codable {
    var replaceDefaults: Bool = false
    var continuationPrefixes: [String] = []
    var summaryPrefixes: [String] = []
    var injectedTags: [String] = []

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        replaceDefaults = decodeOr(c, .replaceDefaults, false)
        continuationPrefixes = decodeOr(c, .continuationPrefixes, [String]())
        summaryPrefixes = decodeOr(c, .summaryPrefixes, [String]())
        injectedTags = decodeOr(c, .injectedTags, [String]())
    }

    enum CodingKeys: String, CodingKey {
        case replaceDefaults, continuationPrefixes, summaryPrefixes, injectedTags
    }
}

/// Cost calculation settings (`modelProxy.pricing`).
///
/// Each rule targets an upstream provider and the actual model sent to it (after alias
/// resolution) and holds a whitelisted expression evaluated per recorded request.
public struct ModelPricingConfig: Codable {
    /// Currency symbol shown next to computed costs; must be exactly one character
    var currencySymbol: String = "¥"
    var models: [ModelPriceRule] = []

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        currencySymbol = decodeOr(c, .currencySymbol, "¥")
        models = decodeOr(c, .models, [ModelPriceRule]())
    }

    enum CodingKeys: String, CodingKey {
        case currencySymbol, models
    }
}

/// One per-provider-model pricing formula (`modelProxy.pricing.models[]`).
public struct ModelPriceRule: Codable {
    var provider: String = ""
    var model: String = ""
    var formula: String = ""

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = decodeOr(c, .provider, "")
        model = decodeOr(c, .model, "")
        formula = decodeOr(c, .formula, "")
    }

    enum CodingKeys: String, CodingKey {
        case provider, model, formula
    }
}

/// Shell tool output slimming (config.yaml `modelProxy.outputFilter`).
///
/// Trims head/tail of long output with a marker and minifies JSON losslessly.
/// Command rules default to an empty table; users add only what they need.
public struct OutputFilterConfig: Codable {
    var enabled: Bool = true
    var maxBytes: Int = 0
    var formatCompress: Bool = true
    /// Fold consecutive repeated lines. **Not lossless** (the line count changes), hence off by default.
    var foldRepeatedLines: Bool = false
    var bypassTools: [String] = []
    /// Additionally declared shell tool names. Names differ across clients, hence a configuration surface rather than hardcoded.
    var shellTools: [String] = []
    var rules: [OutputFilterRule] = []

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = decodeOr(c, .enabled, true)
        maxBytes = decodeOr(c, .maxBytes, 0)
        formatCompress = decodeOr(c, .formatCompress, true)
        foldRepeatedLines = decodeOr(c, .foldRepeatedLines, false)
        bypassTools = decodeOr(c, .bypassTools, [String]())
        shellTools = decodeOr(c, .shellTools, [String]())
        rules = decodeOr(c, .rules, [OutputFilterRule]())
    }

    enum CodingKeys: String, CodingKey {
        case enabled, maxBytes, formatCompress, foldRepeatedLines
        case bypassTools, shellTools, rules
    }
}

/// A single command rule (`modelProxy.outputFilter.rules[]`), semantics aligned with snip's filter:
/// Matches on the first token of `command`, optionally narrowed by `subcommand`; `maxBytes` of 0 uses the global value.
public struct OutputFilterRule: Codable {
    var command: String = ""
    var subcommand: String = ""
    var maxBytes: Int = 0
    var dropLines: [String] = []
    var keepLines: [String] = []

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        command = decodeOr(c, .command, "")
        subcommand = decodeOr(c, .subcommand, "")
        maxBytes = decodeOr(c, .maxBytes, 0)
        dropLines = decodeOr(c, .dropLines, [String]())
        keepLines = decodeOr(c, .keepLines, [String]())
    }

    enum CodingKeys: String, CodingKey {
        case command, subcommand, maxBytes, dropLines, keepLines
    }
}

private func decodeOr<T: Decodable, K: CodingKey>(
    _ container: KeyedDecodingContainer<K>, _ key: K, _ fallback: T,
) -> T {
    (try? container.decodeIfPresent(T.self, forKey: key)) ?? fallback
}

// MARK: - Clipboard

public struct ClipboardConfig: Codable {
    var maxDays: Int = 3
    var excludeApps: [String] = ["SecurityAgent", "KeychainAccess"]
    var hotkey: String = "cmd+shift+c"
    var pollInterval: Double = 0.3

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxDays = try c.decodeIfPresent(Int.self, forKey: .maxDays) ?? 3
        excludeApps =
            try c.decodeIfPresent([String].self, forKey: .excludeApps) ?? [
                "SecurityAgent", "KeychainAccess",
            ]
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? "cmd+shift+c"
        pollInterval = try c.decodeIfPresent(Double.self, forKey: .pollInterval) ?? 0.3
    }
}

// MARK: - Translation

public struct TranslationConfig: Codable {
    var hotkey: String = "option+d"
    var hotkeyOCR: String = "option+s"
    var sourceLang: String = "auto"
    var targetLang: String = "auto"
    var firstLang: String = "zh"
    var secondLang: String = "en"

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? "option+d"
        hotkeyOCR = try c.decodeIfPresent(String.self, forKey: .hotkeyOCR) ?? "option+s"
        sourceLang = try c.decodeIfPresent(String.self, forKey: .sourceLang) ?? "auto"
        targetLang = try c.decodeIfPresent(String.self, forKey: .targetLang) ?? "auto"
        firstLang = try c.decodeIfPresent(String.self, forKey: .firstLang) ?? "zh"
        secondLang = try c.decodeIfPresent(String.self, forKey: .secondLang) ?? "en"
    }
}

// MARK: - Stage

public struct StageConfig: Codable {
    var moveOnDragOut: Bool = true

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        moveOnDragOut = decodeOr(c, .moveOnDragOut, true)
    }
}

// MARK: - RSS

public struct RSSConfig: Codable {
    var feeds: [RSSFeedConfig] = []
    var daily: RSSDailyConfig = .init()

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        feeds = try c.decodeIfPresent([RSSFeedConfig].self, forKey: .feeds) ?? []
        daily = try c.decodeIfPresent(RSSDailyConfig.self, forKey: .daily) ?? .init()
    }
}

/// RSS 日报内置任务配置。cron 为空字符串时只注册手动任务（菜单栏点击触发）。
public struct RSSDailyConfig: Codable {
    var enabled: Bool = false
    var cron: String = "0 10 * * *"
    /// Empty = `<NOTES_DIR>/RSS`
    var outputDir: String = ""
    var markRead: Bool = true
    var maxConcurrency: Int = 4
    var articleMaxChars: Int = 12000
    /// Characters of the article body quoted in the digest.
    var previewChars: Int = 800
    var filterBatch: Int = 40
    var summaryBatch: Int = 4
    /// Only items published within this window enter a digest; 0 disables the window.
    var maxAgeDays: Int = 7
    var maxDigestLinks: Int = 10
    var fetchTimeout: Int = 20
    var llmTimeout: Int = 120
    var filterTypes: [String] = []
    var quality: RSSQualityConfig = .init()

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        cron = try c.decodeIfPresent(String.self, forKey: .cron) ?? "0 10 * * *"
        outputDir = try c.decodeIfPresent(String.self, forKey: .outputDir) ?? ""
        markRead = try c.decodeIfPresent(Bool.self, forKey: .markRead) ?? true
        maxConcurrency = try c.decodeIfPresent(Int.self, forKey: .maxConcurrency) ?? 4
        articleMaxChars = try c.decodeIfPresent(Int.self, forKey: .articleMaxChars) ?? 12000
        previewChars = try c.decodeIfPresent(Int.self, forKey: .previewChars) ?? 800
        filterBatch = try c.decodeIfPresent(Int.self, forKey: .filterBatch) ?? 40
        summaryBatch = try c.decodeIfPresent(Int.self, forKey: .summaryBatch) ?? 4
        maxAgeDays = try c.decodeIfPresent(Int.self, forKey: .maxAgeDays) ?? 7
        maxDigestLinks = try c.decodeIfPresent(Int.self, forKey: .maxDigestLinks) ?? 10
        fetchTimeout = try c.decodeIfPresent(Int.self, forKey: .fetchTimeout) ?? 20
        llmTimeout = try c.decodeIfPresent(Int.self, forKey: .llmTimeout) ?? 120
        filterTypes = try c.decodeIfPresent([String].self, forKey: .filterTypes) ?? []
        quality = try c.decodeIfPresent(RSSQualityConfig.self, forKey: .quality) ?? .init()
    }
}

public struct RSSQualityConfig: Codable {
    var profile: String = "default"
    var threshold: Int = 60
    var maxChars: Int = 12000
    var timeout: Int = 180
    var batchSize: Int = 20
    var maxItems: Int = 0
    var onError: String = "keep"

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profile = try c.decodeIfPresent(String.self, forKey: .profile) ?? "default"
        threshold = try c.decodeIfPresent(Int.self, forKey: .threshold) ?? 60
        maxChars = try c.decodeIfPresent(Int.self, forKey: .maxChars) ?? 12000
        timeout = try c.decodeIfPresent(Int.self, forKey: .timeout) ?? 180
        batchSize = try c.decodeIfPresent(Int.self, forKey: .batchSize) ?? 20
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? 0
        onError = try c.decodeIfPresent(String.self, forKey: .onError) ?? "keep"
    }
}

public struct RSSFeedConfig: Codable {
    var name: String
    var url: String
    var tags: [String] = []

    public init(name: String, url: String, tags: [String] = []) {
        self.name = name
        self.url = url
        self.tags = tags
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        url = try c.decode(String.self, forKey: .url)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    }
}

// MARK: - Notification

public struct NotificationConfig: Codable {
    var enabled: Bool = true

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

// MARK: - Task

public enum TaskTriggerMode: String, Codable {
    case cron
    case manual
}

public struct TaskConfig: Codable {
    var name: String = ""
    var trigger: String = ""  // cron expression or event name
    var exec: TaskExecConfig = .sh("")
    var enabled: Bool = true
    var mode: TaskTriggerMode = .cron

    public init() {}

    public init(
        name: String = "", trigger: String = "", exec: TaskExecConfig = .sh(""),
        enabled: Bool = true, mode: TaskTriggerMode = .cron
    ) {
        self.name = name
        self.trigger = trigger
        self.exec = exec
        self.enabled = enabled
        self.mode = mode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        trigger = try c.decodeIfPresent(String.self, forKey: .trigger) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        mode = (try? c.decode(TaskTriggerMode.self, forKey: .mode)) ?? .cron
        // exec may be a string (auto-inferred) or a dictionary (explicitly declared)
        if let str = try? c.decode(String.self, forKey: .exec) {
            exec = TaskExecConfig.infer(from: str)
        } else if let dict = try? c.decode(TaskExecConfig.self, forKey: .exec) {
            exec = dict
        } else {
            exec = .sh("")
        }
    }
}

public enum TaskExecConfig: Codable {
    case sh(String)
    case js(String)
    case shortcuts(String)
    case py(String)

    enum CodingKeys: String, CodingKey { case type, command }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        let cmd = try c.decode(String.self, forKey: .command)
        switch type {
        case "sh": self = .sh(cmd)
        case "js": self = .js(cmd)
        case "shortcuts": self = .shortcuts(cmd)
        case "py": self = .py(cmd)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: c, debugDescription: "Unknown exec type: \(type)",
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .sh(let v):
            try c.encode("sh", forKey: .type)
            try c.encode(v, forKey: .command)
        case .js(let v):
            try c.encode("js", forKey: .type)
            try c.encode(v, forKey: .command)
        case .shortcuts(let v):
            try c.encode("shortcuts", forKey: .type)
            try c.encode(v, forKey: .command)
        case .py(let v):
            try c.encode("py", forKey: .type)
            try c.encode(v, forKey: .command)
        }
    }

    /// Process execution config — contains the configured Process and pipes
    struct ProcessConfig {
        let task: Process
        let outputPipe: Pipe
        let errorPipe: Pipe
    }

    /// Inherit the parent environment without the multi-tenant table: the desktop
    /// host is a single-tenant local process and tasks must not see tenant routing.
    static func sanitizedEnvironment(
        from base: [String: String] = ProcessInfo.processInfo.environment,
    ) -> [String: String] {
        var env = base
        env.removeValue(forKey: "GATEWAY_TENANTS")
        return env
    }

    /// Convert the config into a ProcessConfig
    func toProcess() -> ProcessConfig {
        let outPipe = Pipe()
        let errPipe = Pipe()
        let task = Process()
        task.standardOutput = outPipe
        task.standardError = errPipe
        task.environment = Self.sanitizedEnvironment()

        switch self {
        case .sh(let cmd):
            task.executableURL = URL(fileURLWithPath: "/bin/bash")
            task.arguments = ["-c", cmd]
        case .js(let code):
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = ["-l", "JavaScript", "-e", code]
        case .shortcuts(let name):
            task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            task.arguments = ["run", name]
        case .py(let code):
            task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            task.arguments = ["python3", "-c", code]
        }

        return ProcessConfig(task: task, outputPipe: outPipe, errorPipe: errPipe)
    }

    var typeName: String {
        switch self {
        case .sh: "sh"
        case .js: "js"
        case .shortcuts: "shortcuts"
        case .py: "py"
        }
    }

    var commandText: String {
        switch self {
        case .sh(let v), .js(let v), .shortcuts(let v), .py(let v): v
        }
    }

    static func make(type: String, command: String) -> TaskExecConfig {
        switch type {
        case "js": .js(command)
        case "shortcuts": .shortcuts(command)
        case "py": .py(command)
        default: .sh(command)
        }
    }

    /// Auto-infer the execution type from a string
    static func infer(from raw: String) -> TaskExecConfig {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasSuffix(".sh") { return .sh(t) }
        if t.hasSuffix(".js") || t.contains("Application(") { return .js(t) }
        if t.hasSuffix(".py") || t.contains("def ") || t.contains("import ") { return .py(t) }
        if t.contains("\n") { return .sh(t) }  // multiline defaults to shell
        return .shortcuts(t)  // single line defaults to a shortcut name
    }
}
