import SwiftData
import SwiftUI

struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SiteCategory.name) private var categories: [SiteCategory]
    @State private var showNew = false
    @State private var newName = ""
    @State private var renaming: SiteCategory?
    @State private var renameText = ""
    @State private var deleting: SiteCategory?

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(categories) { category in
                        NavigationLink(value: category) { CategoryTile(category: category) }
                            .buttonStyle(PressableStyle())
                            .contextMenu {
                                Button("Rename", systemImage: "pencil") {
                                    renameText = category.name
                                    renaming = category
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) { deleting = category }
                            }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(Color(.systemGroupedBackground))
            .overlay {
                if categories.isEmpty {
                    ContentUnavailableView("No Categories", systemImage: "square.grid.2x2",
                                           description: Text("Create a category to organize your sites."))
                }
            }
            .navigationTitle("Categories")
            .toolbar {
                Button("New Category", systemImage: "plus") { showNew = true }
            }
            .alert("New Category", isPresented: $showNew) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) { newName = "" }
                Button("Create") { create() }
            }
            .alert("Rename Category", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) {}
                Button("Rename") { rename() }
            }
            .confirmationDialog("Delete \(deleting?.name ?? "")?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete Category", role: .destructive) {
                    if let deleting { context.delete(deleting) }
                }
            } message: {
                Text("Its sites stay in FreeHub without a category.")
            }
            .siteDestinations()
        }
    }

    private func create() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        newName = ""
        guard !name.isEmpty,
              !categories.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        context.insert(SiteCategory(name: name))
    }

    private func rename() {
        let name = renameText.trimmingCharacters(in: .whitespaces)
        guard let renaming, !name.isEmpty,
              !categories.contains(where: { $0 !== renaming && $0.name.caseInsensitiveCompare(name) == .orderedSame })
        else { return }
        renaming.name = name
    }
}

/// Reminders-style tile: glyph and count on top, name below.
private struct CategoryTile: View {
    let category: SiteCategory

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                CategoryIcon(category: category, size: 36)
                Spacer()
                Text(category.sites.count, format: .number)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary)
            }
            Text(category.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct CategoryDetailView: View {
    let category: SiteCategory
    @State private var showAdd = false

    /// Sites grouped by subcategory, in the order FMHY lists them alphabetically.
    private var groups: [(String, [Site])] {
        Dictionary(grouping: category.sites) { $0.subcategory ?? "General" }
            .map { ($0.key, $0.value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    var body: some View {
        List {
            if let details = category.details {
                Section {
                    Label {
                        Text(details).foregroundStyle(.secondary)
                    } icon: {
                        CategoryIcon(category: category)
                    }
                }
            }
            ForEach(groups, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1) { site in
                        NavigationLink(value: site) { SiteRow(site: site) }
                            .siteActions(site)
                    }
                }
            }
        }
        .overlay {
            if category.sites.isEmpty {
                ContentUnavailableView {
                    Label("No Sites", systemImage: category.symbol)
                } actions: {
                    Button("Add a Site") { showAdd = true }
                }
            }
        }
        .navigationTitle(category.name)
        .toolbar {
            Button("Add Site", systemImage: "plus") { showAdd = true }
        }
        .sheet(isPresented: $showAdd) { SiteEditor(initialCategory: category) }
    }
}
