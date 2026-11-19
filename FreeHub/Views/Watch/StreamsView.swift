import AVKit
import SwiftUI

struct StreamsView: View {
    let route: StreamsRoute
    @Environment(AddonStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var streams: [StreamItem]?
    @State private var playing: StreamItem?
    @State private var playbackError: String?
    @State private var failedURL: URL?

    /// Streams grouped by add-on, keeping the add-on order.
    private var groups: [(String, [StreamItem])] {
        guard let streams else { return [] }
        var order: [String] = []
        var byAddon: [String: [StreamItem]] = [:]
        for s in streams {
            if byAddon[s.addonName] == nil { order.append(s.addonName) }
            byAddon[s.addonName, default: []].append(s)
        }
        return order.map { ($0, byAddon[$0]!) }
    }

    var body: some View {
        List {
            ForEach(groups, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1) { stream in StreamRow(stream: stream, action: open) }
                }
            }
        }
        .overlay {
            if streams == nil {
                ProgressView("Asking your add-ons…")
            } else if streams?.isEmpty == true {
                ContentUnavailableView("No Streams",
                                       systemImage: "play.slash",
                                       description: Text("None of your add-ons has a stream for this title. Install an add-on that provides streams."))
            }
        }
        .navigationTitle(route.title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .fullScreenCover(item: $playing) { stream in
            PlayerView(stream: stream) { error in
                failedURL = stream.playableURL
                playing = nil
                playbackError = error
            }
            .ignoresSafeArea()
        }
        .alert("Can't Play This Stream", isPresented: Binding(get: { playbackError != nil }, set: { if !$0 { playbackError = nil } })) {
            if let url = failedURL {
                Button("Open in Browser") { openURL(url) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(playbackError ?? "")
        }
    }

    private func load() async {
        streams = await store.client.streams(store.addons, type: route.type, id: route.id)
    }

    private func open(_ stream: StreamItem) {
        if stream.playableURL != nil {
            playing = stream
        } else if let link = stream.externalLink {
            openURL(link)
        }
    }
}

private struct StreamRow: View {
    let stream: StreamItem
    let action: (StreamItem) -> Void

    private var isTorrentOnly: Bool { stream.playableURL == nil && stream.externalLink == nil }

    var body: some View {
        Button { action(stream) } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: stream.playableURL != nil ? "play.circle.fill"
                                  : isTorrentOnly ? "nosign" : "arrow.up.forward.app.fill")
                    .font(.title2)
                    .foregroundStyle(stream.playableURL != nil ? Color.accentColor : .secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(stream.name ?? stream.addonName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    if let description = stream.description {
                        Text(description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(5)
                    }
                    if isTorrentOnly {
                        Text("Torrent streams can't be played in FreeHub.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else if stream.playableURL == nil {
                        Text("Opens outside FreeHub")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .disabled(isTorrentOnly)
    }
}

/// AVKit's player, which brings native controls, AirPlay and Picture in Picture.
/// It goes full screen when playback starts, and closing full screen closes the player.
struct PlayerView: UIViewControllerRepresentable {
    let stream: StreamItem
    let onClose: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onClose: onClose) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.delegate = context.coordinator
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.entersFullScreenWhenPlaybackBegins = true
        vc.exitsFullScreenWhenPlaybackEnds = true

        guard let url = stream.playableURL else { return vc }
        // Some add-ons need request headers (behaviorHints.proxyHeaders) for playback.
        let options: [String: Any]? = stream.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        let item = AVPlayerItem(asset: AVURLAsset(url: url, options: options))
        context.coordinator.watch(item)
        vc.player = AVPlayer(playerItem: item)
        vc.player?.play()
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: Coordinator) {
        vc.player?.pause()
    }

    final class Coordinator: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
        let onClose: (String?) -> Void
        private var statusObservation: NSKeyValueObservation?

        init(onClose: @escaping (String?) -> Void) { self.onClose = onClose }

        /// AVPlayer can't play MKV and some codecs; report it instead of showing a black screen.
        func watch(_ item: AVPlayerItem) {
            // KVO can fire on any thread, so this closure must not inherit main-actor isolation.
            statusObservation = item.observe(\.status) { @Sendable [weak self] item, _ in
                guard item.status == .failed else { return }
                let message = item.error?.localizedDescription ?? "The stream format isn't supported."
                Task { @MainActor in self?.onClose(message) }
            }
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            coordinator.animate(alongsideTransition: nil) { [weak self] context in
                guard !context.isCancelled else { return }
                self?.onClose(nil)
            }
        }
    }
}
