import AppKit
import SwiftUI

// Developer Mode, site by site (byearc's "developer view", Cra's Developer
// Mode): the page's whole address and a slim bar of the tools you reach for
// while building a site — Web Inspector, a reload that skips the cache, and
// a cache kept off for the site's reloads.
//
// On by itself for a site on this Mac — localhost, 127.0.0.1, [::1], and
// names ending in .localhost or .test — unless Settings › About › Developer
// says otherwise; turned on or off for any site from its site card or with
// ⇧⌥⌘I, and remembered for that site. Nothing changes for any other site:
// someone who never opens a local server never sees it.
//
// The bar floats over the page's bottom corner, as the link bubble does,
// rather than taking a line of the window: the page keeps its size, which
// is what a developer is looking at. × turns it off for the site.

@MainActor
final class DevMode: ObservableObject {
    static let shared = DevMode()

    /// The settings key for the choices made site by site.
    nonisolated static let sitesKey = "developer.sites"
    /// The settings key for local sites turning it on by themselves.
    nonisolated static let localKey = "developer.local"

    /// Sites turned on (true) or off (false) by hand, by host.
    @Published private(set) var sites: [String: Bool]
    /// The same for private tabs, which remember nothing: for as long as
    /// Search runs.
    @Published private var shySites: [String: Bool] = [:]
    /// Sites whose reloads skip the cache, until Search quits: a switch you
    /// flip while working, not a setting to find again weeks later.
    @Published private(set) var cacheOff: Set<String> = []

    init(store: UserDefaults = Store.settings) {
        self.store = store
        sites = store.dictionary(forKey: Self.sitesKey) as? [String: Bool] ?? [:]
    }

    private let store: UserDefaults

    /// Whether a site on this Mac turns it on by itself (Settings › About ›
    /// Developer). Set here only by unit tests.
    var localOverride: Bool?
    var local: Bool { localOverride ?? Shared.prefs.developerLocal }

    /// The host as kept: lowercased, without IPv6's brackets.
    static func host(of url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty
        else { return nil }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        return host
    }

    /// A name or address that only ever means this Mac, or one a developer
    /// gave a site of their own: localhost and its subdomains, the loopback
    /// addresses, and .test, which is never a real site (RFC 6761).
    static func isLocal(_ host: String) -> Bool {
        var host = host.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host.hasSuffix(".") { host.removeLast() }
        if host == "localhost" || host == "::1" || host == "0.0.0.0" { return true }
        if host.hasSuffix(".localhost") || host.hasSuffix(".test") { return true }
        // 127.0.0.0/8, written out in full.
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127"
            && parts.allSatisfy { part in !part.isEmpty && part.count <= 3 && part.allSatisfy(\.isASCII) && UInt8(part) != nil }
    }

    /// Whether the page at `url` is in Developer Mode.
    func isOn(_ url: URL?, shy: Bool) -> Bool {
        guard let host = Self.host(of: url) else { return false }
        if shy, let chosen = shySites[host] { return chosen }
        if let chosen = sites[host] { return chosen }
        return local && Self.isLocal(host)
    }

    func isOn(_ tab: Tab) -> Bool { isOn(tab.pageAddress, shy: tab.shy) }

    /// Turned on or off for the site at `url`. Back to what it would be by
    /// itself, nothing is kept.
    func set(_ on: Bool, for url: URL?, shy: Bool) {
        guard let host = Self.host(of: url) else { return }
        let byItself = local && Self.isLocal(host)
        if shy {
            shySites[host] = on
            return
        }
        if on == byItself { sites[host] = nil } else { sites[host] = on }
        if sites.isEmpty { store.removeObject(forKey: Self.sitesKey) } else { store.set(sites, forKey: Self.sitesKey) }
    }

    func toggle(_ tab: Tab) { set(!isOn(tab), for: tab.pageAddress, shy: tab.shy) }

    /// Whether reloads of the site at `url` skip the cache.
    func skipsCache(_ url: URL?) -> Bool {
        guard let host = Self.host(of: url) else { return false }
        return cacheOff.contains(host)
    }

    func setSkipsCache(_ on: Bool, for url: URL?) {
        guard let host = Self.host(of: url) else { return }
        if on { cacheOff.insert(host) } else { cacheOff.remove(host) }
    }
}

extension Browser {
    func copyQuote(of tab: Tab? = nil) {
        guard let tab = tab ?? tabInFront, let url = tab.address else { return }
        let link = Browser.markdownLink(Browser.ownTitle(of: tab), url)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("> " + link, forType: .string)
        announce("Quote copied")
    }

    func viewSource() {
        guard let tab = active, let host = DevMode.host(of: tab.pageAddress) else { return }
        tab.web.evaluateJavaScript("document.documentElement.outerHTML") { [weak self] html, _ in
            guard let self, let html = html as? String else { return }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Source of \(host).txt")
            guard (try? html.write(to: file, atomically: true, encoding: .utf8)) != nil else { return }
            _ = self.open(file, foreground: true)
        }
    }

    func clearCookiesAndRefresh() {
        guard let tab = active, tab.isWeb, let web = tab.built, let host = tab.pageAddress?.host() else { return }
        let store = web.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { cookies in
            let mine = cookies.filter { Browser.cookie($0.domain, covers: host) }
            let group = DispatchGroup()
            for cookie in mine {
                group.enter()
                store.delete(cookie) { group.leave() }
            }
            group.notify(queue: .main) { tab.reload(fromOrigin: true) }
        }
    }

    nonisolated static func cookie(_ domain: String, covers host: String) -> Bool {
        let bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return host == bare || host.hasSuffix("." + bare)
    }

    func captureFullPage() {
        guard let tab = active else { return }
        tab.web.evaluateJavaScript("[document.documentElement.scrollWidth, document.documentElement.scrollHeight]") { [weak self] value, _ in
            guard let self, let size = value as? [Double], size.count == 2 else { return }
            self.snap(SnapGeometry.Choice(kind: .page, document: CGSize(width: size[0], height: size[1])), in: tab)
        }
    }

    /// ⇧⌥⌘I, and the site card's switch: Developer Mode for the site in front.
    func toggleDeveloperMode() {
        guard let tab = active, DevMode.host(of: tab.pageAddress) != nil else { return }
        DevMode.shared.toggle(tab)
    }
}

/// The bar, over the page's bottom corner while its site is in Developer
/// Mode: the whole address, then the tools.
struct DevBar: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    @ObservedObject private var mode = DevMode.shared
    /// For Settings' switch for local sites.
    @ObservedObject private var prefs = Shared.prefs

    var body: some View {
        if mode.isOn(tab), let url = tab.pageAddress, prefs.arcLook {
            arcBar(url)
        } else if mode.isOn(tab), let url = tab.pageAddress {
            let noCache = mode.skipsCache(url)
            HStack(spacing: 2) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 9)
                    .padding(.trailing, 4)
                    .help("Developer Mode")
                // The whole address, selectable to copy a part of it.
                Text(url.absoluteString)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: 420, alignment: .leading)
                    .padding(.trailing, 6)
                Divider().frame(height: 14)
                tool("hammer", "Web Inspector", keys: "view.inspector") { browser.toggleWebInspector() }
                tool("arrow.clockwise", "Reload Ignoring Cache", keys: "view.reloadOrigin") {
                    tab.reload(fromOrigin: true)
                }
                tool(noCache ? "externaldrive.fill.badge.xmark" : "externaldrive.badge.xmark",
                     noCache ? "Cache Off for This Site's Reloads — Turn On" : "Turn Cache Off for This Site's Reloads",
                     on: noCache) {
                    mode.setSkipsCache(!noCache, for: url)
                }
                tool("xmark", "Turn Off Developer Mode for This Site", keys: "view.developerMode") {
                    mode.set(false, for: url, shy: tab.shy)
                }
                .padding(.trailing, 3)
            }
            .frame(height: 26)
            .background(Palette.ground, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 3)
            .padding(10)
            .transition(.opacity)
        }
    }

    private func arcBar(_ url: URL) -> some View {
        HStack(spacing: 0) {
            Image(systemName: url.scheme == "https" ? "lock.fill" : "lock.open.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 16)
                .padding(.leading, 8)
                .padding(.trailing, 5)
            Text(url.absoluteString)
                .font(.system(size: 8, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: 8)
            arcTool("link", "Copy Address") { browser.copyAddress(of: tab) }
            arcDivider
            arcTool("photo.on.rectangle", "Capture…") { browser.toggleSnap() }
            arcTool("camera", "Capture Full Page") { browser.captureFullPage() }
            arcDivider
            arcTool("terminal", "JavaScript Console") { browser.showConsole() }
            arcTool("globe", "Network Inspector") { browser.showWebNetwork() }
            arcTool("scope", "Inspect Element") { browser.inspectElement() }
            arcDivider
            arcTool("puzzlepiece.extension", "Extensions") { _ = browser.show(InternalPage(.settings, "extensions")) }
            arcTool("sidebar.right", "Web Inspector") { browser.toggleWebInspector() }
                .padding(.trailing, 4)
        }
        .frame(height: 28.5)
        .frame(maxWidth: .infinity)
        .background(arcStripes(browser.washSpace.tint ?? ArcLook.hex(0x3E43CA)))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: ArcLook.cardRadius, topTrailingRadius: ArcLook.cardRadius, style: .continuous))
        .transition(.opacity)
    }

    private var arcDivider: some View {
        Rectangle().fill(Color.white.opacity(0.22)).frame(width: 1, height: 14).padding(.horizontal, 5)
    }

    private func arcStripes(_ base: Color) -> some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            let period: CGFloat = 24, band: CGFloat = 8
            var x = -size.height
            while x < size.width {
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + band, y: size.height))
                path.addLine(to: CGPoint(x: x + band + size.height, y: 0))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                path.closeSubpath()
                context.fill(path, with: .color(.white.opacity(0.035)))
                x += period
            }
        }
    }

    private func arcTool(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        ArcBarButton(symbol: symbol, help: help, action: action)
    }

    private func tool(_ symbol: String, _ help: String, keys: String? = nil, on: Bool = false,
                      action: @escaping () -> Void) -> some View {
        let shown = keys.flatMap { ShortcutStore.shared.display($0) }.map { "\(help) (\($0))" } ?? help
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(on ? Palette.ink : Palette.muted)
                .frame(width: 22, height: 22)
                .background(on ? Palette.wash : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(shown)
        .accessibilityLabel(help)
    }
}

private struct ArcBarButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(hovering ? 0.16 : 0)))
                .frame(width: 20, height: 28.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onAppear { Bench.arcHover("devbar:\(symbol)") { hovering = $0 } }
        .animation(ArcLook.ease, value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}
