import Foundation
import Network
import Synchronization

/// UserDefaults keys for the Torrent Streaming settings (read with @AppStorage). Both default to off.
enum TorrentSettings {
    static let enabledKey = "torrentStreaming"
    static let wifiOnlyKey = "torrentWiFiOnly"

    /// True when the current route to the internet is cellular (checked once, when a torrent is tapped).
    nonisolated static func isOnCellular() async -> Bool {
        await withCheckedContinuation { cont in
            let monitor = NWPathMonitor()
            let resumed = Mutex(false)
            monitor.pathUpdateHandler = { path in
                // The first update is the current path. Resume once even if another update was already queued.
                guard resumed.withLock({ done in defer { done = true }; return !done }) else { return }
                monitor.cancel()
                cont.resume(returning: path.usesInterfaceType(.cellular))
            }
            monitor.start(queue: DispatchQueue(label: "TorrentSettings.path"))
        }
    }
}
