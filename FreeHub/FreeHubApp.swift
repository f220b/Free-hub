import AVFoundation
import SwiftData
import SwiftUI

@main
struct FreeHubApp: App {
    let container: ModelContainer
    @State private var addons = AddonStore()
    @AppStorage("appearance") private var appearance = Appearance.system

    init() {
        do {
            container = try ModelContainer(for: Site.self, SiteCategory.self)
        } catch {
            fatalError("Could not open the FreeHub database: \(error)")
        }
        TorrentEngine.clearCache()   // leftovers from a crash or a killed app; the player deletes its own on close
        // Movie playback: plays with the silent switch on, and enables Picture in Picture.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(addons)
                .task { await addons.installDefaults() }
                .preferredColorScheme(appearance.colorScheme)
        }
        .modelContainer(container)
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AppTab: Hashable {
    case discover, categories, watch, saved, search
}

struct RootView: View {
    @State private var tab = AppTab.discover

    var body: some View {
        TabView(selection: $tab) {
            Tab("Discover", systemImage: "sparkles", value: AppTab.discover) {
                DiscoverView(tab: $tab)
            }
            Tab("Categories", systemImage: "square.grid.2x2", value: AppTab.categories) {
                CategoriesView()
            }
            Tab("Watch", systemImage: "play.tv", value: AppTab.watch) {
                WatchView()
            }
            Tab("Saved", systemImage: "bookmark", value: AppTab.saved) {
                SavedView()
            }
            Tab(value: AppTab.search, role: .search) {
                SearchView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
