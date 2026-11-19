import SwiftData
import SwiftUI

/// Add (site == nil) or edit a site.
struct SiteEditor: View {
    var site: Site?
    var initialCategory: SiteCategory?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SiteCategory.name) private var categories: [SiteCategory]

    @State private var url = ""
    @State private var name = ""
    @State private var details = ""
    @State private var category: SiteCategory?
    @State private var subcategory = ""
    @State private var kind = SiteKind.free
    @State private var tags = ""
    @State private var suggestedName = ""
    @State private var showNewCategory = false
    @State private var newCategoryName = ""
    @FocusState private var urlFocused: Bool

    private var normalizedURL: String { URLTools.normalized(url) }

    /// Inline validation instead of an error after tapping Save.
    private var urlProblem: String? {
        guard !url.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        guard URLTools.isValid(normalizedURL) else { return "Enter a web address like example.com." }
        let key = URLTools.dedupeKey(normalizedURL)
        let matches = (try? context.fetch(FetchDescriptor<Site>(predicate: #Predicate { $0.dedupeKey == key }))) ?? []
        if matches.contains(where: { $0 !== site }) { return "This site is already in FreeHub." }
        return nil
    }

    private var canSave: Bool {
        !url.isEmpty && urlProblem == nil && !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Web Address", text: $url)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($urlFocused)
                        .onChange(of: url) {
                            // Keep suggesting a name until the user types their own.
                            let suggestion = URLTools.suggestedName(normalizedURL)
                            if name.isEmpty || name == suggestedName { name = suggestion }
                            suggestedName = suggestion
                        }
                    TextField("Name", text: $name)
                } footer: {
                    if let urlProblem {
                        Text(urlProblem).foregroundStyle(.red)
                    }
                }

                Section("Description") {
                    TextField("What is this site for?", text: $details, axis: .vertical)
                        .lineLimit(2...6)
                }

                Section {
                    Picker("Category", selection: $category) {
                        Text("None").tag(SiteCategory?.none)
                        ForEach(categories) { c in
                            Label(c.name, systemImage: c.symbol).tag(Optional(c))
                        }
                    }
                    Button("New Category…", systemImage: "folder.badge.plus") { showNewCategory = true }
                    TextField("Subcategory", text: $subcategory)
                }

                Section("Type") {
                    Picker("Type", selection: $kind) {
                        ForEach(SiteKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    TextField("Tags", text: $tags)
                        .textInputAutocapitalization(.never)
                } footer: {
                    Text("Separate tags with commas.")
                }
            }
            .navigationTitle(site == nil ? "New Site" : "Edit Site")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") { save() }
                        .disabled(!canSave)
                }
            }
            .alert("New Category", isPresented: $showNewCategory) {
                TextField("Name", text: $newCategoryName)
                Button("Cancel", role: .cancel) { newCategoryName = "" }
                Button("Create") { createCategory() }
            }
            .onAppear(perform: load)
        }
        .interactiveDismissDisabled(site == nil ? !url.isEmpty : false)
    }

    private func load() {
        guard let site else {
            category = initialCategory
            urlFocused = true
            return
        }
        url = site.url
        name = site.name
        suggestedName = site.name
        details = site.details ?? ""
        category = site.category
        subcategory = site.subcategory ?? ""
        kind = site.kind
        tags = site.tags.joined(separator: ", ")
    }

    private func createCategory() {
        let trimmed = newCategoryName.trimmingCharacters(in: .whitespaces)
        newCategoryName = ""
        guard !trimmed.isEmpty else { return }
        if let existing = categories.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            category = existing
        } else {
            let new = SiteCategory(name: trimmed)
            context.insert(new)
            category = new
        }
    }

    private func save() {
        let tagList = tags.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "") }
            .filter { !$0.isEmpty }
        let trimmedDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSub = subcategory.trimmingCharacters(in: .whitespaces)

        let target = site ?? Site(name: name, url: normalizedURL)
        if site == nil { context.insert(target) }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.setURL(normalizedURL)
        target.details = trimmedDetails.isEmpty ? nil : trimmedDetails
        target.category = category
        target.subcategory = trimmedSub.isEmpty ? nil : trimmedSub
        target.kind = kind
        target.tags = tagList
        target.lastUpdated = .now
        try? context.save()
        dismiss()
    }
}
