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
          {"name":"Torrent","infoHash":"deadbeef"}]}
        """.utf8)
    }
    let broken = Addon(transportURL: "https://broken/manifest.json", manifest: streams.manifest)
    let result = await client.streams([streams, broken, meta], type: "series", id: "tt1:1:2")
    let urls = await requested.urls.sorted()
    check(urls == ["https://broken/stream/series/tt1%3A1%3A2.json", "https://s/stream/series/tt1%3A1%3A2.json"],
          "requested \(urls)")
    check(result.count == 3, "stream count \(result.count)")
    check(result.first?.playableURL?.absoluteString == "https://cdn/x.mp4", "playable url")
    check(result.first?.description == "legacy title", "legacy title -> description")
    check(result.first?.headers == ["Referer": "https://r"], "proxy headers")
    check(result[1].playableURL == nil && result[1].externalLink?.absoluteString == "https://www.youtube.com/watch?v=abc", "ytId")
    check(result[2].playableURL == nil && result[2].externalLink == nil, "torrent not playable")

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
