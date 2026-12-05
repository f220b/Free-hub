import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage(TorrentSettings.enabledKey) private var torrentStreaming = false
    @AppStorage(TorrentSettings.wifiOnlyKey) private var torrentWiFiOnly = false
    @Query private var sites: [Site]
    @Query private var categories: [SiteCategory]

    @State private var exportDocument: JSONDocument?
    @State private var showImporter = false
    @State private var pendingImport: ImportCandidate?
    @State private var message: Message?
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section("Library") {
                    LabeledContent("Sites", value: sites.count.formatted())
                    LabeledContent("Categories", value: categories.count.formatted())
                    LabeledContent("Bookmarks", value: sites.filter(\.isBookmarked).count.formatted())
                    LabeledContent("Visits", value: sites.reduce(0) { $0 + $1.visitCount }.formatted())
                }

                Section {
                    Toggle("Play Torrent Streams", systemImage: "point.3.connected.trianglepath.dotted", isOn: $torrentStreaming)
                    Toggle("Wi-Fi Only", systemImage: "wifi", isOn: $torrentWiFiOnly)
                        .disabled(!torrentStreaming)
                } header: {
                    Text("Torrent Streaming")
                } footer: {
                    Text("Downloads the video from other people while you watch, and uploads pieces to them. Your IP address is visible to everyone sharing the same file. It uses mobile data unless Wi-Fi Only is on. The download is deleted when you close the player.")
                }

                Section {
                    Button("Export Backup", systemImage: "square.and.arrow.up", action: export)
                    Button("Import Backup", systemImage: "square.and.arrow.down") { showImporter = true }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Backups are FreeHub JSON (schema v1), compatible with the Android app.")
                }

                Section {
                    Button("Clear Visit History", systemImage: "clock.arrow.circlepath", role: .destructive) {
                        confirmClear = true
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Link(destination: URL(string: "https://fmhy.net")!) {
                        Label("Catalog Source: FMHY", systemImage: "arrow.up.right.square")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .fileExporter(isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                          document: exportDocument, contentType: .json,
                          defaultFilename: "FreeHub Backup \(Date.now.formatted(.iso8601.year().month().day()))") { result in
                if case .failure(let error) = result { message = Message(title: "Export Failed", text: error.localizedDescription) }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], onCompletion: load)
            .sheet(item: $pendingImport) { ImportPreviewView(candidate: $0) { result in
                message = Message(title: "Import Complete", text: result.summary)
            } }
            .confirmationDialog("Clear visit history?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear History", role: .destructive) {
                    try? Library.clearHistory(context)
                }
            }
            .alert(message?.title ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } }),
                   presenting: message) { _ in
                Button("OK") {}
            } message: {
                Text($0.text)
            }
        }
        // An open sheet ignores the root's change until it closes, and never resets on nil, so "System" is
        // passed as the system's actual scheme (the screen's style isn't affected by the app's override).
        .preferredColorScheme(appearance.colorScheme ?? systemScheme)
    }

    private var systemScheme: ColorScheme {
        UIApplication.shared.screen?.traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }

    private func export() {
        do {
            exportDocument = JSONDocument(data: try Library.export(context).encoded())
        } catch {
            message = Message(title: "Export Failed", text: error.localizedDescription)
        }
    }

    private func load(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let file = try CatalogFile.decode(try Data(contentsOf: url))
            pendingImport = ImportCandidate(file: file, preview: file.preview(existingKeys: Library.existingKeys(context)))
        } catch {
            message = Message(title: "Can't Import File", text: error.localizedDescription)
        }
    }
}

private struct Message: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}

struct ImportCandidate: Identifiable {
    let id = UUID()
    let file: CatalogFile
    let preview: (new: Int, duplicates: Int)
}

private struct ImportPreviewView: View {
    let candidate: ImportCandidate
    let onDone: (ImportResult) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var updateExisting = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("In This File") {
                    LabeledContent("Sites", value: candidate.file.websites.count.formatted())
                    LabeledContent("Categories", value: candidate.file.categories.count.formatted())
                    LabeledContent("New to Your Library", value: candidate.preview.new.formatted())
                    LabeledContent("Already in Your Library", value: candidate.preview.duplicates.formatted())
                }
                if candidate.preview.duplicates > 0 {
                    Section {
                        Picker("Existing Sites", selection: $updateExisting) {
                            Text("Keep Mine").tag(false)
                            Text("Update from File").tag(true)
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } header: {
                        Text("Sites Already in Your Library")
                    } footer: {
                        Text("Updating changes names, descriptions and categories. Sites you added yourself, bookmarks and visit history are never changed.")
                    }
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Import Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import", systemImage: "checkmark") {
                        do {
                            let result = try Library.importFile(candidate.file, into: context, updateExisting: updateExisting)
                            dismiss()
                            onDone(result)
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Wraps encoded JSON for `fileExporter`. `nonisolated` because SwiftUI reads and
/// writes documents off the main actor.
nonisolated struct JSONDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
