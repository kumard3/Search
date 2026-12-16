import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class ArcLookLayoutTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheColumnKeepsTheInsetOnBothSidesAtAnyWidth() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        defer { NSApp.setActivationPolicy(policy) }
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.arcLook, prefs.sideWidth, prefs.hidesNewTabRow, prefs.splitView)
        defer { (prefs.sidebar, prefs.arcLook, prefs.sideWidth, prefs.hidesNewTabRow, prefs.splitView) = before }
        Session.write(now: true, space: Space.firstID, Session.Shape(tabs: [], active: 0))
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        prefs.sidebar = true
        prefs.arcLook = true
        prefs.hidesNewTabRow = false
        prefs.splitView = false
        prefs.usesSpaces = true
        for index in 0..<12 { browser.addSpace(named: "s\(index)", icon: index % 3 == 0 ? "🫣" : nil) }
        browser.tabs.last?.restore(url: URL(string: "https://example.com/")!, title: "example")
        for width in [225.0, 241.0, 251.0] {
            prefs.sideWidth = width
            AddressLine.drawnLine = nil
            SideBar.newTabRow = nil
            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: 600),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: prefs, onFrame: true, corner: 0).frame(maxHeight: .infinity, alignment: .top))
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(400))
            let line = try XCTUnwrap(AddressLine.drawnLine, "width \(width)")
            XCTAssertEqual(line.minX, ArcLook.inset, accuracy: 0.5, "pill, width \(width)")
            XCTAssertEqual(line.maxX, width - ArcLook.inset, accuracy: 0.5, "pill, width \(width)")
            if let row = SideBar.newTabRow {
                XCTAssertEqual(row.minX, ArcLook.inset, accuracy: 0.5, "new tab row, width \(width)")
                XCTAssertEqual(row.maxX, width - ArcLook.inset, accuracy: 0.5, "new tab row, width \(width)")
            }
            window.contentView = nil
            window.close()
        }
    }
}
