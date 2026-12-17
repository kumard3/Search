import AppKit
import SwiftUI

enum LibraryPage: CaseIterable {
    case media, downloads, spaces, archived

    var title: String {
        switch self {
        case .media: return "Media"
        case .downloads: return "Downloads"
        case .spaces: return "Spaces"
        case .archived: return "Archived Tabs"
        }
    }

    var symbol: String {
        switch self {
        case .media: return "photo.on.rectangle.angled"
        case .downloads: return "arrow.down.circle"
        case .spaces: return "square.on.square"
        case .archived: return "archivebox"
        }
    }
}

enum ArchiveRange: String, CaseIterable {
    case any = "Any time", today = "Today", week = "Past 7 days"
}

enum LibraryList {
    static let pictures: Set<String> = ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "bmp"]

    static func days(_ tabs: [Archived], calendar: Calendar = .current) -> [(day: Date, tabs: [Archived])] {
        var made: [(day: Date, tabs: [Archived])] = []
        for tab in tabs {
            let day = calendar.startOfDay(for: tab.closed)
            if let last = made.last, last.day == day { made[made.count - 1].tabs.append(tab) } else { made.append((day, [tab])) }
        }
        return made
    }

    static func within(_ tabs: [Archived], _ range: ArchiveRange, now: Date = Date(), calendar: Calendar = .current) -> [Archived] {
        let start = calendar.startOfDay(for: now)
        switch range {
        case .any: return tabs
        case .today: return tabs.filter { $0.closed >= start }
        case .week: return tabs.filter { $0.closed >= calendar.date(byAdding: .day, value: -6, to: start) ?? start }
        }
    }

    static func media(_ kept: [Keep], matching hunt: String = "") -> [Keep] {
        let words = hunt.lowercased().split(whereSeparator: \.isWhitespace)
        return kept.filter { keep in
            pictures.contains(keep.url.pathExtension.lowercased()) && keep.stillThere
                && words.allSatisfy { keep.name.lowercased().contains($0) }
        }
    }

    static func recent(_ kept: [Keep], limit: Int) -> [Keep] {
        Array(kept.filter(\.stillThere).sorted { $0.date > $1.date }.prefix(limit))
    }
}

private struct Pixels: @unchecked Sendable {
    let image: NSImage?
}

@MainActor
enum Thumbs {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(_ url: URL, pixels: Int) async -> NSImage? {
        let key = "\(url.path)#\(pixels)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let made = await Task.detached { () -> Pixels in
            guard LibraryList.pictures.contains(url.pathExtension.lowercased()),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: pixels,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary)
            else { return Pixels(image: nil) }
            return Pixels(image: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)))
        }.value.image ?? NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(made, forKey: key)
        return made
    }
}

private struct FileThumb: View {
    let url: URL
    let side: CGFloat
    var fill = false
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else {
                Color.clear
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .task(id: url) { image = await Thumbs.image(url, pixels: Int(side * 4)) }
    }
}

private struct KeepRow: View {
    let keep: Keep
    let open: Bool

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8.5) {
            FileThumb(url: keep.url, side: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(keep.name)
                    .font(.system(size: 12))
                    .foregroundStyle(ArcLook.hex(0xE6E6F0))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(Self.ago.localizedString(for: keep.date, relativeTo: Date()))
                    .font(.system(size: 10.5))
                    .foregroundStyle(ArcLook.hex(0x7E7C88))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(height: 37.5)
        .background(RoundedRectangle(cornerRadius: ArcLook.radius, style: .continuous)
            .fill(ArcLook.hoverRow.opacity(open && hovering ? 1 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = open && $0 }
        .animation(ArcLook.ease, value: hovering)
        .onTapGesture { if open { NSWorkspace.shared.open(keep.url) } }
    }

    private static let ago: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

extension Browser {
    func openLibrary(_ page: LibraryPage) {
        prefs.libraryHover = false
        withAnimation(Motion.glide) { prefs.library = page }
    }
}

struct LibraryDoor: View {
    @ObservedObject var prefs: Preferences
    @State private var hovering = false

    var body: some View {
        Button {
            prefs.libraryHover = false
            withAnimation(Motion.glide) { prefs.library = prefs.libraryLast }
        } label: {
            Image(systemName: "archivebox.fill")
                .font(.system(size: 12))
                .foregroundStyle(hovering ? ArcLook.ink : ArcLook.glyph)
                .frame(width: 21, height: 21)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(hovering ? 0.09 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover {
            hovering = $0
            prefs.libraryHover = $0
        }
        .onAppear { Bench.arcHover("library") { hovering = $0; prefs.libraryHover = $0 } }
        .animation(ArcLook.ease, value: hovering)
        .arcHelp(true, "View Library", "view.library", beside: true, plain: "Library")
        .accessibilityLabel("Library")
    }
}

struct LibraryTip: View {
    let browser: Browser
    @ObservedObject var loot: Loot

    var body: some View {
        let recent = LibraryList.recent(loot.kept, limit: 4)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(recent) { KeepRow(keep: $0, open: false) }
        }
    }
}

private struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(ArcLook.placeholder)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(ArcLook.ink)
        }
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ArcLook.hex(0x373748)))
    }
}

private struct RailItem: View {
    let page: LibraryPage
    let on: Bool
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            VStack(spacing: 5) {
                Image(systemName: page.symbol).font(.system(size: 17))
                Text(page.title).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? ArcLook.ink : ArcLook.hex(0xA09FAB))
            .frame(width: ArcLook.rail - 5, height: 52.5)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(on ? ArcLook.hex(0x3B3849) : ArcLook.hex(0x312F41).opacity(hovering ? 1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .onAppear { Bench.arcHover("rail:\(page.title)") { hovering = $0 } }
        .animation(ArcLook.ease, value: hovering)
    }
}

struct LibraryView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let page: LibraryPage

    var body: some View {
        HStack(spacing: 0) {
            rail
            content.frame(maxWidth: .infinity)
        }
        .background(ArcLook.ground)
        .environment(\.colorScheme, .dark)
    }

    private var rail: some View {
        VStack(spacing: 14.5) {
            Color.clear.frame(height: 177 - Metrics.strip - 14.5)
            ForEach(LibraryPage.allCases, id: \.self) { item in
                RailItem(page: item, on: item == page) { choose(item) }
            }
            Spacer(minLength: 0)
            HStack {
                Button { withAnimation(Motion.glide) { prefs.library = nil } } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 13))
                        .foregroundStyle(ArcLook.glyph)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to spaces")
                Spacer(minLength: 0)
            }
            .padding(.leading, 2)
            .padding(.bottom, 8)
        }
        .padding(.top, Metrics.strip)
        .frame(width: ArcLook.rail)
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.03))
    }

    private func choose(_ item: LibraryPage) {
        guard item == .spaces else { return prefs.library = item }
        prefs.library = nil
        if !browser.spacesSpread { browser.toggleSpacesSpread() }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .archived: ArchivedList(browser: browser, archive: browser.archive)
        case .media: MediaGrid(loot: browser.loot, browser: browser)
        case .downloads: DownloadsList(loot: browser.loot)
        case .spaces: Color.clear
        }
    }
}

private struct ArchivedList: View {
    let browser: Browser
    @ObservedObject var archive: Archive
    @State private var hunt = ""
    @State private var range = ArchiveRange.any

    var body: some View {
        let listed = LibraryList.within(archive.listed(matching: hunt), range)
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                SearchField(prompt: "Search Archive...", text: $hunt)
                Menu {
                    ForEach(ArchiveRange.allCases, id: \.self) { item in
                        Button(item.rawValue) { range = item }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "line.3.horizontal.decrease.circle").font(.system(size: 12))
                        Text("Filter").font(.system(size: 13))
                    }
                    .foregroundStyle(ArcLook.glyph)
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(Capsule().fill(ArcLook.hex(0x2F2E3F)))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.horizontal, ArcLook.inset)
            .padding(.top, 7)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(LibraryList.days(listed), id: \.day) { group in
                        Text(When.day(group.day))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ArcLook.muted)
                            .padding(.horizontal, 12)
                            .padding(.top, 14)
                            .padding(.bottom, 4)
                        ForEach(group.tabs) { tab in
                            ArchivedRow(tab: tab) { browser.reopen(tab) }
                        }
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }
}

private struct ArchivedRow: View {
    let tab: Archived
    let go: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Mark(icon: Favicons.shared.cached(for: tab.url),
                 letter: tab.site.first.map { String($0).uppercased() } ?? "•", size: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(tab.label).font(.system(size: 13)).foregroundStyle(ArcLook.ink).lineLimit(1)
                Text(tab.url.host().map { $0 + tab.url.path } ?? tab.url.absoluteString)
                    .font(.system(size: 11))
                    .foregroundStyle(ArcLook.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11.5)
        .frame(height: 37.5)
        .background(RoundedRectangle(cornerRadius: ArcLook.radius, style: .continuous)
            .fill(ArcLook.hoverRow.opacity(hovering ? 1 : 0))
            .padding(.horizontal, ArcLook.inset))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(ArcLook.ease, value: hovering)
        .onTapGesture(perform: go)
    }
}

private struct MediaGrid: View {
    @ObservedObject var loot: Loot
    let browser: Browser
    @State private var hunt = ""

    var body: some View {
        let shown = LibraryList.media(loot.kept, matching: hunt)
        VStack(spacing: 0) {
            SearchField(prompt: "Search Media...", text: $hunt)
                .padding(.horizontal, ArcLook.inset)
                .padding(.top, 7)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 11.5), GridItem(.flexible())], spacing: 6) {
                    ForEach(shown) { keep in
                        FileThumb(url: keep.url, side: 68)
                            .frame(maxWidth: .infinity)
                            .frame(height: 88)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ArcLook.hex(0x2D2D3D)))
                            .contentShape(Rectangle())
                            .onTapGesture { _ = browser.open(keep.url, foreground: true) }
                            .help(keep.name)
                    }
                }
                .padding(.horizontal, 11.5)
                .padding(.top, 10)
                .padding(.bottom, 8)
            }
        }
    }
}

private struct DownloadsList: View {
    @ObservedObject var loot: Loot

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(LibraryList.recent(loot.kept, limit: 200)) { KeepRow(keep: $0, open: true) }
            }
            .padding(.horizontal, ArcLook.inset)
            .padding(.top, Metrics.strip + 7)
        }
    }
}
