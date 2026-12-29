import AppKit
import XCTest
@testable import StatsMenu

final class SettingsLayoutTests: XCTestCase {
    func testSettingsContentFitsWindow() throws {
        _ = NSApplication.shared
        let controller = SettingsWindowController()
        let window = try XCTUnwrap(controller.window)
        let container = try XCTUnwrap(window.contentView)
        let stack = try XCTUnwrap(container.subviews.compactMap { $0 as? NSStackView }.first)
        container.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(stack.fittingSize.height, container.bounds.height)
    }
}