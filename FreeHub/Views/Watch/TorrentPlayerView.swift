import AVFoundation
import MediaPlayer
import SwiftUI
import VLCKit

/// Plays a torrent stream: `TorrentEngine` downloads, `LocalStreamServer` serves it on loopback, VLCKit plays it.
/// VLC handles what AVKit can't (MKV, HEVC, DTS/AC3, embedded subtitles); VLCKit has no controls, so they're drawn here.
struct TorrentPlayerView: View {
    let ref: TorrentRef
    /// Called once when the player should close: nil when the user closed it or the video ended, else the error.
    let onClose: (String?) -> Void

    @State private var playback = TorrentPlayback()
    @State private var controlsVisible = true
    @State private var scrub: Double?        // 0...1 while the user drags the scrubber
    @State private var interaction = 0       // bumped on every touch; restarts the auto-hide timer
    // Each skip tap adds a full turn (forward clockwise, back counter-clockwise); counting turns instead of
    // resetting to 0 means a quick second tap continues from wherever the icon is, with no snap.
    @State private var forwardSpins = 0
    @State private var showWaiting = true    // the spinner as shown: lags playback.isWaiting (see the task below)
    @State private var backSpins = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: DragKind?
    @State private var dismissOffset: CGFloat = 0
    @State private var size = CGSize(width: 1, height: 1)
    private var dragProgress: CGFloat { min(dismissOffset / max(size.height, 1), 1) }
    @State private var level: Level?
    @State private var volumeView = MPVolumeView()

    private enum DragKind { case dismiss, volume(start: Float), brightness(start: CGFloat), ignored }

    private var controlsShown: Bool {
        controlsVisible || scrub != nil || playback.pausedByUser || playback.phase == .connecting
    }

    var body: some View {
        ZStack {
            // Fades as the player is dragged down, revealing the stream list behind (presentation background is clear).
            Color.black.opacity(1 - dragProgress).ignoresSafeArea()

            ZStack {   // the player as one piece: follows the finger 1:1 and shrinks a little while dragged down
                VLCVideoView(playback: playback)
                    .ignoresSafeArea()

                // Taps go here, not to the video: VLC's video view takes touches itself, so taps on it never arrived.
                Color.clear
                    .contentShape(.rect)
                    .ignoresSafeArea()
                    .onTapGesture { setControls(!controlsVisible) }

                controls
                    .opacity(controlsShown && dismissOffset == 0 ? 1 : 0)
                    .allowsHitTesting(controlsShown)

                waiting.opacity(showWaiting ? 1 : 0)
            }
            .scaleEffect(1 - dragProgress * 0.2)
            .offset(y: dismissOffset)
            // Simultaneous, so a swipe that starts on a visible control still drags; global space, because the
            // player moves under the finger while dragging.
            .simultaneousGesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { dragChanged($0, in: size) }
                .onEnded { dragEnded($0) })

            if let level { LevelHUD(level: level) }

            SystemVolumeView(view: volumeView)   // must be in the window for its slider to work; also hides the system HUD
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .presentationBackground(.clear)
        .preferredColorScheme(.dark)
        .statusBarHidden(!controlsShown)
        .persistentSystemOverlays(controlsShown ? .automatic : .hidden)
        .task { await playback.run(ref) }
        // Spinner timing: "Connecting" shows at once; a mid-play stall only after 0.5 s, so short hiccups never
        // flash. Fades in 0.2 s, out 0.15 s (exit faster than enter), ease-out, opacity only.
        .task(id: playback.isWaiting) {
            if playback.isWaiting {
                if playback.phase != .connecting { try? await Task.sleep(for: .milliseconds(500)) }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) { showWaiting = true }
            } else {
                withAnimation(.easeOut(duration: 0.15)) { showWaiting = false }
            }
        }
        .task(id: [interaction, playback.phase == .playing ? 1 : 0]) {   // re-arm on touch and when frames start
            try? await Task.sleep(for: .seconds(3))
            // VLC reports isPlaying as soon as play() is called, so also require the playing phase.
            if !Task.isCancelled, playback.phase == .playing, playback.isPlaying, scrub == nil { setControls(false) }
        }
        .onChange(of: playback.phase) { _, phase in
            switch phase {
            case .failed(let message): onClose(message)
            case .ended: onClose(nil)
            default: break
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: Controls

    private var controls: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 180)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack {
                topBar
                Spacer()
                bottomBar
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            // Cross-fades with the spinner instead of being swapped out on the same frame.
            transport
                .opacity(showWaiting ? 0 : 1)
                .allowsHitTesting(!showWaiting)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { onClose(nil) } label: { Image(systemName: "xmark") }
                .accessibilityLabel("Close")
            Spacer()
            if let pip = playback.pictureInPicture {
                Button { pip.startPictureInPicture(); touched() } label: { Image(systemName: "pip.enter") }
                    .accessibilityLabel("Picture in Picture")
            }
            tracksMenu
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
    }

    private var tracksMenu: some View {
        Menu {
            if !playback.audioTracks.isEmpty {
                Picker("Audio", selection: Binding(
                    get: { playback.audioTracks.first(where: \.selected)?.id },
                    set: { if let id = $0 { playback.selectAudio(id) } })) {
                    ForEach(playback.audioTracks) { Text($0.name).tag(Optional($0.id)) }
                }
                .pickerStyle(.inline)
            }
            Picker("Subtitles", selection: Binding(
                get: { playback.textTracks.first(where: \.selected)?.id },
                set: { playback.selectSubtitles($0) })) {
                Text("Off").tag(Int?.none)
                ForEach(playback.textTracks) { Text($0.name).tag(Optional($0.id)) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "captions.bubble")
        }
        .accessibilityLabel("Audio and Subtitles")
        .simultaneousGesture(TapGesture().onEnded { touched() })
    }

    private var transport: some View {
        HStack(spacing: 48) {
            Button { playback.skip(seconds: -10); backSpins += 1; touched() } label: {
                SkipIcon(forward: false, turns: reduceMotion ? 0 : backSpins)
            }
            .accessibilityLabel("Back 10 seconds")
            Button { playback.togglePlay(); touched() } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(.largeTitle).weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
            Button { playback.skip(seconds: 10); forwardSpins += 1; touched() } label: {
                SkipIcon(forward: true, turns: reduceMotion ? 0 : forwardSpins)
            }
            .accessibilityLabel("Forward 10 seconds")
        }
        .buttonStyle(PressableSymbolStyle())
        .foregroundStyle(.white)
        .disabled(playback.lengthMs == 0)
    }

    private var bottomBar: some View {
        VStack(spacing: 4) {
            Slider(value: Binding(get: { scrub ?? playback.fraction }, set: { scrub = $0 }), in: 0...1) { editing in
                if !editing, let target = scrub {
                    playback.seek(fraction: target)
                    scrub = nil
                }
                touched()
            }
            .tint(.white)
            .disabled(playback.lengthMs == 0)
            .accessibilityLabel("Playback position")
            .accessibilityValue(Self.clock(shownTime))

            HStack {
                Text(Self.clock(shownTime))
                Spacer()
                if let status = playback.status, !playback.isWaiting {
                    Text(Self.peersLine(status))
                        .lineLimit(1)
                }
                Spacer()
                Text("-" + Self.clock(max(0, playback.lengthMs - shownTime)))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    /// Spinner and swarm status while connecting or waiting for pieces. Visible even when controls are hidden.
    private var waiting: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
            Text(waitingText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private var waitingText: String {
        guard let status = playback.status else { return "Connecting to peers…" }
        return "Buffering · \(Self.peersLine(status))"
    }

    private var shownTime: Int64 { scrub.map { Int64($0 * Double(playback.lengthMs)) } ?? playback.timeMs }

    private func touched() { interaction += 1 }

    // MARK: Swipes

    /// Portrait: swipe down anywhere in the middle half of the width to drag the player away. Landscape: up/down on the left third sets brightness,
    /// on the right third sets volume. A full-screen-height swipe covers the whole 0–1 range.
    private func dragChanged(_ v: DragGesture.Value, in size: CGSize) {
        if drag == nil {
            let x = v.startLocation.x / size.width
            let vertical = abs(v.translation.height) > abs(v.translation.width)
            drag = switch (size.height > size.width, vertical) {
            case (true, true) where (0.25...0.75).contains(x) && v.translation.height > 0: .dismiss
            case (false, true) where x < 1.0/3: .brightness(start: screen?.brightness ?? 0.5)
            case (false, true) where x > 2.0/3: .volume(start: AVAudioSession.sharedInstance().outputVolume)
            default: .ignored
            }
        }
        let delta = -v.translation.height / size.height
        switch drag {
        case .dismiss:
            dismissOffset = max(0, v.translation.height)
        case .brightness(let start):
            let value = min(max(start + delta, 0), 1)
            screen?.brightness = value
            level = Level(icon: "sun.max.fill", value: value)
        case .volume(let start):
            let value = min(max(start + Float(delta), 0), 1)
            volumeView.subviews.lazy.compactMap { $0 as? UISlider }.first?.value = value
            level = Level(icon: value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", value: Double(value))
        default: break
        }
    }

    /// Dismiss on distance (a fifth of the screen) or a downward flick; the spring starts at the finger's speed,
    /// so there's no seam between dragging and animating. Snap-back gets a little bounce: the drag applied force.
    private func dragEnded(_ v: DragGesture.Value) {
        if case .dismiss = drag {
            let speed = v.velocity.height   // pt/s, down is positive
            if v.translation.height > size.height * 0.2 || speed > 700 {
                let remaining = max(size.height - dismissOffset, 1)
                withAnimation(.interpolatingSpring(duration: 0.3, bounce: 0, initialVelocity: max(speed, 0) / remaining)) {
                    dismissOffset = size.height
                } completion: {
                    // Already off-screen: close without the cover's own slide-down on top.
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) { onClose(nil) }
                }
            } else if dismissOffset > 0 {
                withAnimation(.interpolatingSpring(duration: 0.35, bounce: 0.15, initialVelocity: -speed / dismissOffset)) {
                    dismissOffset = 0
                }
            }
        }
        drag = nil
        withAnimation(.easeOut(duration: 0.2).delay(0.6)) { level = nil }
    }

    private var screen: UIScreen? { UIApplication.shared.screen }

    private func setControls(_ visible: Bool) {
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = visible }
        touched()
    }

    static func peersLine(_ s: TorrentStatus) -> String {
        let peers = s.peers == 1 ? "1 peer" : "\(s.peers) peers"
        return "\(peers) · \(Int64(s.downloadRate).formatted(.byteCount(style: .file, spellsOutZero: false)))/s"
    }

    static func clock(_ ms: Int64) -> String {
        let s = max(0, ms / 1000)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct Level: Equatable { let icon: String; let value: Double }

/// Brightness / volume level while swiping, top center.
private struct LevelHUD: View {
    let level: Level
    var body: some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: level.icon).frame(width: 22)
                ProgressView(value: level.value).tint(.white).frame(width: 120)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect()
            .padding(.top, 12)
            Spacer()
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

/// The system volume can only be set through MPVolumeView's slider.
private struct SystemVolumeView: UIViewRepresentable {
    let view: MPVolumeView
    func makeUIView(context: Context) -> MPVolumeView { view }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// The ±10 s symbol with only its arrow spinning: the plain `goforward`/`gobackward` arrow turns once per tap
/// (ease-out, 0.35 s) about the ring's centre, and a fixed "10" sits on top, sized and placed to match Apple's
/// `goforward.10` glyph (measured by rendering both side by side).
private struct SkipIcon: View {
    let forward: Bool
    let turns: Int
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 28

    var body: some View {
        ZStack {
            Image(systemName: forward ? "goforward" : "gobackward")
                .font(.system(size: size))
                // The symbol's box includes the arrowhead, so the ring's centre is 53.5% down, not 50%.
                .rotationEffect(.degrees(Double(turns) * (forward ? 360 : -360)), anchor: UnitPoint(x: 0.496, y: 0.535))
                .animation(.easeOut(duration: 0.35), value: turns)
            Text("10")
                .font(.system(size: size * 0.48, weight: .semibold))
                .offset(y: size * 0.05)
        }
        .accessibilityHidden(true)   // the button carries the label
    }
}

/// Transport symbols: 64-pt targets, a subtle press scale, and a shadow so white glyphs read over bright video.
private struct PressableSymbolStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 64, height: 64)
            .contentShape(.circle)
            .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.25, bounce: 0), value: configuration.isPressed)
    }
}

extension UIApplication {
    var screen: UIScreen? { connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first }
}

// MARK: - Model

/// Owns one torrent playback: engine + loopback server + VLC player. Polls VLC (4 Hz) instead of using its
/// delegate, which keeps all state on the main actor.
@Observable
final class TorrentPlayback {
    enum Phase: Equatable { case connecting, playing, ended, failed(String) }
    struct Track: Identifiable, Equatable { let id: Int; let name: String; let selected: Bool }

    let player = VLCMediaPlayer()
    private(set) var phase = Phase.connecting
    private(set) var status: TorrentStatus?
    private(set) var timeMs: Int64 = 0
    private(set) var lengthMs: Int64 = 0
    private(set) var isPlaying = false
    private(set) var isStalled = false            // should be playing, but the playhead hasn't moved for 1 s
    private(set) var pausedByUser = false
    private(set) var audioTracks: [Track] = []
    private(set) var textTracks: [Track] = []
    var pictureInPicture: (any VLCPictureInPictureWindowControlling)?

    @ObservationIgnored private var lastAdvance = ContinuousClock.now

    var isWaiting: Bool { phase == .connecting || isStalled }
    var fraction: Double { lengthMs > 0 ? min(1, Double(timeMs) / Double(lengthMs)) : 0 }

    /// Runs until the view's task is cancelled or playback fails/ends; always cleans up the download.
    func run(_ ref: TorrentRef) async {
        var file: TorrentFile?
        var server: LocalStreamServer?
        do {
            let opened = try await TorrentEngine.shared.open(ref)
            file = opened
            try Task.checkCancellation()
            server = try LocalStreamServer(file: opened)
            let url = try await server!.start()
            player.media = VLCMedia(url: url)
            player.play()
            status = await TorrentEngine.shared.status(opened)
            for tick in 1... {
                try await Task.sleep(for: .milliseconds(250))
                poll()
                if tick % 4 == 0 { status = await TorrentEngine.shared.status(opened) }
                guard phase == .connecting || phase == .playing else { break }
            }
        } catch is CancellationError {
        } catch {
            phase = .failed(error.localizedDescription)
        }
        player.stop()
        server?.stop()
        if let file { await TorrentEngine.shared.close(file) }
    }

    private func poll() {
        let state = player.state
        let time = Int64(player.time.intValue)
        if time != timeMs { lastAdvance = .now; timeMs = time }
        let length = Int64(player.media?.length.intValue ?? 0)
        if length != lengthMs { lengthMs = length }
        if isPlaying != player.isPlaying { isPlaying = player.isPlaying }
        let stalled = !pausedByUser && (state == .opening || ContinuousClock.now - lastAdvance > .seconds(1))
        if stalled != isStalled { isStalled = stalled }

        switch state {
        case .playing where phase == .connecting: phase = .playing
        case .error: phase = .failed("This video couldn't be played.")
        case .stopped where timeMs > 0: phase = .ended
        default: break
        }

        let audio = player.audioTracks.enumerated().map { Track(id: $0.offset, name: $0.element.trackName, selected: $0.element.isSelected) }
        if audio != audioTracks { audioTracks = audio }
        let text = player.textTracks.enumerated().map { Track(id: $0.offset, name: $0.element.trackName, selected: $0.element.isSelected) }
        if text != textTracks { textTracks = text }
    }

    func togglePlay() {
        if player.isPlaying {
            player.pause()
            pausedByUser = true
        } else {
            player.play()
            pausedByUser = false
            lastAdvance = .now
        }
        isPlaying = !pausedByUser
    }

    func seek(fraction: Double) {
        guard lengthMs > 0 else { return }
        player.position = min(max(fraction, 0), 1)
        timeMs = Int64(fraction * Double(lengthMs))   // show the target right away; the next poll confirms
        lastAdvance = .now
    }

    func skip(seconds: Int) {
        guard lengthMs > 0 else { return }
        seek(fraction: Double(timeMs + Int64(seconds) * 1000) / Double(lengthMs))
    }

    func selectAudio(_ index: Int) {
        guard player.audioTracks.indices.contains(index) else { return }
        player.audioTracks[index].isSelectedExclusively = true
    }

    func selectSubtitles(_ index: Int?) {
        guard let index, player.textTracks.indices.contains(index) else { return player.deselectAllTextTracks() }
        player.textTracks[index].isSelectedExclusively = true
    }
}

// MARK: - Video surface

/// VLC draws into this view. It also offers VLCKit 4's Picture in Picture hooks; when VLC reports PiP is
/// ready, the controller is handed to the model and the PiP button appears.
private struct VLCVideoView: UIViewRepresentable {
    let playback: TorrentPlayback

    func makeUIView(context: Context) -> VideoSurface {
        let view = VideoSurface(player: playback.player) { [weak playback] controller in
            Task { @MainActor in playback?.pictureInPicture = controller }
        }
        view.backgroundColor = .black
        playback.player.drawable = view
        return view
    }

    func updateUIView(_ uiView: VideoSurface, context: Context) {}
}

private final class VideoSurface: UIView, @preconcurrency VLCPictureInPictureDrawable {
    private let controls: PiPMediaControls
    private let onReady: (any VLCPictureInPictureWindowControlling) -> Void

    init(player: VLCMediaPlayer, onReady: @escaping (any VLCPictureInPictureWindowControlling) -> Void) {
        controls = PiPMediaControls(player: player)
        self.onReady = onReady
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func mediaController() -> any VLCPictureInPictureMediaControlling { controls }
    func pictureInPictureReady() -> (((any VLCPictureInPictureWindowControlling)?) -> Void)? {
        { [onReady] controller in if let controller { onReady(controller) } }
    }
}

/// What the system PiP window's buttons drive.
private final class PiPMediaControls: NSObject, @preconcurrency VLCPictureInPictureMediaControlling {
    private let player: VLCMediaPlayer
    init(player: VLCMediaPlayer) { self.player = player }

    func play() { player.play() }
    func pause() { player.pause() }
    func seek(by offset: Int64, completion: @escaping () -> Void) {
        player.jump(withOffset: Int32(clamping: offset)) { completion() }   // milliseconds
    }
    func mediaLength() -> Int64 { Int64(player.media?.length.intValue ?? 0) }
    func mediaTime() -> Int64 { Int64(player.time.intValue) }
    func isMediaSeekable() -> Bool { player.isSeekable }
    func isMediaPlaying() -> Bool { player.isPlaying }
}
