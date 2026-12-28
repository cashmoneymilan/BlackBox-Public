import Foundation

@main struct Weekend {
    @MainActor static func main() async throws {
        await verifyArtwork()
        precondition(ViewerReturn.canResume(leftAt: 1000, now: 1899))
        precondition(!ViewerReturn.canResume(leftAt: 1000, now: 1900))
        precondition(!ViewerReturn.canResume(leftAt: 1000, now: 900))
        let roster = try TVViewer.roster(["_id":"a", "premiumPrefs":["userProfiles":[
            "a":["name":"Owner"], "b":["name":"Reader", "hasPin":true]
        ]]])
        let list = try TVViewer.roster(["_id":"a", "premiumPrefs":["userProfiles":[
            ["_id":"b","name":"Reader","hasPin":true], ["_id":"a","name":"Owner","isMaster":true]
        ]]])
        precondition(roster == list && roster.count == 2 && roster[0].owner && roster[1].locked)
        let main = TVLibrary(roster[0].storage, session:"mock-main")
        let second = TVLibrary(roster[1].storage, session:"mock-second")
        precondition(main.cache != second.cache && main.token != second.token)
        let solo = try TVViewer.roster(["_id":"single"])
        precondition(solo.count == 1 && solo[0].owner)
        print("PASS Stremio profile choices, PIN flag, stable identity and separate progress caches")
        if let path = CommandLine.arguments.dropFirst().first {
            let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
            let records = try JSONSerialization.jsonObject(with: bytes) as! [[String:Any]]
            precondition(records.count == 2)
            for record in records {
                let state = record["state"] as! [String:Any]
                precondition(state["lastWatched"] != nil && state["timeoffset"] == nil && state["lastwatched"] == nil)
                var receiver = Viewer()
                receiver.merge([record])
                precondition(receiver.recent.first?.id == "tt1486217")
                precondition(receiver.history.first?.videoID == "tt1486217:10:4")
                precondition(receiver.history.first?.seconds == 930 && receiver.history.first?.duration == 1500)
                precondition(receiver.history.first?.updated != Date.distantPast)
            }
            print("PASS Apple client resumed Roku episode at 15m30s from offline progress record")
        }
        let json = """
        {"items":[
          {"id":"tt1486217:10:5","type":"series","title":"Episode 5","series":"Archer","episode":5,"season":10,"url":"https://example.invalid/5.mp4"},
          {"id":"tt1486217:10:4","type":"series","title":"Dining with the Zarglorp","series":"Archer","episode":4,"season":10,"url":"https://example.invalid/4.mp4"},
          {"id":"nfl","type":"live","title":"NFL Network","url":"https://example.invalid/nfl.m3u8"},
          {"id":"nfl","type":"live","title":"Repeat","url":"https://example.invalid/other.m3u8"},
          {"id":"nhl","type":"live","title":"NHL Network","url":"https://example.invalid/nhl.m3u8"},
          {"id":"bad","type":"live","title":"Insecure","url":"http://example.invalid/unsafe.m3u8"}
        ]}
        """
        let feed = try JSONDecoder().decode(TVFeed.self, from:Data(json.utf8)).catalogue()
        precondition(feed.items.count == 3 && feed.links.count == 4)
        precondition(feed.items.filter(\.live).count == 2)
        precondition(feed.links["feed:nfl"]?.lastPathComponent == "nfl.m3u8")
        var sports=Viewer()
        let live=feed.items.filter(\.live)
        sports.rememberGrid(live,sound:live[1].id)
        let nextWeekend=try JSONDecoder().decode(Viewer.self,from:JSONEncoder().encode(sports))
        precondition(nextWeekend.gridSound==live[1].id && nextWeekend.restoreGrid(from:feed.items.reversed())==live)
        precondition(nextWeekend.restoreGrid(from:[live[0]])==[live[0]] && Viewer().restoreGrid(from:live).isEmpty)
        print("PASS TV viewer restores NFL and NHL in the saved order with NHL audio and skips unavailable stations")
        let series = feed.items[0]
        precondition(series.videos?.first?.episode == 4)
        precondition(EpisodePolicy.next(in:series,after:"feed:tt1486217:10:4")?.episode == 5)
        precondition(EpisodePolicy.next(in:series,after:"feed:tt1486217:10:5") == nil)
        let archer = MediaItem(id:"tt1486217",type:"series",name:"Archer",videos:[
            Episode(id:"tt1486217:10:4",season:10,episode:4),Episode(id:"tt1486217:10:5",season:10,episode:5)])
        var handoff=Viewer()
        var finished:[String:Any] = ["_id":archer.id,"name":archer.name,"type":archer.type,
            "_mtime":"2026-12-25T10:00:00.345Z","state":["video_id":"tt1486217:10:4","timeOffset":0,"duration":1500000,"flaggedWatched":1]]
        handoff.merge([finished])
        precondition(handoff.recent.isEmpty)
        let next = ContinueWatchingPolicy.shelf(handoff.history,details:[archer.id:archer])
        precondition(next.first?.targetID=="tt1486217:10:5")
        handoff.dismiss(next[0])
        let reopened=try JSONDecoder().decode(Viewer.self,from:JSONEncoder().encode(handoff))
        precondition(ContinueWatchingPolicy.shelf(reopened.history,hidden:reopened.removed ?? [:],details:[archer.id:archer]).isEmpty)
        finished["state"]=["video_id":"tt1486217:10:5","timeOffset":0,"duration":1500000,"flaggedWatched":1]
        handoff.merge([finished])
        precondition(ContinueWatchingPolicy.shelf(handoff.history,details:[archer.id:archer]).isEmpty)
        print("PASS TV cross-device completion, resolved next episode, removal and last available episode")
        let archive:[String:Any] = ["_id":"tt1486217","type":"series","name":"Archer","removed":false,
            "_mtime":"2026-12-01T12:30:00.000Z",
            "state":["video_id":"tt1486217:10:4","timeOffset":540000,"duration":1200000]]
        var viewer = Viewer()
        viewer.merge([archive])
        precondition(viewer.recent.first?.name == "Archer" && viewer.history.first?.seconds == 540)
        viewer.history[0].seconds = 310
        viewer.history[0].updated = Date(timeIntervalSince1970:1_800_000_000)
        viewer.pending.insert("tt1486217")
        viewer.merge([archive])
        precondition(viewer.history.first?.seconds == 310 && viewer.pending.contains("tt1486217"))
        viewer.hidden.insert(series.id)
        let restored = try JSONDecoder().decode(Viewer.self,from:JSONEncoder().encode(viewer))
        precondition(restored.picks(feed.items).isEmpty)
        precondition(Viewer().recent.isEmpty && Viewer().saved.isEmpty && Viewer().picks(feed.items).count == 1)
        print("PASS TV feed, two live sources, episode order, finale, sync conflict, persisted picks and guest isolation")
    }
}

// Replay the real missing-image cases with a private URLSession and no live requests.
private final class ArtworkStub: URLProtocol {
    static let lock = NSLock()
    static var calls = [String:Int]()
    static func count(_ url: URL) -> Int {
        lock.lock(); defer { lock.unlock() }
        return calls[url.absoluteString, default:0]
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        Self.lock.lock()
        Self.calls[url.absoluteString,default:0] += 1
        Self.lock.unlock()
        var code = 200, mime = "image/png"
        var bytes = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        if url.host == "v3.sg.media-imdb.com" {
            mime = "application/json"
            bytes = Data(#"{"d":[{"id":"tt8652728","i":{"imageUrl":"https://m.media-amazon.com/images/M/wrong.jpg"}},{"id":"tt11098502","i":{"imageUrl":"https://m.media-amazon.com/images/M/right._V1_.jpg"}}]}"#.utf8)
        } else if url.path.contains("corrupt") {
            bytes = Data("not a photo".utf8)
        } else if url.host == "images.metahub.space" && url.path != "/poster/small/tt2425520/img" {
            code = 404
        }
        let response = HTTPURLResponse(url:url,statusCode:code,httpVersion:nil,headerFields:["Content-Type":mime])!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:bytes)
        client?.urlProtocolDidFinishLoading(self)
    }
}

private func verifyArtwork() async {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [ArtworkStub.self]
    config.urlCache = nil
    let cache = MediaArtworkCache(configuration:config)
    let waves = MediaItem(id:"tt2425520",name:"Waves",poster:"https://images.metahub.space/poster/small/tt2425520/img")
    let wide = ArtworkRequest(item:waves,wide:true)
    async let first = cache.resolve(wide)
    async let second = cache.resolve(wide)
    let pair = await (first,second)
    precondition(pair.0?.absoluteString == waves.poster && pair.0 == pair.1)
    let reused = await cache.resolve(wide)
    precondition(reused == pair.0 && wide.urls.allSatisfy { ArtworkStub.count($0) == 1 })
    let series = MediaItem(id:"tt11098502",type:"series",name:"Super Follower")
    let recovered = await cache.resolve(ArtworkRequest(item:series,first:"https://example.invalid/corrupt"))
    precondition(recovered?.lastPathComponent == "right._V1_UX500_.jpg")
    let missing = MediaItem(id:"tt28511296",name:"Waves",poster:"https://images.metahub.space/poster/small/tt28511296/img")
    let absent = await cache.resolve(ArtworkRequest(item:missing))
    let ranked = await cache.ranked([missing,waves])
    precondition(absent == nil && ranked.map(\.id) == [waves.id,missing.id])
    precondition(ArtworkRequest(["https://user:secret@example.invalid/x"],id:"feed:tt0387199").urls.isEmpty)
    precondition(ArtworkRequest([],id:"tt0387199?x").publicID == nil)
    precondition(ArtworkRequest(item:MediaItem(id:"tt0387199",type:"live",name:"Live")).publicID == nil)
    print("PASS artwork fallback, decoding, cache reuse, same-name isolation and missing-result ranking")
}
