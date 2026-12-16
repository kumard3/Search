import XCTest
@testable import Search

@MainActor
final class EmojiSpaceIconTests: XCTestCase {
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

    func testTypedTextGivesItsFirstEmoji() {
        XCTAssertEqual(Spaces.firstEmoji(in: "🫣"), "🫣")
        XCTAssertEqual(Spaces.firstEmoji(in: " a🚀🫣"), "🚀")
        XCTAssertEqual(Spaces.firstEmoji(in: "👩‍💻"), "👩‍💻")
        XCTAssertNil(Spaces.firstEmoji(in: "abc 12"))
    }
}
