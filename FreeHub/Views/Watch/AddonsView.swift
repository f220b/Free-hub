import SwiftUI

struct AddonsView: View {
    @Environment(AddonStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showAdd = false
    @State private var urlText = ""
    @State private var installing = false
    @State private var error: String?
    @State private var installed = 0

    var body: some View {
        NavigationStack {
            List {
                if !store.addons.isEmpty {
                    Section {
                        ForEach(store.addons) { AddonRow(addon: $0) }
                            .onDelete { store.remove(atOffsets: $0) }
                            .onMove { store.move(fromOffsets: $0, toOffset: $1) }
                    } footer: {
                        Text("Add-ons are asked for details in this order. Drag to reorder.")
                    }
                }

                if !store.hasCinemeta {
                    Section {
                        Button {
                            install(AddonClient.cinemetaManifestURL)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Install Cinemeta")
                                    Text("Official movie and series catalogs and details. No streams.")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "film.stack")
                            }
                        }
                    } header: {
                        Text("Suggested")
                    }
                }

                Section {
                    Button("Add by URL…", systemImage: "link.badge.plus") { showAdd = true }
                } footer: {
                    Text("Add-ons are run by third parties and can see what you browse in Watch. Only install add-ons you trust, for content you have the right to watch.")
                }
            }
            .disabled(installing)
            .overlay {
                if installing { ProgressView("Installing…").padding().background(.regularMaterial, in: .rect(cornerRadius: 16)) }
            }
            .navigationTitle("Add-ons")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.addons.isEmpty { EditButton() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .alert("Add Add-on", isPresented: $showAdd) {
                TextField("https://…/manifest.json", text: $urlText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Cancel", role: .cancel) { urlText = "" }
                Button("Install") {
                    install(urlText)
                    urlText = ""
                }
            } message: {
                Text("Paste a manifest URL or a stremio:// link.")
            }
            .alert("Couldn't Install Add-on", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: {
                Text(error ?? "")
            }
            .sensoryFeedback(.success, trigger: installed)
        }
    }

    private func install(_ url: String) {
        guard !url.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        installing = true
        Task {
            defer { installing = false }
            do {
                try await store.install(url)
                installed += 1
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct AddonRow: View {
    let addon: Addon

    private var capabilities: [String] {
        let names = Set(addon.manifest.resources.map(\.name))
        return [("catalog", "Catalogs"), ("meta", "Details"), ("stream", "Streams"), ("subtitles", "Subtitles")]
            .filter { names.contains($0.0) || ($0.0 == "catalog" && !addon.manifest.catalogs.isEmpty) }
            .map(\.1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(addon.manifest.name).font(.headline)
                if let v = addon.manifest.version {
                    Text("v\(v)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(addon.manifest.description ?? addon.baseURL)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack(spacing: 6) {
                ForEach(capabilities, id: \.self) { Badge(text: $0, tint: .accentColor) }
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 2)
    }
}
