import SwiftUI

struct MetaDetailView: View {
    let preview: MetaItem
    @Environment(AddonStore.self) private var store
    @State private var meta: MetaItem?
    @State private var loading = true
    @State private var season: Int?

    /// Falls back to the catalog preview when no add-on serves full details.
    private var shown: MetaItem { meta ?? preview }
    private var videos: [Video] { shown.sortedVideos }
    private var seasons: [Int] {
        var seen = Set<Int>()
        return videos.compactMap(\.season).filter { seen.insert($0).inserted }
    }
    private var episodes: [Video] { videos.filter { $0.season == season } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero

                VStack(alignment: .leading, spacing: 20) {
                    if videos.isEmpty {
                        NavigationLink(value: StreamsRoute(type: shown.type, id: shown.id, title: shown.name)) {
                            Label("Find Streams", systemImage: "play.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }

                    if let description = shown.description {
                        Text(description)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    } else if loading {
                        ProgressView().frame(maxWidth: .infinity)
                    }

                    if !seasons.isEmpty {
                        episodeList
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(shown.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            meta = await store.client.meta(store.addons, type: preview.type, id: preview.id)
            loading = false
            season = seasons.first
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            PosterImage(url: shown.background ?? shown.poster)
                .clipShape(.rect)
                .frame(height: 300)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay {
                    LinearGradient(colors: [.clear, Color(.systemBackground)], startPoint: .center, endPoint: .bottom)
                }
                .accessibilityHidden(true)

            HStack(alignment: .bottom, spacing: 16) {
                PosterImage(url: shown.poster)
                    .frame(width: 96, height: 144)
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                VStack(alignment: .leading, spacing: 4) {
                    Text(shown.name)
                        .font(.title2.weight(.bold))
                        .lineLimit(3)
                    if let info = shown.releaseInfo {
                        Text(info).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 20)
            .offset(y: 40)
        }
        .padding(.bottom, 40)
    }

    private var episodeList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Season", selection: $season) {
                ForEach(seasons, id: \.self) { s in
                    Text(s == 0 ? "Specials" : "Season \(s)").tag(Optional(s))
                }
            }
            .pickerStyle(.menu)
            .fixedSize()

            VStack(spacing: 0) {
                ForEach(episodes) { video in
                    NavigationLink(value: StreamsRoute(type: shown.type, id: video.id,
                                                       title: "\(shown.name) · S\(video.season ?? 0)E\(video.episode ?? 0)")) {
                        HStack(spacing: 14) {
                            Text("\(video.episode ?? 0)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 28)
                            Text(video.title.isEmpty ? "Episode \(video.episode ?? 0)" : video.title)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 12)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
        }
    }
}
