import XCTest
@testable import Search

@MainActor
final class ArcLookTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testEmojiIconIsNotASymbol() {
        XCTAssertEqual(Spaces.emoji("🫣"), "🫣")
        XCTAssertNil(Spaces.emoji("briefcase"))
        XCTAssertNil(Spaces.emoji("chevron.left.forwardslash.chevron.right"))
        XCTAssertNil(Spaces.emoji("star.fill"))
        XCTAssertNil(Spaces.emoji(nil))
        XCTAssertNil(Spaces.emoji(""))
        let space = Space(id: UUID(), name: "Works", colour: 0, icon: "🫣")
        XCTAssertEqual(space.mark, "🫣")
        XCTAssertEqual(Space(id: UUID(), name: "x", colour: 0, icon: "film").mark, "film")
    }

    func testEmojiIconSurvivesTheFile() throws {
        let space = Space(id: UUID(), name: "Works", colour: 0, icon: "🫣")
        let back = try JSONDecoder().decode(Space.self, from: JSONEncoder().encode(space))
        XCTAssertEqual(back.icon, "🫣")
    }

    func testPinColumnsAndOffByDefault() {
        XCTAssertEqual((1...9).map(ArcLook.columns), [1, 2, 3, 4, 3, 3, 4, 4, 3])
        let cells = ArcLook.cells(7, room: 272)
        XCTAssertEqual(Set(cells.map(\.width)).count, 1)
        XCTAssertEqual(cells.filter { $0.minY == 0 }.count, 4)
        let key = Preferences.arcLookKey
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        XCTAssertFalse(Preferences().arcLook)
    }
}
