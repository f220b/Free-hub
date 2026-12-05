// Logic checks for FreeHub/Core, runnable without Xcode:
//   FreeHub-iOS/LogicTests/run.sh
import Foundation

var failures = 0
func check(_ ok: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if !ok() { failures += 1; print("FAIL line \(line): \(msg)") }
}

let metaManifest = """
{"id":"meta.addon","name":"Meta","version":1,"types":["movie","series"],
 "resources":["catalog","meta"],"idPrefixes":["tt"],
 "catalogs":[{"type":"movie","id":"top","name":"Popular"},
   {"type":"movie","id":"search","name":"Search","extra":[{"name":"search","isRequired":true}]},
   {"type":"series","id":"legacy","extraSupported":["search"],"extraRequired":["search"]}]}
"""
let streamManifest = """
{"id":"stream.addon","name":"Streams","version":"2.0.0","types":["movie"],"catalogs":[],
 "resources":[{"name":"stream","types":["movie","series"],"idPrefixes":["tt","kitsu"]}]}
"""
func manifest(_ s: String) -> Manifest { try! JSONDecoder().decode(Manifest.self, from: Data(s.utf8)) }

@MainActor func run() async {
    // URL normalization
    let n = AddonClient.normalizeManifestURL
    check(n(" stremio://a.com/x/manifest.json ") == "https://a.com/x/manifest.json", "stremio scheme")
    check(n("a.com") == "https://a.com/manifest.json", "bare host")
    check(n("http://a.com/cfg=1/") == "http://a.com/cfg=1/manifest.json", "base url w/ config")
    check(n("https://a.com/%7B%22l%22%3A%22en%22%7D/manifest.json") == "https://a.com/%7B%22l%22%3A%22en%22%7D/manifest.json",
          "percent-encoded JSON config kept")
    check(Addon(transportURL: "https://a.com/cfg/manifest.json", manifest: manifest(metaManifest)).baseURL
          == "https://a.com/cfg", "baseURL")

    // supports()
    let meta = Addon(transportURL: "https://m/manifest.json", manifest: manifest(metaManifest))
    let streams = Addon(transportURL: "https://s/manifest.json", manifest: manifest(streamManifest))
    check(meta.manifest.version == "1", "numeric version is lossy-decoded")
    check(meta.supports("meta", type: "movie", id: "tt1"), "meta movie tt")
    check(!meta.supports("meta", type: "movie", id: "kitsu:1"), "prefix mismatch")
    check(!meta.supports("meta", type: "channel", id: "tt1"), "type mismatch")
    check(!meta.supports("stream", type: "movie", id: "tt1"), "resource missing")
    check(streams.supports("stream", type: "series", id: "tt1:1:2"), "resource-level type override")
    check(!streams.supports("stream", type: "movie", id: "yt:abc"), "resource-level prefix override")

    // catalogs
    let flags = meta.manifest.catalogs.map { [$0.searchable, $0.requiresExtra] }
    check(flags == [[false, false], [true, true], [true, true]], "catalog flags \(flags)")
    check(meta.manifest.catalogs[2].displayName == "legacy", "displayName falls back to id")

    // streams(): aggregation, failure skipping, parsing, request URLs
    let requested = Requested()
    var client = AddonClient()
    client.fetch = { url in
        await requested.add(url.absoluteString)
        if url.host() == "broken" { throw AddonError.http(500) }
        return Data("""
        {"streams":[
          {"name":"HD","title":"legacy title","url":"https://cdn/x.mp4",
           "behaviorHints":{"proxyHeaders":{"request":{"Referer":"https://r"}}}},
          {"name":"Trailer","ytId":"abc"},
          {"name":"Torrent","infoHash":"deadbeef"},
          {"name":"Torrentio","title":"Movie.2020.1080p.mkv","infoHash":"08ADA5A7A6183AAE1E09D831DF6748D566095A10",
           "fileIdx":2,"sources":["tracker:udp://t.example:1337/announce","dht:08ada5a7a6183aae1e09d831df6748d566095a10"],
           "behaviorHints":{"filename":"Movie 2020.mkv","bingeGroup":"x"}},
          {"name":"Torrentio","infoHash":"08ada5a7a6183aae1e09d831df6748d566095a10"}]}
        """.utf8)
    }
    let broken = Addon(transportURL: "https://broken/manifest.json", manifest: streams.manifest)
    let result = await client.streams([streams, broken, meta], type: "series", id: "tt1:1:2")
    let urls = await requested.urls.sorted()
    check(urls == ["https://broken/stream/series/tt1%3A1%3A2.json", "https://s/stream/series/tt1%3A1%3A2.json"],
          "requested \(urls)")
    check(result.count == 5, "stream count \(result.count)")
    check(result.first?.playableURL?.absoluteString == "https://cdn/x.mp4", "playable url")
    check(result.first?.description == "legacy title", "legacy title -> description")
    check(result.first?.headers == ["Referer": "https://r"], "proxy headers")
    check(result[1].playableURL == nil && result[1].externalLink?.absoluteString == "https://www.youtube.com/watch?v=abc", "ytId")
    check(result[2].playableURL == nil && result[2].externalLink == nil, "torrent not playable")
    check(result[2].torrent == nil, "short hash rejected")
    let tio = result[3].torrent
    check(tio?.infoHash == "08ada5a7a6183aae1e09d831df6748d566095a10", "hash lowercased")
    check(tio?.fileIdx == 2 && tio?.filename == "Movie 2020.mkv", "fileIdx + filename decoded")
    check(tio?.trackers == ["udp://t.example:1337/announce"], "trackers from sources, dht skipped")
    check(result[4].torrent?.fileIdx == nil && result[4].torrent?.trackers == TorrentRef.fallbackTrackers,
          "no fileIdx, fallback trackers")

    // Magnet
    check(tio?.magnet == "magnet:?xt=urn:btih:08ada5a7a6183aae1e09d831df6748d566095a10&dn=Movie%202020.mkv"
          + "&tr=udp%3A%2F%2Ft.example%3A1337%2Fannounce", "magnet \(tio?.magnet ?? "nil")")
    check(TorrentRef(infoHash: "zz" + String(repeating: "0", count: 38)) == nil, "non-hex rejected")

    // File selection
    let files: [(index: Int, path: String, size: Int64)] = [
        (0, "Movie/sample.mkv", 50), (1, "Movie/Movie 2020.mkv", 900), (2, "Movie/extras.MP4", 1000),
        (3, "Movie/info.nfo", 5000)]
    let ref = TorrentRef(infoHash: String(repeating: "a", count: 40))!
    check(TorrentRef(infoHash: ref.infoHash, fileIdx: 0)?.selectFile(files) == 0, "by fileIdx")
    check(TorrentRef(infoHash: ref.infoHash, fileIdx: 9, filename: "movie 2020.MKV")?.selectFile(files) == 1,
          "bad fileIdx falls back to filename")
    check(ref.selectFile(files) == 2, "largest video, nfo ignored")
    check(ref.selectFile([(0, "a.txt", 1)]) == nil, "no video")

    // Piece math (16-byte pieces, file starts at byte 40 of the torrent)
    let pc = { ByteRange.pieces($0, fileOffset: 40, pieceLength: 16) }
    check(pc(0...7) == 2...2, "inside one piece")
    check(pc(0...8) == 2...3, "spans two pieces")
    check(pc(100...109) == 8...9, "last partial piece")

    // Range parsing (size 1000)
    let r = { ByteRange.parse($0, size: 1000) }
    check(r(nil) == 0...999, "no header = whole")
    check(r("bytes=0-") == 0...999 && r("bytes=10-19") == 10...19, "open + closed")
    check(r("bytes=990-5000") == 990...999, "end clamped")
    check(r("bytes=-100") == 900...999 && r("bytes=-5000") == 0...999, "suffix")
    check(r("bytes=1000-") == nil && r("bytes=5-4") == nil && r("bytes=-0") == nil, "unsatisfiable")
    check(r("bytes=0-1,5-6") == nil && r("items=0-1") == nil && r("bytes=a-b") == nil && r("bytes=1") == nil,
          "malformed")
    check(ByteRange.parse("bytes=0-", size: 0) == nil, "empty file")

    // meta(): lossy releaseInfo, episode sort with specials last
    client.fetch = { _ in Data("""
        {"meta":{"id":"tt1","type":"series","name":"Show","year":2020,"videos":[
          {"id":"tt1:0:1","name":"Special","season":0,"episode":1},
          {"id":"tt1:2:1","title":"S2E1","season":2,"episode":1},
          {"id":"tt1:1:2","title":"S1E2","season":"1","episode":2},
          {"id":"tt1:1:1","title":"S1E1","season":1,"episode":1}]}}
        """.utf8) }
    let m = await client.meta([streams, meta], type: "series", id: "tt1")
    check(m?.releaseInfo == "2020", "year -> releaseInfo")
    check(m?.sortedVideos.map(\.id) == ["tt1:1:1", "tt1:1:2", "tt1:2:1", "tt1:0:1"], "episode order")
    check(m?.imdbRating == nil, "no imdbRating -> nil")
    let rated = try? JSONDecoder().decode(MetaItem.self, from: Data(#"{"id":"tt2","type":"movie","name":"Film","imdbRating":"8.5"}"#.utf8))
    check(rated?.imdbRating == "8.5", "imdbRating decoded")
    let decodeMeta = { (s: String) in try? JSONDecoder().decode(MetaItem.self, from: Data(s.utf8)) }
    let film = decodeMeta(#"{"id":"tt3","type":"movie","name":"F","director":["A","B"],"country":"US"}"#)
    let show = decodeMeta(#"{"id":"tt4","type":"series","name":"S","director":null,"status":"Ended","country":"UK"}"#)
    check(film?.director == ["A", "B"] && film?.country == "US" && film?.status == nil, "movie director/country")
    check(show?.status == "Ended" && show?.country == "UK" && show?.director == nil, "series status/country")
    check(rated != nil && rated?.director == nil && rated?.country == nil && rated?.status == nil, "missing info fields")

    // fetchAddon rejects non-manifests
    client.fetch = { _ in Data(#"{"foo":1}"#.utf8) }
    do { _ = try await client.fetchAddon("a.com"); check(false, "should throw") }
    catch { check(error as? AddonError == .notManifest, "notManifest") }

    // URLTools
    check(URLTools.dedupeKey("http://WWW.A.com/") == URLTools.dedupeKey("https://a.com"), "dedupe key")
    check(URLTools.dedupeKey("a.com/x?y=1") != URLTools.dedupeKey("a.com/x"), "query matters")
    check(URLTools.suggestedName("https://www.github.com/x") == "Github", "suggested name")
    check(URLTools.isValid("https://a.com") && !URLTools.isValid("notaurl") && !URLTools.isValid("ftp://a.com"), "isValid")
    check(URLTools.faviconURL(for: "https://a.com/x", stored: "https://www.google.com/s2/favicons?domain=a.com")?
          .absoluteString == "https://a.com/favicon.ico", "google favicon replaced")

    // ISO dates incl. Python's 6-digit fractions
    check(ISODate.parse("2026-11-13T06:57:08.341734+00:00") != nil, "python iso")
    check(ISODate.parse("2026-11-13T06:57:08.341Z") != nil, "dart iso")
    check(ISODate.parse("2026-11-13T06:57:08Z") != nil, "no fraction")
    let d = Date(timeIntervalSince1970: 1_800_000_000.25)
    check(abs((ISODate.parse(ISODate.string(d)) ?? .distantPast).timeIntervalSince(d)) < 0.001, "round trip")

    // CatalogFile: decode, schema checks, preview, round trip
    let sample = Data(#"""
    {"schemaVersion":1,"categories":[{"name":"Tools","icon":"development"}],"websites":[
     {"name":"A","url":"https://a.example/","category_name":"Tools","date_added":"2026-11-13T06:57:08.341Z"},
     {"name":"A again","url":"http://www.A.example"},
     {"name":"B","url":"https://b.example","tags":["x"]}]}
    """#.utf8)
    do {
        let file = try CatalogFile.decode(sample)
        check(file.websites.count == 3 && file.categories.count == 1, "sample counts")
        let p = file.preview(existingKeys: [URLTools.dedupeKey(file.websites[0].url)])
        check(p.new + p.duplicates == 3 && p.duplicates >= 1, "preview \(p)")
        let again = try CatalogFile.decode(try file.encoded())
        check(again.websites.count == 3 && again.websites[0].categoryName == "Tools", "round trip")
    } catch { check(false, "sample decode: \(error)") }
    check((try? CatalogFile.decode(Data("nope".utf8))) == nil, "invalid json rejected")
    do { _ = try CatalogFile.decode(Data(#"{"schemaVersion":2,"websites":[]}"#.utf8)); check(false, "v2 accepted") }
    catch { check(error as? CatalogFileError == .unsupportedSchema(2), "future schema rejected") }
    do { _ = try CatalogFile.decode(Data(#"{"websites":[]}"#.utf8)); check(false, "no schema accepted") }
    catch { check(error as? CatalogFileError == .missingSchema, "missing schema rejected") }

    print(failures == 0 ? "All logic checks passed" : "\(failures) check(s) failed")
    exit(failures == 0 ? 0 : 1)
}

actor Requested {
    var urls: [String] = []
    func add(_ s: String) { urls.append(s) }
}

await run()
