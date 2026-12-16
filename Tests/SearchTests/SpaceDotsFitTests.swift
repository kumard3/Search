import XCTest
@testable import Search

final class SpaceDotsFitTests: XCTestCase {
    func testSqueezedRowCountsDotsNarrower() {
        XCTAssertEqual(SpaceButtons.squeezedWidth(spaces: 4, dotted: 0), 88)
        XCTAssertEqual(SpaceButtons.squeezedWidth(spaces: 4, dotted: 2), 2 * 22 + 2 * 10)
        XCTAssertLessThan(SpaceButtons.squeezedWidth(spaces: 9, dotted: 8), SpaceButtons.squeezedWidth(spaces: 9, dotted: 0))
    }
}
