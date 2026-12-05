import SwiftUI

struct MetaDetailView: View {
    let preview: MetaItem
    @Environment(AddonStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var meta: MetaItem?
    @State private var loading = true
    @State private var season: Int?
    @State private var tab = DetailTab.info
    @State private var viewport: CGFloat = 0   // visible scroll height between the bars
    @State private var scrollY: CGFloat = 0    // 0 = sheet collapsed
    @State private var gestureBeganUndocked = false   // a drag that starts below docked can only end at 0 or docked
    @State private var position = ScrollPosition()
    // Title flight endpoints, measured in the scroll content's coordinate space.
    @State private var heroTitleFrame = CGRect.zero
    @State private var heroDetailsFrame = CGRect.zero
    @State private var dockFrame = CGRect.zero
    @State private var heroButtonsFrame = CGRect.zero
    @State private var dockButtonsFrame = CGRect.zero
    @State private var cardHeight: CGFloat = 0

    private enum DetailTab: Hashable { case episodes, info }
    /// How much of the details sheet shows at the bottom of the screen while collapsed.
    private let peek: CGFloat = 36
    private let contentSpace = "detailContent"

    /// Falls back to the catalog preview when no add-on serves full details.
    private var shown: MetaItem { meta ?? preview }
    private var videos: [Video] { shown.sortedVideos }
    private var seasons: [Int] {
        var seen = Set<Int>()
        return videos.compactMap(\.season).filter { seen.insert($0).inserted }
    }
    private var episodes: [Video] { videos.filter { $0.season == season } }

    /// Scroll distance from collapsed to fully up.
    private var travel: CGFloat { max(viewport - peek, 0) }
    /// 0 = collapsed, 1 = covering the poster. Read straight off the scroll offset, so it moves with the finger.
    private var sheetProgress: CGFloat { travel > 0 ? min(max(scrollY / travel, 0), 1) : 0 }
    /// Scrolling past fully up. The header stays pinned and the description card collapses from its bottom edge.
    private var extra: CGFloat { max(scrollY - travel, 0) }

    private var details: String {
        [shown.releaseInfo, shown.imdbRating.flatMap { $0.isEmpty ? nil : "★ \($0)" }, shown.type.capitalized].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private var shareText: String {
        shown.id.hasPrefix("tt") ? "\(shown.name) https://www.imdb.com/title/\(shown.id)/" : shown.name
    }
    /// Series play their first episode; movies (or a series whose episodes haven't loaded) open the title's streams.
    private var playRoute: StreamsRoute {
        videos.first.map(route(for:)) ?? StreamsRoute(type: shown.type, id: shown.id, title: shown.name)
    }

    var body: some View {
        // One ScrollView carries both layers: the first `travel` points of scrolling raise the sheet, the rest scroll
        // its content. The system owns tracking, catching mid-flight and momentum; SheetSnap only picks the rest point.
        ScrollView {
            VStack(spacing: 0) {
                heroInfo.frame(height: travel, alignment: .bottom)
                sheet
            }
            .overlay(alignment: .topLeading) { travelingTitle }
            .coordinateSpace(.named(contentSpace))
        }
        .scrollPosition($position)
        .scrollTargetBehavior(SheetSnap(travel: travel, clampToDock: gestureBeganUndocked))
        .scrollIndicators(.hidden)
        // containerSize is already the area between the bars; subtracting the insets again left short pages unable to dock.
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { viewport = $1 }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { scrollY = $1 }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { gestureBeganUndocked = scrollY < travel - 0.5 }
        }
        .background { poster }
        // VoiceOver can't drag the sheet, so it starts expanded.
        .onChange(of: voiceOver && travel > 0, initial: true) { _, expand in
            if expand { position.scrollTo(y: travel) }
        }
        .navigationTitle(shown.name)
        .navigationBarTitleDisplayMode(.inline)
        // The title lives in the page (it flies into the sheet header), so the bar shows none; navigationTitle
        // stays for the back button's history menu.
        .toolbar(removing: .title)
        // Liquid Glass instead of the frosted scroll-edge band: content scrolls clear under the bar beside the
        // glass back and Share buttons.
        .scrollEdgeEffectHidden(true, for: .top)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareText)
            }
        }
        .task {
            let fetched = await store.client.meta(store.addons, type: preview.type, id: preview.id)
            // Description, season picker and episodes fade in together instead of popping in on one frame.
            withAnimation(.easeOut(duration: 0.2)) {
                meta = fetched
                loading = false
                season = seasons.first
                tab = seasons.isEmpty ? .info : .episodes
            }
        }
    }

    /// Cinemeta serves 300×450 posters by default; the full-screen layer needs the 780×1170 size.
    /// Other add-ons' URLs don't contain this path and pass through unchanged.
    private var largePosterURL: String? {
        shown.poster?
            .replacingOccurrences(of: "/poster/small/", with: "/poster/large/")
            .replacingOccurrences(of: "/poster/medium/", with: "/poster/large/")
    }

    /// The whole poster at screen width (~1.5× upscale at most) over a heavily blurred copy filling the screen,
    /// so nothing is stretched far enough to look soft. Landscape backgrounds just fill, as they'd crop badly at 2:3.
    private var posterArt: some View {
        ZStack(alignment: .top) {
            if let url = largePosterURL {
                PosterImage(url: url, cornerRadius: 0)
                    .blur(radius: 40, opaque: true)
                    .scaleEffect(1.2)
                PosterImage(url: url, cornerRadius: 0)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    // Soft bottom edge so the sharp poster melts into the blurred fill instead of ending on a line.
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
            } else {
                PosterImage(url: shown.background, cornerRadius: 0)
            }
        }
        .clipped()
    }

    /// Full-screen poster. Blur, scale and dimming are pure functions of sheet progress, never timed animations.
    private var poster: some View {
        let p = sheetProgress
        return posterArt
            .overlay {
                // Reduce Motion: cross-fade to a pre-blurred copy instead of ramping the radius.
                if reduceMotion {
                    posterArt.blur(radius: 20, opaque: true).opacity(p)
                }
            }
            .blur(radius: reduceMotion ? 0 : 20 * p, opaque: true)
            .scaleEffect(reduceMotion ? 1 : 1 + 0.06 * p)
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            }
            .overlay { Color.black.opacity(0.35 * p) }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    private var heroTitleText: some View {
        Text(shown.name)
            .font(.largeTitle.weight(.bold))
            .lineLimit(3)
    }

    private var heroDetailsText: some View {
        Text(details)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white.opacity(0.75))
    }

    /// Layer 1 slot: lays the title and details out where they rest over the poster's bottom gradient, only to
    /// measure them. `travelingTitle` draws them, except under Reduce Motion, where this copy cross-fades out.
    private var heroInfo: some View {
        VStack(alignment: .leading, spacing: 14) {
            heroTitleText
                .frame(maxWidth: .infinity, alignment: .leading)   // full width, so the flying copy wraps identically
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(contentSpace)) } action: { heroTitleFrame = $0 }
            if !details.isEmpty {
                heroDetailsText
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(contentSpace)) } action: { heroDetailsFrame = $0 }
            }
            buttonRow
                .allowsHitTesting(reduceMotion)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(contentSpace)) } action: { heroButtonsFrame = $0 }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(reduceMotion ? 1 - sheetProgress : 0)
        .accessibilityHidden(true)
    }

    /// Hero-to-docked size. Scaling the hero text (never swapping its font) keeps its line breaks mid-flight.
    private var dockScale: CGFloat {
        let ratio = UIFont.preferredFont(forTextStyle: .title2).pointSize / UIFont.preferredFont(forTextStyle: .largeTitle).pointSize
        return heroTitleFrame.width > 0 ? min(ratio, dockFrame.width / heroTitleFrame.width) : ratio
    }

    /// The one visible title block. It flies from the hero slot to the dock slot as a pure function of sheet
    /// progress; once docked it tracks the measured dock slots, so it stays pinned with the header.
    @ViewBuilder private var travelingTitle: some View {
        if !reduceMotion && heroTitleFrame != .zero && dockFrame != .zero && heroButtonsFrame != .zero && dockButtonsFrame != .zero {
            let p = sheetProgress
            let s = dockScale
            let title = lerp(heroTitleFrame.origin, dockFrame.origin, p)
            let detailsDock = CGPoint(x: dockFrame.minX, y: dockFrame.minY + heroTitleFrame.height * s + 4)
            let detailsAt = lerp(heroDetailsFrame.origin, detailsDock, p)
            let buttonsAt = lerp(heroButtonsFrame.origin, dockButtonsFrame.origin, p)
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    heroTitleText
                        .frame(width: heroTitleFrame.width, alignment: .leading)
                        .scaleEffect(1 + (s - 1) * p, anchor: .topLeading)
                        .offset(x: title.x, y: title.y)
                    if !details.isEmpty {
                        heroDetailsText
                            .fixedSize()
                            .offset(x: detailsAt.x, y: detailsAt.y)
                    }
                }
                .foregroundStyle(.white)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                // The one visible, tappable button row; both slots share a width, so it only moves.
                buttonRow
                    .frame(width: dockButtonsFrame.width)
                    .offset(x: buttonsAt.x, y: buttonsAt.y)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    private var playButton: some View {
        NavigationLink(value: playRoute) {
            Label("Play", systemImage: "play.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
    }

    private var buttonRow: some View {
        HStack(spacing: 12) {
            playButton.buttonStyle(.borderedProminent)
            downloadButton.buttonStyle(.bordered)
        }
        .controlSize(.large)
        .environment(\.colorScheme, .dark)
    }

    private var downloadButton: some View {
        Button("Download", systemImage: "arrow.down.circle") {}   // TODO: download backend
    }

    /// Layer 2: the details page that drags up over the poster.
    private var sheet: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
                .padding(.top, 8)   // fully up, the poster and docked title sit 8pt below the nav bar
                // Pinned past fully up. The dock frames are measured inside this offset, so the overlay follows.
                .offset(y: extra)

            // Rides along under the traveling buttons, so the gap below them never changes. An offset, not layout:
            // content height, `travel` and the measured frames stay put.
            VStack(alignment: .leading, spacing: 20) {
                // Top edge pinned under the buttons; the bottom edge keeps scrolling, so the card collapses from
                // the bottom without reflowing. The shape moves up by `extra`, carrying the rounded bottom corners.
                let cardShape = RoundedRectangle(cornerRadius: 20, style: .continuous).offset(y: -extra)
                overviewCard
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                    .clipShape(cardShape)
                    .contentShape(cardShape)
                    .offset(y: extra)

                // Scrolls naturally, but is cut off at the card's pinned top edge so it never runs under the header.
                // Wide and tall so the edge-to-edge episode row and shadows are only cut at that line.
                let belowShape = Rectangle().scale(x: 2, y: 3, anchor: .top).offset(y: extra - cardHeight - 20)
                VStack(alignment: .leading, spacing: 20) {
                    if !seasons.isEmpty {
                        Picker("Section", selection: $tab) {
                            Text("Episodes").tag(DetailTab.episodes)
                            Text("More Info").tag(DetailTab.info)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    if tab == .episodes && !seasons.isEmpty {
                        episodesSection
                    } else {
                        infoSection
                    }
                }
                .clipShape(belowShape)
                .contentShape(belowShape)
            }
            .offset(y: !reduceMotion && heroButtonsFrame != .zero && dockButtonsFrame != .zero
                    ? (heroButtonsFrame.minY - dockButtonsFrame.minY) * (1 - sheetProgress) : 0)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
        .frame(minHeight: viewport, alignment: .top)
        // No sheet fill: the blurred poster is the background, so the sheet is always dark-on-poster in both modes.
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        // The poster grows in with the flying title; under Reduce Motion it is simply shown.
        let p = reduceMotion ? 1 : sheetProgress
        let dockedTitleHeight = heroTitleFrame.height * dockScale + 4 + (details.isEmpty ? 0 : heroDetailsFrame.height)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16 * p) {
                PosterImage(url: shown.poster ?? shown.background)
                    .frame(width: 96, height: 144)
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
                    .scaleEffect(p, anchor: .topLeading)
                    .opacity(p)
                    .frame(width: 96 * p, height: 144 * p, alignment: .topLeading)
                    .accessibilityHidden(true)
                // Clear slot the traveling title docks into. Under Reduce Motion a docked copy fades in here instead.
                VStack(alignment: .leading, spacing: 4) {
                    if reduceMotion {
                        Text(shown.name)
                            .font(.title2.weight(.bold))
                            .lineLimit(3)
                        if !details.isEmpty {
                            Text(details).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: reduceMotion ? nil : dockedTitleHeight, alignment: .topLeading)
                .opacity(sheetProgress)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(contentSpace)) } action: { dockFrame = $0 }
            }
            // Dock slot for the traveling button row. Under Reduce Motion this copy fades in instead.
            buttonRow
                .opacity(reduceMotion ? sheetProgress : 0)
                .allowsHitTesting(reduceMotion)
                .accessibilityHidden(!reduceMotion)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(contentSpace)) } action: { dockButtonsFrame = $0 }
        }
    }

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let description = shown.description {
                Text(description)
                    .font(.body)
                    .foregroundStyle(.secondary)
            } else if loading {
                ProgressView().frame(maxWidth: .infinity)
            }
            HStack {
                Button {} label: { actionLabel("My List", "plus") }            // TODO: My List backend
                Button {} label: { actionLabel("Rate", "hand.thumbsup") }      // TODO: rating backend
                ShareLink(item: shareText) { actionLabel("Share", "square.and.arrow.up") }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func actionLabel(_ title: String, _ icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3)
            Text(title).font(.caption)
        }
        .frame(maxWidth: .infinity)
    }

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Season", selection: $season) {
                ForEach(seasons, id: \.self) { s in
                    Text(s == 0 ? "Specials" : "Season \(s)").tag(Optional(s))
                }
            }
            .pickerStyle(.menu)
            .fixedSize()

            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(episodes) { video in
                        EpisodeCard(video: video, route: route(for: video))
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 20)
            .padding(.horizontal, -20)   // row runs edge to edge; cards still align with the page margin
            .animation(.easeOut(duration: 0.15), value: season)   // season switch cross-fades the episodes
        }
    }

    private var infoSection: some View {
        let rows = [
            shown.type == "movie" ? ("Director", (shown.director ?? []).joined(separator: ", "))
                                  : ("Status", shown.type == "series" ? shown.status ?? "" : ""),
            ("Released", shown.releaseInfo ?? ""),
            ("Country", shown.country ?? ""),
            ("Seasons", seasons.isEmpty ? "" : "\(seasons.filter { $0 != 0 }.count)"),
            ("Episodes", videos.isEmpty ? "" : "\(videos.count)"),
        ].filter { !$0.1.isEmpty }
        return VStack(spacing: 0) {
            ForEach(rows, id: \.0) { row in
                LabeledContent(row.0, value: row.1).padding(.vertical, 12)
                if row.0 != rows.last?.0 { Divider() }
            }
        }
        .padding(.horizontal, 16)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func route(for video: Video) -> StreamsRoute {
        StreamsRoute(type: shown.type, id: video.id,
                     title: "\(shown.name) · S\(video.season ?? 0)E\(video.episode ?? 0)")
    }
}

/// Lets momentum carry the sheet, but never leaves it parked between collapsed and expanded: the projected end
/// point snaps to the nearer one, and the scroll view decelerates there from the release velocity.
private struct SheetSnap: ScrollTargetBehavior {
    let travel: CGFloat
    let clampToDock: Bool   // the gesture began undocked, so momentum can't carry it on into the content

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let end = target.rect.minY
        guard end < travel || clampToDock else { return }   // landing inside the sheet's content: plain scrolling
        target.rect.origin.y = end < travel / 2 ? 0 : travel
    }
}

private struct EpisodeCard: View {
    let video: Video
    let route: StreamsRoute
    var progress: Double?   // stays nil until watch progress has a backend, which hides the bar

    private var number: Int { video.episode ?? 0 }

    var body: some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Episode \(number)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(video.title.isEmpty ? "Episode \(number)" : video.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let progress { ProgressView(value: progress) }
            }
            .padding(14)
            .padding(.trailing, 28)   // room for the download button
            .frame(width: 240, height: 112, alignment: .topLeading)
            .background(.ultraThinMaterial, in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Overlay, not nested in the link's label, so tapping it never also opens the episode.
        .overlay(alignment: .topTrailing) {
            Button("Download episode \(number)", systemImage: "arrow.down.circle") {}   // TODO: download backend
                .labelStyle(.iconOnly)
                .font(.title3)
                .padding(10)
        }
    }
}
