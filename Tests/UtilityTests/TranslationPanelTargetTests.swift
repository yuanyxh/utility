import AppKit
import XCTest

@testable import utility

@MainActor
final class TranslationPanelTargetTests: XCTestCase {
    func testShowEmptyMakesPanelVisible() {
        let controller = TranslationPanelController()
        defer { controller.window?.orderOut(nil) }
        XCTAssertFalse(controller.isPanelVisible)
        controller.showEmpty()
        XCTAssertTrue(controller.isPanelVisible)
    }

    func testRepeatedShowKeepsFirstTriggerApp() {
        let controller = TranslationPanelController()
        defer { controller.window?.orderOut(nil) }
        controller.showEmpty()
        let sentinel = NSRunningApplication.current
        controller.previousFrontmostApp = sentinel
        controller.showEmpty()
        XCTAssertEqual(
            controller.previousFrontmostApp?.processIdentifier,
            sentinel.processIdentifier,
        )
    }
}
