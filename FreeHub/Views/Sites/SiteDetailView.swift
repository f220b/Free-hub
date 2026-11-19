import SwiftData
import SwiftUI

struct SiteDetailView: View {
    @Bindable var site: Site
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var browsing = false
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var copies = 0

    private var url: URL? { URL(string: site.url) }

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    FaviconView(site: site, size: 72)
                    VStack(spacing: 4) {
                        Text(site.name)
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.center)
                        Text(site.host)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Badge(text: site.kind.rawValue, tint: .green)
                        Badge(text: site.isCustom ? "Added by You" : "FMHY", tint: site.isCustom ? .blue : .teal)
                    }
                    Button {
                        site.recordVisit()
                        browsing = true
                    } label: {
                        Label("Open Site", systemImage: "safari")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(url == nil)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)

            if let details = site.details, !details.isEmpty {
                Section("About") {
                    Text(details)
                }
            }

            Section("Details") {
                LabeledContent("Category") {
                    if let category = site.category {
                        NavigationLink(value: category) {
                            Label(category.name, systemImage: category.symbol)
                        }
                    } else {
                        Text("None")
                    }
                }
                if let sub = site.subcategory, !sub.isEmpty {
                    LabeledContent("Subcategory", value: sub)
                }
                LabeledContent("Added", value: site.dateAdded.formatted(date: .abbreviated, time: .omitted))
                LabeledContent("Updated", value: site.lastUpdated.formatted(date: .abbreviated, time: .omitted))
                LabeledContent("Visits", value: site.visitCount.formatted())
            }

            if !site.tags.isEmpty {
                Section("Tags") {
                    Text(site.tags.map { "#\($0)" }.joined(separator: "  "))
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("Delete Site", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(site.isBookmarked ? "Remove Bookmark" : "Bookmark",
                       systemImage: site.isBookmarked ? "bookmark.fill" : "bookmark") {
                    site.isBookmarked.toggle()
                }
                .symbolEffect(.bounce, value: site.isBookmarked)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    if let url {
                        ShareLink(item: url)
                        Button("Copy Link", systemImage: "doc.on.doc") {
                            UIPasteboard.general.url = url
                            copies += 1
                        }
                    }
                    Button("Edit", systemImage: "pencil") { showEdit = true }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: site.isBookmarked)
        .sensoryFeedback(.success, trigger: copies)
        .fullScreenCover(isPresented: $browsing) {
            if let url { SafariView(url: url).ignoresSafeArea() }
        }
        .sheet(isPresented: $showEdit) { SiteEditor(site: site) }
        .confirmationDialog("Delete \(site.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Site", role: .destructive) {
                dismiss()
                context.delete(site)
            }
        } message: {
            Text("This site will be removed from FreeHub.")
        }
    }
}

struct Badge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(tint)
            .background(tint.opacity(0.15), in: .capsule)
    }
}
