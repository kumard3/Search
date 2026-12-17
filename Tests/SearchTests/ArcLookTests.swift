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

    func testFolderIconsSurviveSavingAndImporting() throws {
        let folder = PinFolder(id: UUID(), name: "Work", icon: "📁")
        XCTAssertEqual(try JSONDecoder().decode(PinFolder.self, from: JSONEncoder().encode(folder)).icon, "📁")
        let imported = ArcSidebar.Node.folder(.init(title: "Work", items: [], icon: "star"))
        XCTAssertEqual(PinTree.fromArc([imported], into: []).folders.first?.icon, "star")
        XCTAssertEqual(PinTree.fromArc([imported], into: [folder]).folders.first?.icon, "📁")
    }

    func testPinColumnsAndOffByDefault() {
        XCTAssertEqual((1...9).map { ArcLook.columns($0, room: 307) }, [1, 2, 3, 4, 3, 3, 4, 4, 3])
        XCTAssertEqual(ArcLook.columns(8, room: 261), 3)
        XCTAssertEqual(ArcLook.columns(8, room: 262), 4)
        XCTAssertEqual(ArcLook.columns(10, room: 329), 4)
        XCTAssertEqual(ArcLook.columns(10, room: 330), 5)
        XCTAssertEqual(ArcLook.columns(1, room: 0), 1)
        XCTAssertTrue(ArcLook.cells(0, room: 307).isEmpty)
        let cells = ArcLook.cells(7, room: 272)
        XCTAssertEqual(Set(cells.map(\.width)).count, 1)
        XCTAssertEqual(cells.filter { $0.minY == 0 }.count, 4)
        XCTAssertEqual(cells[3].maxX, 272, accuracy: 0.001)
        let key = Preferences.arcLookKey
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        XCTAssertFalse(Preferences().arcLook)
    }

    func testLibraryLists() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func tab(_ title: String, ago: TimeInterval) -> Archived {
            Archived(url: URL(string: "https://\(title).com/x")!, title: title, closed: now.addingTimeInterval(-ago))
        }
        let tabs = [tab("a", ago: 60), tab("b", ago: 120), tab("c", ago: 3 * 86_400), tab("d", ago: 20 * 86_400)]
        XCTAssertEqual(LibraryList.within(tabs, .any, now: now, calendar: calendar).count, 4)
        XCTAssertEqual(LibraryList.within(tabs, .week, now: now, calendar: calendar).map(\.title), ["a", "b", "c"])
        let today = LibraryList.within(tabs, .today, now: now, calendar: calendar)
        XCTAssertEqual(LibraryList.days(today, calendar: calendar).map(\.tabs.count), [today.count])
        XCTAssertEqual(LibraryList.days(tabs, calendar: calendar).map(\.tabs.count).reduce(0, +), 4)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shot = folder.appendingPathComponent("Shot one.png"), doc = folder.appendingPathComponent("a.pdf")
        for file in [shot, doc] { try Data([0]).write(to: file) }
        let kept = [shot, doc, folder.appendingPathComponent("gone.png")].map {
            Keep(name: $0.lastPathComponent, from: "", path: $0.path, date: now, address: nil)
        }
        for name in [".hidden", "partial.crdownload"] {
            try Data([0]).write(to: folder.appendingPathComponent(name))
        }
        let existing = folder.appendingPathComponent("existing.txt")
        try Data([0]).write(to: existing)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("nested"), withIntermediateDirectories: false)
        let files = LibraryList.files(in: folder)
        XCTAssertEqual(Set(files.map(\.name)), ["Shot one.png", "a.pdf", "existing.txt"])
        let merged = LibraryList.combined(kept, with: files)
        XCTAssertEqual(merged.count, 4)
        XCTAssertEqual(merged.first { $0.name == doc.lastPathComponent }?.date, now)
        XCTAssertTrue(merged.contains { $0.name == existing.lastPathComponent })
        XCTAssertEqual(LibraryList.media(kept).map(\.name), ["Shot one.png"])
        XCTAssertEqual(LibraryList.media(kept, matching: "nothing").count, 0)
        XCTAssertEqual(LibraryList.recent(kept, limit: 1).count, 1)
    }

    @MainActor func testLibraryWidensTheColumn() {
        let prefs = Shared.prefs
        let before = (prefs.arcLook, prefs.library, prefs.sideWidth)
        defer { (prefs.arcLook, prefs.library, prefs.sideWidth) = before }
        prefs.arcLook = true
        prefs.library = nil
        let base = prefs.columnWidth
        prefs.library = .media
        if !prefs.iconColumn { XCTAssertEqual(prefs.columnWidth, base + ArcLook.libraryExtra) }
        prefs.arcLook = false
        XCTAssertEqual(prefs.libraryExtra, 0)
    }

    func testCookieDomainCoversHost() {
        XCTAssertTrue(Browser.cookie(".github.com", covers: "gist.github.com"))
        XCTAssertTrue(Browser.cookie("github.com", covers: "github.com"))
        XCTAssertFalse(Browser.cookie("hub.com", covers: "github.com"))
        XCTAssertFalse(Browser.cookie("api.github.com", covers: "github.com"))
    }

    func testSwipePastTheFirstSpaceOpensTheLibrary() {
        let opens = { (here: Int, step: Int, far: Bool, cancelled: Bool, wraps: Bool, arc: Bool) in
            SpaceSwipe.opensLibrary(here: here, step: step, far: far, cancelled: cancelled, wraps: wraps, arc: arc)
        }
        XCTAssertTrue(opens(0, -1, true, false, false, true))
        XCTAssertFalse(opens(1, -1, true, false, false, true))
        XCTAssertFalse(opens(0, 1, true, false, false, true))
        XCTAssertFalse(opens(0, -1, false, false, false, true))
        XCTAssertFalse(opens(0, -1, true, true, false, true))
        XCTAssertFalse(opens(0, -1, true, false, true, true))
        XCTAssertFalse(opens(0, -1, true, false, false, false))
    }
}
