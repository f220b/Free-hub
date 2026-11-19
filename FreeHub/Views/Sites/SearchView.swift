import SwiftData
import SwiftUI

struct SearchView: View {
    enum Scope: Hashable, CaseIterable {
        case all, free, freemium, openSource

        var title: String {
            switch self {
            case .all: "All"
            case .free: "Free"
            case .freemium: "Freemium"
            case .openSource: "Open Source"
            }
        }

        var kind: SiteKind? {
            switch self {
            case .all: nil
            case .free: .free
            case .freemium: .freemium
            case .openSource: .openSource
            }
        }
    }

    @Query(sort: \Site.name) private var sites: [Site]
    @State private var query = ""
    @State private var scope = Scope.all

    private var results: [Site] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty || scope != .all else { return [] }
        return sites.filter { site in
            if let kind = scope.kind, site.kind != kind { return false }
            guard !q.isEmpty else { return true }
            return [site.name, site.url, site.details ?? "", site.subcategory ?? "", site.category?.name ?? ""]
                .contains { $0.localizedStandardContains(q) }
                || site.tags.contains { $0.localizedStandardContains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List(results) { site in
                NavigationLink(value: site) { SiteRow(site: site) }
                    .siteActions(site)
            }
            .overlay {
                if query.isEmpty && scope == .all {
                    ContentUnavailableView("Search FreeHub", systemImage: "magnifyingglass",
                                           description: Text("Find any of your \(sites.count) sites by name, address, tag or category."))
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Sites, tags, categories")
            .searchScopes($scope, activation: .onSearchPresentation) {
                ForEach(Scope.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .siteDestinations()
        }
    }
}
