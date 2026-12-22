import XCTest

@testable import utility

private final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (status, data) = handler(request)
        guard let url = request.url,
            let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class MeshClientTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    private func makeClient() -> MeshClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return MeshClient(
            baseURL: URL(string: "http://mesh.test")!,
            session: URLSession(configuration: configuration)
        )
    }

    private func bodyData(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    func testTouchAndDeregisterAcceptEmptyAndNonJSONResponses() async throws {
        let client = makeClient()
        StubURLProtocol.handler = { _ in (204, Data()) }
        try await client.touch(serviceID: "ws-1", status: "ready")
        StubURLProtocol.handler = { _ in (200, Data("not json".utf8)) }
        try await client.deregister(serviceID: "ws-1")
    }

    func testListFallsBackToEmptyWhenServicesNotArrayOfObjects() async throws {
        let client = makeClient()
        for body in [#"{"ok":true,"services":"bad"}"#, #"{"ok":true,"services":[1]}"#] {
            StubURLProtocol.handler = { _ in (200, Data(body.utf8)) }
            let cards = try await client.list()
            XCTAssertTrue(cards.isEmpty)
        }
        StubURLProtocol.handler = { _ in
            (200, Data(#"{"ok":true,"services":[{"id":"ws-1","name":"n","endpoint":"e"}]}"#.utf8))
        }
        let cards = try await client.list()
        XCTAssertEqual(cards.map(\.id), ["ws-1"])
    }

    func testRegisterMissingCardThrowsMeshError() async {
        let client = makeClient()
        StubURLProtocol.handler = { _ in (200, Data(#"{"ok":true,"card":"not-object"}"#.utf8)) }
        do {
            _ = try await client.register(MeshCard(id: "ws-1", name: "n", endpoint: "e"))
            XCTFail("register should fail")
        } catch let error as MeshError {
            XCTAssertEqual(error.code, "invalid_response")
            XCTAssertEqual(error.message, "missing card")
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testRegisterBodyKeepsExplicitNullStartCommand() async throws {
        let client = makeClient()
        var captured: Data?
        StubURLProtocol.handler = { request in
            captured = self.bodyData(of: request)
            return (200, Data(#"{"ok":true,"card":{"id":"ws-1","name":"n","endpoint":"e"}}"#.utf8))
        }
        let card = try await client.register(
            MeshCard(id: "ws-1", name: "n", endpoint: "e", startCommand: nil)
        )
        XCTAssertEqual(card.id, "ws-1")
        let root = try ConfigValue.loadJSON(XCTUnwrap(captured))
        XCTAssertEqual(root["start_command"], .null)
    }

    func testSendOmitsEmptyReplyToAndPreservesMessageID() async throws {
        let client = makeClient()
        var captured: Data?
        StubURLProtocol.handler = { request in
            captured = self.bodyData(of: request)
            return (200, Data(#"{"ok":true,"message_id":"m-1"}"#.utf8))
        }
        let messageID = try await client.send(
            sender: "a", recipient: "b", kind: "task", text: "hi", replyTo: ""
        )
        XCTAssertEqual(messageID, "m-1")
        let root = try ConfigValue.loadJSON(XCTUnwrap(captured))
        XCTAssertNil(root["message"]?["reply_to"])
        _ = try await client.send(
            sender: "a", recipient: "b", kind: "task", text: "hi", replyTo: "m-0"
        )
        let replyRoot = try ConfigValue.loadJSON(XCTUnwrap(captured))
        XCTAssertEqual(replyRoot["message"]?["reply_to"], .string("m-0"))
    }

    func testOkFalseWithMalformedDetailStillThrowsMeshError() async {
        let client = makeClient()
        StubURLProtocol.handler = { _ in
            (200, Data(#"{"ok":false,"error_code":"denied","detail":123}"#.utf8))
        }
        do {
            try await client.touch(serviceID: "ws-1", status: "ready")
            XCTFail("touch should fail")
        } catch let error as MeshError {
            XCTAssertEqual(error.code, "denied")
            XCTAssertEqual(error.message, "")
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}
