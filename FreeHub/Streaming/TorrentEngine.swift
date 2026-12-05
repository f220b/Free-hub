import Foundation
import TorrentKit

/// The one file being streamed out of an open torrent.
nonisolated struct TorrentFile: Sendable {
    let torrent: LTTorrent
    let file: LTFile
    let pieceLength: Int64

    var infoHash: String { torrent.infoHash }
    var size: Int64 { file.size }
    var url: URL { URL(fileURLWithPath: torrent.savePath).appendingPathComponent(file.path) }

    func pieces(_ range: ClosedRange<Int64>) -> ClosedRange<Int> {
        ByteRange.pieces(range, fileOffset: file.offset, pieceLength: pieceLength)
    }
}

nonisolated struct TorrentStatus: Sendable {
    var peers: Int
    var downloadRate: Int      // bytes/s
    var buffered: Double       // 0...1, share of the read-ahead window already downloaded
}

nonisolated enum TorrentError: LocalizedError, Equatable {
    case noPeers, noVideoFile, notEnoughSpace(needed: Int64), failed(String)

    var errorDescription: String? {
        switch self {
        case .noPeers: "Couldn't find anyone sharing this torrent. Try a stream with more seeders."
        case .noVideoFile: "This torrent doesn't contain a video file."
        case .notEnoughSpace(let n):
            "Not enough free space. This video needs \(ByteCountFormatter.string(fromByteCount: n, countStyle: .file))."
        case .failed(let s): s
        }
    }
}

/// Owns the app's single libtorrent session. Downloads only the chosen file, pieces nearest the playhead first.
actor TorrentEngine {
    static let shared = TorrentEngine()

    static let cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Torrents", isDirectory: true)
    private static let uploadLimit: Int32 = 100_000           // bytes/s while watching
    private static let metadataTimeout: Duration = .seconds(30)
    private static let headBytes: Int64 = 10_000_000          // start of file, read first by the player
    private static let tailBytes: Int64 = 2_000_000           // MP4/MKV index often lives at the end
    private static let readAhead: Int64 = 30_000_000
    private static let spareSpace: Int64 = 1_000_000_000

    private lazy var session = LTSession(uploadLimit: Self.uploadLimit)
    private var torrents: [String: LTTorrent] = [:]            // open torrents by info hash
    private var lastPiece: [String: Int] = [:]                 // per info hash: last piece the player asked for

    /// Deletes leftovers from a crash or a killed app. Call at launch.
    nonisolated static func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
    }

    /// Adds the torrent, waits for its file list, and starts fetching the chosen file's head and tail.
    func open(_ ref: TorrentRef) async throws -> TorrentFile {
        let dir = Self.cacheDirectory.appendingPathComponent(ref.infoHash, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Reuse an open torrent: a season pack is one torrent with a file per episode.
        let t: LTTorrent
        if let open = torrents[ref.infoHash] { t = open } else {
            do { t = try session.addMagnet(ref.magnet, savePath: dir.path) }
            catch { throw TorrentError.failed(error.localizedDescription) }
            torrents[ref.infoHash] = t
        }

        // ponytail: polls metadata and pieces (250/100 ms); move to libtorrent alerts if it shows up in battery use.
        let deadline = ContinuousClock.now + Self.metadataTimeout
        var files = t.files
        while files == nil {
            if ContinuousClock.now > deadline || Task.isCancelled {
                remove(t)
                throw Task.isCancelled ? CancellationError() : TorrentError.noPeers
            }
            try? await Task.sleep(for: .milliseconds(250))
            files = t.files
        }
        guard let files, let index = ref.selectFile(files.map { ($0.index, $0.path, $0.size) }),
              let chosen = files.first(where: { $0.index == index }) else {
            remove(t)
            throw TorrentError.noVideoFile
        }
        let free = (try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? .max
        guard free >= chosen.size + Self.spareSpace else {
            remove(t)
            throw TorrentError.notEnoughSpace(needed: chosen.size + Self.spareSpace)
        }

        t.selectOnlyFile(chosen.index)
        let f = TorrentFile(torrent: t, file: chosen, pieceLength: Int64(t.pieceLength))
        request(f, f.pieces(0...min(f.size - 1, Self.headBytes)), startMs: 0)
        request(f, f.pieces(max(0, f.size - Self.tailBytes)...(f.size - 1)), startMs: 0)
        return f
    }

    /// Suspends until every piece covering `range` is on disk. Also moves the read-ahead window there,
    /// so a seek re-targets the download. Throws CancellationError if the player hangs up.
    func waitForBytes(_ f: TorrentFile, _ range: ClosedRange<Int64>) async throws {
        let need = f.pieces(range)
        let window = f.pieces(range.lowerBound...min(f.size - 1, range.lowerBound + Self.readAhead))
        if let last = lastPiece[f.infoHash], !(last...(last + window.count)).contains(need.lowerBound) {
            f.torrent.clearPieceDeadlines()   // seek: stop chasing the old position
        }
        lastPiece[f.infoHash] = need.upperBound
        request(f, window, startMs: 1000)
        request(f, need, startMs: 0)
        // During a seek the player's old and new connections overlap and each clears the other's deadlines,
        // so keep re-asserting ours while waiting.
        var polls = 0
        while !need.allSatisfy({ f.torrent.havePiece(Int32($0)) }) {
            try await Task.sleep(for: .milliseconds(100))
            polls += 1
            if polls % 10 == 0 { request(f, need, startMs: 0) }
        }
    }

    func status(_ f: TorrentFile) -> TorrentStatus {
        let s = f.torrent.status
        let from = lastPiece[f.infoHash] ?? 0
        let window = f.pieces(0...min(f.size - 1, Self.readAhead)).count
        let to = min(from + window, Int(f.torrent.pieceCount)) - 1
        let have = to < from ? 0 : (from...to).count(where: { f.torrent.havePiece(Int32($0)) })
        return TorrentStatus(peers: Int(s.peers), downloadRate: Int(s.downloadRate),
                             buffered: to < from ? 1 : Double(have) / Double(to - from + 1))
    }

    /// Stops the torrent and deletes its data.
    func close(_ f: TorrentFile) { remove(f.torrent) }

    private func remove(_ t: LTTorrent) {
        session.remove(t, deleteFiles: true)
        torrents[t.infoHash] = nil
        lastPiece[t.infoHash] = nil
        try? FileManager.default.removeItem(at: Self.cacheDirectory.appendingPathComponent(t.infoHash))
    }

    /// Deadlines staggered 200 ms apart so pieces arrive roughly in play order.
    private func request(_ f: TorrentFile, _ pieces: ClosedRange<Int>, startMs: Int) {
        for (i, p) in pieces.enumerated() where !f.torrent.havePiece(Int32(p)) {
            f.torrent.setPieceDeadline(Int32(p), milliseconds: Int32(startMs + i * 200))
        }
    }
}
