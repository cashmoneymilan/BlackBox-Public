import Foundation
@main struct DiscoveryTests {
    static func main() async throws {
        func check(_ value:Bool,_ message:String)throws {guard value else {throw AppFailure(message:"FAIL: "+message)};print("PASS: "+message)}
        let item=MediaItem(id:"tt1",type:"series",name:"First pick",poster:"https://example.org/private?token=SECRET",genres:["Animation"])
        var session=RecommendationSession();session.picks=[item];session.reasons=[item.id:"A good reason"]
        let originalIntent=WatchIntent.refining("pirate anime under 10 minutes",previous:WatchIntent());session.intent=originalIntent
        session.applyPicks([],reasons:[:])
        try check(session.picks==[item] && session.reasons[item.id]=="A good reason","empty results preserve saved picks and explanations")
        try check(session.notice != nil && session.intent==originalIntent,"empty result notice keeps strict request intact")
        let saved=try JSONDecoder().decode(RecommendationSession.self,from:JSONEncoder().encode(session))
        try check(saved.notice==session.notice && saved.picks==session.picks,"empty result state survives relaunch")
        session.applyPicks([item],reasons:[item.id:"New reason"])
        try check(session.notice==nil && session.reasons[item.id]=="New reason","successful request clears empty notice")
        var empty=RecommendationSession();empty.applyPicks([],reasons:[:]);try check(empty.notice != nil,"first empty request has an actionable message")
        let json=Data(#"{"id":1,"title":{"romaji":"Aoashi","english":"Aoashi"},"synonyms":["Ao Ashi"],"countryOfOrigin":"JP","format":"TV","status":"FINISHED","isAdult":false,"startDate":{"year":2022},"tags":[{"name":"Football","rank":98,"isMediaSpoiler":false},{"name":"Secret twist","rank":99,"isMediaSpoiler":true}],"relations":{"edges":[]}}"#.utf8)
        var anime=try JSONDecoder().decode(AnimeRecord.self,from:json)
        try check(anime.matches("ao ashi") && !anime.matches("Blue Lock"),"anime aliases resolve without fuzzy unrelated matches")
        var match=MediaItem(id:"tt2",type:"series",name:"Aoashi",releaseInfo:"2022",genres:["Animation","Sport"])
        try check(anime.matchesCatalog(match),"anime title and year map to catalog identity")
        match.releaseInfo="2012";try check(!anime.matchesCatalog(match),"different-year remake does not match")
        match.releaseInfo="2022";match.genres=["Drama"];try check(!anime.matchesCatalog(match),"live-action adaptation does not match anime")
        try check(anime.usefulTags==["Football"],"spoiler tags excluded from explanations")
        anime.relations = .init(edges:[.init(relationType:"PREQUEL",node:.init(id:8,title:.init(romaji:"Original",english:"Original")))])
        try check(!anime.canStart(known:[]) && anime.canStart(known:[MediaItem(id:"tt8",name:"Original")]),"sequels require a known prerequisite")
        anime.status="NOT_YET_RELEASED";try check(!anime.usable,"unreleased anime excluded")
        anime.status="FINISHED";anime.isAdult=true;try check(!anime.usable,"adult-only suggestions excluded from discovery")
        let other = MediaItem(id:"tt-bear",type:"series",name:"The Bear",genres:["Comedy","Drama"])
        let newerHero = MediaItem(id:"tt-new",type:"series",name:"Different feature")
        let settled = HomeFeed(hero:other,shelves:[])
        let incoming = HomeFeed(hero:newerHero,shelves:[HomeShelf(id:"movies",title:"Popular Movies",items:[item])])
        try check(incoming.retainingHero(from:settled,refresh:false).hero == other,"shelf updates retain the settled banner instead of flashing a second title")
        try check(incoming.retainingHero(from:settled,refresh:true).hero == newerHero,"explicit Home refresh may change the banner")
        try check(incoming.retainingHero(from:HomeFeed(),refresh:false).hero == newerHero,"first completed feed publishes the resolved feature")
        try check(incoming.retainingHero(from:settled,refresh:false).shelves.count == 1,"retaining a banner still updates its shelves")
        var hydrated=other;hydrated.background="https://example.org/feature.jpg"
        try check(HomeFeed(hero:hydrated,shelves:[]).retainingHero(from:settled,refresh:false).hero?.background == hydrated.background,"early feature can gain its full artwork without changing titles")
        let snapshotURL=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("home.json")
        defer {try? FileManager.default.removeItem(at:snapshotURL.deletingLastPathComponent())}
        HomeFeedSnapshot(feed:incoming,key:"fixture",updated:Date(timeIntervalSince1970:123)).write(to:snapshotURL)
        let restoredHome=HomeFeedSnapshot.read(from:snapshotURL)
        try check(restoredHome?.feed.hero == newerHero && restoredHome?.feed.shelves.first?.items == [item] && restoredHome?.key == "fixture","Home snapshot restores feature and shelves before a network request")
        try Data("invalid snapshot".utf8).write(to:snapshotURL)
        try check(HomeFeedSnapshot.read(from:snapshotURL) == nil,"corrupt Home cache falls back without preventing launch")
        let longShelf=(0..<45).map {MediaItem(id:"title-\($0)",name:"Title \($0)")}
        try check(HomeFeedPolicy.items(longShelf + longShelf).count == 32,"Home shelves extend to 32 unique titles")
        try check(HomeFeedPolicy.items([item,item,MediaItem(id:item.id,type:"movie",name:"Movie")]).count == 2,"shelf deduplication respects movie and series identities")
        try check(HomeFeedPolicy.items([item,other],excluding:[HomeFeedPolicy.identity(item)]) == [other],"related shelves can exclude already highlighted picks")
        let homeGenres=HomeFeedPolicy.genres(preferred:["Animation","Romance","Drama","Romance","Invalid genre"])
        try check(Array(homeGenres.prefix(3)) == ["Adventure","Action","Animation"] && Set(homeGenres).count == homeGenres.count && homeGenres.count <= 9 && !homeGenres.contains("Invalid genre"),"requested Home genres lead a varied, bounded set without duplicates")
        func watched(_ media:MediaItem,_ video:String,_ time:Double,_ date:Double) -> WatchEntry {
            WatchEntry(id:video,item:media,videoID:video,label:video,seconds:time,duration:1800,updated:Date(timeIntervalSince1970:date))
        }
        let watchedFirst=watched(other,"bear:1:1",700,100)
        let watchedAgain=watched(other,"bear:1:2",700,200)
        let watchedSecond=watched(item,"anime:1:1",700,50)
        let openedOnly=watched(newerHero,"opened",0,300)
        let loved=TasteSnapshot(entries:[TasteEntry(item:other,opinion:.love)])
        let homeSeeds=HomeFeedPolicy.seeds([watchedFirst,watchedSecond,openedOnly,watchedAgain],taste:loved,bookmarks:[])
        try check(homeSeeds.map {$0.0.id} == [other.id,item.id] && homeSeeds.allSatisfy {$0.1},"related shelves use two recent distinct watched shows, including loved titles")
        try check(HomeFeedPolicy.seeds([],taste:loved,bookmarks:[]).first?.0 == other,"saved favourites seed discovery before watch history exists")
        let disliked=TasteSnapshot(entries:[TasteEntry(item:other,opinion:.dislike)])
        try check(HomeFeedPolicy.seeds([watchedFirst],taste:disliked,bookmarks:[]).isEmpty,"disliked titles do not seed Home recommendations")
        let homeKey=HomeFeedPolicy.key(history:[watchedFirst],bookmarks:[],revision:1)
        try check(homeKey == HomeFeedPolicy.key(history:[openedOnly,watchedFirst],bookmarks:[],revision:1),"merely opening an unwatched title does not reload Home")
        try check(homeKey != HomeFeedPolicy.key(history:[watchedAgain],bookmarks:[],revision:1) && homeKey != HomeFeedPolicy.key(history:[watchedFirst],bookmarks:[item],revision:1) && homeKey != HomeFeedPolicy.key(history:[watchedFirst],bookmarks:[],revision:2),"new viewing, watchlist and taste changes invalidate cached shelves")
        if ProcessInfo.processInfo.environment["BLACKBOX_LIVE_HOME_CHECK"] == "1" {
            let loader=HomeDiscovery()
            let first=try await loader.load(api:MediaAPI(),history:[],bookmarks:[],taste:TasteSnapshot(),revision:0)
            try check(first.hero != nil && first.shelves.contains {$0.id == "genre:Adventure"} && first.shelves.contains {$0.id == "genre:Action"} && first.shelves.contains {$0.id == "genre:Animation"},"live Home resolves feature and requested genre shelves")
            try check(first.shelves.first {$0.id == "shows"}?.items.count == 32 && first.shelves.first {$0.id == "movies"}?.items.count == 32,"live popular shelves contain 32 titles each")
            let second=try await loader.load(api:MediaAPI(),history:[],bookmarks:[],taste:TasteSnapshot(),revision:0)
            try check(first.hero == second.hero && first.shelves.map(\.id) == second.shelves.map(\.id),"warm Home visits reuse one settled feed")
            print("Live Home: \(first.shelves.count) shelves, \(first.shelves.map {$0.items.count}.reduce(0,+)) shelf titles")
        }
        if ProcessInfo.processInfo.environment["BLACKBOX_LIVE_ANIME_CHECK"]=="1" {
            let live=await AnimeDiscovery(cacheURL:nil).lookup("Ao Ashi")
            try check(live?.seed.matches("Aoashi")==true && !(live?.related.isEmpty ?? true),"live AniList lookup returns Aoashi and audience recommendations")
            if let record=live?.seed {
                let mapped=await AnimeDiscovery.shared.catalogMatch(record,api:MediaAPI())
                try check(mapped?.name.lowercased()=="aoashi" && mapped?.anime?.tags.isEmpty==false,"live anime maps to playable-catalog title with theme tags")
            }
        }
    }
}
