import XCTest

@testable import utility

final class GatewayDomainContractTests: XCTestCase {
    func testTaskSnapshotFieldsMatchScheduleContract() throws {
        let snapshot = TaskStatusSnapshot.initial(task: "mcp-summary", enabled: true)
        let object = try ConfigValue.fromEncodable(snapshot)
        XCTAssertEqual(
            Set(object.objectValue?.keys.map { $0 } ?? []),
            Set(GatewayMemoryContract.scheduleTaskFields)
        )
        XCTAssertEqual(TaskStatusSnapshot.fieldNames.sorted(), GatewayMemoryContract.scheduleTaskFields.sorted())
        XCTAssertTrue(GatewayMemoryContract.scheduleStatuses.contains(snapshot.status))
        let disabled = TaskStatusSnapshot.initial(task: "rss-daily", enabled: false)
        XCTAssertEqual(disabled.status, ProtocolConventions.DomainStatus.ScheduleRunStatus.disabled)
    }

    func testTraceIdMatchesConventionPattern() {
        let trace = GatewayClock.traceID()
        XCTAssertTrue(trace.hasPrefix(ProtocolConventions.Trace.prefix))
        let pattern = "^rt_[0-9]{8}_[0-9]{6}_[0-9a-f]{6}$"
        XCTAssertNotNil(trace.range(of: pattern, options: .regularExpression))
        let timestamp = GatewayClock.timestamp()
        XCTAssertNotNil(
            timestamp.range(of: "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}\\.\\d{3}Z$", options: .regularExpression)
        )
    }

    func testPromptAndSummarizeContractsMatchHostConstants() {
        XCTAssertEqual(PromptManager.fallbackLanguage, GatewayPromptContract.fallbackLanguage)
        XCTAssertEqual(PromptManager.systemPromptsDelimiter, GatewayPromptContract.systemPromptsDelimiter)
        XCTAssertEqual(PromptManager.contentDelimiter, GatewayPromptContract.contentDelimiter)
        let composed = PromptManager.composeUserPrompt(system: "sys", content: "body")
        XCTAssertTrue(composed.contains(GatewayPromptContract.systemPromptsDelimiter))
        XCTAssertTrue(composed.contains(GatewayPromptContract.contentDelimiter))
        let taskEnv = PythonScriptRunner.taskEnvironmentOverrides(memoryServerURL: "http://127.0.0.1:9001")
        XCTAssertEqual(taskEnv[GatewaySummarizeContract.memoryServerURLEnv], "http://127.0.0.1:9001")
        XCTAssertEqual(GatewaySummarizeContract.module, GatewayEntry.summarize)
    }

    func testQualityRequestFieldsAndFilterTypeNormalization() throws {
        let request = MCPClient.qualityBatchBody(
            items: [QualityScoreItem(id: "1", text: "t", title: "ti", source: "s")],
            profile: "default",
            maxChars: 1000,
            reasonLanguage: "zh-Hans",
            timeout: 30,
            filterTypes: ["  ai   news ", "AI news", "ai news", " "]
        )
        let body = try ConfigValue.fromEncodable(request)
        let keys = Set(body.objectValue?.keys.map { $0 } ?? [])
        XCTAssertTrue(keys.isSubset(of: Set(GatewayQualityContract.scoreBatchBodyFields)))
        for required in GatewayQualityContract.scoreBatchRequiredFields {
            XCTAssertTrue(keys.contains(required), "missing required field \(required)")
        }
        XCTAssertEqual(
            RSSQualitySelection.normalizedFilterTypes(["  ai   news ", "AI news", "ai news", " "]),
            ["ai news", "AI news"]
        )
        XCTAssertEqual(
            Set(GatewayQualityContract.contents.filter { $0 != "text" }),
            ["media", "document", "other"]
        )
    }

    func testMeshHostDefaultsAndProxySummaryShape() throws {
        let card = MeshCard(id: "ws-1", name: "utility", endpoint: "ws-1")
        XCTAssertEqual(card.kind, GatewayMeshContract.hostKind)
        XCTAssertEqual(card.transport, GatewayMeshContract.hostTransport)
        XCTAssertEqual(card.capabilities, [GatewayMeshContract.hostCapability])
        let protocolConfig = WorkspaceProtocolConfig()
        XCTAssertEqual(protocolConfig.capabilities, [GatewayMeshContract.hostCapability])
        let summary = try JSONDecoder().decode(
            TokenProxyManager.TodaySummary.self,
            from: Data(
                #"{"input_tokens":1,"output_tokens":2,"cache_read_tokens":3,"total_requests":4,"invalid_requests":5}"#
                    .utf8)
        )
        XCTAssertEqual(summary.total_requests, 4)
        XCTAssertEqual(GatewayProxyContract.usageSummaryPath, "/usage/summary")
        XCTAssertEqual(GatewayMeshContract.healthPath, GatewayRuntimeContract.meshHealthPath)
    }
}
