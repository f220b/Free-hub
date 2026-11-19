import Foundation
import SwiftData

struct ImportResult: Equatable {
    var added = 0
    var updated = 0
    var skipped = 0
    var newCategories = 0

    var summary: String {
        "Added \(added), updated \(updated), skipped \(skipped)."
    }
}

/// Import, export and history operations on the SwiftData store.
enum Library {
    /// - updateExisting: refresh name/description/category of matching non-custom sites.
    ///   Bookmarks, visit history, dates and the user's own sites are never overwritten.
    @discardableResult
    static func importFile(_ file: CatalogFile, into context: ModelContext,
                           updateExisting: Bool) throws -> ImportResult {
        var result = ImportResult()

        var categories = Dictionary(
            try context.fetch(FetchDescriptor<SiteCategory>()).map { ($0.name.lowercased(), $0) },
            uniquingKeysWith: { a, _ in a })
        func category(named name: String?) -> SiteCategory? {
            guard let key = name?.trimmingCharacters(in: .whitespaces).lowercased(), !key.isEmpty else { return nil }
            if let existing = categories[key] { return existing }
            let new = SiteCategory(name: name!.trimmingCharacters(in: .whitespaces))
            context.insert(new)
            categories[key] = new
            result.newCategories += 1
            return new
        }
        for c in file.categories {
            let cat = category(named: c.name)
            if cat?.details == nil { cat?.details = c.description }
            if let icon = c.icon, cat?.icon == "folder" { cat?.icon = icon }
        }

        var sites = Dictionary(
            try context.fetch(FetchDescriptor<Site>()).map { ($0.dedupeKey, $0) },
            uniquingKeysWith: { a, _ in a })

        var seenInFile = Set<String>()
        for w in file.websites {
            let key = URLTools.dedupeKey(w.url)
            // A repeat inside the same file is a duplicate, not an update of the first copy.
            guard seenInFile.insert(key).inserted else { result.skipped += 1; continue }
            let kind = w.websiteType.flatMap(SiteKind.init(rawValue:)) ?? .free
            if let existing = sites[key] {
                guard updateExisting, !existing.isCustom else { result.skipped += 1; continue }
                existing.name = w.name
                existing.details = w.description
                existing.category = category(named: w.categoryName) ?? existing.category
                existing.subcategory = w.subcategory
                existing.tags = w.tags ?? existing.tags
                existing.kind = kind
                existing.lastUpdated = .now
                result.updated += 1
            } else {
                let site = Site(
                    name: w.name, url: w.url, details: w.description,
                    category: category(named: w.categoryName), subcategory: w.subcategory,
                    faviconURL: w.faviconURL, tags: w.tags ?? [], kind: kind,
                    source: w.source ?? SiteSource.fmhy,
                    isBookmarked: w.isBookmarked ?? false,
                    dateAdded: ISODate.parse(w.dateAdded) ?? .now,
                    lastUpdated: ISODate.parse(w.lastUpdated) ?? .now)
                context.insert(site)
                sites[key] = site
                result.added += 1
            }
        }
        try context.save()
        return result
    }

    static func export(_ context: ModelContext) throws -> CatalogFile {
        let categories = try context.fetch(FetchDescriptor<SiteCategory>(sortBy: [SortDescriptor(\.name)]))
        let sites = try context.fetch(FetchDescriptor<Site>(sortBy: [SortDescriptor(\.name)]))
        return CatalogFile(
            exportedAt: ISODate.string(.now),
            categories: categories.map { .init(name: $0.name, description: $0.details, icon: $0.icon) },
            websites: sites.map {
                .init(name: $0.name, url: $0.url, description: $0.details, categoryName: $0.category?.name,
                      subcategory: $0.subcategory, faviconURL: $0.faviconURL, tags: $0.tags,
                      websiteType: $0.kind.rawValue, source: $0.source, isBookmarked: $0.isBookmarked,
                      dateAdded: ISODate.string($0.dateAdded), lastUpdated: ISODate.string($0.lastUpdated))
            })
    }

    static func existingKeys(_ context: ModelContext) -> Set<String> {
        Set(((try? context.fetch(FetchDescriptor<Site>())) ?? []).map(\.dedupeKey))
    }

    static func clearHistory(_ context: ModelContext) throws {
        for site in try context.fetch(FetchDescriptor<Site>(predicate: #Predicate { $0.visitCount > 0 })) {
            site.visitCount = 0
            site.lastVisited = nil
        }
        try context.save()
    }
}
