import Foundation

/// FreeHub JSON backup format, schema v1. Same shape the Flutter app wrote, so
/// old backups and the bundled FMHY catalog import unchanged.
nonisolated struct CatalogFile: Codable, Sendable {
    static let currentSchema = 1

    struct Category: Codable, Sendable {
        var name: String
        var description: String?
        var icon: String?
    }

    struct Website: Codable, Sendable {
        var name: String
        var url: String
        var description: String?
        var categoryName: String?
        var subcategory: String?
        var faviconURL: String?
        var tags: [String]?
        var websiteType: String?
        var source: String?
        var isBookmarked: Bool?
        var dateAdded: String?
        var lastUpdated: String?

        enum CodingKeys: String, CodingKey {
            case name, url, description, subcategory, tags, source
            case categoryName = "category_name"
            case faviconURL = "favicon_url"
            case websiteType = "website_type"
            case isBookmarked = "is_bookmarked"
            case dateAdded = "date_added"
            case lastUpdated = "last_updated"
        }
    }

    var app: String? = "FreeHub"
    var schemaVersion: Int = currentSchema
    var exportedAt: String?
    var categories: [Category]
    var websites: [Website]

    enum CodingKeys: String, CodingKey { case app, schemaVersion, version, exportedAt, categories, websites }

    init(exportedAt: String?, categories: [Category], websites: [Website]) {
        self.exportedAt = exportedAt
        self.categories = categories
        self.websites = websites
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = try? c.decodeIfPresent(String.self, forKey: .app)
        // Older files used "version"; either may be a number or a string.
        guard let v = c.lossyInt(.schemaVersion) ?? c.lossyInt(.version) else {
            throw CatalogFileError.missingSchema
        }
        guard v <= Self.currentSchema else { throw CatalogFileError.unsupportedSchema(v) }
        schemaVersion = v
        exportedAt = try? c.decodeIfPresent(String.self, forKey: .exportedAt)
        categories = (try? c.decodeIfPresent([Category].self, forKey: .categories)) ?? []
        websites = (try? c.decodeIfPresent([Website].self, forKey: .websites)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(app, forKey: .app)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encodeIfPresent(exportedAt, forKey: .exportedAt)
        try c.encode(categories, forKey: .categories)
        try c.encode(websites, forKey: .websites)
    }

    static func decode(_ data: Data) throws -> CatalogFile {
        do {
            return try JSONDecoder().decode(CatalogFile.self, from: data)
        } catch let e as CatalogFileError {
            throw e
        } catch {
            throw CatalogFileError.invalidJSON
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Counts new vs. duplicate sites against existing dedupe keys (see `URLTools.dedupeKey`).
    func preview(existingKeys: Set<String>) -> (new: Int, duplicates: Int) {
        var seen = existingKeys
        var new = 0, dup = 0
        for w in websites {
            if seen.insert(URLTools.dedupeKey(w.url)).inserted { new += 1 } else { dup += 1 }
        }
        return (new, dup)
    }
}

nonisolated enum CatalogFileError: LocalizedError, Equatable {
    case invalidJSON
    case missingSchema
    case unsupportedSchema(Int)

    var errorDescription: String? {
        switch self {
        case .invalidJSON: "The file isn't valid FreeHub JSON."
        case .missingSchema: "The file has no schemaVersion, so it isn't a FreeHub backup."
        case .unsupportedSchema(let v): "This backup uses schema v\(v), which this version of FreeHub can't read."
        }
    }
}

nonisolated enum ISODate {
    /// Parses ISO-8601 with or without fractional seconds. Python writes 6 fractional
    /// digits ("…08.341734+00:00"), which Foundation's parser rejects, so trim to 3.
    static func parse(_ s: String?) -> Date? {
        guard let s else { return nil }
        let trimmed = s.replacing(/(\.\d{3})\d+/) { $0.output.1 }
        return formatter(fractional: true).date(from: trimmed) ?? formatter(fractional: false).date(from: trimmed)
    }

    static func string(_ date: Date) -> String {
        formatter(fractional: true).string(from: date)
    }

    private static func formatter(fractional: Bool) -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return f
    }
}
