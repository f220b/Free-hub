# Torrent streaming in FreeHub — implementation plan

Status: **Phases 0–5 done 2026-11-19/20** (see `decisions.md` D23–D33); Phase 6 (your iPhone test) and 7 (tuning, README) remain. Written 2026-11-19.
Scope: the SwiftUI app in `FreeHub-iOS/`. Personal use, installed from Xcode, never submitted to the App Store.

Items marked **[verify]** are things I believe but have not checked yet. Phase 0 exists to check them before any real work starts.

---

## 1. Goal

Torrentio (and similar add-ons) return streams that are only a torrent identifier (`infoHash`, often `fileIdx`), with no `url`.
Today FreeHub shows these as disabled rows: "Torrent streams can't be played in FreeHub."

**Target:** tap a torrent stream, and it starts playing inside FreeHub within a reasonable buffer time. Requirements:

- No Mac, no home server, no cloud server.
- No debrid subscription. Free.
- Works on Wi-Fi and mobile data, anywhere.
- Plays the formats torrents actually come in: MKV, MP4, HEVC/H.265, H.264, AAC, AC3, E-AC3, DTS, embedded subtitles.
- Seeking works: jump ahead and it fetches that part first.
- Nothing breaks for the streams that already play: direct `https` streams keep using the current AVKit player with Picture in Picture and AirPlay.

**Out of scope (not doing):**

- Offline downloads / a Downloads tab.
- Seeding after playback ends, ratio tracking, a general torrent client UI.
- Picture in Picture for torrent playback (see §9, Limits).
- Android, App Store, TestFlight.

---

## 2. How it works (same design as Stremio on desktop and Android)

```
 Torrentio add-on ──► StreamItem { infoHash, fileIdx, sources }
                                │
                                ▼
                    ┌───────────────────────────┐
                    │  TorrentEngine (libtorrent)│  joins the swarm, downloads
                    │  in-app, on the iPhone     │  pieces near the playhead first
                    └─────────────┬─────────────┘
                                  │ completed pieces on disk (Caches/Torrents/<hash>/)
                                  ▼
                    ┌───────────────────────────┐
                    │  LocalStreamServer         │  http://127.0.0.1:<port>/<hash>/<fileIdx>
                    │  (Network.framework)       │  answers HTTP Range requests, waits for
                    └─────────────┬─────────────┘  missing pieces instead of failing
                                  │
                                  ▼
                    ┌───────────────────────────┐
                    │  VLCPlayerView (VLCKit)    │  plays MKV/HEVC/DTS directly,
                    │                            │  subtitle + audio track picker
                    └───────────────────────────┘
```

Why each piece exists:

| Piece | Why it's needed | Why this choice |
|---|---|---|
| libtorrent | Something has to speak BitTorrent: DHT, trackers, peers, piece verification. | The standard open-source engine (qBittorrent, Deluge, iTorrent use it). Supports per-piece deadlines, which is exactly what streaming needs. |
| Local HTTP server | Players read byte ranges from a URL. They can't read "a torrent". The server turns "give me bytes 5,000,000–6,000,000" into "make sure pieces 37–38 are downloaded, then send them". | Hand-written on Apple's Network.framework (~150 lines). No dependency. Stremio does the same thing with its `server.js` on port 11470. |
| VLCKit | AVPlayer can't open MKV and can't decode DTS. Most torrents are MKV. Stremio solves this with FFmpeg + mpv/VLC. | VLCKit is VLC's player as an iOS framework. Plays everything, handles embedded subtitles. |

---

## 3. Decisions already made (from our conversation)

1. **Free, self-contained, no Mac.** Rejected: home streaming server (needs the Mac on), debrid (paid), cloud server (paid, maintenance).
2. **Personal use only.** So App Store rule 2.5.x / torrent policies don't apply, and dependencies with LGPL/GPL-style licenses (VLCKit is LGPL, libtorrent is BSD) are fine.
3. **libtorrent over nodejs-mobile + Stremio's `server.js`.** `server.js` on iOS is unverified and has no FFmpeg there anyway, so it would still need VLCKit.
4. **AVKit stays for direct `https` streams.** It gives native PiP and AirPlay, which VLCKit 3 does not.

---

## 4. Approvals needed from you (stop points)

I will stop and ask before each of these:

| # | What | Why it needs your OK |
|---|---|---|
| A1 | Add the libtorrent dependency (prebuilt package or self-compiled; see Phase 0). | New dependency, large, native C++. |
| A2 | Add MobileVLCKit. | New dependency; adds roughly 50–100 MB to the app **[verify size]**. |
| A3 | Any SwiftData model change. | Not expected at all. Torrent state lives in memory and in the Caches folder, not the database. |
| A4 | If Phase 0 fails (libtorrent won't build, or VLCKit can't play from the local server), I stop and report options instead of pushing on. | Changes the estimate from ~2 days to ~4+ days, or kills the approach. |

---

## 5. Phases

Time is **my working time in sessions** unless marked "You". The 1–2 week figure from earlier was for a human developer; this is the realistic split for us.

### Phase 0 — Feasibility check (Me, 1–2 h)

Purpose: retire the two biggest unknowns before writing app code.

1. **libtorrent for iOS.** **[verify]** the open-source iOS app iTorrent (by XITRIX) ships an iOS build of libtorrent with a Swift/Objective-C wrapper as a Swift package. Check:
   - It exists, its license, last update date.
   - It builds for `arm64` iOS device **and** `arm64` simulator with Xcode 27.2.
   - Its API exposes what streaming needs: add magnet, file list after metadata, file priorities, `set_piece_deadline` (or sequential download), `have_piece`, file path on disk, piece size, progress/peers.
   - Fallback if not: compile libtorrent 2.x + Boost myself into an `.xcframework` with CMake (adds 1–2 days, mostly build time and fixing errors).
2. **VLCKit.** **[verify]** current distribution of MobileVLCKit 3.x (official `.xcframework` download, CocoaPods, or an SPM wrapper). Prefer adding the `.xcframework` directly so we don't introduce CocoaPods.
3. **Spike in a throwaway target or scratch copy** (not committed to the app):
   - Add a public-domain test torrent: Sintel (`08ada5a7a6183aae1e09d831df6748d566095a10`) or Big Buck Bunny (`dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c`) **[verify hashes still have seeders]**.
   - Download sequentially into the scratchpad, serve it with a minimal Range server, play it in VLCKit on the iPhone 17 Pro simulator.

**Exit criteria:** video plays in the simulator from `http://127.0.0.1:<port>/…` while still downloading.
**If it fails:** stop, report what failed, list options (A4).

### Phase 1 — Data plumbing in `Core/` (Me, ~2 h) — no new dependencies

Pure Swift, Foundation-only, so it's covered by `LogicTests/run.sh`.

1. **Decode the missing fields** in `FreeHub/Core/Addons.swift`:
   - `RawStream` (line ~185): add `fileIdx: Int?` and `sources: [String]?`, plus `behaviorHints.filename: String?`.
   - `StreamItem` (line ~160): add `fileIdx`, `sources`, `filename`.
   - Mapping in `AddonClient.streams` (line ~314): pass them through.
   - Today `fileIdx` is silently dropped; that's why this step is needed.
2. **`TorrentRef`** (new, in `Core/Torrent.swift`): `infoHash` (lowercased, validated as 40 hex chars), `fileIdx?`, `filename?`, `trackers: [String]`.
   - `StreamItem.torrent: TorrentRef?` computed from `infoHash`.
3. **Magnet builder:** `magnet:?xt=urn:btih:<hash>&dn=<filename>&tr=<tracker>…`
   - Trackers come from `sources` entries shaped `tracker:udp://…` / `tracker:http://…`. Entries shaped `dht:<hash>` mean "use DHT" (always on anyway) and are skipped.
   - If an add-on gives no trackers, add a short built-in list of well-known public trackers.
4. **File selection** (used after the torrent's metadata arrives):
   - If `fileIdx` is present and in range → use it.
   - Else if `filename` matches a file name → use it.
   - Else → largest file with a video extension (`mkv, mp4, m4v, avi, mov, webm, ts`).
   - Live data shows ~30% of Torrentio streams have no `fileIdx`, so this fallback matters.
5. **Byte ↔ piece math:** given file offset in torrent, piece length, and a byte range → the piece indices that cover it.
6. **HTTP Range parsing:** `bytes=a-b`, `bytes=a-`, `bytes=-n`, invalid → 416.

**Tests added to `LogicTests/main.swift`:**
- Decoding a real-shaped Torrentio response (with and without `fileIdx`, with `sources`).
- Magnet string (hash lowercased, trackers URL-encoded, `dht:` skipped).
- File selection: by index, by filename, by largest video, out-of-range index falls back.
- Piece math at boundaries (range inside one piece, spanning pieces, last partial piece).
- Range parsing including malformed headers.

**Exit criteria:** `LogicTests/run.sh` passes. App still builds; no UI change yet.

### Phase 2 — `TorrentEngine` (Me, ~3–4 h after A1)

New file `FreeHub/Core/TorrentEngine.swift` (or `Views/Watch/` if the wrapper needs UIKit; it shouldn't).

- **Isolation:** an `actor` (the project defaults to MainActor; libtorrent callbacks come on its own threads, so the engine must not be MainActor).
- **One libtorrent session for the app**, created lazily on first torrent play.
  - Settings: DHT on, uTP + TCP on, **Local Service Discovery off** (LSD multicasts on the LAN and would trigger iOS's Local Network permission prompt), UPnP/NAT-PMP off (pointless on mobile networks), upload rate capped (e.g. 100 KB/s) **[decide cap]**.
- **API:**
  ```swift
  actor TorrentEngine {
      func open(_ ref: TorrentRef) async throws -> TorrentFile   // adds magnet, waits for metadata, picks file
      func waitForBytes(_ file: TorrentFile, range: ClosedRange<Int64>) async throws  // sets piece deadlines, suspends until pieces are on disk
      func status(_ file: TorrentFile) -> TorrentStatus          // peers, down speed, buffered %, for the UI
      func close(_ file: TorrentFile)                            // removes torrent + deletes its files
  }
  ```
- **Download strategy (the core of streaming):**
  - Only the chosen file gets priority; every other file in the torrent gets priority 0 (not downloaded).
  - On open: deadline the first ~10 MB **and the last ~2 MB** of the file (MKV and MP4 often keep their index at the end; players read it before playing).
  - On every read request: deadline the pieces for that range with short deadlines, plus a read-ahead window (e.g. next 20–30 MB) with longer deadlines. Seeking just moves this window.
  - Clear stale deadlines when the player seeks away.
- **Metadata timeout:** if no metadata in 30 s → throw `noPeers` and the UI says so.
- **Storage:** `Caches/Torrents/<infoHash>/`. Caches means iOS may purge it under storage pressure, and it's never backed up.
  - Delete the torrent's folder when the player closes.
  - On app launch, delete anything left in `Caches/Torrents/` (crash leftovers).
  - Refuse to start if free space < file size + 1 GB, with a clear message. **[decide: or allow and rely on purge]**

### Phase 3 — `LocalStreamServer` (Me, ~2–3 h) — no dependency

New file `FreeHub/Core/LocalStreamServer.swift`, built on `Network.framework` (`NWListener`).

- Binds **only** to `127.0.0.1` on a random free port, so nothing else on the network can reach it. Loopback does not trigger the Local Network permission prompt.
- Routes: `GET`/`HEAD /<infoHash>/<fileIdx>` only; everything else → 404.
- Supports `Range` requests: replies `206 Partial Content` with `Content-Range`, `Accept-Ranges: bytes`, correct `Content-Length`, and `Content-Type` from the extension (`video/x-matroska`, `video/mp4`, …).
- For each request: `await engine.waitForBytes(range)` then streams the bytes from the file on disk in chunks (e.g. 256 KB), awaiting the next pieces as needed. The player sees a slow server, not an error.
- Handles the player cancelling a request mid-stream (seek) without leaking tasks.
- Server starts with the first torrent play and stops when no torrent is open.
- ATS doesn't matter here: VLCKit does its own networking, not `URLSession`.

### Phase 4 — VLCKit player (Me, ~3–4 h after A2)

New file `FreeHub/Views/Watch/VLCPlayerView.swift`.

- `UIViewRepresentable` hosting a `VLCMediaPlayer` drawable, presented full screen like the current `PlayerView`.
- VLCKit has no built-in controls, so we build a small SwiftUI overlay:
  - Close (top-left), play/pause, scrubber with elapsed/remaining time, ±10 s skip.
  - Audio track menu and subtitle track menu (VLC exposes embedded tracks; MKV often has several).
  - Buffering state: spinner + "Connecting to peers… 12 peers · 3.4 MB/s · buffered 18%".
  - Controls auto-hide after 3 s; tap to show.
  - Landscape allowed (the app already enables landscape).
- Errors (no peers, metadata timeout, VLC can't open) → close the player and show the existing "Can't Play This Stream" alert with the reason.
- Keeps the screen awake while playing (`isIdleTimerDisabled`).
- Audio session already set to `.playback`/`.moviePlayback` in `FreeHubApp.swift`, so the silent switch doesn't mute it and audio continues briefly in the background.

### Phase 5 — Wire it into the Watch flow (Me, ~1–2 h)

`FreeHub/Views/Watch/StreamsView.swift`:

- `StreamRow.isTorrentOnly` (line 81) becomes "torrent and torrent streaming is off".
- Torrent rows get their own icon and a caption with the filename/size if the add-on provided it.
- `open(_:)` (line 68): `playableURL` → existing AVKit `PlayerView` (unchanged); `torrent` → `engine.open` → `server.url(for:)` → `VLCPlayerView`; `externalLink` → unchanged.
- Closing the player calls `engine.close` (deletes the data).

`FreeHub/Views/SettingsView.swift` — one new section, "Torrent Streaming":

- Toggle, **default off**.
- Footer text: "Downloads the video from other people while you watch, and uploads pieces to them. Your IP address is visible to everyone sharing the same file, and it uses mobile data unless you turn on Wi-Fi only."
- "Wi-Fi only" toggle (uses `NWPathMonitor` to refuse on cellular) **[decide: keep or skip]**.
- Stored in `@AppStorage` (UserDefaults), not SwiftData, so no schema change.

`FreeHub/FreeHubApp.swift`: clear `Caches/Torrents/` on launch.

### Phase 6 — Testing (Me + You)

**Me, simulator (iPhone 17 Pro):**
1. `LogicTests/run.sh` and `FreeHubTests` pass.
2. Public-domain torrent plays start-to-finish; seek to 50% and 90% works.
3. An MKV with multiple audio/subtitle tracks: tracks switch.
4. A stream with no `fileIdx` picks the right file.
5. Dead torrent (no seeders) → clear error within ~30 s, no hang.
6. Close mid-download → folder under `Caches/Torrents/` is deleted.
7. Direct `https` streams still open in AVKit with PiP (regression check).

**You, real iPhone (3–4 rounds × ~15 min):**
1. Install from Xcode (Personal Team signing).
2. Play one Torrentio stream on Wi-Fi and one on mobile data.
3. Seek around, switch subtitles, lock the phone for 30 s and come back.
4. Report: time to first frame, any stalls, anything confusing.

The simulator can't show real-device performance, cellular behavior, or thermal/battery impact; that's why your rounds are needed.

### Phase 7 — Tuning and docs (Me, a few hours spread over your test rounds)

- Adjust buffer sizes, read-ahead, deadlines, upload cap from your reports.
- Update `README.md` (Watch section, verification status) and replace the "torrent streams are disabled" text.

---

## 6. Files touched

| File | Change |
|---|---|
| `FreeHub/Core/Addons.swift` | Decode `fileIdx`, `sources`, `behaviorHints.filename`; extend `StreamItem`. |
| `FreeHub/Core/Torrent.swift` | **New.** `TorrentRef`, magnet builder, file selection, piece math, Range parsing. |
| `FreeHub/Core/TorrentEngine.swift` | **New.** libtorrent wrapper actor. |
| `FreeHub/Core/LocalStreamServer.swift` | **New.** Loopback HTTP Range server. |
| `FreeHub/Views/Watch/VLCPlayerView.swift` | **New.** VLCKit player + SwiftUI controls. |
| `FreeHub/Views/Watch/StreamsView.swift` | Enable torrent rows, route to the new player. |
| `FreeHub/Views/SettingsView.swift` | Torrent Streaming section. |
| `FreeHub/FreeHubApp.swift` | Clean `Caches/Torrents/` on launch. |
| `LogicTests/main.swift` | New checks (Phase 1). `run.sh` adds `Core/Torrent.swift` automatically (it compiles `Core/*.swift`), but `TorrentEngine.swift` imports libtorrent, so `run.sh` will need to exclude it. |
| `FreeHub.xcodeproj/project.pbxproj` | Package/framework references for libtorrent and VLCKit. |
| `README.md` | Docs. |

No SwiftData model changes. `Info.plist` likely unchanged (background audio already present; LSD off avoids the Local Network prompt).

---

## 7. Estimate

| | Me | You |
|---|---|---|
| Phase 0 feasibility | 1–2 h | approve A1/A2 |
| Phases 1–5 build | ~1.5–2 days | — |
| Phase 6–7 test + tune | a few hours | 1–2 h over 3–4 rounds |
| **Total** | **~2 days** if the prebuilt libtorrent works; **~4 days** if I compile it myself | **~1–2 h** |

---

## 8. Risks

| Risk | Likelihood | Effect | Mitigation |
|---|---|---|---|
| Prebuilt libtorrent package missing/stale/won't build | Medium | +1–2 days | Compile libtorrent + Boost via CMake into an `.xcframework`. |
| Swift 6 strict concurrency vs. C++/ObjC wrapper | Medium | Hours of friction | Keep all libtorrent calls inside the `TorrentEngine` actor; mark the wrapper `@preconcurrency import`. |
| Slow start on poorly seeded torrents | High (depends on torrent) | Long buffering | Show peers/speed; Torrentio lists seeders (👤) in the title, so prefer well-seeded streams; metadata timeout. |
| MKV/MP4 index at end of file | Certain for some files | Player waits | Prioritize the last ~2 MB at open (Phase 2). |
| iOS kills the app in background | Certain if you leave the player | Playback stops | Expected; resumes download when you return. No PiP for torrents. |
| Storage fills on long 4K files (20–60 GB) | Medium | Download fails | Free-space check before start; delete on close; Caches is purgeable. |
| VLCKit size / build time | Certain | Bigger app, slower builds | Accept, or add only the arm64 slices. |

---

## 9. Limits you should expect even when it's done

- **No Picture in Picture for torrent streams.** VLCKit 3 has no native PiP. Leaving the app pauses playback. (Direct `https` streams keep PiP.)
- **Time to first frame** depends on the swarm: seconds for popular releases, minutes or never for dead ones.
- **Mobile data:** a 1080p movie is 2–10 GB; 4K remuxes are 20–60 GB. Plus some upload.
- **Battery and heat:** BitTorrent + HEVC decoding is heavy.
- **Privacy/legal:** your IP is visible to every peer in the swarm, the same as Stremio without a VPN. A VPN app on the iPhone covers this. Copyright law where you live applies to what you stream.
- **Signing:** with a free Apple ID the app stops opening after 7 days until reinstalled from Xcode; $99/year account → 1 year.

---

## 10. Definition of done

1. A Torrentio stream (no debrid) plays inside FreeHub on a real iPhone, on Wi-Fi and on mobile data.
2. MKV with HEVC + DTS or AC3 plays with sound; subtitle and audio tracks can be switched.
3. Seeking to an unbuffered point works within a reasonable wait on a well-seeded torrent.
4. Closing the player deletes the downloaded data.
5. Direct `https` streams still play in AVKit with PiP and AirPlay.
6. `LogicTests/run.sh` and `FreeHubTests` pass; the app builds with no warnings.
7. README updated with how it works, the Settings toggle, and the limits above.

---

## 11. Open decisions (defaults I'll use unless you say otherwise)

| Decision | Default |
|---|---|
| Upload cap | 100 KB/s while watching, 0 after close |
| Wi-Fi only toggle | Include it, default off |
| Low storage | Refuse to start if free space < file size + 1 GB |
| Keep data after closing (for re-watch) | No, delete on close |
| Use VLCKit as fallback when AVKit fails on `https` MKV streams | Not now; easy follow-up once VLCKit is in |
