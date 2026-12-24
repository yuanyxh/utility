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
        XCTAssertEqual(
            composed,
            "---system_prompts\nsys\n---system_prompts\n\n---content\nbody\n---content"
        )
        let tricky = PromptManager.composeUserPrompt(system: "{content}", content: "body")
        XCTAssertEqual(
            tricky,
            "---system_prompts\n{content}\n---system_prompts\n\n---content\nbody\n---content"
        )
        let taskEnv = PythonScriptRunner.taskEnvironmentOverrides(memoryServerURL: "http://127.0.0.1:9001")
        XCTAssertEqual(taskEnv[GatewaySummarizeContract.memoryServerURLEnv], "http://127.0.0.1:9001")
        XCTAssertEqual(GatewaySummarizeContract.module, GatewayEntry.summarize)
    }

    func testLLMConstantsComeFromGeneratedContract() {
        XCTAssertEqual(LLMRetryPolicy.maxAttemptsCap, 2)
        XCTAssertEqual(LLMRetryPolicy().baseDelay, 0.5)
        XCTAssertTrue(LLMFailureKind.timeoutRead.isRetryable)
        XCTAssertTrue(LLMFailureKind.timeoutConnect.isRetryable)
        XCTAssertTrue(LLMFailureKind.timeoutWrite.isRetryable)
        XCTAssertTrue(LLMFailureKind.timeoutPool.isRetryable)
        XCTAssertTrue(LLMFailureKind.connection.isRetryable)
        XCTAssertTrue(LLMFailureKind.protocolViolation.isRetryable)
        XCTAssertTrue(LLMFailureKind.httpRateLimit.isRetryable)
        XCTAssertTrue(LLMFailureKind.httpServer.isRetryable)
        XCTAssertFalse(LLMFailureKind.httpAuth.isRetryable)
        XCTAssertFalse(LLMFailureKind.httpClient.isRetryable)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 401), .httpAuth)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 403), .httpAuth)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 402), .httpQuota)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 429), .httpRateLimit)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 500), .httpServer)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 599), .httpServer)
        XCTAssertEqual(LLMFailureKind.from(httpStatus: 400), .httpClient)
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
