import XCTest

@testable import utility

final class RSSDigestServiceJSONTests: XCTestCase {
    func testStrictJSONPassesThrough() {
        let raw = #"{"items":[{"index":0,"summary":"ok"}]}"#
        let parsed = RSSDigestService.jsonObject(raw)
        XCTAssertEqual(parsed?["items"]?.arrayValue?.count, 1)
    }

    func testSalvageRecoversAllCompleteItemsInTruncatedResponse() {
        let raw =
            "```json\n{\"items\":["
            + "{\"index\":0,\"title_translation\":\"标题\",\"summary\":\"line1\nline2\",\"keep_reason\":\"r\"},"
            + "{\"index\":1,\"title_translation\":\"\",\"summary\":\"nested {braces} [ok]\",\"keep_reason\":\"r\"},"
            + "{\"index\":2,\"title_translation\":\"\",\"summary\":\"cut off"
        let parsed = RSSDigestService.jsonObject(raw)
        let items = parsed?["items"]?.arrayValue
        XCTAssertEqual(items?.count, 2)
        XCTAssertEqual(items?.first?["summary"]?.stringValue, "line1\nline2")
        XCTAssertEqual(items?.last?["summary"]?.stringValue, "nested {braces} [ok]")
    }

    func testSalvageRecoversArbitraryArrayField() {
        let raw =
            "{\"entries\":["
            + "{\"title\":\"A\",\"url\":\"https://a.example/post\"},"
            + "{\"title\":\"B\",\"url\":\"https://b.example/post\",\"why\":\"cut"
        let parsed = RSSDigestService.jsonObject(raw)
        let entries = parsed?["entries"]?.arrayValue
        XCTAssertEqual(entries?.count, 1)
        XCTAssertEqual(entries?.first?["url"]?.stringValue, "https://a.example/post")
    }

    func testSalvageIgnoresNestedArraysBeforeTopLevelField() {
        let raw =
            "{\"meta\":{\"tags\":[{\"name\":\"nested\"}]},\"items\":["
            + "{\"index\":0,\"summary\":\"ok\"},"
            + "{\"index\":1,\"summary\":\"cut"
        let parsed = RSSDigestService.jsonObject(raw)
        let items = parsed?["items"]?.arrayValue
        XCTAssertEqual(items?.count, 1)
        XCTAssertEqual(items?.first?["summary"]?.stringValue, "ok")
    }
}
