import SwiftData
import SwiftUI

/// Bookmarks and the user's own sites (the Flutter app's Bookmarks and My Collection tabs).
struct SavedView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case bookmarks = "Bookmarks"
        case mine = "My Sites"
        var id: String { rawValue }
    }

    @Query(filter: #Predicate<Site> { $0.isBookmarked }, sort: \Site.name) private var bookmarks: [Site]
    @Query(filter: #Predicate<Site> { $0.source == "CUSTOM" }, sort: \Site.dateAdded, order: .reverse)
    private var mine: [Site]
    @State private var filter = Filter.bookmarks
    @State private var showAdd = false

    private var shown: [Site] { filter == .bookmarks ? bookmarks : mine }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section {
                    ForEach(shown) { site in
                        NavigationLink(value: site) { SiteRow(site: site) }
                            .siteActions(site)
                    }
                }
            }
            .overlay {
                if shown.isEmpty {
                    switch filter {
                    case .bookmarks:
                        ContentUnavailableView("No Bookmarks", systemImage: "bookmark",
                                               description: Text("Swipe right on any site, or tap the bookmark button on its page."))
                    case .mine:
                        ContentUnavailableView {
                            Label("No Sites of Your Own", systemImage: "person.crop.square")
                        } description: {
                            Text("Sites you add appear here, separate from the FMHY catalog.")
                        } actions: {
                            Button("Add a Site") { showAdd = true }
                        }
                    }
                }
            }
            .animation(.default, value: filter)
            .navigationTitle("Saved")
            .toolbar {
                Button("Add Site", systemImage: "plus") { showAdd = true }
            }
            .sheet(isPresented: $showAdd) { SiteEditor() }
            .siteDestinations()
        }
    }
}
