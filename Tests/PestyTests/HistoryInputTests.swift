import SwiftUI
import XCTest
@testable import Pesty

final class HistoryInputTests: XCTestCase {
    @MainActor
    func testWheelInHostedStrip() async throws {
        _ = NSApplication.shared
        let panel = BarPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 200),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = NSHostingView(rootView: ScrollViewReader { _ in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack {
                    ForEach(0..<20) { _ in Color.gray.frame(width: 200, height: 160) }
                }
                .background(HistoryScrollAnchor())
            }
        })
        panel.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        let scroll = try XCTUnwrap(panel.historyAnchor?.enclosingScrollView)
        let clip = scroll.contentView
        func wheel(_ lines: Int32) throws {
            let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                                            wheel1: lines, wheel2: 0, wheel3: 0))
            cg.flags = []
            let point = scroll.convert(NSPoint(x: 100, y: 80), to: nil)
            cg.location = CGPoint(x: point.x, y: NSScreen.screens[0].frame.height - point.y)
            let event = try XCTUnwrap(NSEvent(cgEvent: cg))
            panel.sendEvent(event)
        }
        try wheel(-1)
        XCTAssertGreaterThan(clip.bounds.minX, 0)
        try wheel(-100)
        let width = try XCTUnwrap(scroll.documentView).frame.width
        XCTAssertEqual(clip.bounds.maxX, width, accuracy: 1)
        try wheel(100)
        XCTAssertEqual(clip.bounds.minX, 0, accuracy: 1)
    }

    @MainActor
    func testRetryAfterConflictAndCancellation() async throws {
        let retry = HotKeyRetry()
        var stale = 0
        var attempts = 0
        retry.restart { stale += 1; return false }
        let recovered = expectation(description: "Retry survives the old five-second cutoff")
        retry.restart {
            attempts += 1
            if attempts == 4 { recovered.fulfill() }
            return attempts == 4
        }
        await fulfillment(of: [recovered], timeout: 15)
        XCTAssertEqual(stale, 1)
        XCTAssertEqual(attempts, 4)
    }
}
