import Foundation
import SwiftData
import Testing
@testable import FreeHub

/// Re-import / import policy / export against an in-memory store. Run with ⌘U in Xcode.
/// (SwiftData macros need Xcode, so these can't live in LogicTests/run.sh.)
@MainActor
struct LibraryTests {
    let ctx: ModelContext

    init() throws {
        let container = try ModelContainer(for: Site.self, SiteCategory.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        ctx = ModelContext(container)
    }

    func catalog() throws -> CatalogFile {
        CatalogFile(exportedAt: nil, categories: [.init(name: "Tools")], websites: [
            .init(name: "A", url: "https://a.example", categoryName: "Tools"),
            .init(name: "B", url: "https://b.example"),
            .init(name: "C", url: "https://c.example"),
        ])
    }

    @Test func `re-import only adds missing sites and keeps user edits`() throws {
        try Library.importFile(try catalog(), into: ctx, updateExisting: false)
        let edited = try #require(try ctx.fetch(FetchDescriptor<Site>()).first)
        edited.name = "My Name"
        edited.isBookmarked = true

        let r = try Library.importFile(try catalog(), into: ctx, updateExisting: false)
        #expect(r == ImportResult(added: 0, updated: 0, skipped: 3, newCategories: 0))
        #expect(edited.name == "My Name" && edited.isBookmarked)
    }

    @Test func `import never overwrites custom sites and dedupes URL variants`() throws {
        let custom = Site(name: "Mine", url: "https://example.org/")
        ctx.insert(custom)
        try ctx.save()
        let file = CatalogFile(exportedAt: nil, categories: [], websites: [
            .init(name: "Theirs", url: "http://WWW.example.org"),
            .init(name: "New", url: "https://new.example/", categoryName: "Brand New"),
            .init(name: "New again", url: "https://new.example"),
        ])
        let r = try Library.importFile(file, into: ctx, updateExisting: true)
        #expect(custom.name == "Mine")
        #expect(r == ImportResult(added: 1, updated: 0, skipped: 2, newCategories: 1))
    }

    @Test func `export round-trips through import`() throws {
        try Library.importFile(try catalog(), into: ctx, updateExisting: false)
        let first = try #require(try ctx.fetch(FetchDescriptor<Site>()).first)
        first.isBookmarked = true
        first.recordVisit()
        let data = try Library.export(ctx).encoded()

        try Library.clearHistory(ctx)
        #expect(first.visitCount == 0 && first.lastVisited == nil)

        // Import into a fresh, empty store.
        let fresh = ModelContext(try ModelContainer(for: Site.self, SiteCategory.self,
                                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        let r = try Library.importFile(try CatalogFile.decode(data), into: fresh, updateExisting: false)
        #expect(r.added == 3)
        #expect(try fresh.fetch(FetchDescriptor<Site>()).contains { $0.url == first.url && $0.isBookmarked })
    }
}
