import XCTest
@testable import Search

/// Fold pinned tabs under the space's name: off unless asked for, the fold
/// kept per space, and only the tab in front stays among a folded space's rows.
@MainActor
final class SpaceFoldPinsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefaultAndFoldKeptPerSpace() {
        let keys = [Preferences.foldPinsKey, Preferences.foldedPinSpacesKey]
        let saved = keys.map { Store.settings.object(forKey: $0) }
        defer { zip(keys, saved).forEach { Store.settings.set($1, forKey: $0) } }
        keys.forEach { Store.settings.removeObject(forKey: $0) }
        let prefs = Preferences()
        XCTAssertFalse(prefs.foldPins)
        XCTAssertTrue(prefs.foldedPinSpaces.isEmpty)

        let (one, two) = (UUID(), UUID())
        prefs.foldPins = true
        prefs.foldedPinSpaces = [one]
        let again = Preferences()
        XCTAssertTrue(again.foldPins)
        XCTAssertEqual(again.foldedPinSpaces, [one], "kept for that space only")
        XCTAssertFalse(again.foldedPinSpaces.contains(two))
    }

    func testFoldedLinesKeepOnlyTheTabInFront() {
        let (front, other) = (Tab(drawing: ()), Tab(drawing: ()))
        let lines: [PinRowLine] = [.pin(other, depth: 0), .pin(front, depth: 1)]
        XCTAssertEqual(SideBar.folded(lines, false, front.id).count, 2)
        let folded = SideBar.folded(lines, true, front.id)
        XCTAssertEqual(folded.map(\.id), [front.id])
        XCTAssertEqual(folded.first?.depth, 0)
        XCTAssertTrue(SideBar.folded(lines, true, nil).isEmpty)
    }

    func testItsRowInSettings() throws {
        let item = try XCTUnwrap(SettingsIndex.item("spaces.foldPins"))
        XCTAssertEqual(item.keys, [Preferences.foldPinsKey])
        XCTAssertEqual(item.parent, "spaces.heading")
    }
}
