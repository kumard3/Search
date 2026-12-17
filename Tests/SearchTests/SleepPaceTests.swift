import XCTest
@testable import Search

/// What each choice in Settings › Tabs › How soon tabs sleep waits for.
final class SleepPaceTests: XCTestCase {
    func testSoonerWaitsLess() {
        let paces: [SleepPace] = [.later, .normal, .sooner]
        for (slower, faster) in zip(paces, paces.dropFirst()) {
            XCTAssertGreaterThan(slower.wait, faster.wait)
        }
    }

    func testNormalIsTheHalfHourThereWasBefore() {
        XCTAssertEqual(SleepPace.normal.wait, 30 * 60)
    }

    @MainActor func testAgentTabSleepsAfterTwoMinutesButBenchTabStaysAwake() {
        TestWorld.enter()
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = Tab(bench: true)
        tab.setAddressOptimistically(URL(string: "https://example.test")!)
        _ = tab.web
        tab.agentLastUsed = 10

        XCTAssertEqual(browser.awake(because: tab), "a bench tab")
        XCTAssertFalse(browser.agentMaySleep(tab, now: 130))
        tab.agent = true
        XCTAssertFalse(browser.agentMaySleep(tab, now: 129.999))
        XCTAssertTrue(browser.agentMaySleep(tab, now: 130))
        tab.touch()
        XCTAssertTrue(browser.agentMaySleep(tab, now: 130))
        tab.sleep(picture: nil)
        XCTAssertFalse(browser.agentMaySleep(tab, now: 130))
    }
}
