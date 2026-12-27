import XCTest

@testable import utility

final class GatewayEnvironmentTests: XCTestCase {
    func testSharedVariablesStayAlignedAcrossInjectionPoints() {
        let base = PythonScriptRunner.baseEnvironment()
        let task = PythonScriptRunner.taskEnvironmentOverrides(
            memoryServerURL: "http://127.0.0.1:9001",
        )
        let shared = [
            EnvKeys.gatewayLang,
            EnvKeys.rerankModelDir,
            GatewayRuntimeContract.gatewayHomeEnv,
            GatewayRuntimeContract.gatewayCacheEnv,
            GatewayRuntimeContract.gatewayConfigEnv,
            GatewayRuntimeContract.tenantIDEnv,
            GatewayRuntimeContract.tenantRootEnv,
            GatewayRuntimeContract.userIDEnv,
            GatewayRuntimeContract.proxyPortEnv,
            EnvKeys.gatewayInternalToken,
        ]
        for key in shared {
            XCTAssertNotNil(base[key], "base missing \(key)")
            XCTAssertEqual(task[key], base[key], "drift for \(key)")
        }
        XCTAssertEqual(task[GatewayRuntimeContract.tenantIDEnv], GatewayRuntimeContract.defaultTenantID)
        XCTAssertEqual(task[GatewayRuntimeContract.tenantRootEnv], AppPaths.configDir.path)
        XCTAssertEqual(task[EnvKeys.gatewayRenderProvider], base[EnvKeys.gatewayRenderProvider])
        XCTAssertEqual(task["PYTHONDONTWRITEBYTECODE"], "1")
    }

    func testTenantEnvironmentIsLocalSingleTenantOnly() {
        let env = PythonScriptRunner.tenantEnvironment()
        let allowed = Set([
            GatewayRuntimeContract.tenantIDEnv,
            GatewayRuntimeContract.tenantRootEnv,
            GatewayRuntimeContract.userIDEnv,
            GatewayRuntimeContract.proxyPortEnv,
            EnvKeys.gatewayInternalToken,
        ])
        XCTAssertTrue(Set(env.keys).isSubset(of: allowed), "unexpected keys: \(env.keys)")
        XCTAssertNil(env["GATEWAY_TENANTS"])
        XCTAssertEqual(env[GatewayRuntimeContract.tenantIDEnv], GatewayRuntimeContract.defaultTenantID)
        XCTAssertEqual(env[GatewayRuntimeContract.tenantRootEnv], AppPaths.configDir.path)
        let local = UnixSocketIPC.Tenant.local()
        XCTAssertEqual(local.tenantID, GatewayRuntimeContract.defaultTenantID)
        XCTAssertEqual(local.root, AppPaths.configDir.path)
    }

    func testRuntimeEnvironmentKeysMatchContract() {
        let env = PythonScriptRunner.gatewayPathEnvironment()
        XCTAssertEqual(env[GatewayRuntimeContract.gatewayHomeEnv], AppPaths.configDir.path)
        XCTAssertEqual(env[GatewayRuntimeContract.gatewayCacheEnv], AppPaths.cacheDir.path)
        XCTAssertEqual(env[GatewayRuntimeContract.gatewayConfigEnv], GatewayConfigWriter.fileURL.path)
        XCTAssertEqual(GatewayRuntimeContract.healthPath, "/health")
        XCTAssertEqual(PortProbe.Base.gatewayEdge, GatewayRuntimeContract.gatewayEdgeBasePort)
        XCTAssertEqual(PortProbe.Base.tokenProxy, GatewayRuntimeContract.proxyBasePort)
        XCTAssertEqual(GatewayEntry.gatewayEdge, "agent_gateway.services.edge.server")
        XCTAssertEqual(GatewayEntry.memoryWorker, "agent_gateway.services.memory.worker")
        XCTAssertEqual(GatewayEntry.schedulerWorker, "agent_gateway.services.scheduler.worker")
    }

    func testContractVersionMatchesSupportedProtocol() {
        XCTAssertEqual(
            GatewayResources.contractVersion(named: "prompts.json"),
            ProtocolConventions.contractVersion,
        )
        XCTAssertTrue(GatewayResources.supportsContract("prompts.json"))
    }

    func testConfigWriterPreservesGatewayKeysAndUsesSchema() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("config-writer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: directory, resultingItemURL: nil) }
        let file = GatewayConfigWriter.fileURL(in: directory)
        try Data(
            #"{"search":{"runtime":{"legacyExtra":"keep"}},"llm":{"apiKey":"old","baseURL":"http://old","extra":"keep"}}"#
                .utf8
        ).write(to: file)
        try GatewayConfigWriter.write(AppConfig(), to: file)
        let object = try ConfigValue.loadJSON(Data(contentsOf: file))
        XCTAssertEqual(object["search"]?["runtime"]?["legacyExtra"], .string("keep"))
        XCTAssertEqual(object["llm"]?["extra"], .string("keep"))
        XCTAssertNil(object["llm"]?["apiKey"])
        XCTAssertNil(object["llm"]?["baseURL"])
        XCTAssertTrue(GatewayConfigSchema.covers("llm.model"))
        XCTAssertTrue(GatewayConfigSchema.covers("llm.timeout"))
        XCTAssertTrue(GatewayConfigSchema.covers("search.providers"))
        XCTAssertFalse(GatewayConfigSchema.covers("not.a.real.key"))
        XCTAssertFalse(GatewayConfigSchema.covers("search.typo.deep"))
        XCTAssertFalse(GatewayConfigSchema.covers("retrieval.typo"))
    }

    func testConfigWriterDropsLegacyProxyURLAndDefaultStateDir() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("config-writer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.trashItem(at: directory, resultingItemURL: nil) }
        let file = GatewayConfigWriter.fileURL(in: directory)

        try Data(
            #"{"server":{"proxy":{"url":"http://legacy.invalid","unknown":"keep"}},"graph":{"stateDir":".agent-gateway"}}"#
                .utf8
        ).write(to: file)
        var config = AppConfig()
        config.modelProxy = nil
        try GatewayConfigWriter.write(config, to: file)
        var object = try ConfigValue.loadJSON(Data(contentsOf: file))
        XCTAssertNil(object["server"]?["proxy"]?["url"])
        XCTAssertEqual(object["server"]?["proxy"]?["unknown"], .string("keep"))
        XCTAssertNil(object["graph"]?["stateDir"])

        var proxy = ModelProxyConfig()
        proxy.enabled = true
        config.modelProxy = proxy
        try Data(
            #"{"server":{"proxy":{"url":"http://legacy.invalid"}},"graph":{"stateDir":"custom-state"}}"#.utf8
        ).write(to: file)
        try GatewayConfigWriter.write(config, to: file)
        object = try ConfigValue.loadJSON(Data(contentsOf: file))
        XCTAssertNil(object["server"]?["proxy"]?["url"])
        XCTAssertEqual(object["graph"]?["stateDir"], .string("custom-state"))
    }
}
