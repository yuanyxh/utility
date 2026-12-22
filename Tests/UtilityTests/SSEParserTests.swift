import XCTest

@testable import utility

final class SSEParserTests: XCTestCase {
    private func tokens(from lines: [String]) -> [String] {
        let parser = SSEParser()
        var tokens: [String] = []
        var completed = false
        for line in lines {
            parser.feed(
                Data((line + "\n").utf8),
                onToken: { tokens.append($0) },
                onComplete: { completed = true }
            )
        }
        if lines.contains("data: [DONE]") {
            XCTAssertTrue(completed)
        }
        return tokens
    }

    func testFirstChoiceWithMalformedLaterChoiceStillEmitsToken() {
        let lines = [
            "data: {\"choices\":[{\"delta\":{\"content\":\"he\"}},\"junk\"]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\"l\"}},{\"delta\":5}]}",
            "data: [DONE]",
        ]
        XCTAssertEqual(tokens(from: lines), ["he", "l"])
    }

    func testFlushAndCrossChunkAssembly() {
        let parser = SSEParser()
        var tokens: [String] = []
        parser.feed(Data("data: {\"choices\":[{\"delta\":".utf8), onToken: { tokens.append($0) }, onComplete: {})
        parser.feed(Data("{\"content\":\"x\"}}]}\n".utf8), onToken: { tokens.append($0) }, onComplete: {})
        XCTAssertEqual(tokens, ["x"])
        parser.feed(
            Data("data: {\"choices\":[{\"delta\":{\"content\":\"y\"}}]}".utf8), onToken: { tokens.append($0) },
            onComplete: {})
        XCTAssertEqual(tokens, ["x"])
        parser.flush(onToken: { tokens.append($0) }, onComplete: {})
        XCTAssertEqual(tokens, ["x", "y"])
    }

    func testInvalidFramesAreIgnored() {
        XCTAssertTrue(
            tokens(from: [
                "data: {bad}",
                "data: {\"choices\":\"bad\"}",
                "data: {\"choices\":[{\"delta\":null}]}",
                "data: {\"choices\":[{\"delta\":{\"content\":\"\"}}]}",
            ]).isEmpty)
    }

    func testMalformedFirstChoiceIsIgnored() {
        let lines = [
            "data: {\"choices\":[5,{\"delta\":{\"content\":\"later\"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":42}}]}",
        ]
        XCTAssertTrue(tokens(from: lines).isEmpty)
    }
}
