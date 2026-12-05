import Foundation

// Stremio-style add-on protocol: https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/protocol.md
// `<base>/manifest.json` describes an add-on; `<base>/<resource>/<type>/<id>[/<extra>].json`
// serves catalogs, metas and streams. Foundation-only so it compiles and tests without UIKit.

nonisolated struct Addon: Codable, Hashable, Identifiable, Sendable {
    var transportURL: String // full manifest.json URL
    var manifest: Manifest

    var id: String { transportURL }

    /// Base URL that resource paths are appended to.
    var baseURL: String {
        transportURL.replacing(/\/manifest\.json(\?.*)?$/, with: "")
    }

    /// Mirrors stremio-core: a resource entry is a name or an object whose
    /// `types`/`idPrefixes` override the manifest-level ones.
    func supports(_ resource: String, type: String, id: String) -> Bool {
        guard let entry = manifest.resources.first(where: { $0.name == resource }) else { return false }
        guard (entry.types ?? manifest.types ?? []).contains(type) else { return false }
        guard let prefixes = entry.idPrefixes ?? manifest.idPrefixes else { return true }
        return prefixes.contains { id.hasPrefix($0) }
    }
}

nonisolated struct Manifest: Codable, Hashable, Sendable {
    var id: String
    var name: String
    var version: String?
    var description: String?
    var types: [String]?
    var idPrefixes: [String]?
    var resources: [Resource]
    var catalogs: [CatalogDef]

    enum CodingKeys: String, CodingKey {
        case id, name, version, description, types, idPrefixes, resources, catalogs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        version = c.lossyString(.version)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        types = try? c.decodeIfPresent([String].self, forKey: .types)
        idPrefixes = try? c.decodeIfPresent([String].self, forKey: .idPrefixes)
        resources = (try? c.decodeIfPresent([Resource].self, forKey: .resources)) ?? []
        catalogs = (try? c.decodeIfPresent([CatalogDef].self, forKey: .catalogs)) ?? []
    }

    struct Resource: Codable, Hashable, Sendable {
        var name: String
        var types: [String]?
        var idPrefixes: [String]?

        enum CodingKeys: String, CodingKey { case name, types, idPrefixes }

        init(from decoder: Decoder) throws {
            if let name = try? decoder.singleValueContainer().decode(String.self) {
                self.name = name
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            types = try? c.decodeIfPresent([String].self, forKey: .types)
            idPrefixes = try? c.decodeIfPresent([String].self, forKey: .idPrefixes)
        }
    }
}

nonisolated struct CatalogDef: Codable, Hashable, Sendable {
    struct Extra: Codable, Hashable, Sendable {
        var name: String
        var isRequired: Bool?
    }

    var type: String
    var id: String
    var name: String?
    var extra: [Extra]?
    // Legacy manifests use these string lists instead of `extra`.
    var extraSupported: [String]?
    var extraRequired: [String]?

    var displayName: String { name ?? id }
    var searchable: Bool {
        (extra ?? []).contains { $0.name == "search" } || (extraSupported ?? []).contains("search")
    }
    /// Can't be listed without an extra (e.g. a search query).
    var requiresExtra: Bool {
        (extra ?? []).contains { $0.isRequired == true } || !(extraRequired ?? []).isEmpty
    }
}

/// Catalog previews and full metas (videos are empty for previews).
nonisolated struct MetaItem: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var type: String
    var name: String
    var poster: String?
    var background: String?
    var description: String?
    var releaseInfo: String?
    var imdbRating: String?
    var director: [String]?
    var country: String?
    var status: String?
    var videos: [Video]

    enum CodingKeys: String, CodingKey {
        case id, type, name, poster, background, description, releaseInfo, year, imdbRating, director, country, status, videos
    }

    init(id: String, type: String, name: String, poster: String? = nil) {
        self.id = id
        self.type = type
        self.name = name
        self.poster = poster
        self.videos = []
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        type = c.lossyString(.type) ?? ""
        name = c.lossyString(.name) ?? ""
        poster = try? c.decodeIfPresent(String.self, forKey: .poster)
        background = try? c.decodeIfPresent(String.self, forKey: .background)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        releaseInfo = c.lossyString(.releaseInfo) ?? c.lossyString(.year)
        imdbRating = c.lossyString(.imdbRating)
        director = try? c.decodeIfPresent([String].self, forKey: .director)
        country = c.lossyString(.country)
        status = c.lossyString(.status)
        videos = (try? c.decodeIfPresent([Video].self, forKey: .videos)) ?? []
    }

    /// Episodes sorted by season then episode, specials (season 0) last.
    var sortedVideos: [Video] {
        videos.sorted {
            let a = $0.season == 0 ? Int.max : ($0.season ?? 0)
            let b = $1.season == 0 ? Int.max : ($1.season ?? 0)
            return a != b ? a < b : ($0.episode ?? 0) < ($1.episode ?? 0)
        }
    }
}

nonisolated struct Video: Decodable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var season: Int?
    var episode: Int?

    enum CodingKeys: String, CodingKey { case id, title, name, season, episode }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = c.lossyString(.title) ?? c.lossyString(.name) ?? ""
        season = c.lossyInt(.season)
        episode = c.lossyInt(.episode)
    }
}

nonisolated struct StreamItem: Hashable, Identifiable, Sendable {
    let id = UUID()
    var addonName: String
    var name: String?
    var description: String?
    var url: String?
    var ytId: String?
    var infoHash: String?
    var fileIdx: Int?
    var sources: [String] = []
    var filename: String?
    var externalUrl: String?
    var headers: [String: String] = [:]

    /// Torrent identity for streams that carry only an `infoHash`.
    var torrent: TorrentRef? {
        infoHash.flatMap { TorrentRef(infoHash: $0, fileIdx: fileIdx, filename: filename, sources: sources) }
    }

    /// Direct HTTP(S) streams play in the app; everything else is handed off.
    var playableURL: URL? {
        guard let url, let u = URL(string: url), ["http", "https"].contains(u.scheme?.lowercased()) else { return nil }
        return u
    }

    /// Where non-playable streams go (nil for torrent-only streams).
    var externalLink: URL? {
        if let externalUrl { return URL(string: externalUrl) }
        if let ytId { return URL(string: "https://www.youtube.com/watch?v=\(ytId)") }
        return nil
    }
}

private nonisolated struct RawStream: Decodable {
    struct Hints: Decodable {
        struct Proxy: Decodable { var request: [String: String]? }
        var proxyHeaders: Proxy?
        var filename: String?
    }
    var name: String?
    var title: String? // legacy name for `description`
    var description: String?
    var url: String?
    var ytId: String?
    var infoHash: String?
    var fileIdx: Int?
    var sources: [String]?
    var externalUrl: String?
    var behaviorHints: Hints?
}

nonisolated enum AddonError: LocalizedError, Equatable {
    case badURL(String)
    case http(Int)
    case notManifest

    var errorDescription: String? {
        switch self {
        case .badURL(let s): "Invalid URL: \(s)"
        case .http(let code): "The add-on server responded with HTTP \(code)."
        case .notManifest: "That URL doesn't point to an add-on manifest."
        }
    }
}

nonisolated struct AddonClient: Sendable {
    static let cinemetaManifestURL = "https://v3-cinemeta.strem.io/manifest.json"

    /// Injected so tests can run without the network.
    var fetch: @Sendable (URL) async throws -> Data = AddonClient.urlSessionFetch

    static func urlSessionFetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw AddonError.http(http.statusCode)
        }
        return data
    }

    /// Accepts `stremio://` links, bare hosts, and base URLs without /manifest.json.
    static func normalizeManifestURL(_ input: String) -> String {
        var url = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.hasPrefix("stremio://") {
            url = "https://" + url.dropFirst("stremio://".count)
        } else if !url.hasPrefix("http://") && !url.hasPrefix("https://") {
            url = "https://" + url
        }
        guard var parts = URLComponents(string: url) else { return url }
        if !parts.path.hasSuffix("/manifest.json") {
            parts.path = (parts.path.hasSuffix("/") ? parts.path : parts.path + "/") + "manifest.json"
        }
        return parts.string ?? url
    }

    private static let componentAllowed = CharacterSet.alphanumerics.union(.init(charactersIn: "-._~"))

    private func resourceURL(_ addon: Addon, _ resource: String, _ type: String, _ id: String,
                             extra: String? = nil) throws -> URL {
        let enc = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: Self.componentAllowed) ?? s }
        var path = "\(addon.baseURL)/\(resource)/\(enc(type))/\(enc(id))"
        if let extra { path += "/\(extra)" }
        guard let url = URL(string: path + ".json") else { throw AddonError.badURL(path) }
        return url
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await fetch(url))
    }

    /// Fetches and validates a manifest.
    func fetchAddon(_ input: String) async throws -> Addon {
        let normalized = Self.normalizeManifestURL(input)
        guard let url = URL(string: normalized) else { throw AddonError.badURL(input) }
        let data = try await fetch(url)
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
            throw AddonError.notManifest
        }
        return Addon(transportURL: normalized, manifest: manifest)
    }

    func catalog(_ addon: Addon, _ catalog: CatalogDef, search: String? = nil) async throws -> [MetaItem] {
        struct Response: Decodable { var metas: [MetaItem]? }
        let extra = search.map {
            "search=" + ($0.addingPercentEncoding(withAllowedCharacters: Self.componentAllowed) ?? $0)
        }
        let url = try resourceURL(addon, "catalog", catalog.type, catalog.id, extra: extra)
        return try await decode(Response.self, from: url).metas ?? []
    }

    /// Searches every searchable catalog of every add-on; failing add-ons are skipped.
    func search(_ addons: [Addon], query: String) async -> [MetaItem] {
        let jobs = addons.flatMap { a in a.manifest.catalogs.filter(\.searchable).map { (a, $0) } }
        let results = await withTaskGroup(of: (Int, [MetaItem]).self) { group in
            for (i, job) in jobs.enumerated() {
                group.addTask { (i, (try? await catalog(job.0, job.1, search: query)) ?? []) }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
        var seen = Set<String>()
        return results.sorted { $0.0 < $1.0 }.flatMap(\.1).filter { seen.insert("\($0.type):\($0.id)").inserted }
    }

    /// First add-on that supports `meta` for this id and answers wins.
    func meta(_ addons: [Addon], type: String, id: String) async -> MetaItem? {
        struct Response: Decodable { var meta: MetaItem? }
        for addon in addons where addon.supports("meta", type: type, id: id) {
            guard let url = try? resourceURL(addon, "meta", type, id),
                  let meta = try? await decode(Response.self, from: url).meta else { continue }
            return meta
        }
        return nil
    }

    /// Streams from every supporting add-on, fetched in parallel, kept in add-on order.
    func streams(_ addons: [Addon], type: String, id: String) async -> [StreamItem] {
        struct Response: Decodable { var streams: [RawStream]? }
        let sources = addons.filter { $0.supports("stream", type: type, id: id) }
        let results = await withTaskGroup(of: (Int, [StreamItem]).self) { group in
            for (i, addon) in sources.enumerated() {
                group.addTask {
                    guard let url = try? resourceURL(addon, "stream", type, id),
                          let raw = try? await decode(Response.self, from: url).streams else { return (i, []) }
                    return (i, raw.map {
                        StreamItem(addonName: addon.manifest.name, name: $0.name,
                                   description: $0.description ?? $0.title, url: $0.url, ytId: $0.ytId,
                                   infoHash: $0.infoHash, fileIdx: $0.fileIdx, sources: $0.sources ?? [],
                                   filename: $0.behaviorHints?.filename, externalUrl: $0.externalUrl,
                                   headers: $0.behaviorHints?.proxyHeaders?.request ?? [:])
                    })
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
        return results.sorted { $0.0 < $1.0 }.flatMap(\.1)
    }
}

nonisolated extension KeyedDecodingContainer {
    /// Add-ons are loose about types: accept a string or a number.
    func lossyString(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return String(d) }
        return nil
    }

    func lossyInt(_ key: Key) -> Int? {
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Int(s) }
        return nil
    }
}
