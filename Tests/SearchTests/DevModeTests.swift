import XCTest
@testable import Search

@MainActor
final class DevModeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func mode(local: Bool = true) -> (DevMode, UserDefaults) {
        let suite = "devmode.tests.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        addTeardownBlock { store.removePersistentDomain(forName: suite) }
        let mode = DevMode(store: store)
        mode.localOverride = local
        return (mode, store)
    }

    func testLocalHosts() {
        for host in ["localhost", "127.0.0.1"] {
            XCTAssertTrue(DevMode.isLocal(host), host)
        }
        for host in ["example.com", "localhost.com", "app.localhost", "shop.test", "127.1.2.3", "::1", "0.0.0.0"] {
            XCTAssertFalse(DevMode.isLocal(host), host)
        }
    }

    func testOnByItselfForLocalSitesOnly() {
        let (mode, _) = mode()
        XCTAssertTrue(mode.isOn(URL(string: "http://localhost:3000/"), shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "http://127.0.0.1:8080/a?b=c"), shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "http://LOCALHOST.:3000/"), shy: true))
        XCTAssertFalse(mode.isOn(URL(string: "http://[::1]:8080/a?b=c"), shy: false))
        XCTAssertFalse(mode.isOn(URL(string: "https://app.test/"), shy: true))
        XCTAssertFalse(mode.isOn(URL(string: "https://example.com/"), shy: false))
        // Not a web page: never.
        XCTAssertFalse(mode.isOn(URL(string: "file:///tmp/a.html"), shy: false))
        XCTAssertFalse(mode.isOn(nil, shy: false))

        let (off, _) = self.mode(local: false)
        XCTAssertFalse(off.isOn(URL(string: "http://localhost:3000/"), shy: false))
    }

    func testChoicesReloadPerHostEvenWhenTheyMatchTheDefault() {
        let (mode, store) = mode()
        let local = URL(string: "http://localhost:5173/")!
        let site = URL(string: "https://staging.example.com/x")!

        mode.set(true, for: site, shy: false)
        XCTAssertTrue(mode.isOn(site, shy: false))
        XCTAssertTrue(mode.isOn(URL(string: "https://staging.example.com/other"), shy: false))
        XCTAssertEqual(store.dictionary(forKey: DevMode.sitesKey) as? [String: Bool], ["staging.example.com": true])

        mode.set(false, for: local, shy: false)
        XCTAssertFalse(mode.isOn(local, shy: false))
        XCTAssertEqual(store.dictionary(forKey: DevMode.sitesKey)?["localhost"] as? Bool, false)

        mode.set(true, for: local, shy: false)
        mode.set(false, for: site, shy: false)
        let reopened = DevMode(store: store)
        reopened.localOverride = false
        XCTAssertEqual(reopened.sites, ["localhost": true, "staging.example.com": false])
        XCTAssertTrue(reopened.isOn(local, shy: false))
        XCTAssertFalse(reopened.isOn(site, shy: false))
        XCTAssertFalse(reopened.isOn(URL(string: "https://other.example.com/"), shy: false))
    }

    func testPrivateTabsKeepNothing() {
        let (mode, store) = mode()
        let site = URL(string: "https://example.org/")!
        mode.set(true, for: site, shy: true)
        XCTAssertTrue(mode.isOn(site, shy: true))
        XCTAssertFalse(mode.isOn(site, shy: false))
        XCTAssertNil(store.object(forKey: DevMode.sitesKey))
    }

    func testCacheOffPerSite() {
        let (mode, _) = mode()
        let page = URL(string: "http://localhost:3000/a")!
        XCTAssertFalse(mode.skipsCache(page))
        mode.setSkipsCache(true, for: page)
        XCTAssertTrue(mode.skipsCache(URL(string: "http://localhost:3000/b")))
        XCTAssertFalse(mode.skipsCache(URL(string: "https://example.com/")))
        mode.setSkipsCache(false, for: page)
        XCTAssertFalse(mode.skipsCache(page))
    }

    func testShortcutAndSettings() {
        let command = Command.named("view.developerMode")
        XCTAssertNotNil(command)
        let controlD = KeyCombo("d", command: false, control: true)
        XCTAssertEqual(ShortcutStore.shared.customCommand(on: controlD)?.id, "view.developerModeArc")
        XCTAssertEqual(ShortcutStore.shared.display("view.developerMode"), "⌥⇧⌘I")
        XCTAssertNotNil(SettingsIndex.items.first { $0.id == "developer.local" })
    }
}
