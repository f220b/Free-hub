import Foundation

nonisolated enum URLTools {
    /// Trims and adds https:// when the scheme is missing.
    static func normalized(_ input: String) -> String {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.contains("://") ? s : "https://" + s
    }

    static func isValid(_ s: String) -> Bool {
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(), let host = u.host() else { return false }
        return (scheme == "http" || scheme == "https") && host.contains(".")
    }

    /// Host without a leading "www.".
    static func host(_ s: String) -> String {
        guard let host = URL(string: normalized(s))?.host()?.lowercased() else { return s }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// "github.com" -> "Github"
    static func suggestedName(_ s: String) -> String {
        guard let first = host(s).split(separator: ".").first, !first.isEmpty else { return "" }
        return first.prefix(1).uppercased() + first.dropFirst()
    }

    /// Key for duplicate detection. Ignores scheme, "www.", host case and a
    /// trailing slash, so `http://WWW.a.com/` and `https://a.com` are the same site.
    static func dedupeKey(_ s: String) -> String {
        guard let parts = URLComponents(string: normalized(s)) else { return s.lowercased() }
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        let query = parts.percentEncodedQuery.map { "?" + $0 } ?? ""
        return host(s) + path + query
    }

    /// Icon served by the site itself. Google's favicon service (which the bundled
    /// data points at) would tell Google every domain the user looks at.
    static func faviconURL(for site: String, stored: String?) -> URL? {
        if let stored, !stored.isEmpty, !stored.contains("google.com/s2/favicons") {
            return URL(string: stored)
        }
        return URL(string: "https://\(host(site))/favicon.ico")
    }
}
