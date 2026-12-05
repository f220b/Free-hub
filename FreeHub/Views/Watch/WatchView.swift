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
    // Scroll-driven title: the big "Watch" travels into the bar as the list scrolls (see bigTitle).
    // Intentional custom design: do not replace with the native large title without the owner's approval.
    @State private var scrolled: CGFloat = 0      // how far the list has scrolled, clamped to 0...titleTravel
    @State private var barTitle: CGRect = .zero   // the bar's "Watch" text, in global coordinates (the landing spot)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let titleTravel: CGFloat = 60         // scroll distance over which the title flies into the bar

    /// 0 = big title at rest, 1 = landed in the bar. Empty and search states have no big title: always 1.
    private var titleProgress: CGFloat { boards.isEmpty || !query.isEmpty ? 1 : scrolled / titleTravel }
    /// The glass capsule forms over the last 20% of the flight, as the big title arrives and fades.
    /// With Reduce Motion the title doesn't travel: the two simply cross-fade at the end of the range.
    private var landed: CGFloat {
        reduceMotion ? (titleProgress >= 1 ? 1 : 0) : min(max((titleProgress - 0.8) / 0.2, 0), 1)
    }
    @Namespace private var zoom   // poster → title page zoom transition

    private var boards: [Board] {
        store.addons.flatMap { addon in
            addon.manifest.catalogs.filter { !$0.requiresExtra }.map { Board(addon: addon, catalog: $0) }
        }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Watch")
                .navigationBarTitleDisplayMode(.inline)
                // Liquid Glass bar (as on the detail page): no frosted scroll-edge band; the small title is a
                // glass capsule that materializes once the big heading scrolls away.
                .scrollEdgeEffectHidden(true, for: .top)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        // Always present (an empty slot would bring back the system's plain title).
                        Text("Watch")
                            .font(.headline)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { barTitle = $0 }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .glassEffect()
                            .opacity(landed)
                            .scaleEffect(0.9 + 0.1 * landed)
                            .blur(radius: 4 * (1 - landed))
                            .animation(reduceMotion ? .easeOut(duration: 0.2) : nil, value: landed)
                    }
                    .sharedBackgroundVisibility(.hidden)
                    ToolbarItem {
                        Button("Add-ons", systemImage: "puzzlepiece.extension") { showAddons = true }
                    }
                }
                .searchable(text: $query, prompt: "Movies & series")
                .task(id: query) { await search() }
                .sheet(isPresented: $showAddons) { AddonsView() }
                .navigationDestination(for: MetaItem.self) { item in
                    // The page grows out of the tapped poster and shrinks back into it on swipe-back.
                    MetaDetailView(preview: item).navigationTransition(.zoom(sourceID: item.id, in: zoom))
                }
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
            SearchResults(results: results, query: query, zoom: zoom)
        } else if boards.isEmpty {
            ContentUnavailableView {
                Label("No Catalogs", systemImage: "rectangle.stack")
            } description: {
                Text("Your add-ons only provide streams. Add a catalog add-on like Cinemeta to browse movies and series.")
            } actions: {
                Button("Add an Add-on") { showAddons = true }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    bigTitle
                        .padding(.horizontal, 20)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(boards) { CatalogRow(board: $0, zoom: zoom) }
                }
                .padding(.vertical, 8)
            }
            // Clamped, so state stops changing once the title has landed: no per-frame updates after that.
            .onScrollGeometryChange(for: CGFloat.self) {
                min(max($0.contentOffset.y + $0.contentInsets.top, 0), titleTravel)
            } action: { _, y in
                scrolled = y
            }
        }
    }

    /// Shared element transition, driven by scroll: at progress p the big title is moved p of the way from where
    /// the list has carried it to the bar's title, and scaled p of the way to its size. At p = 1 it sits exactly on
    /// the bar's text (and stays pinned there while invisible). Transform and opacity only; the geometry is read
    /// in `visualEffect`, so the per-frame work stays out of the view body.
    private var bigTitle: some View {
        Text("Watch")
            .font(.largeTitle.bold())
            .visualEffect { [p = reduceMotion ? 0 : titleProgress, target = barTitle] content, proxy in
                let frame = proxy.frame(in: .global)
                let ready = target != .zero && frame.width > 0
                let scale = ready ? 1 + (target.width / frame.width - 1) * p : 1
                let dx = ready ? (target.midX - frame.midX) * p : 0
                let dy = ready ? (target.midY - frame.midY) * p : 0
                return content.scaleEffect(scale).offset(x: dx, y: dy)
            }
            // Gone by 90% of the flight, so it barely overlaps the capsule forming over the last 20% (no ghosting).
            .opacity(reduceMotion ? 1 - landed : 1 - min(max((titleProgress - 0.75) / 0.15, 0), 1))
            .animation(reduceMotion ? .easeOut(duration: 0.2) : nil, value: landed)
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
    let zoom: Namespace.ID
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
                            NavigationLink(value: item) { PosterCard(item: item).matchedTransitionSource(id: item.id, in: zoom) }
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
    var cornerRadius: CGFloat = 12

    /// Takes exactly the size it's offered and fills it. The image sits in an overlay so its aspect-fill size
    /// never reaches layout: a backdrop much wider than tall used to widen the whole detail page off-screen.
    var body: some View {
        Color.clear
            .overlay {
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
            }
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
    }
}

private struct SearchResults: View {
    let results: [MetaItem]?
    let query: String
    let zoom: Namespace.ID

    var body: some View {
        if let results {
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 16) {
                        ForEach(results) { item in
                            NavigationLink(value: item) { PosterCard(item: item, width: 104).matchedTransitionSource(id: item.id, in: zoom) }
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
