import Foundation

@main struct SeasonDownloadTests {
    static var count = 0
    static func check(_ value: @autoclosure () -> Bool, _ label: String) { count += 1; guard value() else { fatalError("FAIL: \(label)") } }
    static func main() throws {
        let now = ISO8601DateFormatter().date(from:"2026-10-04T00:00:00Z")!
        let media = MediaItem(id:"show",type:"series",name:"Show",videos:[
            Episode(id:"show:1:3",season:1,episode:3,released:"2020-01-01"),
            Episode(id:"show:1:1",season:1,episode:1,released:"2020-01-01T00:00:00.000Z"),
            Episode(id:"show:1:2",season:1,episode:2),
            Episode(id:"show:1:2",season:1,episode:2),
            Episode(id:"show:1:4",season:1,episode:4,released:"2099-01-01"),
            Episode(id:"show:1:5",season:1,episode:5,released:"invalid"),
            Episode(id:"show:2:1",season:2,episode:1),
            Episode(id:"show:0:1",season:0,episode:1)
        ])
        check(SeasonDownloadPolicy.episodes(media,season:1,items:[],now:now).map(\.id) == ["show:1:1","show:1:2","show:1:3"],"ordered deduplicated released episodes")
        check(SeasonDownloadPolicy.episodes(media,season:2,items:[],now:now).count == 1,"other seasons isolated")
        check(SeasonDownloadPolicy.episodes(media,season:0,items:[],now:now).count == 1,"specials selected explicitly")
        for state in ["Ready","Queued","Downloading","Finding stream…","Paused","Pausing…"] {
            let job = OfflineItem(id:UUID(),title:"Episode",videoID:"show:1:1",state:state,media:media)
            check(!SeasonDownloadPolicy.episodes(media,season:1,items:[job],now:now).contains {$0.id == job.videoID},"no duplicate \(state)")
        }
        let failed = OfflineItem(id:UUID(),title:"Episode",videoID:"show:1:1",state:"Failed — tap Retry",media:media)
        check(SeasonDownloadPolicy.episodes(media,season:1,items:[failed],now:now).count == 3,"failed jobs may retry")
        let restored = try JSONDecoder().decode(OfflineItem.self,from:JSONEncoder().encode(OfflineItem(id:UUID(),title:"Episode",videoID:"show:1:1",state:"Queued",media:media)))
        check(restored.state == "Queued" && restored.media?.videos?.count == 8,"pending queue round trip without source credentials")
        let streams = [MediaStream(name:"HLS",url:"https://example.org/live.m3u8"),MediaStream(name:"Best",url:"https://example.org/best.mkv"),MediaStream(name:"Best duplicate",url:"https://example.org/best.mkv"),MediaStream(name:"Other",url:"https://example.org/other.mp4"),MediaStream(name:"Unsafe",url:"http://example.org/other.mp4")]
        check(SeasonDownloadPolicy.sources(streams).map(\.name) == ["Best","Other"],"file candidates retain provider quality order")
        check(SeasonDownloadPolicy.sources([MediaStream(url:"https://example.org/stream",behaviorHints:StreamHints(filename:"live.m3u8"))]).isEmpty,"playlist filename excluded")
        check(SeasonDownloadPolicy.parallelTransfers == 2,"bounded transfers")
        check(SeasonDownloadPolicy.occupiesSlot("Finding stream…") && !SeasonDownloadPolicy.occupiesSlot("Paused"),"resolvers count toward concurrency")
        check(SeasonDownloadPolicy.episodes(MediaItem(id:"empty",name:"Empty"),season:1,items:[]).isEmpty,"empty catalog safe")
        print("PASS: \(count) season-download checks")
    }
}
