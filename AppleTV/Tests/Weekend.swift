import Foundation

@main struct Weekend {
    @MainActor static func main() throws {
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
        let series = feed.items[0]
        precondition(series.videos?.first?.episode == 4)
        precondition(EpisodePolicy.next(in:series,after:"feed:tt1486217:10:4")?.episode == 5)
        precondition(EpisodePolicy.next(in:series,after:"feed:tt1486217:10:5") == nil)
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
