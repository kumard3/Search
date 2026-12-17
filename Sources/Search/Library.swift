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

    static func files(in folder: URL) -> [Keep] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .addedToDirectoryDateKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return files.compactMap { url in
            guard !["download", "crdownload", "part"].contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
            return Keep(name: url.lastPathComponent, from: "", path: url.path,
                        date: values.addedToDirectoryDate ?? values.contentModificationDate ?? .distantPast, address: nil)
        }
    }

    @MainActor static func combined(_ kept: [Keep], with files: [Keep]) -> [Keep] {
        var seen = Set(Shared.fetches.entries.compactMap { $0.destination?.standardizedFileURL })
        return (kept + files).filter { seen.insert($0.url.standardizedFileURL).inserted }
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
    let open: () -> Void

    @State private var hovering = false

    var body: some View {
        let now = Date()
        let age = abs(now.timeIntervalSince(keep.date)) < 60 ? "Just now" : Self.ago.localizedString(for: keep.date, relativeTo: now)
        return Button(action: open) {
            HStack(spacing: 9) {
                FileThumb(url: keep.url, side: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(keep.name)
                        .font(.system(size: 12))
                        .foregroundStyle(ArcLook.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(age)
                        .font(.system(size: 10.5))
                        .foregroundStyle(ArcLook.muted)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5)
            .frame(height: 38)
            .background(ArcLook.hoverRow.opacity(hovering ? 1 : 0), in: RoundedRectangle(cornerRadius: ArcLook.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(ArcLook.ease, value: hovering)
    }

    private static let ago: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

extension Browser {
    func openLibrary(_ page: LibraryPage) {
        guard prefs.arcLook, prefs.sidebar, !privateWindow else { return }
        if folded { toggleFold() }
        prefs.libraryHover = false
        withAnimation(Motion.glide) { prefs.library = page }
    }

    @discardableResult
    func closeLibrary() -> Bool {
        guard prefs.arcLook, prefs.sidebar, !privateWindow, prefs.library != nil else { return false }
        withAnimation(Motion.glide) { prefs.library = nil }
        return true
    }
}

struct LibraryDoor: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @State private var hovering = false

    var body: some View {
        Button {
            browser.openLibrary(prefs.libraryLast)
        } label: {
            Image(systemName: "archivebox.fill")
                .font(.system(size: 13, weight: .medium))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "sparkle").font(.system(size: 6, weight: .bold)).offset(x: 3, y: -4)
                }
                .foregroundStyle(hovering ? ArcLook.ink : ArcLook.glyph)
                .frame(width: 21, height: 21)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(hovering ? 0.09 : 0)))
                .padding(.horizontal, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover {
            hovering = $0
            prefs.libraryHover = $0
        }
        .onAppear { Bench.arcHover("library") { hovering = $0; prefs.libraryHover = $0 } }
        .animation(ArcLook.ease, value: hovering)
        .arcHelp(true, "View Library", "view.library", beside: true, plain: "Library", hovered: hovering)
        .accessibilityLabel("Library")
    }
}

struct LibraryTip: View {
    let folder: URL
    @ObservedObject var loot: Loot
    let width: CGFloat
    @State private var files: [Keep] = []

    var body: some View {
        let recent = LibraryList.recent(LibraryList.combined(loot.kept, with: files), limit: 4)
        VStack(alignment: .leading, spacing: 3) {
            Text("Recent downloads").font(.system(size: 12, weight: .semibold)).foregroundStyle(ArcLook.muted)
                .padding(.horizontal, 5)
            if recent.isEmpty {
                Text("No recent downloads").font(.system(size: 12)).foregroundStyle(ArcLook.ink)
                    .padding(5)
            }
            ForEach(recent) { keep in KeepRow(keep: keep) { loot.open(keep) } }
        }
        .padding(9)
        .frame(width: min(244, width), alignment: .leading)
        .background(ArcLook.field, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ArcLook.line).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
        .task(id: folder) {
            files = []
            let scanned = await libraryFiles(in: folder)
            if !Task.isCancelled { files = scanned }
        }
    }
}

private func libraryFiles(in folder: URL) async -> [Keep] {
    await Task.detached(priority: .utility) { LibraryList.files(in: folder) }.value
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
        .padding(.horizontal, 11)
        .frame(height: 34)
        .background(ArcLook.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct LibrarySectionButton: View {
    let page: LibraryPage
    let on: Bool
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            VStack(spacing: 7) {
                Image(systemName: page.symbol).font(.system(size: 19)).frame(height: 22)
                Text(page.title).font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(on || hovering ? ArcLook.ink : ArcLook.muted)
            .frame(width: 96, height: 80)
            .background(on ? Color.white.opacity(0.1) : ArcLook.hoverRow.opacity(hovering ? 1 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(page.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .onHover { hovering = $0 }
        .onAppear { Bench.arcHover("rail:\(page.title)") { hovering = $0 } }
        .animation(ArcLook.ease, value: hovering)
    }
}

struct LibraryView: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let page: LibraryPage
    @State private var exitHover = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                DragStrip()
                    .frame(height: Metrics.strip)
                    .overlay(alignment: .leading) {
                        if browser.ownLights { FullScreenLights(vertical: false) }
                    }
                Spacer(minLength: 0)
                VStack(spacing: 20) {
                    ForEach(LibraryPage.allCases, id: \.self) { item in
                        LibrarySectionButton(page: item, on: item == page) { prefs.library = item }
                    }
                }
                Spacer(minLength: 0)
                HStack {
                    exit
                    Spacer(minLength: 0)
                }
                .padding(.leading, 8)
                .padding(.bottom, 10)
            }
            .frame(width: 113)
            content
                .padding(.top, 6)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ArcLook.ground)
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("library-panel")
    }

    private var exit: some View {
        Button { browser.closeLibrary() } label: {
            Image(systemName: "arrow.left")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(exitHover ? ArcLook.ink : ArcLook.glyph)
                .frame(width: 30, height: 30)
                .background(ArcLook.hoverRow.opacity(exitHover ? 1 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { exitHover = $0 }
        .arcHelp(true, "Exit Library", "view.library", beside: true, plain: "Exit Library", hovered: exitHover)
        .accessibilityLabel("Exit Library")
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .archived: ArchivedList(browser: browser, archive: browser.archive)
        case .media: MediaGrid(loot: browser.loot, browser: browser, folder: browser.downloadsFolder)
        case .downloads: DownloadsList(loot: browser.loot, folder: browser.downloadsFolder)
        case .spaces: LibrarySpaces(browser: browser)
        }
    }
}

private struct LibrarySpaces: View {
    @ObservedObject var browser: Browser

    var body: some View {
        if browser.showsSpaces {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(browser.spaces) { space in
                        Button {
                            browser.switchSpace(to: space.id)
                            browser.closeLibrary()
                        } label: {
                            HStack {
                                SpaceLabel(space: space)
                                Spacer(minLength: 0)
                                if space.id == browser.spaceID {
                                    Image(systemName: "checkmark").foregroundStyle(ArcLook.accent)
                                }
                            }
                            .foregroundStyle(ArcLook.ink)
                            .padding(9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, ArcLook.inset)
            }
        } else {
            LibraryEmpty(message: "Spaces are turned off")
        }
    }
}

private struct LibraryEmpty: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 13))
            .foregroundStyle(ArcLook.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 22)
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
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(ArcLook.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.leading, 0)
            .padding(.trailing, ArcLook.inset)
            .padding(.top, 2)
            if listed.isEmpty { LibraryEmpty(message: hunt.isEmpty ? "No archived tabs" : "No matching tabs") }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(LibraryList.days(listed), id: \.day) { group in
                        Text(When.day(group.day))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ArcLook.muted)
                            .padding(.leading, 4)
                            .padding(.top, 16)
                            .padding(.bottom, 4)
                        ForEach(group.tabs) { tab in
                            ArchivedRow(tab: tab) {
                                browser.closeLibrary()
                                browser.reopen(tab)
                            }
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
        HStack(spacing: 12) {
            Mark(icon: Favicons.shared.cached(for: tab.url),
                 letter: tab.site.first.map { String($0).uppercased() } ?? "•", size: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.label).font(.system(size: 14)).foregroundStyle(ArcLook.ink).lineLimit(1)
                Text(tab.url.host().map { $0 + tab.url.path } ?? tab.url.absoluteString)
                    .font(.system(size: 12))
                    .foregroundStyle(ArcLook.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 56)
        .background(RoundedRectangle(cornerRadius: ArcLook.radius, style: .continuous)
            .fill(ArcLook.hoverRow.opacity(hovering ? 1 : 0))
            .padding(.trailing, ArcLook.inset))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(ArcLook.ease, value: hovering)
        .onTapGesture(perform: go)
    }
}

private struct MediaGrid: View {
    @ObservedObject var loot: Loot
    let browser: Browser
    let folder: URL
    @State private var hunt = ""
    @State private var files: [Keep] = []

    var body: some View {
        let shown = LibraryList.media(LibraryList.recent(LibraryList.combined(loot.kept, with: files), limit: 200), matching: hunt)
        VStack(spacing: 0) {
            SearchField(prompt: "Search Media...", text: $hunt)
                .padding(.horizontal, ArcLook.inset)
                .padding(.top, 7)
            if shown.isEmpty { LibraryEmpty(message: hunt.isEmpty ? "No downloaded images" : "No matching images") }
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 11.5), GridItem(.flexible())], spacing: 6) {
                    ForEach(shown) { keep in
                        FileThumb(url: keep.url, side: 68)
                            .frame(maxWidth: .infinity)
                            .frame(height: 88)
                            .background(ArcLook.field, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                browser.closeLibrary()
                                _ = browser.open(keep.url, foreground: true)
                            }
                            .help(keep.name)
                    }
                }
                .padding(.horizontal, 11.5)
                .padding(.top, 10)
                .padding(.bottom, 8)
            }
        }
        .task(id: folder) {
            files = []
            let scanned = await libraryFiles(in: folder)
            if !Task.isCancelled { files = scanned }
        }
    }
}

private struct DownloadsList: View {
    @ObservedObject var loot: Loot
    let folder: URL
    @State private var files: [Keep] = []

    var body: some View {
        let recent = LibraryList.recent(LibraryList.combined(loot.kept, with: files), limit: 200)
        Group {
            if recent.isEmpty {
                LibraryEmpty(message: "No downloads yet")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(recent) { keep in KeepRow(keep: keep) { loot.open(keep) } }
                    }
                    .padding(.horizontal, ArcLook.inset)
                    .padding(.top, 7)
                }
            }
        }
        .task(id: folder) {
            files = []
            let scanned = await libraryFiles(in: folder)
            if !Task.isCancelled { files = scanned }
        }
    }
}
