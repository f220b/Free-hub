# FreeHub iOS: decision log

Every decision taken in this project so far, in the order it was made. For each one: what was decided, why,
what was rejected, and what it costs.
**Append new decisions at the end and don't rewrite old ones.** If a decision is reversed, add a new entry
that points back to it.

Dates are absolute. Work before 2026-11-16 happened in the first session; its exact day isn't recorded.

---

## D1. Start from an audit of the Flutter app

- **When:** first session (before 2026-11-16)
- **Decision:** before changing anything, scan the whole `freehub-main.zip` Flutter project and list what it does, how, and its limitations.
- **Why:** the Flutter app was the only spec. Its bugs had to be known so they weren't carried into the new code.
- **Findings that shaped later decisions:**
  - **"Restore catalog" clobbered your work:** it overwrote user edits and re-bookmarked sites.
  - **Imports lost data:** imports dropped the original dates, and the import preview compared URLs differently from the import itself.
  - **Deleting brought everything back:** deleting every site re-seeded the whole catalog.
  - **Backups weren't checked:** any `schemaVersion` was accepted, including future ones.
  - **Privacy:** favicons were fetched through Google's favicon service, which saw every domain the user viewed.
  - **Bookmarks:** FMHY's "starred" sites were imported as the user's bookmarks.
  - **Scraper and catalog quality:**
    - capped at 30 links per category,
    - any description mentioning "GitHub" marked a site Open Source,
    - zero sites labeled Freemium,
    - 143 filler descriptions.
  - **CI:** published a debug APK under a fixed `v1.0.0` tag.
- **Cost:** about an hour of reading. No code changed.

## D2. Add Stremio-style add-ons with in-app playback

- **When:** first session
- **Decision:** add a **Watch** feature. Users install Stremio-protocol add-ons, browse catalogs, open titles, list streams, and play them inside the app.
- **Why:** this was the user's main feature request.
- **Rejected:** shipping or recreating Stremio itself. FreeHub implements only the open add-on protocol.
- **Cost:** the largest feature in the app (see D13–D15).

## D3. Drop Flutter and rewrite natively for iPhone only

- **When:** first session
- **Decision:** stop the Flutter work and build a native **SwiftUI** app for **iPhone only**. No Android, no iPad, no macOS.
- **Why:** the user asked for it: "Forget about Flutter… We need to develop this application for iOS (no need for Android)."
- **Rejected:**
  - Continuing in Flutter. The `video_player` dependency install was declined, and the partial Flutter add-on code was abandoned.
  - Keeping Android.
- **Cost:**
  - A full rewrite.
  - The Flutter add-on code remains uncommitted in the parent `freehub-main/` folder and is unused.
  - Flutter 3.27.4 is still downloaded at `~/development/flutter`, also unused.

## D4. Target iOS 26, designed for iPhone 17 Pro, using Apple's own design language

- **When:** first session
- **Decision:**
  - Deployment target iOS 26, iPhone only, portrait plus landscape.
  - The UI is designed against Apple's guidelines (via the `apple-design` skill), using standard SwiftUI components so Liquid Glass comes for free. That means the iOS 26 `Tab` API, `Tab(role: .search)` and `.tabBarMinimizeBehavior(.onScrollDown)`.
  - Interaction details: press feedback (scale 0.96, spring with no bounce), haptics through `sensoryFeedback`, `ContentUnavailableView` for empty states, inline validation in forms, confirmation dialogs only for destructive actions, and specific button labels.
- **Why:** the user asked for UI "in accordance with" Apple design on iPhone 17 Pro. Standard components adapt automatically to dark mode, Dynamic Type and accessibility.
- **Rejected:**
  - A custom visual style copied from the Android app.
  - Supporting older iOS versions, which would lose the iOS 26 tab and glass APIs.
- **Cost:** the app won't install on iPhones that can't run iOS 26.

## D5. Five tabs instead of six

- **When:** first session
- **Decision:** the tabs are **Discover · Categories · Watch · Saved · Search**.
  - Settings moved to a sheet (gear button on Discover).
  - Flutter's separate Bookmarks and My Collection screens became one **Saved** tab with a Bookmarks / My Sites switch.
- **Why:** an iPhone tab bar holds five items. More would push items into a "More" menu, which goes against Apple's guidelines.
- **Rejected:** six tabs with an overflow menu, or putting Watch in a sheet.
- **Cost:** Settings is one tap deeper than in the Flutter app.

## D6. Store data in SwiftData, keep only the visit history fields that were used

- **When:** first session
- **Decision:**
  - **Storage:** sites and categories are SwiftData models (`Site`, `SiteCategory`).
  - **Uniqueness:** the database enforces unique site addresses with `@Attribute(.unique) dedupeKey`.
  - **Visit history:** stored as `visitCount` and `lastVisited` on each site, replacing Flutter's separate `visit_history` table.
- **Why:**
  - SwiftData is Apple's built-in database and needs no dependency.
  - Nothing in the Flutter app ever read individual visits, only the count and the last one.
- **Rejected:**
  - Core Data, which is older and wordier.
  - SQLite through a library, which would add a dependency.
  - A full visits table, which nothing would read.
- **Cost:** no per-visit history. It could be added later with a schema migration.

## D7. Drop the AMOLED theme

- **When:** first session
- **Decision:** appearance offers only System / Light / Dark.
- **Why:** iOS dark mode is already true black on OLED iPhones.
- **Cost:** none.

## D8. Swift 6 with MainActor by default and Approachable Concurrency

- **When:** first session
- **Decision:**
  - **Build settings:** Swift 6 language mode, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `SWIFT_APPROACHABLE_CONCURRENCY = YES`.
  - **Core code:** marked `nonisolated` so it can run on any thread.
  - **Parallel network calls:** done with task groups.
- **Why:** this is Apple's recommended setup for new apps. Data races become compile errors, and UI code needs almost no concurrency annotations.
- **Rejected:** Swift 5 mode with warnings only.
- **Cost:**
  - Needs care at boundaries. The first build failed on exactly this: three helper enums used by the data models had to be marked `nonisolated`.
  - The AVKit player delegate uses a `@preconcurrency` conformance.

## D9. No third-party dependencies (so far)

- **When:** first session
- **Decision:** use only Apple frameworks: SwiftUI, SwiftData, AVKit, SafariServices, Foundation.
- **Why:**
  - Nothing to update or audit, and a fast clean build.
  - The repo builds on any Mac with Xcode alone. This was verified with a fresh clone on 2026-11-19.
- **Cost:**
  - AVPlayer's format limits (D15).
  - Revisited for torrent streaming in D20, where two dependencies are proposed and need approval.

## D10. Hand-written Xcode project using synchronized folders

- **When:** first session
- **Decision:** the `.xcodeproj` uses project format 77 with synchronized root groups for `FreeHub/` and `FreeHubTests/`. A small `Info.plist` holds only the keys that build settings can't generate.
- **Why:**
  - Files added to those folders are included automatically, with no per-file project edits.
  - The project file stays small and easy to review.
- **Cost:** needs Xcode 16 or later to open. The iOS 26 target already requires Xcode 26.

## D11. Keep the Flutter backup format, and make importing safe

- **When:** first session, with one rule added on 2026-11-16
- **Decision:**
  - **Format:** keep the Flutter app's JSON backup format, schema v1 with snake_case keys, so old backups import unchanged.
    - Accept either `schemaVersion` or `version`.
    - Reject files with no schema, or with a schema newer than 1.
  - **Dates:** imports keep the original dates from the file. Parsing accepts both Python's 6-digit and Dart's 3-digit fractional seconds.
  - **Duplicates:** a site is a duplicate when its address matches after ignoring scheme, `www.`, letter case and a trailing slash (`URLTools.dedupeKey`).
    - **Rule added 2026-11-16:** a repeat *inside the same file* is skipped, not counted as an update. This was found by the first real test run.
  - **Your own sites:** sites you added (`source == "CUSTOM"`) are never overwritten by an import.
  - **Preview first:** importing shows a preview (new versus duplicate) and lets you choose **Keep Mine** or **Update from File**. Updating changes only name, details, category, subcategory, tags and type, never bookmarks, visits or dates.
- **Why:** this fixes the data-loss and preview-mismatch bugs found in D1.
- **Rejected:** a new backup format, which would break old backups.
- **Cost:** stays tied to the v1 field names.

## D12. Load favicons from each site directly

- **When:** first session
- **Decision:** favicons load from `https://<host>/favicon.ico`. Stored Google `s2/favicons` URLs are rewritten to that. If loading fails, a letter monogram is shown.
- **Why:** Google's service learned every domain the user viewed (D1).
- **Rejected:** Google's or DuckDuckGo's favicon services, which have the same privacy issue.
- **Cost:** some sites have no `favicon.ico` and show the monogram instead.

## D13. Watch: a Stremio add-on protocol client

- **When:** first session
- **Decision:**
  - **Client:** a Foundation-only `AddonClient` in `Core/Addons.swift` implements the protocol.
    - It reads `manifest.json` and requests `<base>/<resource>/<type>/<id>[/<extra>].json`.
    - Resources can be strings or objects, with type and ID-prefix rules.
    - Catalogs support `extra`, `extraSupported` and `extraRequired`.
  - **Installing:** by manifest URL, a `stremio://` link, or a bare host.
  - **Fetching:**
    - search and streams ask all add-ons in parallel, and streams are listed in add-on order;
    - metadata comes from the first add-on that answers;
    - an add-on that fails is skipped, not fatal.
  - **What ships:** no add-ons are bundled. **Cinemeta** (official catalogs and metadata, no streams) is offered as a one-tap suggestion.
  - **Storage:** the installed add-on list lives in UserDefaults and is **not** included in backups.
  - **Trust:** the add-ons screen warns that add-ons are run by third parties.
- **Why:**
  - The protocol is open and simple.
  - Shipping no stream add-ons keeps the app neutral about content.
  - Add-on URLs can contain personal keys, which shouldn't end up in backup files.
- **Rejected:** bundling stream add-ons, or a hard-coded catalog source.
- **Cost:** a new user sees an empty Watch tab until they install an add-on.

## D14. Playback through AVKit, with limits stated openly

- **When:** first session
- **Decision:**
  - **Player:** direct `http(s)` streams play in `AVPlayerViewController`, which gives native controls, full screen, AirPlay and Picture in Picture.
  - **Headers:** add-on request headers (`behaviorHints.proxyHeaders.request`) are passed through.
  - **Insecure links:** the ATS exception is `NSAllowsArbitraryLoadsForMedia`, which allows plain-http **media only**, not all network traffic.
  - **Background:** the `audio` background mode and `.playback`/`.moviePlayback` audio session make PiP work and keep sound on when the silent switch is on.
  - **Hand-offs:** YouTube and `externalUrl` streams open outside the app.
  - **Torrents:** torrent streams are listed but disabled.
  - **Failures:** when AVPlayer can't play a stream, for example MKV, the app shows the error and offers **Open in Browser**.
- **Why:**
  - AVKit is the native player and needs no dependency.
  - A media-only ATS exception is the narrowest one that lets add-on http streams play.
- **Rejected:** a third-party player at this stage (later revisited, D20).
- **Cost:** MKV and some codecs, such as DTS audio, don't play.

## D15. Open sites in in-app Safari

- **When:** first session
- **Decision:** sites open in `SFSafariViewController` inside the app, and each open records a visit.
- **Why:** you stay in FreeHub while getting Safari's cookies, Reader mode and content blockers.
- **Rejected:** a custom `WKWebView` browser (more code, worse privacy), or always opening the Safari app.
- **Cost:** none significant. The custom toolbar tint was dropped on 2026-11-16 because iOS 26 deprecated it.

## D16. Two test layers

- **When:** first session; first passing Xcode run on 2026-11-16
- **Decision:**
  - **`LogicTests/run.sh`:** compiles `FreeHub/Core/*.swift` with `swiftc` under the same Swift 6 and MainActor settings, and runs assert-style checks.
    - It needs only the Command Line Tools, not Xcode.
    - It covers add-on parsing, the parallel stream fetch with a failing add-on, schema checks, ISO dates, duplicate rules, and backup round trips.
  - **`FreeHubTests`:** Swift Testing on an in-memory SwiftData store. It covers re-import, import policy and the export round trip.
- **Why:**
  - The core logic was written before Xcode was installed.
  - SwiftData's macros need Xcode, so model tests live in a separate target.
- **Cost:** two runners to keep green. Neither tests UI taps or gestures; there are no UI tests.

## D17. First real build and verification setup

- **When:** 2026-11-16
- **Decision:**
  - Use Xcode 27.2 and the iOS 27.2 simulator runtime.
  - Create an **iPhone 17 Pro** simulator, since none existed.
  - Fix the compile errors (D8, D15, D11).
  - Correct the test expectations: the bundled catalog had 449 entries, 2 of them URL duplicates, so 447 sites. The duplicates were correct behavior.
  - Verify the UI by taking screenshots of every tab.
- **Why:** the code had been written without a compiler, so building it and looking at it were required before calling anything done.
- **Workaround used:** no simulator tap tool was installed, so the starting tab was changed temporarily for each screenshot and then restored.
- **Cost:** a cold debug launch shows a blank screen for about 5–10 seconds. This hasn't been profiled.

## D18. Remove the bundled FMHY catalog; the app starts empty

- **When:** 2026-11-17
- **Decision:**
  - **Deleted:** `FreeHub/Resources/initial_websites.json` and the empty `Resources/` folder.
  - **Removed from the code:**
    - `Library.bundledCatalog()`, `Library.seedIfNeeded()`, the `seededCatalog` flag, and the seed-only option in `importFile`;
    - the launch-time seeding in `FreeHubApp`;
    - the "Restore FMHY Catalog" button and its code in Settings;
    - the restore button on Discover's empty screen, which now offers "Add a Site" and mentions importing a backup;
    - the restore hint in the site delete message.
  - **Tests:** both suites switched to small inline sample data. The seeding test was removed because seeding no longer exists.
  - **Kept unchanged:** manually added sites, backup import and export, and all add-on code.
  - **Screens:** none were removed. Discover, Categories, Search, Saved, SiteDetail and SiteEditor all work with sites you add or import.
- **Why:** the user asked for the pre-added sites to go while keeping add-ons.
- **Rejected:**
  - Keeping the catalog behind a Settings option.
  - Removing the Sites screens. The checkpoint found none that depend only on the catalog.
- **Cost:**
  - Existing installs keep their already-seeded sites, because the database survives reinstalls. Delete the app and install again for an empty start.
  - Two small FMHY references are left (see Open items).

## D19. Torrent streams staying disabled is expected, not a bug

- **When:** 2026-11-17 (analysis only, no code changed)
- **Decision:** the "Torrent streams can't be played in FreeHub." message is how the app was designed, not a regression.
- **Evidence:**
  - A live Torrentio request for `tt0111161` returned 500 streams, none with a `url`. Every one had `infoHash`, most also had `fileIdx`.
  - `StreamItem.playableURL` (`Core/Addons.swift:172`) accepts only http(s), and `externalLink` (`:178`) is empty for these streams.
  - So `StreamRow.isTorrentOnly` (`Views/Watch/StreamsView.swift:81`) is true, and the row is disabled (`:114`).
  - `RawStream` doesn't decode `fileIdx`, so it's silently dropped today.
- **Cost:** none. It's recorded so the question isn't re-investigated.

## D20. Personal use only, never on the App Store

- **When:** 2026-11-17
- **Decision:** the app is installed from Xcode onto the user's own devices and never submitted to the App Store.
- **Why:** this is the user's intent. It also removes App Review as a constraint on torrent streaming and on licenses such as VLCKit's LGPL.
- **Cost:**
  - With a free Apple ID, installs stop opening after 7 days and must be reinstalled from Xcode.
  - A paid account ($99/year) makes installs last a year.

## D21. In-app torrent streaming: on-device engine plus VLCKit (planned, not built)

- **When:** 2026-11-19
- **Decision:** make torrent streams playable using the same design Stremio uses on desktop and Android, entirely on the iPhone:
  1. **libtorrent** downloads the chosen file's pieces, nearest the playhead first.
  2. **A local web server** on `127.0.0.1` serves byte ranges to the player and waits for missing pieces.
  3. **MobileVLCKit** plays the result, including MKV, HEVC, DTS and embedded subtitles.
  - AVKit stays for direct `https` streams, so they keep PiP and AirPlay.
  - It's behind a Settings toggle that is **off by default** and explains that your IP is visible to peers and that mobile data is used.
- **Full plan:** `torrentfunctionality.md`, with phases 0–7, approval points A1–A4, the files touched, risks, limits and a definition of done.
- **Why:**
  - It's free, needs no Mac, no home server and no subscription, and works anywhere.
  - It's how Stremio itself plays torrents where the platform allows it.
- **Rejected, in the order they came up:**
  1. **A streaming server on the user's Mac** (Stremio's `server.js`), reached over the home network or Tailscale. Rejected because the Mac would have to be on and awake whenever the app is used.
  2. **A debrid service** such as Real-Debrid with Torrentio. Rejected as paid, around €3–4 a month. It still works today with no code changes, for MP4 files.
  3. **A rented cloud server** running Stremio's server. Rejected: it costs money, needs maintenance, and the format conversion needs a strong processor.
  4. **nodejs-mobile running Stremio's `server.js` inside the app.** Rejected because it's unverified on iOS and would still need VLCKit, since FFmpeg isn't available there.
- **Cost:**
  - **Work:** about 2 days of Claude's session time if a prebuilt iOS libtorrent works, about 4 days if it has to be compiled. About 1–2 hours of the user's time for testing on a real iPhone.
  - **Dependencies:** two new ones, libtorrent and MobileVLCKit, each needing approval. VLCKit adds tens of MB to the app.
  - **Limits:**
    - no Picture in Picture for torrent streams;
    - start time depends on the swarm;
    - heavy on data and battery;
    - your IP is visible to peers.
- **Note on the earlier estimate:** the first "1–2 weeks" figure was for a human developer working full time. The split above replaced it on 2026-11-19.

## D22. Version the iOS app as its own repo

- **When:** 2026-11-19
- **Decision:**
  - `FreeHub-iOS/` gets its own git repository, branch `main`, with one commit ("Initial commit: FreeHub iOS app").
  - It was pushed to GitHub as **`f220b/Free-hub`** (private) with the GitHub CLI.
  - The Flutter app in the parent `freehub-main/` stays local and is not pushed.
  - `.DS_Store` was added to `.gitignore`.
- **Why:**
  - The Flutter app is abandoned (D3).
  - The iOS app turned out to be fully standalone. A fresh clone from GitHub built and passed both test suites with no references outside its folder.
  - Private because it's personal and includes planned torrent features.
- **Rejected:**
  - Pushing the whole `freehub-main/` folder, which would include the abandoned Flutter code.
  - A public repo.
- **Follow-ups found:**
  - The README said the Flutter app was "in the parent folder", which isn't true in the repo. Fixed locally; not yet committed.
  - Anyone else installing on a real iPhone must change the bundle identifier `com.freehub.FreeHub`. The first Apple account that signs it claims it.
- **Later on 2026-11-19:** the user deleted the GitHub repo "for now". The local repo and its commit remain. Its `origin` remote still points to the deleted repo.

## D23. libtorrent: compile it ourselves with our own thin wrapper ("TorrentKit")

- **When:** 2026-11-19 (Phase 0; user approved A1)
- **Phase 0 findings:**
  - XITRIX's `LibTorrent-Swift` is maintained (libtorrent 2.1.0, last commit 2026-11-06) but is an Xcode project with a `make.sh`, **not a Swift package**, and has **no LICENSE file**. The earlier spike's `.package(url:)` failed with "`/Package.swift` doesn't exist".
  - Its API has sequential download, file priorities and first/last-piece priority, but **no piece deadlines and no have-piece check**, which seeking needs.
  - So libtorrent has to be compiled either way.
- **Decision:** compile libtorrent **v2.1.2** (latest tag) from `arvidn/libtorrent` and write our own small Objective-C++ wrapper, `TorrentKit`, exposing only: add magnet, file list, select one file, piece deadlines, have-piece, status, remove.
- **Rejected:** forking XITRIX's wrapper (large API we don't use, no license, still needs the two missing methods).
- **Manual step outside the repo:** `brew install cmake boost` on this Mac (cmake 4.5.0, Boost 1.92). Needed only to rebuild TorrentKit, not to build the app.
- **Cost:** a build script to maintain; rebuild when updating libtorrent.

## D24. VLCKit 4 (alpha) via Swift Package Manager instead of MobileVLCKit 3

- **When:** 2026-11-19 (user approved A2). Changes D21's choice of MobileVLCKit 3.
- **Decision:** use the official VLCKit 4 Swift package (`code.videolan.org/videolan/VLCKit`, latest tag `4.0.0-a26`, binary built 2026-11-09).
- **Why:** plain SPM (no manual framework, no CocoaPods), and VLCKit 4 supports Picture in Picture, so torrent playback may get PiP after all (to verify in Phase 4).
- **Rejected:** MobileVLCKit 3.7.5 (stable, but a ~230 MB manual download, no SPM, no PiP).
- **Cost:** alpha API may change between tags; pin an exact tag.

## D25. TorrentKit is shipped as one prebuilt xcframework

- **When:** 2026-11-19
- **Decision:**
  - `TorrentKit/build.sh` builds libtorrent with CMake for iOS device and simulator (arm64, iOS 26), compiles the wrapper with the same defines, merges both into `libTorrentKit.a`, and packs an `.xcframework` whose only public header is `TorrentKit.h` (plus a module map linking `c++`).
  - libtorrent settings: DHT on; Local Service Discovery, UPnP and NAT-PMP off (no Local Network prompt); random listen port; upload cap set by the app; `TORRENT_HAVE_MMAP=0`.
  - Alerts are off; the Swift side will poll status and have-piece. (Simple; switch to alerts if polling shows up in battery use.)
- **Why:** the app then needs no Boost or libtorrent headers to build. Keeps "builds with Xcode alone" (D9) once the xcframework is in the repo.
- **Result:** builds cleanly; xcframework is 31 MB (15 MB per slice).
- **Open:** whether to commit the 31 MB binary or rebuild it locally (decide when moving out of the spike).

## D26. Phase 0 spike app: a separate throwaway Xcode project

- **When:** 2026-11-19
- **Decision:**
  - `scratch-spike/Spike.xcodeproj` (hand-written, same format as the app, Swift 6 + MainActor default) links `out/TorrentKit.xcframework` and VLCKit `4.0.0-a26` (exact pin).
  - On launch it adds a public-domain torrent (Sintel, or a magnet passed as a launch argument), serves the chosen file on `http://127.0.0.1:<port>/stream.<ext>`, plays it in VLCKit, and logs player state, peers and speed every 2 s.
  - The spike's `TorrentEngine.swift` and `LocalStreamServer.swift` are written in the shape planned for Phases 2–3 so they can move into the app after review instead of being rewritten.
  - The earlier spike's `Package.swift` / `Sources/` (pointing at XITRIX's repo, which isn't a package) were deleted.
  - TorrentKit classes are marked `NS_SWIFT_SENDABLE`: libtorrent's handle and session calls are thread-safe, so Swift 6 can pass them between actors without wrappers.
- **Why:** the exit criterion of Phase 0 is "plays in the simulator while still downloading"; that needs a real iOS app, and keeping it out of `FreeHub.xcodeproj` keeps the app untouched until the approach is proven.
- **Rejected:** adding spike code to the FreeHub target temporarily (risk of leftovers in the app).
- **Cost:** a second project to delete after Phase 0.

## D27. Phase 0 passed: torrent plays in VLCKit from the loopback server while downloading

- **When:** 2026-11-19
- **Result (iPhone 17 Pro simulator, iOS 27.2, Mac's Wi-Fi):**
  - Sintel (`08ada5a7…`, `Sintel/Sintel.mp4`, 129 MB, 128 KB pieces): metadata, then video playing at about 8 s after launch.
  - VLC's requests: `bytes=0-`, then the last 600 KB (MP4 index at the end; prioritizing the tail at open was needed), then `bytes=48-`. All answered as 206 by the loopback server.
  - 17–39 peers, 2–3.9 MB/s. The whole file finished in about 45 s; peers then dropped to 0, as expected once nothing is left to download. Playback continued.
  - Screenshot confirmed real frames.
- **Fixes needed on the way:**
  - libtorrent 2.1 renamed `torrent_info::files()` to `layout()`.
  - libtorrent links `SystemConfiguration` (network-change notifier); added to TorrentKit's module map, so the app links it automatically.
- **Size:** VLCKit's iPhone slice is 44 MB (simulator slice 96 MB). TorrentKit adds about 15 MB before linker stripping. The SPM download itself is a 910 MB zip, cached once per Mac.
- **Swift 6:** the engine actor, the `Sendable` server and the SwiftUI view compiled with no concurrency errors under the app's settings.
- **Not tested yet (later phases):** seeking, MKV/HEVC/DTS/AC3, embedded subtitles, a real Torrentio stream, dead torrents, a real iPhone, mobile data, PiP with VLCKit 4.

## D28. Phase 1: torrent data plumbing in `Core/` (no dependencies)

- **When:** 2026-11-20
- **Decision:**
  - **`Core/Addons.swift`:** streams now decode `fileIdx`, `sources` and `behaviorHints.filename` (previously dropped). `StreamItem.torrent` returns a `TorrentRef` when `infoHash` is valid.
  - **`Core/Torrent.swift` (new):**
    - `TorrentRef`: hash lowercased and required to be 40 hex chars (v1); trackers taken from `tracker:` entries in `sources`, `dht:` entries skipped (DHT is always on); four well-known public UDP trackers used when an add-on lists none.
    - `magnet`: `xt`, `dn` (filename) and `tr` values percent-encoded with RFC 3986 unreserved characters only.
    - `selectFile`: `fileIdx` if it exists in the torrent, else a file whose name matches `filename` (case-insensitive), else the largest file with a video extension; nil if no video.
    - `ByteRange.pieces` (byte range → piece indices) and `ByteRange.parse` (HTTP `Range`: `a-b`, `a-`, `-n`; end clamped to file size; multi-range, malformed and out-of-range → nil, i.e. 416).
  - The spike's own `parseRange` and piece math get replaced by these in Phase 3.
- **Tests:** `LogicTests/main.swift` gained checks for Torrentio-shaped decoding (with and without `fileIdx`, with `sources`), short/non-hex hashes, magnet text, file selection (index, bad index → filename, largest video, no video), piece boundaries, and Range parsing including malformed headers. A mutation run (breaking the clamp and the largest-file pick) made 2 checks fail, so the checks bite.
- **Verified:** `LogicTests/run.sh` passes; the app builds with no warnings; `FreeHubTests` passes. No UI change.
- **Rejected:** lossy decoding of `fileIdx` (string or number). Torrentio sends numbers; add it if an add-on sends strings.
- **Cost:** a stream whose `fileIdx` has the wrong JSON type would fail that add-on's whole stream list (same as any other wrongly typed field today).

## D29. Commit the TorrentKit xcframework to the repo

- **When:** 2026-11-20 (user's choice, after the options were explained)
- **Decision:**
  - `TorrentKit/` in the repo holds `include/TorrentKit.h`, `TorrentKit.mm`, `build.sh` and the built `TorrentKit.xcframework` (31 MB; 15 MB per slice), which is committed.
  - `build.sh` now takes no arguments: it pins `LIBTORRENT_TAG=v2.1.2`, clones it into `TorrentKit/.build/` (git-ignored) if missing, refuses a checkout at another tag, and writes the xcframework next to itself. A clean build takes 85 s on this Mac.
  - Rule: after any change under `TorrentKit/` or to the tag, rerun `build.sh` and commit the new xcframework with it.
- **Why:** a fresh clone still builds with Xcode alone (D9). Release builds use the exact tested binary, which also suits the later plan to let other people download the app from a website (builds happen on one machine; users get the finished app).
- **Rejected:** rebuilding on every Mac (needs Homebrew + cmake + Boost and ~5 min before the first build; a newer Boost/cmake can break or change it).
- **Cost:** about 31 MB of git history per committed rebuild; the binary can drift from the source if the rule is forgotten.

## D30. Phase 2: `TorrentEngine` in the app, and streaming tuning found by measuring

- **When:** 2026-11-20
- **Decision:**
  - **Linking:** `FreeHub.xcodeproj` links `TorrentKit/TorrentKit.xcframework` (app target only).
  - **Location:** `FreeHub/Streaming/TorrentEngine.swift`, outside `Core/`, so `LogicTests/run.sh` (macOS, no TorrentKit) is untouched.
  - **API:** `open(TorrentRef) -> TorrentFile`, `waitForBytes(_:_:)`, `status(_:) -> TorrentStatus` (peers, seeds, speed, share of the 30 MB read-ahead already downloaded), `close(_:)`, and `clearCache()` for launch.
  - **Behavior:**
    - one session, created on first use;
    - an already-open torrent is reused (season packs: one torrent, a file per episode);
    - 30 s metadata timeout → `noPeers`;
    - refuses to start if free space is below file size + 1 GB;
    - data in `Caches/Torrents/<infoHash>/`, deleted on close and on any failure;
    - head (10 MB) and tail (2 MB) requested at open.
  - **Errors** (`TorrentError`) carry user-facing messages for the player alert.
- **Tuning (each step measured on the simulator with Sintel, seek to 50% after ~16 s):**
  1. **First version:** seek took 14–25 s to resume. A temporary TorrentKit debug call showed each 128 KB urgent piece split over 8 different peers at 20–90 KB/s, so a piece waited for its slowest block.
  2. **Tried top priority for the whole 30 MB read-ahead window:** made it worse (24.8 s). Every peer's queue filled with window pieces, so libtorrent's urgent-piece logic had no free fast peer. **Reverted.**
  3. **libtorrent settings in TorrentKit:**
     - `request_queue_time` 3 → 1 s, so urgent blocks don't wait behind seconds of ordinary requests at a slow peer;
     - `request_timeout` 60 → 5 s and `piece_timeout` 20 → 5 s, so a stuck block moves to another peer;
     - `strict_end_game_mode` off.
     Result: seeks 2.4–14 s; still uneven.
  4. **Bug found with the debug call:** during a seek, VLC's old and new connections overlap. Each saw the other's position as a seek and cleared all deadlines, so the urgent pieces sat unrequested for 10+ s. **Fix:** `waitForBytes` re-asserts its deadlines every second while waiting.
- **Result after cleanup (5 runs):**
  - **Seek → playing again:** 4–8 s.
  - **Launch → first frame:** 17–22 s. That's 6–7 s for metadata plus 10–16 s to start. The first pieces of a fresh torrent still take ~6 s, because libtorrent can't spot stalled urgent blocks until it has timed a few pieces.
  - The debug call and the window-priority method were removed afterwards.
- **Verified:** app builds with no warnings; `LogicTests` and `FreeHubTests` pass; the spike runs on the app's own `Torrent.swift` and `TorrentEngine.swift` (symlinked), not copies.
- **Not verified:** popular Torrentio torrents (bigger swarms), real iPhone, mobile data, MKV.
- **Open for Phase 7:**
  - Start-up time. The Phase 0 run (default libtorrent settings) started in about 8 s, but that's one run on a different swarm, so it's unclear whether `request_queue_time` = 1 slows the start. Measure on real streams.
  - VLC 4 alpha sometimes reported a wrong `time` right after a seek (`position` was right).
  - Seeding: `upload_rate_limit` is 100 KB/s while watching (§11 default).

## D31. Phase 3: loopback stream server in the app

- **When:** 2026-11-20
- **Decision:** `FreeHub/Streaming/LocalStreamServer.swift`, built from the spike's version, on `Network.framework` with no dependency.
  - **Binding:** only `127.0.0.1`, random port. The URL is `http://127.0.0.1:<port>/<infoHash>/<fileIdx>.<ext>`; the extension helps VLC pick a demuxer.
  - **Methods:** `GET` and `HEAD` only (else 405); any other path → 404; malformed request line → 400.
  - **Ranges:** parsed by the tested `ByteRange.parse`. No `Range` → 200 with the whole file; valid → 206 with `Content-Range`; unsatisfiable → 416 with `Content-Range: bytes */<size>`. Always `Accept-Ranges: bytes`, `Content-Type` from the extension, `Connection: close`.
  - **Body:** sent in 256 KB chunks, each after `TorrentEngine.waitForBytes`, from one file handle per request.
  - **Hang-ups:** while sending, a 1-byte receive runs alongside the body and ends the request as soon as the player closes the connection.
  - **Stop:** `stop()` cancels the listener and every open request.
  - **One server per played file:** created when playback starts, stopped when the player closes.
- **Why:** a closed connection doesn't change `NWConnection`'s state (it stays `.ready`). The first version watched the state, so an abandoned request kept polling for unwanted pieces, and kept re-asserting their deadlines (D30), which pulled the download away from the playhead.
- **Changed from the plan (§5 Phase 3):** the plan had one shared server for all open torrents, started with the first and stopped with the last. With one player at a time, a server per file is simpler and has the same effect.
- **Verified** (spike, via `curl` from the Mac, which shares the simulator's loopback):
  - HEAD → 200 with the right length; `bytes=0-99` → 206, and the bytes are the real MP4 header (`ftypisom`);
  - `bytes=-10` → 206 10 B; past the end → 416; wrong path → 404; POST → 405;
  - a 9 MB request abandoned after 2 s → its task logged `CancellationError` within 1 s. Before the fix: nothing, it kept waiting;
  - VLC played and seeked (07:25 after a 50% seek) while these ran;
  - app builds with no warnings; `LogicTests` and `FreeHubTests` pass. The temporary log line was removed afterwards.
- **Also:** `scratch-spike/` is now in `.gitignore` (several GB of build output).
- **Cost:** none new.

## D32. Phase 4: VLCKit player with native-style controls

- **When:** 2026-11-20
- **Decision:** `FreeHub/Views/Watch/TorrentPlayerView.swift`. VLCKit `4.0.0-a26` (exact pin) is added to `FreeHub.xcodeproj` as a Swift package (A2).
  - **Model (`TorrentPlayback`, `@Observable`):**
    - runs engine → loopback server → `VLCMediaPlayer`, and always closes the download when it finishes, fails or is dismissed;
    - polls VLC 4×/s (swarm status 1×/s) instead of using VLC's delegate, which keeps all state on the main actor;
    - "stalled" means the playhead hasn't moved for 1 s while not paused by the user, and shows the spinner;
    - VLC state `.error` → failure message; `.stopped` after playback → ended.
  - **Controls (designed with `apple-design`, `impeccable`, `emil-design-eng`; Operate mode, so the familiar AVKit layout comes first):**
    - **Top:** close (top-left); Audio & Subtitles menu, using native inline pickers with checkmarks and "Off" for subtitles; a PiP button only when VLC offers PiP. All are system Liquid Glass circle buttons (`.buttonStyle(.glass)`).
    - **Center:** −10 s, play/pause (SF Symbol replace transition), +10 s. 64 pt targets with a press scale and a soft shadow so the white glyphs read over bright video.
    - **Bottom:** scrubber (seeks on release), elapsed and remaining time in monospaced digits, swarm line "36 peers · 2.3 MB/s".
    - **Waiting:** spinner with "Connecting to peers…", then "Buffering · 34 peers · 2.2 MB/s"; visible even when the controls are hidden.
    - **Hiding:** controls hide 3 s after frames start playing. Tapping the video toggles them; they stay up while paused or scrubbing. The only motion is a 200 ms ease-out opacity fade, so Reduce Motion is respected without extra code.
    - **Chrome:** status bar and home indicator hide with the controls; the screen stays awake while the player is open; the player is always dark. Top and bottom gradient scrims sit behind the bars for legibility, as AVKit does.
- **Verified** (iPhone 17 Pro simulator, the real `TorrentPlayerView` hosted by the spike, with frame-by-frame screenshots):
  - connecting → buffering with live peers and speed → controls with time (`0:02` / `-14:45`) → controls hide after 3 s → video plays;
  - app builds with no warnings; `LogicTests` and `FreeHubTests` pass.
- **Bugs found in that check and fixed:**
  - Controls vanished the moment playback started. VLC reports `isPlaying` as soon as `play()` is called, so the hide timer had already run during connecting. The timer is now keyed on the playing phase.
  - The speed read "Zero kB/s"; now "0 bytes/s".
  - The peers line showed twice while buffering; the bottom copy now hides while the spinner shows it.
- **Picture in Picture: wired, but not available in the simulator.** VLC's log says "Picture In Picture isn't supported" even with the `.playback` audio session and the `audio` background mode. The button only appears when VLC offers PiP, so nothing breaks either way. **To check on a real iPhone (Phase 6).**
- **Not verified on the simulator** (no tap tool, see D17): pause/play, ±10 s, scrubbing, the tracks menu, closing, landscape layout, Dynamic Type sizes, MKV with several audio/subtitle tracks. These are covered by the Phase 6 device test.
- **Rejected:**
  - VLC's delegate, which calls back off the main actor and needs isolation bridging; polling is enough at 4×/s.
  - A title or filename in the controls, which AVKit doesn't show and the user just picked.
  - Double-tap-to-skip, not requested (YAGNI).
- **Cost:** VLCKit adds about 44 MB to the app on iPhone (D27). The SPM download (910 MB) is cached per Mac.

## D33. Phase 5: torrent streams playable from the Watch flow, behind a Settings toggle

- **When:** 2026-11-20
- **Decision:**
  - **Settings › Torrent Streaming** (new section, after Library):
    - "Play Torrent Streams", **off by default**;
    - "Wi-Fi Only", off by default and disabled until streaming is on;
    - the footer says pieces are uploaded to others, your IP is visible to everyone sharing the file, it uses mobile data unless Wi-Fi Only is on, and the download is deleted on close.
    - Stored with `@AppStorage` (keys in `FreeHub/Streaming/TorrentSettings.swift`), not SwiftData, so no schema change (A3 not needed).
  - **`StreamsView`:**
    - direct `https` streams still open in AVKit (unchanged);
    - torrent streams open `TorrentPlayerView` full screen when the setting is on;
    - when it's off, the row stays disabled with "Torrent stream. Turn on Torrent Streaming in Settings to play it.";
    - enabled torrent rows show "Torrent · <filename>" when the add-on gives one;
    - streams that are neither playable nor torrents keep a generic "can't be played" hint;
    - player errors reuse the existing "Can't Play This Stream" alert.
  - **Wi-Fi Only:** checked once when a torrent is tapped (`NWPathMonitor`, first path update, resumed exactly once). On cellular, the alert explains why.
  - **Launch:** `FreeHubApp` calls `TorrentEngine.clearCache()` to remove leftovers from a crash or a killed app.
  - **Identity:** `TorrentRef` is `Identifiable` (hash + file index, or filename), since one torrent can hold several episodes.
- **Verified end to end on the iPhone 17 Pro simulator, with the real app and no third-party service:**
  - **Setup:** a throwaway local Stremio add-on (Python, `127.0.0.1:8765`) serves one title, Sintel, whose only stream is torrent-only like Torrentio's (`infoHash`, `sources`, `behaviorHints.filename`, no `fileIdx`, so the filename fallback was exercised).
  - **Driver:** a throwaway XCUITest in `scratch-spike/`, controlling FreeHub by bundle ID on a fresh install.
  - **Steps:** install add-on → open title → row disabled with the hint → Settings toggle on (Wi-Fi Only becomes enabled) → row enabled with "Torrent · Sintel.mp4" → tap → "Connecting to peers…" → playing (22 peers, 2.1 MB/s, −14:47) → Pause → Play icon → Close → back on the list. **Passed in 68 s**; screenshots checked.
  - **This run also verified the taps D32 couldn't check:** pause, and close.
  - The 129 MB download was deleted on close. An **empty** `Caches/Torrents/<hash>/` folder remained, probably recreated by libtorrent's asynchronous removal after our delete; the launch cleanup removes it.
  - App builds with no warnings; `LogicTests` and `FreeHubTests` pass.
- **Rejected:**
  - Hiding torrent rows entirely while the setting is off. Showing them disabled with the reason tells the user the feature exists and where to turn it on.
  - Watching the network continuously for Wi-Fi Only. One check at tap time is enough; a switch to cellular mid-playback isn't caught.
- **Not verified:** the Wi-Fi Only refusal path (the simulator has no cellular), a real iPhone, a real Torrentio stream.

## D34. Fix: detail page pushed off-screen by wide backdrops

- **When:** 2026-11-20 (reported by the user with a screenshot of a series page)
- **Symptom:** on some titles the whole detail page (poster, description, season picker, episode rows) was wider than the screen and cut off on the left.
- **Root cause:** `PosterImage` (`Views/Watch/WatchView.swift`) used `scaledToFill()` and reported the scaled image's size. The detail hero gives it only a height (300 pt), so a backdrop wider than the screen at that height made the hero wider than the screen. The page's `VStack` took that width, and the `ScrollView` centered it past the left edge.
  - It wasn't specific to series: any title whose backdrop is wide enough breaks, movies included.
  - Poster cards were unaffected because they set both width and height.
- **Fix (in the shared view, not the hero):** `PosterImage` is now `Color.clear` (takes exactly the offered size) with the `AsyncImage` in an overlay, clipped. The image's fill size never reaches layout. No call site changed.
- **Verified:**
  - Reproduced first with a throwaway UI test (local add-on: a series and a movie with a 3000×600 backdrop). Before the fix the description started at x = −529 for both and the episode row at −487, so the test failed.
  - After the fix the same test passes, and screenshots show both pages fitting the screen.
  - Builds with no warnings; `LogicTests` and `FreeHubTests` pass.
- **Cost:** none.

---

## D35. Player: tap fix, swipe-down to close, brightness/volume swipes (2026-11-20)
- **Bug:** tapping the video didn't bring the controls back on the iPhone. Cause: VLC's video view takes touches itself, so the tap gesture attached to it never fired. Fix: a transparent touch layer above the video owns all player gestures.
- **Portrait:** a downward swipe that starts in the middle third of the width drags the video down; release past 120 pt (or a fast flick) closes the player, otherwise it springs back.
- **Landscape:** vertical swipes on the left third set screen brightness, on the right third the system volume. A swipe the full screen height covers the whole range. A small glass HUD at the top shows the level.
- **Volume:** iOS has no public API to set the system volume except MPVolumeView's slider. A 1-pt, nearly invisible MPVolumeView sits in the player; it also hides the system volume HUD while the player is open. Rejected: VLC's own player volume (doesn't move the system volume, so the hardware buttons and the swipe would disagree).
- **Not done:** brightness isn't restored on close (same as other players; iOS resets it on lock). A swipe that starts on a visible control button goes to the button.
- **Check:** throwaway `PlayerGestureUITests` on the simulator: controls hide, a tap shows them, a swipe down from the middle closes the player (screenshots). Brightness and volume swipes need a real device.

## D36. Fix: Settings sheet didn't follow the Appearance picker until closed (2026-11-20)
- **Bug:** changing Appearance in Settings recoloured the app behind the sheet, but the sheet itself kept the old theme until it was closed.
- **Cause:** `preferredColorScheme` was set only at the app root; an open sheet doesn't take the root's new value. Setting it on the sheet too fixed Light/Dark, but SwiftUI never resets a sheet when the value becomes nil, so switching back to System left it stuck.
- **Fix:** `SettingsView` sets `preferredColorScheme` itself and turns System into the system's actual scheme, read from the screen's trait collection (the app's override doesn't change it).
- **Check:** throwaway `AppearanceUITests` with the simulator in light and in dark mode: Dark, Light, then Dark → System; the open sheet matched every time.

## D37. Detail page: backdrop below the bars, no fade behind the title (2026-11-20)
- **Ask:** the backdrop ran under the status bar and navigation bar, so its top was cut off; remove the translucent fade the title sat on.
- **Change:** `MetaDetailView` no longer ignores the top safe area, so the backdrop starts below the bars. The fade-to-background gradient is gone. The title and year now sit beside the poster, below the backdrop, so they stay readable without it. The poster still overlaps the backdrop's bottom edge.
- `PosterImage` gained `cornerRadius` (default 12); the full-width backdrop uses 0.
- **Check:** `DetailLayoutUITests` (series with a 5:1 backdrop, and a movie) passes; screenshots show the backdrop under the bars and the title clear of it.

## D38. Detail page top bar: Liquid Glass instead of the frosted band (2026-11-21)
- **Ask:** the bar showed a frosted, translucent band once content scrolled under it; make it Liquid Glass.
- **Cause:** that band is iOS 26's default scroll-edge effect, a blur that sits behind the bar. The glass is only on the bar's controls.
- **Change:** `MetaDetailView` hides the top scroll-edge effect, so content scrolls clear under the bar. The title moved into its own glass capsule (a principal toolbar item with `.glassEffect()`; the system's shared toolbar background is hidden for it so the glass isn't doubled), matching the glass back button. Only this page; other screens keep the system default.
- **Trade-off:** the status bar (time, battery) sits directly on the backdrop when scrolled; on a very busy or white image it's less legible.
- **Check:** `DetailLayoutUITests` passes; screenshots at rest and after a short scroll show no frosted band and both glass elements refracting the backdrop.

## D39. Watch: collapsing title into a glass capsule, glass bar, IMDb Ratings add-on by default (2026-11-21)
- **Title animation:** the Watch tab now draws its own big "Watch" heading as the first row of the catalog list. Once the list scrolls 44 pt, the heading fades and a glass "Watch" capsule materializes in the bar (opacity + scale 0.9→1 + blur 4→0, critically damped spring, 0.35 s), and reverses on scroll back. The capsule always occupies the title slot and animates its own visibility, because an empty slot brings back the system's plain title (seen in testing: the title showed twice). Rejected: the native large title, which can't be restyled as glass.
- **Glass bar:** same as the detail page (D38): the top scroll-edge blur is hidden, so posters scroll clear under the glass capsule and the glass Add-ons button. Empty and search states show the capsule from the start.
- **IMDb Ratings add-on (https://imdbratings.kgenovz.com/manifest.json):** installed once per device at launch by `AddonStore.installDefaults()`, placed first in the list. It only provides "streams": one row per title, "IMDb Rating · 7.4/10 (3,807 votes)", which opens IMDb. Being first, that row leads every stream list. Removing it is respected (a done-list in UserDefaults); a failed install (offline) retries next launch. It only answers for IMDb (`tt…`), Kitsu and TMDB ids, which Cinemeta and Torrentio use.
- **Side effect:** a fresh install now has one add-on, so Watch shows "No Catalogs" instead of "No Add-ons". That screen gained the same "Add an Add-on" button.
- **Not done:** the rating isn't shown on posters or the detail page; it lives in the stream list, as in Stremio.
- **Check:** throwaway `WatchTitleUITests` on a fresh install: IMDb Ratings installed and listed, big heading at rest, glass capsule after scrolling, IMDb row first on Sintel's streams (test add-on now uses Sintel's real id tt1727587). `FreeHubTests` and `LogicTests` pass.

## D40. Player: drag the whole player down to dismiss (portrait) (2026-11-21)
- **Ask:** the player should be draggable by a swipe down anywhere around the middle of the screen's width, in portrait.
- **Track phase:** the whole player (video, controls, buffering overlay) follows the finger 1:1 and shrinks up to 20%; the black backdrop fades with the same drag progress, revealing the stream list behind (`presentationBackground(.clear)`). One value (`dismissOffset`) drives all three, so they never drift apart. Upward past the start is clamped.
- **Where:** a vertical, downward swipe that starts in the middle half of the width (was the middle third). It's a simultaneous gesture on the player, so a swipe that starts on a visible control (e.g. the play button) still drags; it uses global coordinates because the player moves under the finger.
- **Release:** dismiss past 20% of the screen height or on a flick faster than 700 pt/s. The dismiss spring is seeded with the finger's velocity (no seam), then the cover closes without its own slide-down (animations disabled, the player is already off-screen). Otherwise it springs back with a small bounce (0.15, the drag applied force).
- Landscape is unchanged (brightness/volume swipes, no dismiss).
- **Check:** throwaway `PlayerGestureUITests`: a short slow drag springs back (player still open, full size), a swipe starting on the play button closes the player and lands on the stream list.

## D41. Player: skip icons spin a full turn on tap (2026-11-21)
- **Ask:** tapping skip ±10 s spins its icon 360° around its centre as tap feedback: clockwise forward, counter-clockwise back; ease-out, about 300–400 ms.
- **Change:** each button counts its taps; the icon's rotation is taps × 360° (back: × −360°), animated with ease-out 0.35 s. Counting turns instead of resetting to 0 means a fast second tap continues from where the icon is, without snapping back. Rotation is a transform, so it costs no layout. The press-scale from `PressableSymbolStyle` still applies on top.
- **Reduce Motion:** no spin (the press-scale feedback remains).
- **Check:** builds with no warnings. The spin itself is not verified on screen (needs a recording on the device).

## D42. Player: only the skip arrow spins, the "10" stays still (2026-11-21, refines D41)
- **Ask:** same spin as D41, but the "10" must not rotate, only the arrow outline.
- **Change:** `SkipIcon` stacks the plain `goforward`/`gobackward` arrow (rotates) under a fixed "10" text. The "10" (semibold, 0.48× the symbol size, 5% lower) was matched to Apple's `goforward.10` by rendering both side by side on the Mac. The symbol's box includes the arrowhead, so the ring's centre is 53.5% down; the rotation pivots there (anchor 0.496, 0.535). Without that it wobbles. Size follows Dynamic Type (`@ScaledMetric` relative to `.title`).
- **Rejected:** SF Symbols' built-in `.rotate` symbol effect: its duration and easing can't be set to ease-out 0.35 s.
- **Check:** renders at 0/90/180/270° show the ring turning in place around a still "10". Builds with no warnings. The motion itself still needs a look on the device.

## D43. Player: buffering spinner waits 0.5 s and cross-fades with the transport (2026-11-21)
- **Problem (from an animation review of the player):** a stall swapped the transport buttons for the spinner on the same frame and swapped back the instant playback resumed; a weak swarm made it flicker. The "Connecting" overlay also vanished on the frame the video appeared.
- **Change:** `showWaiting` follows `playback.isWaiting` with a lag: "Connecting" shows at once, a mid-play stall only after it has lasted 0.5 s (short hiccups never show). It fades in over 0.2 s and out over 0.15 s, ease-out, opacity only (fine under Reduce Motion). The transport cross-fades the other way and can't be tapped while hidden. The debounce is a `task(id:)`, so a stall that ends inside 0.5 s cancels it.
- **Deliberately unchanged (same review):** scrubber and time labels jump on seek (data you read); peers/speed text stays static; the brightness/volume bar appears instantly (swipe feedback); system menus, PiP and rotation keep iOS's own motion; controls fade, play/pause swap, press scale, skip spin and drag-to-close were already right.
- **Check:** builds with no warnings; `PlayerGestureUITests` passes (connect → play → transport → close). The fade timing itself needs a look on the device.

## D44. App-wide motion: poster zoom, and fades where content popped in (2026-11-21)
From an animation review of the whole app (built as the review proposed; rejected candidates stay unanimated on purpose):
1. **Poster → title page zoom:** catalog and search posters are `matchedTransitionSource`s, and `MetaDetailView` opens with `.navigationTransition(.zoom)`: the page grows out of the tapped poster and shrinks back into it on swipe-back. Same speed as the old push and interactive; iOS handles Reduce Motion. If the same title is in two rows, iOS picks one of the two posters as the source.
2. **Title page details:** the description, season picker and episodes fade in together (0.2 s ease-out) when the add-on answers, instead of popping in on one frame.
3. **Stream list:** fades in (0.2 s ease-out) when streams arrive. Only the List's opacity is animated (`.animation(_:body:)`), so List's own row insert animations stay off.
4. **Season switch:** the episode list cross-fades (0.15 s ease-out; faster than #2 because the user triggered it).
- **Not animated, by decision:** search results (typing-driven), catalog loading boxes → posters (images already fade, same size), the light/dark switch (needs UIKit, rare), system tab/scroll/row motion, add-on installed (haptic covers it).
- **Check:** builds with no warnings; `DetailLayoutUITests` (open title, back) and `WatchTitleUITests` (Watch → title → streams) pass; the stream list renders fully after the fade. The motion itself needs a look on the device.

## D45. Watch title: scroll-driven flight into the glass capsule (2026-11-21, replaces D39's fade)
- **Ask:** instead of the big "Watch" fading while a capsule appears, the title itself should travel into the bar (a shared element transition), driven by scroll.
- **Change:** scroll progress p = scrolled / 60 pt (0…1, clamped, so state stops changing once landed). At p the big title moves p of the way from where the list has carried it to the bar's "Watch" text and scales p of the way to its size; at p = 1 it sits exactly on the bar's text. The landing spot is measured (`onGeometryChange` on the bar text); the transform is computed in `visualEffect` (transform + opacity only). The big title fades out over 75–90% of the flight; the glass capsule forms over 80–100% (opacity, scale 0.9→1, blur 4→0). Scrolling back reverses it frame by frame; a scroll can be caught mid-flight.
- **Search field:** the first part of a scroll collapses the search field; the flight starts after that (contentOffset doesn't move while the drawer collapses).
- **Reduce Motion:** no flight; the big title and capsule cross-fade (0.2 s) at the end of the range.
- **Fixed during testing:** the first version faded the big title over the same range as the capsule formed, so both were half-visible together ("VWatch"); the fade now ends earlier.
- **Check:** `WatchTitleUITests` holds the scroll at 70/85/100/110/130 pt: screenshots show the title rising, shrinking and centring, then the capsule. Builds with no warnings. The 1:1 feel needs a look on the device.

## Open items

1. **Torrent streaming:** Phases 0–5 done (D27, D28, D30–D33), uncommitted. Next: **Phase 6, your iPhone test** (Personal Team signing; Torrentio on Wi-Fi and on mobile data; seek, switch subtitles/audio on an MKV, lock 30 s; check whether the PiP button appears and works; report time to first frame and stalls). Then Phase 7 (tuning from your reports, README update).
2. **Open defaults for torrent streaming** (`torrentfunctionality.md` §11):
   - upload cap 100 KB/s,
   - Wi-Fi-only toggle included,
   - refuse to start when free space is below file size + 1 GB,
   - delete data when the player closes,
   - no VLCKit fallback for https MKV yet.
3. **GitHub repo:** deleted. If it's recreated, run `git remote remove origin` first, or reuse the same name, then push.
4. **Uncommitted README fix:** "Flutter app (not in this repo)" is edited but not committed.
5. **README Run steps:** they don't yet say that other people must change the bundle identifier before installing on a real iPhone.
6. **Leftover FMHY references** after D18:
   - the "Catalog Source: FMHY" link in Settings › About;
   - imported sites with no `source` field are labeled FMHY (`SiteSource.fmhy` default in `Library.importFile`).
7. **Not verified yet:**
   - the empty first-launch state on a fresh install,
   - installing an add-on over the network inside the app,
   - playing a stream,
   - taps and gestures (no UI tests),
   - the 5–10 second blank screen on a cold debug launch.
8. **Parent folder cleanup:** `freehub-main/` (Flutter app, uncommitted Flutter add-on code, a local-only git repo) and `~/development/flutter` (about 1–2 GB) are unused. Keep or delete them; this is the user's call.
9. **Distributing the app from a website (raised 2026-11-20):** would reverse D20 (personal use only). Decide before any release:
   - **Route:** iOS doesn't install apps from a website directly. The options are App Store (torrent streaming likely rejected), EU web distribution (strict eligibility), Ad Hoc (100 devices), TestFlight (reviewed, 90-day builds), or a downloadable app file installed through sideloading tools (users re-sign; free accounts every 7 days). Check Apple's current rules first.
   - **Licenses:** a Licenses screen with VLCKit's LGPL notice and a source link, plus libtorrent's and Boost's notices.
   - **Legal exposure:** offering torrent streaming to the public carries more copyright risk for the distributor than personal use.
