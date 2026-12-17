import AppKit
import XCTest
@testable import Search

final class SpaceWheelTests: XCTestCase {
    private func event(units: CGScrollEventUnit, phase: Int64 = 0, momentum: Int64 = 0,
                       dx: Int32 = 0, dy: Int32 = 0) throws -> NSEvent {
        let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2,
                                      wheel1: dy, wheel2: dx, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: units == .pixel ? 1 : 0)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        return try XCTUnwrap(NSEvent(cgEvent: cg))
    }

    func testUnphasedMouseWheelBypassesSwipesOnBothAxes() throws {
        for units in [CGScrollEventUnit.line, .pixel] {
            XCTAssertFalse(SpaceSwipe.isTrackpadScroll(try event(units: units, dx: -3)))
            XCTAssertFalse(SpaceSwipe.isTrackpadScroll(try event(units: units, dy: -3)))
        }
        XCTAssertFalse(SpaceSwipe.isTrackpadScroll(try event(units: .line, phase: 2, dx: -3)))
    }

    func testTrackpadStrokeAndItsMomentumAreRoutedToTheGestureHandler() throws {
        for phase: Int64 in [1, 2, 4, 8, 128] {
            XCTAssertTrue(SpaceSwipe.isTrackpadScroll(try event(units: .pixel, phase: phase, dx: -3)))
        }
        XCTAssertTrue(SpaceSwipe.isTrackpadScroll(try event(units: .pixel, momentum: 2, dx: -3)))
    }
}
