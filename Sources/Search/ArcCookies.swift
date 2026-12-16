import Foundation
import WebKit

enum ArcCookies {
    struct Item: Decodable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var expires: Double?
        var secure: Bool
        var httpOnly: Bool
        var sameSite: String?

        var cookie: HTTPCookie? {
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: name, .value: value, .domain: domain, .path: path.isEmpty ? "/" : path,
            ]
            if let expires { properties[.expires] = Date(timeIntervalSince1970: expires) }
            if secure { properties[.secure] = "TRUE" }
            if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let sameSite { properties[.sameSitePolicy] = sameSite }
            return HTTPCookie(properties: properties)
        }
    }

    @MainActor static func bringIn() {
        let file = Store.file("arc-cookies.json")
        guard let found = try? FileManager.default.attributesOfItem(atPath: file.path) else { return }
        defer { try? FileManager.default.removeItem(at: file) }
        guard (found[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
              (found[.posixPermissions] as? NSNumber)?.intValue == 0o600,
              let data = try? Data(contentsOf: file),
              let all = try? JSONDecoder().decode([String: [Item]].self, from: data) else { return }
        for (space, items) in all {
            guard let id = UUID(uuidString: space) else { continue }
            let jar = Spaces.store(for: id).httpCookieStore
            for case let cookie? in items.map(\.cookie) { jar.setCookie(cookie) }
        }
    }
}
