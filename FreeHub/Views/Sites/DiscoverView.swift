import SwiftData
import SwiftUI

struct DiscoverView: View {
    @Binding var tab: AppTab
    @Query(sort: \Site.dateAdded, order: .reverse) private var sites: [Site]
    @Query(sort: \SiteCategory.name) private var categories: [SiteCategory]
    @State private var showSettings = false
    @State private var showAdd = false

    private var recentlyVisited: [Site] {
        sites.filter { $0.lastVisited != nil }
            .sorted { $0.lastVisited! > $1.lastVisited! }
            .prefix(10).map { $0 }
    }
    private var bookmarked: [Site] { sites.filter(\.isBookmarked) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    StatsStrip(sites: sites.count, categories: categories.count,
                               saved: bookmarked.count, visits: sites.reduce(0) { $0 + $1.visitCount })
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                if !categories.isEmpty {
                    Section {
                        CategoryCarousel(categories: categories)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    } header: {
                        SectionTitle(title: "Categories") { tab = .categories }
                    }
                }

                if !recentlyVisited.isEmpty {
                    Section {
                        RecentCarousel(sites: recentlyVisited)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    } header: {
                        SectionTitle(title: "Jump Back In")
                    }
                }

                if !bookmarked.isEmpty {
                    Section {
                        ForEach(bookmarked.prefix(5)) { site in
                            NavigationLink(value: site) { SiteRow(site: site) }
                                .siteActions(site)
                        }
                    } header: {
                        SectionTitle(title: "Favorites") { tab = .saved }
                    }
                }

                Section {
                    ForEach(sites.prefix(10)) { site in
                        NavigationLink(value: site) { SiteRow(site: site) }
                            .siteActions(site)
                    }
                } header: {
                    SectionTitle(title: "Recently Added")
                }
            }
            .overlay {
                if sites.isEmpty {
                    ContentUnavailableView {
                        Label("No Sites Yet", systemImage: "globe")
                    } description: {
                        Text("Add your own sites, or import a FreeHub backup in Settings.")
                    } actions: {
                        Button("Add a Site") { showAdd = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Discover")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Site", systemImage: "plus") { showAdd = true }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showAdd) { SiteEditor() }
            .siteDestinations()
        }
    }
}

extension View {
    /// Push destinations shared by every tab that lists sites or categories.
    func siteDestinations() -> some View {
        navigationDestination(for: Site.self) { SiteDetailView(site: $0) }
            .navigationDestination(for: SiteCategory.self) { CategoryDetailView(category: $0) }
    }
}

private struct StatsStrip: View {
    let sites: Int, categories: Int, saved: Int, visits: Int

    var body: some View {
        Grid(horizontalSpacing: 10) {
            GridRow {
                tile(sites, "Sites", "globe", .accentColor)
                tile(categories, "Categories", "square.grid.2x2.fill", .indigo)
                tile(saved, "Saved", "bookmark.fill", .orange)
                tile(visits, "Visits", "clock.fill", .teal)
            }
        }
        .padding(.vertical, 4)
    }

    private func tile(_ value: Int, _ label: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
            Text(value, format: .number)
                .font(.title3.weight(.bold).monospacedDigit())
                .contentTransition(.numericText(value: Double(value)))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct CategoryCarousel: View {
    let categories: [SiteCategory]

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(categories) { category in
                    NavigationLink(value: category) {
                        VStack(alignment: .leading, spacing: 10) {
                            CategoryIcon(category: category, size: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(category.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(category.sites.count) sites")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 132, alignment: .leading)
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
    }
}

private struct RecentCarousel: View {
    let sites: [Site]

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(sites) { site in
                    NavigationLink(value: site) {
                        VStack(spacing: 8) {
                            FaviconView(site: site, size: 52)
                            Text(site.name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .frame(width: 76)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
    }
}
