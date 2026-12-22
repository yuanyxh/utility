import XCTest

@testable import utility

final class RSSQualityTests: XCTestCase {
    func testQualityConfigDefaultsWhenBlockMissing() throws {
        let json = """
            {"enabled":true,"cron":"0 10 * * *"}
            """
        let cfg = try JSONDecoder().decode(RSSDailyConfig.self, from: Data(json.utf8))
        XCTAssertEqual(cfg.quality.profile, "default")
        XCTAssertEqual(cfg.quality.threshold, 60)
        XCTAssertEqual(cfg.quality.maxChars, 12000)
        XCTAssertEqual(cfg.quality.timeout, 180)
        XCTAssertEqual(cfg.quality.batchSize, 20)
        XCTAssertEqual(cfg.quality.maxItems, 0)
        XCTAssertEqual(cfg.quality.onError, "keep")
    }

    func testQualityConfigExplicitAndPartialDecode() throws {
        let json = """
            {"quality":{"threshold":72,"onError":"filter"}}
            """
        let cfg = try JSONDecoder().decode(RSSDailyConfig.self, from: Data(json.utf8))
        XCTAssertEqual(cfg.quality.threshold, 72)
        XCTAssertEqual(cfg.quality.onError, "filter")
        XCTAssertEqual(cfg.quality.batchSize, 20)
    }

    func testLegacyQualityModeKeyIsIgnored() throws {
        let json = """
            {"quality":{"mode":"off","threshold":72}}
            """
        let cfg = try JSONDecoder().decode(RSSDailyConfig.self, from: Data(json.utf8))
        XCTAssertEqual(cfg.quality.threshold, 72)
    }

    func testFilterTypesDecodeAndLegacyClashIgnored() throws {
        let json = """
            {"filterTypes":["个人叙事","outdated"],"clash":{"enabled":true}}
            """
        let cfg = try JSONDecoder().decode(RSSDailyConfig.self, from: Data(json.utf8))
        XCTAssertEqual(cfg.filterTypes, ["个人叙事", "outdated"])
        XCTAssertTrue(cfg.filterTypes.count == 2)
    }

    func testQualityBatchBodyShape() {
        let items = [
            QualityScoreItem(
                id: "0", text: "body", title: "title", source: "feed"
            )
        ]
        let request = MCPClient.qualityBatchBody(
            items: items,
            profile: "default",
            maxChars: 9000,
            reasonLanguage: "zh",
            timeout: 90,
            filterTypes: ["过浅", "广告"]
        )
        let body = try! ConfigValue.fromEncodable(request)
        XCTAssertEqual(body["profile"]?.stringValue, "default")
        XCTAssertEqual(body["max_chars"]?.intValue, 9000)
        XCTAssertEqual(body["reason_language"]?.stringValue, "zh")
        XCTAssertEqual(body["timeout"], .double(90))
        XCTAssertEqual(
            body["filter_types"]?.arrayValue?.compactMap { $0.stringValue },
            ["过浅", "广告"]
        )
        let encodedItems = body["items"]?.arrayValue
        XCTAssertEqual(encodedItems?.first?["id"]?.stringValue, "0")
        XCTAssertEqual(encodedItems?.first?["text"]?.stringValue, "body")
        XCTAssertEqual(encodedItems?.first?["truncated"]?.boolValue, false)
    }

    func testQualityResponseDecodesPartialFailures() throws {
        let json = """
            {"ok":true,"trace_id":"rt_1","results":[
              {"id":"0","ok":true,"score":82.5,"reasons":["deep"],
               "deduction":"lacks data",
               "dimensions":[{"name":"depth","score":82.5,"weight":0.25}],
               "category":"media","kind":"digest","types":["release_announcement","dataset_release"],
               "engine":"llm","degraded":false,"truncated":false,"cached":false},
              {"id":"1","ok":false,"error_code":"llm_timeout","degraded":true}
            ],"stats":{"total":2,"ok":1,"failed":1},"error_code":""}
            """
        let response = try JSONDecoder().decode(
            QualityBatchResponse.self, from: Data(json.utf8)
        )
        XCTAssertTrue(response.ok)
        XCTAssertEqual(response.traceId, "rt_1")
        XCTAssertEqual(response.results?.count, 2)
        XCTAssertEqual(response.results?.first?.score, 82.5)
        XCTAssertEqual(response.results?.first?.deduction, "lacks data")
        XCTAssertEqual(response.results?.first?.category, "media")
        XCTAssertEqual(response.results?.first?.kind, "digest")
        XCTAssertEqual(
            response.results?.first?.types, ["release_announcement", "dataset_release"]
        )
        XCTAssertEqual(response.results?.last?.errorCode, "llm_timeout")
    }

    func testQualityResponseDecodesTopLevelError() throws {
        let json = """
            {"ok":false,"error_code":"too_many_items"}
            """
        let response = try JSONDecoder().decode(
            QualityBatchResponse.self, from: Data(json.utf8)
        )
        XCTAssertFalse(response.ok)
        XCTAssertEqual(response.errorCode, "too_many_items")
        XCTAssertNil(response.results)
    }
}
