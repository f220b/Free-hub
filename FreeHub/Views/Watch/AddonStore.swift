import Foundation
import Observation
import SwiftUI // remove(atOffsets:) / move(fromOffsets:toOffset:)

/// Installed add-ons, in query order, persisted to UserDefaults as JSON.
@Observable
final class AddonStore {
    private static let key = "installedAddons"

    private(set) var addons: [Addon]
    let client: AddonClient
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, client: AddonClient = AddonClient()) {
        self.defaults = defaults
        self.client = client
        addons = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Addon].self, from: $0) } ?? []
    }

    /// Fetches the manifest and installs it; re-installing an add-on refreshes it in place.
    @discardableResult
    func install(_ url: String) async throws -> Addon {
        let addon = try await client.fetchAddon(url)
        if let i = addons.firstIndex(where: { $0.transportURL == addon.transportURL || $0.manifest.id == addon.manifest.id }) {
            addons[i] = addon
        } else {
            addons.append(addon)
        }
        save()
        return addon
    }

    func remove(atOffsets offsets: IndexSet) {
        addons.remove(atOffsets: offsets)
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        addons.move(fromOffsets: source, toOffset: destination)
        save()
    }

    /// Installed once per device, first in the list (the ratings add-on's row then leads each stream list).
    /// Removing one is respected; a failed install (offline) retries next launch.
    static let defaultAddonURLs = ["https://imdbratings.kgenovz.com/manifest.json"]
    private static let defaultsDoneKey = "installedDefaultAddons"

    func installDefaults() async {
        var done = Set(defaults.stringArray(forKey: Self.defaultsDoneKey) ?? [])
        for url in Self.defaultAddonURLs where !done.contains(url) {
            guard let addon = try? await install(url) else { continue }
            if let i = addons.firstIndex(where: { $0.manifest.id == addon.manifest.id }), i > 0 {
                move(fromOffsets: [i], toOffset: 0)
            }
            done.insert(url)
            defaults.set(Array(done), forKey: Self.defaultsDoneKey)
        }
    }

    var hasCinemeta: Bool {
        addons.contains { $0.transportURL == AddonClient.cinemetaManifestURL }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(addons), forKey: Self.key)
    }
}
