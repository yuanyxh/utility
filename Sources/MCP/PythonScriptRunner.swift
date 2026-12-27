import Foundation

/// Unified entry point for executing Python scripts.
///
/// For every gateway entry module (see `GatewayEntry`), venv location, bootstrap arguments,
/// environment variable construction, one-shot execution, and the resident daemon are all
/// consolidated here; callers no longer each implement their own.
/// Business decisions (state semantics, event broadcast, reuse probing, notification) remain with the
/// composing parties (MCPProcessManager / TokenProxyManager); this class only provides the generic skeleton.
enum PythonScriptRunner {
    // MARK: - venv path (single source of truth)

    /// Path to the Python venv where MCP dependencies are installed.
    /// Auto-detect the system Python version and construct the corresponding venv path.
    /// Created by `GatewayInstaller` on first launch (venv + the bundled gateway wheel)
    /// Lazily resolved once and cached.
    ///
    /// Resolution spawns a child process (`/usr/bin/env python3 --version`) and synchronously waits
    /// for it to exit, and this property is called from many places (`resolvePython`, `shellCommand`,
    /// `pythonCheck`, etc.) -- making it a computed property that re-resolves each time would make every
    /// call point pay for a process creation and blocking wait for nothing. The venv path does not change
    /// during the process lifetime, so caching is safe.
    static let pythonVenvPath: String = resolveVenvPath()

    /// `~/.config/utility/mcp-venv` — the installer needs it before the interpreter exists.
    static let venvDir: String = AppPaths.configDir
        .appendingPathComponent("mcp-venv")
        .path

    private static func resolveVenvPath() -> String {
        let venvDir = venvDir

        // Detect the system Python version (e.g. python3.12)
        if let version = detectPythonVersion() {
            // Try the exact versioned path: ~/.config/utility/mcp-venv/bin/python3.12
            let versionedPath = "\(venvDir)/bin/python\(version)"
            if FileManager.default.fileExists(atPath: versionedPath) {
                return versionedPath
            }
        }

        // Fall back to the generic path: ~/.config/utility/mcp-venv/bin/python3
        return "\(venvDir)/bin/python3"
    }

    /// Detect the system Python version number (e.g. "3.12"); returns nil on failure
    private static func detectPythonVersion() -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        task.arguments = ["python3", "--version"]
        task.standardOutput = Pipe()
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        let data = (task.standardOutput as! Pipe).fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let components = output.components(separatedBy: " ").last?.components(separatedBy: ".")
        guard let components, components.count >= 2 else { return nil }
        return "\(components[0]).\(components[1])"
    }

    /// True when the gateway can be imported: a sibling checkout provides sources, or the venv
    /// holds a verified install. A bare venv is not enough — the wheel install may have failed
    /// offline, and registering tasks against it would fail every run.
    static var isGatewayAvailable: Bool {
        GatewayResources.developmentSourceRoot() != nil || GatewayInstaller.isInstalled
    }

    /// Resolve an available python executable: prefer the mcp venv, fall back to the system python3 when missing.
    static func resolvePython() -> String? {
        if FileManager.default.fileExists(atPath: pythonVenvPath) {
            return pythonVenvPath
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        task.arguments = ["bash", "-c", "command -v python3 || command -v python"]
        task.standardOutput = Pipe()
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        let data = (task.standardOutput as! Pipe).fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Entry module resolution (single source of truth)

    /// `-c` code that runs `main()` of a gateway entry module, so the host never needs a
    /// script path inside the bundle. `sys.exit` propagates the module's return code —
    /// without it a failing task still exits 0 and the scheduler counts it as success.
    static func bootstrapCode(for module: String) -> String {
        "import sys; from \(module) import main; sys.exit(main())"
    }

    static func bootstrapArguments(for module: String) -> [String] {
        ["-c", bootstrapCode(for: module)]
    }

    // MARK: - Environment variables (single source of truth)

    /// Common base environment variables; config-surface values live only in agent-gateway.yaml.
    /// Script-specific runtime variables (ports, proxy, timeouts) are appended by callers via
    /// `environment(overrides:)`.
    static func baseEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        // The desktop host is a single-tenant local process; never inherit a tenant table.
        env.removeValue(forKey: "GATEWAY_TENANTS")
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        let general = ConfigManager.shared.config.general
        if general.proxyEnabled, let proxyURL = URLSessionManager.shared.systemProxyURL {
            let proxyString = proxyURL.absoluteString
            env["HTTP_PROXY"] = proxyString
            env["HTTPS_PROXY"] = proxyString
            env["http_proxy"] = proxyString
            env["https_proxy"] = proxyString
        }
        for (key, value) in sharedCrossLanguageEnvironment() {
            env[key] = value
        }
        return env
    }

    /// Shared by resident services and `.sh` tasks; do not duplicate per caller.
    private static func sharedCrossLanguageEnvironment() -> [String: String] {
        var env: [String: String] = [:]
        env.merge(rerankEnvironment()) { _, new in new }
        env.merge(languageEnvironment()) { _, new in new }
        env.merge(gatewayPathEnvironment()) { _, new in new }
        env.merge(tenantEnvironment()) { _, new in new }
        env[GatewayRuntimeContract.proxyPortEnv] = String(
            TokenProxyManager.shared.currentPort)
        env[EnvKeys.gatewayInternalToken] = TokenProxyManager.internalAuthToken
        if let binary = Bundle.main.executableURL?.path, !binary.isEmpty {
            env["GATEWAY_SEARCH_PROVIDERS"] = gatewaySearchProviders(binary: binary)
            env[EnvKeys.gatewayRenderProvider] = gatewayRenderProvider(binary: binary)
        }
        if let devRoot = GatewayResources.developmentSourceRoot() {
            env["PYTHONPATH"] = devRoot
        }
        return env
    }

    /// Search providers injected into the gateway. The gateway never discovers this binary itself.
    private static func gatewaySearchProviders(binary: String) -> String {
        let command = [binary, "websearch", "--query", "{q}", "--limit", "{limit}"]
        let payload: ConfigValue = .object([
            "google": .object([
                "command": .array(command.map { .string($0) }),
                "timeout": .int(25),
            ])
        ])
        guard let data = try? payload.jsonData(pretty: false, sortedKeys: true),
            let json = String(data: data, encoding: .utf8)
        else { return "" }
        return json
    }

    /// Offscreen renderer command for the gateway read tier. Shared by both injection points.
    private static func gatewayRenderProvider(binary: String) -> String {
        let command = [
            binary, "render", "--url", "{url}", "--timeout", "{timeout}",
        ]
        let payload: ConfigValue = .object([
            "command": .array(command.map { .string($0) }),
            "timeout": .int(30),
        ])
        guard let data = try? payload.jsonData(pretty: false, sortedKeys: true),
            let json = String(data: data, encoding: .utf8)
        else { return "" }
        return json
    }

    // MARK: - Cross-language env values (shared by the service process and `.sh` tasks)

    /// UI/prompt language resolved from config plus the system preference.
    static func languageEnvironment() -> [String: String] {
        var env: [String: String] = [:]
        env[EnvKeys.gatewayLang] = L10n.resolvedLanguage(
            configured: ConfigManager.shared.config.general.language,
        )
        return env
    }

    /// Re-ranking model location and its kill switch.
    static func rerankEnvironment() -> [String: String] {
        var env: [String: String] = [:]
        env[EnvKeys.rerankModelDir] = AppPaths.rerankerModelDir.path
        if let recall = ProcessInfo.processInfo.environment[EnvKeys.recallRerank], !recall.isEmpty {
            env[EnvKeys.recallRerank] = recall
        }
        return env
    }

    /// Gateway data, cache and config roots; without these it falls back to its own defaults.
    static func gatewayPathEnvironment() -> [String: String] {
        [
            GatewayRuntimeContract.gatewayHomeEnv: AppPaths.configDir.path,
            GatewayRuntimeContract.gatewayCacheEnv: AppPaths.cacheDir.path,
            GatewayRuntimeContract.gatewayConfigEnv: GatewayConfigWriter.fileURL.path,
        ]
    }

    /// Local tenant identity shared by resident services and `.sh` tasks.
    static func tenantEnvironment() -> [String: String] {
        var env: [String: String] = [
            GatewayRuntimeContract.tenantIDEnv: GatewayRuntimeContract.defaultTenantID,
            GatewayRuntimeContract.tenantRootEnv: AppPaths.configDir.path,
        ]
        let username = NSUserName()
        if !username.isEmpty { env[GatewayRuntimeContract.userIDEnv] = username }
        return env
    }

    /// Knowledge base notes directory (empty config -> `<config domain>/notes`). Also shared by the two injection points.
    static func resolvedNotesDir() -> String? {
        guard let mcp = ConfigManager.shared.config.mcp else { return nil }
        // Empty string = use the default path
        return mcp.knowledgeBasePath.isEmpty
            ? AppPaths.configDir.appendingPathComponent("notes").path
            : (mcp.knowledgeBasePath as NSString).expandingTildeInPath
    }

    /// The env the internal `.sh` tasks need inlined (**the minimal common set for the service process and scheduled tasks**).
    ///
    /// The difference from `baseEnvironment()` is **intentional**: `.sh` runs through `/bin/bash -c`, and inlining all of
    /// baseEnvironment (inherited environment, proxy settings, etc.) into the command string both pollutes it and can be
    /// truncated if a value contains spaces, so only the keys the script truly needs are listed here. But **the values must
    /// share the same source as baseEnvironment** (`aiEnvironment()` / `resolvedNotesDir()`) -- when adding a cross-language
    /// env, both places must be handled.
    /// `MEMORY_SERVER_URL` / `SUMMARY_EXCLUDE_TAGS` are unique to the `.sh` side and passed by the caller.
    static func taskEnvironmentOverrides(
        memoryServerURL: String,
    ) -> [String: String] {
        var overrides = sharedCrossLanguageEnvironment()
        overrides["PYTHONDONTWRITEBYTECODE"] = "1"
        overrides[GatewaySummarizeContract.memoryServerURLEnv] = memoryServerURL
        return overrides
    }

    /// baseEnvironment + script-specific overrides.
    static func environment(overrides: [String: String]) -> [String: String] {
        var env = baseEnvironment()
        for (key, value) in overrides {
            env[key] = value
        }
        return env
    }

    // MARK: - Shell command construction (for TaskScheduler .sh tasks)

    /// Single-quote a value for `/bin/bash -c` (embedded single quotes are escaped).
    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Build a shell command string: `KEY=VALUE ... pythonVenv script args`.
    /// TaskScheduler's .sh runs through `/bin/bash -c`; TaskExecConfig.toProcess() inherits the app environment
    /// (with tenant tables stripped), so only the script-specific variables are inlined as `KEY=VALUE` prefixes.
    ///
    /// Note: only inline the variables the caller explicitly provides (environmentOverrides); do not stuff in
    /// baseEnvironment() -- it starts from ProcessInfo.processInfo.environment and would bring in every inherited
    /// environment variable, polluting the command and carrying values with spaces/special characters. bash itself
    /// inherits the parent process environment, so only the overrides the script needs are injected here (consistent
    /// with the existing call behavior).
    static func shellCommand(
        entry: String,
        arguments: [String] = [],
        environmentOverrides: [String: String] = [:],
    ) -> String {
        var parts: [String] = []
        // Sorting keeps the output stable (KEY order does not affect bash semantics)
        for key in environmentOverrides.keys.sorted() {
            // Quoting is required: bash strips the double quotes of a JSON array
            // (`["a","b"]` -> `[a,b]`) and splits values containing spaces.
            parts.append("\(key)=\(shellQuote(environmentOverrides[key] ?? ""))")
        }
        parts.append(shellQuote(pythonVenvPath))
        parts.append("-c")
        parts.append(shellQuote(bootstrapCode(for: entry)))
        parts.append(contentsOf: arguments.map(shellQuote))
        return parts.joined(separator: " ")
    }

}
