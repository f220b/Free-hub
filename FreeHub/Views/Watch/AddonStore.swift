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

    var hasCinemeta: Bool {
        addons.contains { $0.transportURL == AddonClient.cinemetaManifestURL }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(addons), forKey: Self.key)
    }
}
