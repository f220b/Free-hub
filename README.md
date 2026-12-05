# FreeHub for iOS

A personal iPhone app (designed for iPhone 17 Pro, iOS 26) with two halves:

- **Sites:** your own bookmark library of websites, with categories, search and favorites.
- **Watch:** a Stremio-style player. Install add-ons, browse catalogs, and play streams inside the app.

It's a native SwiftUI rewrite of an earlier FreeHub Flutter app (not in this repo), which served as the spec.
The only thing carried over is the JSON backup format, so old backups still import. A fresh install starts empty, with no sites
and no add-ons.

**Personal use only.** It's installed from Xcode and will not be submitted to the App Store.

## Run

1. Install Xcode 26 or later.
2. Open `FreeHub.xcodeproj`.
3. **Simulator:** choose an iPhone 17 Pro simulator and press ⌘R. Run the tests with ⌘U.
4. **Your iPhone:**
   1. Select the **FreeHub** target › Signing & Capabilities, and pick your Personal Team (free Apple ID) or a paid team.
   2. Plug the phone in, choose it as the destination, and press ⌘R.
   3. With a free Apple ID the app stops opening after 7 days. Run it from Xcode again to reinstall. A paid account ($99/year) lasts a year.

There are no package dependencies yet. Logic tests that run without Xcode: `LogicTests/run.sh`.

## What's in it

| Tab | Contents (Flutter equivalent) |
| --- | --- |
| Discover | Stats, category carousel, Jump Back In, Favorites, Recently Added; Settings (gear) and Add Site (+) in the toolbar (Home) |
| Categories | 2-column category tiles; long-press to rename or delete; detail grouped by subcategory (Categories) |
| Watch | Stremio-style add-ons: catalogs, search, title details, seasons/episodes, streams, in-app player (new) |
| Saved | Bookmarks / My Sites segmented (Bookmarks + My Collection) |
| Search | Search tab with Free / Freemium / Open Source scopes (Search) |

How sites work:

- **Adding sites:** add them by hand with **+**, or import a FreeHub JSON backup in Settings. No catalog ships with the app; the FMHY list the Flutter app bundled was removed.
- **Site lists:** swipe to bookmark or delete, long-press for Copy Link and Share.
- **Opening:** sites open in in-app Safari.
- **Settings:** appearance, export, import (with a preview and a duplicate policy), and clearing visit history.

## Layout

```
FreeHub/Core/      Foundation-only: add-on protocol client, backup format, URL rules (tested by LogicTests/)
FreeHub/Models/    SwiftData models + Library (import / export / history), tested by FreeHubTests/
FreeHub/Views/     SwiftUI screens (Sites/, Watch/, SettingsView, Components)
Info.plist         Merged with generated keys: media-only ATS exception, background audio for PiP
torrentfunctionality.md   Implementation plan for in-app torrent streaming (see Roadmap)
```

The project uses Xcode's synchronized folders, so files added under `FreeHub/` or `FreeHubTests/` are
included automatically. Build settings: Swift 6, default actor isolation MainActor, Approachable Concurrency.

## Changes from the Flutter app

- **Tabs:** 6 became 5, because iOS tab bars hold five. Settings moved to a sheet, and Bookmarks and My Collection were merged into Saved.
- **No bundled catalog:** the app starts empty instead of preloading the FMHY list.
- **AMOLED theme dropped:** iOS dark mode is already true black on OLED.
- **Visit history:** stored as `visitCount` / `lastVisited` on each site. Nothing ever read the individual visits.
- **Bugs fixed during the port:**
  - Imports keep original dates.
  - Re-importing only adds missing sites and never overwrites your edits.
  - Duplicate detection ignores scheme, `www.`, letter case and a trailing slash, including repeats inside one file.
  - Backups with a future schema version are rejected.
- **Favicons** come from each site directly instead of Google's favicon service, which saw every domain you viewed.

## Watch / add-ons (today)

- **Protocol:** add-ons follow the [Stremio add-on protocol](https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/protocol.md) and are installed by manifest URL or `stremio://` link. The installed list lives in UserDefaults and isn't included in backups.
- **Defaults:** no add-ons ship with the app. Cinemeta (official catalogs and metadata, no streams) is offered as a one-tap suggestion.
- **Playback:** direct `http(s)` streams play in AVKit, with full screen, AirPlay and Picture in Picture. Add-on request headers (`behaviorHints.proxyHeaders`) are passed through.
  - YouTube and `externalUrl` streams open outside the app.
  - Torrent streams (`infoHash` with no `url`, which is everything Torrentio returns without debrid) are listed but disabled: "Torrent streams can't be played in FreeHub."
- **Formats:** AVPlayer plays MP4, MOV and HLS. MKV and some codecs (for example DTS audio) fail. The app shows the error and offers "Open in Browser".
- **Works today with Torrentio:** configure Torrentio with a debrid service and install the manifest URL it generates. It then returns `https` streams, which play now (MP4 files; MKV hits the format limit above).

## Roadmap: in-app torrent streaming (planned, not built)

Full plan: [`torrentfunctionality.md`](torrentfunctionality.md).

**Goal:** play Torrentio's torrent streams inside FreeHub for free. No Mac, no home server, no debrid. This is the same design Stremio uses on desktop and Android:

1. **libtorrent** inside the app downloads the chosen file's pieces from other people, nearest the playhead first.
2. **A local web server**, bound to `127.0.0.1` only, hands those bytes to the player over HTTP and waits for pieces that aren't downloaded yet.
3. **VLCKit** plays the result, including MKV, HEVC, DTS and embedded subtitles. AVKit stays for direct `https` streams.

**Phases:**

| Phase | Work |
|---|---|
| 0 | Feasibility check |
| 1 | Decode `fileIdx` and add tested helper code |
| 2 | Torrent engine |
| 3 | Local web server |
| 4 | VLCKit player with its own controls |
| 5 | Settings toggle, off by default, and connecting it to the stream list |
| 6–7 | Testing on the simulator and a real iPhone, then tuning |

**Expected limits:**

- No Picture in Picture for torrent streams.
- Start time depends on how many people are sharing the file.
- Heavy on mobile data and battery.
- Your IP address is visible to other peers. A VPN covers this.

**New dependencies:** libtorrent and MobileVLCKit. Each is added only after approval.

## Verification status

Built and tested with Xcode 27.2 on an iPhone 17 Pro simulator (iOS 27.2):

- The app builds with no errors or warnings.
- `FreeHubTests` passes 3/3: re-import, import policy, export round trip.
- `LogicTests/run.sh` passes.
- All five tabs render. Screenshots were checked by eye before the bundled catalog was removed.
- Not tested yet:
  - the empty first-launch state on a fresh install,
  - playing a stream,
  - installing an add-on over the network,
  - taps or gestures (no UI tests).
- Torrent streaming is planned only. None of it is built yet.
