import SwiftUI

struct StreamsRoute: Hashable {
    var type: String
    var id: String
    var title: String
}

private struct Board: Identifiable, Hashable {
    let addon: Addon
    let catalog: CatalogDef
    var id: String { "\(addon.id)|\(catalog.type)|\(catalog.id)" }
}

struct WatchView: View {
    @Environment(AddonStore.self) private var store
    @State private var showAddons = false
    @State private var query = ""
    @State private var results: [MetaItem]?

    private var boards: [Board] {
        store.addons.flatMap { addon in
            addon.manifest.catalogs.filter { !$0.requiresExtra }.map { Board(addon: addon, catalog: $0) }
        }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Watch")
                .toolbar {
                    Button("Add-ons", systemImage: "puzzlepiece.extension") { showAddons = true }
                }
                .searchable(text: $query, prompt: "Movies & series")
                .task(id: query) { await search() }
                .sheet(isPresented: $showAddons) { AddonsView() }
                .navigationDestination(for: MetaItem.self) { MetaDetailView(preview: $0) }
                .navigationDestination(for: StreamsRoute.self) { StreamsView(route: $0) }
        }
    }

    @ViewBuilder private var content: some View {
        if store.addons.isEmpty {
            ContentUnavailableView {
                Label("No Add-ons", systemImage: "puzzlepiece.extension")
            } description: {
                Text("Install Stremio-compatible add-ons to browse catalogs and play streams right here. Start with Cinemeta for movie and series catalogs.")
            } actions: {
                Button("Add an Add-on") { showAddons = true }
                    .buttonStyle(.borderedProminent)
            }
        } else if !query.isEmpty {
            SearchResults(results: results, query: query)
        } else if boards.isEmpty {
            ContentUnavailableView("No Catalogs", systemImage: "rectangle.stack",
                                   description: Text("Your add-ons only provide streams. Add a catalog add-on like Cinemeta, or search above."))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(boards) { CatalogRow(board: $0) }
                }
                .padding(.vertical, 8)
            }
        }
    }

    /// Debounced: `task(id:)` cancels the previous run on every keystroke.
    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { results = nil; return }
        results = nil
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        let found = await store.client.search(store.addons, query: q)
        guard !Task.isCancelled else { return }
        results = found
    }
}

private struct CatalogRow: View {
    let board: Board
    @Environment(AddonStore.self) private var store
    @State private var items: [MetaItem]?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(board.catalog.displayName) \(board.catalog.type.capitalized)")
                    .font(.title3.weight(.bold))
                Text(board.addon.manifest.name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    if let items {
                        ForEach(items) { item in
                            NavigationLink(value: item) { PosterCard(item: item) }
                                .buttonStyle(PressableStyle())
                        }
                    } else if !failed {
                        ForEach(0..<6, id: \.self) { _ in PosterCard.placeholder }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .overlay {
                if failed {
                    Button("Couldn't load. Try Again", systemImage: "arrow.clockwise") {
                        Task { await load() }
                    }
                } else if items?.isEmpty == true {
                    Text("Nothing here yet").foregroundStyle(.secondary)
                }
            }
        }
        .task(id: board) { await load() }
    }

    private func load() async {
        failed = false
        do {
            items = try await store.client.catalog(board.addon, board.catalog)
        } catch {
            failed = !Task.isCancelled
        }
    }
}

struct PosterCard: View {
    let item: MetaItem
    var width: CGFloat = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PosterImage(url: item.poster)
                .frame(width: width, height: width * 1.5)
            Text(item.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2, reservesSpace: true)
                .frame(width: width, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    static var placeholder: some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.fill.tertiary)
                .frame(width: 120, height: 180)
            Text("Loading title").font(.caption).lineLimit(2, reservesSpace: true)
        }
        .redacted(reason: .placeholder)
    }
}

struct PosterImage: View {
    let url: String?

    var body: some View {
        AsyncImage(url: url.flatMap(URL.init(string:)), transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                ZStack {
                    Rectangle().fill(.fill.tertiary)
                    Image(systemName: "film").font(.title2).foregroundStyle(.tertiary)
                }
            }
        }
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
    }
}

private struct SearchResults: View {
    let results: [MetaItem]?
    let query: String

    var body: some View {
        if let results {
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 16) {
                        ForEach(results) { item in
                            NavigationLink(value: item) { PosterCard(item: item, width: 104) }
                                .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(16)
                }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
