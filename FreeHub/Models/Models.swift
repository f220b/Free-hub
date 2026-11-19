import Foundation
import SwiftData

nonisolated enum SiteKind: String, CaseIterable, Identifiable {
    case free = "Free"
    case freemium = "Freemium"
    case openSource = "Open Source"

    var id: String { rawValue }
}

nonisolated enum SiteSource {
    static let fmhy = "FMHY"
    static let custom = "CUSTOM"
}

@Model
final class SiteCategory {
    @Attribute(.unique) var name: String
    var details: String?
    var icon: String

    @Relationship(deleteRule: .nullify, inverse: \Site.category)
    var sites: [Site] = []

    init(name: String, details: String? = nil, icon: String = "folder") {
        self.name = name
        self.details = details
        self.icon = icon
    }
}

@Model
final class Site {
    var name: String
    var url: String
    /// See `URLTools.dedupeKey`; unique so the same site can't be stored twice.
    @Attribute(.unique) var dedupeKey: String
    var details: String?
    var category: SiteCategory?
    var subcategory: String?
    var faviconURL: String?
    var tags: [String]
    var kindRaw: String
    var source: String
    var isBookmarked: Bool
    var dateAdded: Date
    var lastUpdated: Date
    // Replaces the Flutter visit_history table: only the count and the last visit were ever read.
    var visitCount: Int = 0
    var lastVisited: Date?

    init(name: String, url: String, details: String? = nil, category: SiteCategory? = nil,
         subcategory: String? = nil, faviconURL: String? = nil, tags: [String] = [],
         kind: SiteKind = .free, source: String = SiteSource.custom, isBookmarked: Bool = false,
         dateAdded: Date = .now, lastUpdated: Date = .now) {
        self.name = name
        self.url = url
        self.dedupeKey = URLTools.dedupeKey(url)
        self.details = details
        self.category = category
        self.subcategory = subcategory
        self.faviconURL = faviconURL
        self.tags = tags
        self.kindRaw = kind.rawValue
        self.source = source
        self.isBookmarked = isBookmarked
        self.dateAdded = dateAdded
        self.lastUpdated = lastUpdated
    }

    var kind: SiteKind {
        get { SiteKind(rawValue: kindRaw) ?? .free }
        set { kindRaw = newValue.rawValue }
    }

    var isCustom: Bool { source == SiteSource.custom }
    var host: String { URLTools.host(url) }

    func setURL(_ newValue: String) {
        url = newValue
        dedupeKey = URLTools.dedupeKey(newValue)
    }

    func recordVisit() {
        visitCount += 1
        lastVisited = .now
    }
}
