import Foundation
import XCTest

@testable import utility

final class FileSupportTests: XCTestCase {
    func testRelativePathStaysWithinRootAndFallsBackToName() {
        let root = URL(fileURLWithPath: "/tmp/file-support-root", isDirectory: true)
        let child = root.appendingPathComponent("nested/item.txt")
        XCTAssertEqual(FileSupport.relativePath(of: child, root: root), "nested/item.txt")
        XCTAssertEqual(
            FileSupport.relativePath(of: URL(fileURLWithPath: "/tmp/other.txt"), root: root),
            "other.txt"
        )
    }

    func testPlaceholdersAreDeduplicatedInOrder() {
        let parsed = PromptPlaceholders.parse(in: "{b} {a} {b} {\"json\": true} {a}")
        XCTAssertEqual(parsed, ["b", "a"])
    }

    func testSha256MatchesKnownDigest() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "file-support-\(UUID().uuidString).txt"
        )
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("abc".utf8).write(to: url)
        XCTAssertEqual(
            try FileSupport.sha256(url),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }
}
