import AppKit
import SwiftUI

// Developer Mode, site by site (byearc's "developer view", Cra's Developer
// Mode): the page's whole address and a slim bar of the tools you reach for
// while building a site — Web Inspector, a reload that skips the cache, and
// a cache kept off for the site's reloads.
//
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
        if host.hasSuffix(".") { host.removeLast() }
        return host.isEmpty ? nil : host
    }

    static func isLocal(_ host: String) -> Bool {
        host == "localhost" || host == "127.0.0.1"
    }

    /// Whether the page at `url` is in Developer Mode.
    func isOn(_ url: URL?, shy: Bool) -> Bool {
        guard let host = Self.host(of: url) else { return false }
        if shy, let chosen = shySites[host] { return chosen }
        if let chosen = sites[host] { return chosen }
        return local && Self.isLocal(host)
    }

    func isOn(_ tab: Tab) -> Bool { isOn(tab.pageAddress, shy: tab.shy) }

    func set(_ on: Bool, for url: URL?, shy: Bool) {
        guard let host = Self.host(of: url) else { return }
        if shy {
            shySites[host] = on
            return
        }
        sites[host] = on
        store.set(sites, forKey: Self.sitesKey)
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

    func toggleDeveloperMode() {
        guard let tab = active, DevMode.host(of: tab.pageAddress) != nil else { return }
        DevMode.shared.toggle(tab)
    }
}

struct DevBarSlot: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    var corner: CGFloat = 0
    @ObservedObject private var mode = DevMode.shared
    @ObservedObject private var prefs = Shared.prefs

    var body: some View {
        if prefs.arcLook {
            if mode.isOn(tab), tab.pageAddress != nil {
                ArcDevBar(browser: browser, tab: tab, corner: corner)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        } else {
            DevBar(browser: browser, tab: tab)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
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
        if mode.isOn(tab), let url = tab.pageAddress {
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
                if prefs.arcLook { tools }
                tool("xmark", "Turn Off Developer Mode for This Site", keys: "view.developerMode") {
                    mode.set(false, for: url, shy: tab.shy)
                }
                .padding(.trailing, 3)
            }
            .frame(height: 26)
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.hairline, lineWidth: 1).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 3)
            .padding(10)
            .transition(.opacity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("developer-mode-bar")
        }
    }

    private var tools: some View {
        Menu {
            Button("Copy Address") { browser.copyAddress(of: tab) }
            Button("Capture…") { browser.toggleSnap() }
            Button("Capture Full Page") { browser.captureFullPage() }
            Button("JavaScript Console") { browser.showConsole() }
            Button("Network Inspector") { browser.showWebNetwork() }
            Button("Inspect Element") { browser.inspectElement() }
            Button("Extensions") { _ = browser.show(InternalPage(.settings, "extensions")) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.muted)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More developer tools")
        .accessibilityLabel("More developer tools")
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

/// Arc's Developer Mode bar: a striped band across the page's top, the page
/// pushed down under it.
struct ArcDevBar: View {
    static let height: CGFloat = 38
    let browser: Browser
    @ObservedObject var tab: Tab
    var corner: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: tab.pageAddress?.scheme == "https" ? "lock.fill" : "lock.open.fill")
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 14)
                .padding(.leading, 14)
            Text(tab.pageAddress?.absoluteString ?? "")
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .padding(.leading, 8)
            Spacer(minLength: 12)
            tool("link", "Copy URL", "tabs.copyAddress") { browser.copyAddress(of: tab) }
            rule
            tool("rectangle.portrait.on.rectangle.portrait", "Capture Full Page", nil) { browser.captureFullPage() }
            tool("camera", "Take Screenshot", nil) { browser.toggleSnap() }
            rule
            tool("terminal", "Toggle Console", "view.console") { browser.showConsole() }
            tool("globe", "Toggle Network Panel", "view.network") { browser.showWebNetwork() }
            tool("scope", "Inspect Element", "view.inspect") { browser.inspectElement() }
            rule
            tool("puzzlepiece.extension", "Extensions", nil) { _ = browser.show(InternalPage(.settings, "extensions")) }
            tool("rectangle.split.2x1", "Split View Options", nil) { browser.openInSplit(tab) }
                .padding(.trailing, 8)
        }
        .foregroundStyle(.white)
        .frame(height: Self.height)
        .background(ArcDevStripes())
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous))
        .onAppear { inset(Self.height) }
        .onDisappear { inset(0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("developer-mode-bar")
    }

    private func inset(_ top: CGFloat) {
        guard #available(macOS 26, *), let web = tab.built, web.obscuredContentInsets.top != top else { return }
        web.obscuredContentInsets = NSEdgeInsets(top: top, left: 0, bottom: 0, right: 0)
    }

    private var rule: some View {
        Rectangle().fill(.white.opacity(0.25)).frame(width: 1, height: 16).padding(.horizontal, 6)
    }

    private func tool(_ symbol: String, _ title: String, _ id: String?, action: @escaping () -> Void) -> some View {
        ArcDevTool(symbol: symbol, action: action)
            .arcHelp(true, title, id, plain: title)
            .accessibilityLabel(title)
    }
}

private struct ArcDevTool: View {
    let symbol: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .regular))
                .frame(width: 26, height: 26)
                .background(.white.opacity(hovering ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 1)
        .onHover { on in withAnimation(ArcLook.ease) { hovering = on } }
    }
}

private struct ArcDevStripes: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ArcLook.hex(0x3E43CA)))
            var x: CGFloat = -size.height
            while x < size.width {
                var band = Path()
                band.move(to: CGPoint(x: x, y: size.height))
                band.addLine(to: CGPoint(x: x + size.height, y: 0))
                band.addLine(to: CGPoint(x: x + size.height + 11, y: 0))
                band.addLine(to: CGPoint(x: x + 11, y: size.height))
                context.fill(band, with: .color(.white.opacity(0.025)))
                x += 22
            }
        }
    }
}
