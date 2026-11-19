import SafariServices
import SwiftData
import SwiftUI

// MARK: - Category styling

/// Maps the catalog's icon keys (shared with the Android app) to SF Symbols and tints.
nonisolated enum CategoryStyle {
    static func symbol(_ icon: String) -> String {
        switch icon {
        case "ai": "sparkles"
        case "streaming": "play.tv.fill"
        case "music": "music.note"
        case "gaming": "gamecontroller.fill"
        case "reading": "book.fill"
        case "downloading": "arrow.down.circle.fill"
        case "torrenting": "arrow.up.arrow.down"
        case "educational": "graduationcap.fill"
        case "android": "iphone"
        case "linux": "desktopcomputer"
        case "privacy": "lock.shield.fill"
        case "development": "chevron.left.forwardslash.chevron.right"
        case "design": "paintpalette.fill"
        case "productivity": "checklist"
        case "miscellaneous": "square.grid.2x2.fill"
        default: "folder.fill"
        }
    }

    static func tint(_ icon: String) -> Color {
        switch icon {
        case "ai": .purple
        case "streaming": .red
        case "music": .pink
        case "gaming": .green
        case "reading": .orange
        case "downloading": .blue
        case "torrenting": .teal
        case "educational": .indigo
        case "android": .mint
        case "linux": .gray
        case "privacy": .cyan
        case "development": .brown
        case "design": .yellow
        case "productivity": .blue
        default: .secondary
        }
    }
}

extension SiteCategory {
    var symbol: String { CategoryStyle.symbol(icon) }
    var tint: Color { CategoryStyle.tint(icon) }
}

/// Settings-app style glyph: white symbol on a tinted continuous rounded square.
struct CategoryIcon: View {
    let category: SiteCategory?
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: category?.symbol ?? "tray.fill")
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(category?.tint ?? .gray, in: .rect(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Site visuals

/// The site's own favicon, with a monogram fallback while loading or when missing.
struct FaviconView: View {
    let site: Site
    var size: CGFloat = 32

    var body: some View {
        AsyncImage(url: URLTools.faviconURL(for: site.url, stored: site.faviconURL)) { phase in
            if case .success(let image) = phase {
                image.resizable().scaledToFit().padding(size * 0.14)
            } else {
                Text(site.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.45, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(site.category?.tint ?? .accentColor)
            }
        }
        .frame(width: size, height: size)
        .background(.background.secondary)
        .clipShape(.rect(cornerRadius: size * 0.25, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }
}

struct SiteRow: View {
    let site: Site

    var body: some View {
        HStack(spacing: 12) {
            FaviconView(site: site, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(site.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if site.isBookmarked {
                        Image(systemName: "bookmark.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Bookmarked")
                    }
                }
                Text(site.details ?? site.host)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}

extension View {
    /// Swipe and long-press actions shared by every list of sites.
    func siteActions(_ site: Site) -> some View {
        modifier(SiteActions(site: site))
    }
}

private struct SiteActions: ViewModifier {
    let site: Site
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading) {
                Button {
                    site.isBookmarked.toggle()
                } label: {
                    Label(site.isBookmarked ? "Remove Bookmark" : "Bookmark",
                          systemImage: site.isBookmarked ? "bookmark.slash" : "bookmark")
                }
                .tint(.orange)
            }
            .swipeActions(edge: .trailing) {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    context.delete(site)
                }
            }
            .contextMenu {
                Button(site.isBookmarked ? "Remove Bookmark" : "Bookmark",
                       systemImage: site.isBookmarked ? "bookmark.slash" : "bookmark") {
                    site.isBookmarked.toggle()
                }
                if let url = URL(string: site.url) {
                    Button("Copy Link", systemImage: "doc.on.doc") { UIPasteboard.general.url = url }
                    ShareLink(item: url)
                }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { context.delete(site) }
            }
    }
}

// MARK: - Shared pieces

/// Scales down on touch-down with a critically damped spring, so taps feel immediate.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.3, bounce: 0), value: configuration.isPressed)
    }
}

/// In-app Safari for opening sites (keeps the user in FreeHub, shares Safari's cookies and Reader).
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

/// Section header with an optional trailing "See All" action.
struct SectionTitle: View {
    let title: String
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
            Spacer()
            if let action {
                Button("See All", action: action)
                    .font(.subheadline)
            }
        }
        .textCase(nil)
    }
}
