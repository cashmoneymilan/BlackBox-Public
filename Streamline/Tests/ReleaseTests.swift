import Foundation

final class FixtureProtocol: URLProtocol {
    static var captured: [[String:Any]] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating:0,count:4096); var data = Data()
            while stream.hasBytesAvailable { let count = stream.read(&buffer,maxLength:buffer.count); if count <= 0 { break }; data.append(contentsOf:buffer.prefix(count)) }; body = data
        }
        let decoded = (body.flatMap {try? JSONSerialization.jsonObject(with:$0)} as? [String:Any]) ?? [:]
        Self.captured.append(decoded)
        let endpoint = request.url!.lastPathComponent
        let value: Any
        switch endpoint {
        case "login", "loginWithToken": value = ["authKey":"fixture-token","user":["email":"fixture@example.org"]]
        case "create": value = ["code":"fixture-code","link":"https://link.stremio.com/?code=fixture-code","qrcode":"fixture-qr"]
        case "read": value = ["authKey":"fixture-token"]
        case "addonCollectionGet": value = ["addons":[["transportUrl":"https://example.org/sports/manifest.json","manifest":["id":"sports","name":"Sports","types":["tv"],"resources":["catalog","meta",["name":"stream","types":["tv"],"idPrefixes":["sport:"]]],"catalogs":[["id":"live","type":"tv","name":"Live Sports"]]]]],"lastModified":"2026-10-01T00:00:00Z"]
        case "datastoreGet": value = [["_id":"tt1","name":"Title","type":"series","_mtime":"2026-09-01T00:00:00Z","state":["watched":"opaque-field-must-survive","video_id":"tt1:1:3","timeOffset":10000,"duration":60000]]]
        default: value = ["success":true]
        }
        let data = try! JSONSerialization.data(withJSONObject:["result":value])
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:["Content-Type":"application/json"])!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:data); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
@main struct ReleaseTests {
    static func main() async throws {
        setbuf(stdout,nil)
        func check(_ condition: Bool, _ name: String) throws { if !condition { throw AppFailure(message:"FAIL: \(name)") }; print("PASS: \(name)") }
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [FixtureProtocol.self]
        let api = StremioAPI(session:URLSession(configuration:config))
        let token = try await api.login(email:"fixture@example.org",password:"synthetic-password")
        try check(token == "fixture-token","login response and endpoint")
        try check(FixtureProtocol.captured.last?["type"] as? String == "Login","official login request fields")
        let connection = try await api.createLoginLink()
        try check(connection.url.host == "link.stremio.com","browser sign-in uses official Stremio domain")
        let linked = try await api.linkedAccount(connection.code)
        try check(linked?.email == "fixture@example.org" && linked?.token == token,"browser sign-in resolves account securely")
        let liveLink = try await StremioAPI().createLoginLink()
        try check(liveLink.url.scheme == "https","live official sign-in link responds")
        let addons = try await api.addons(key:token)
        try check(addons.count == 1 && addons[0].manifest.supports("stream",type:"tv",videoID:"sport:game"),"mixed addon resources and sports prefix")
        try check(!addons[0].manifest.supports("stream",type:"series",videoID:"tt1"),"addon type and prefix restrictions")
        let rows = try await api.library(key:token)
        let imported = CloudPolicy.entries(rows)
        try check(imported.first?.seconds == 10 && imported.first?.videoID == "tt1:1:3","cloud milliseconds convert to playback seconds")
        let item = MediaItem(id:"tt1",type:"series",name:"Title",videos:[Episode(id:"tt1:0:1",season:0,episode:1),Episode(id:"tt1:1:3",season:1,episode:3),Episode(id:"tt1:2:1",season:2,episode:1),Episode(id:"future",season:2,episode:2,released:"2099-01-01T00:00:00.000Z")])
        try check(EpisodePolicy.next(in:item,after:"tt1:1:3")?.id == "tt1:2:1","next episode crosses seasons")
        try check(EpisodePolicy.next(in:item,after:"tt1:2:1") == nil,"future episodes and specials excluded")
        let fresh = WatchEntry(id:"tt1:1:3",item:item,videoID:"tt1:1:3",label:"Episode",seconds:25,duration:60,updated:Date())
        let changes = CloudPolicy.changes(entries:[fresh],bookmarks:[],remote:rows)
        let state = changes.first?["state"] as? [String:Any]
        try check(state?["watched"] as? String == "opaque-field-must-survive","cloud episode watched flags preserved")
        try check(state?["timeOffset"] as? Int == 25000,"cloud progress uses milliseconds")
        let older = WatchEntry(id:fresh.id,item:item,videoID:fresh.id,label:"Episode",seconds:1,duration:60,updated:.distantPast)
        try check(CloudPolicy.changes(entries:[older],bookmarks:[],remote:rows).isEmpty,"newer remote progress is not overwritten")
        try await api.save(key:token,entries:[fresh],bookmarks:[],bookmarkChanges:[:])
        try check((FixtureProtocol.captured.last?["changes"] as? [[String:Any]])?.count == 1 && FixtureProtocol.captured.last?["collection"] as? String == "libraryItem","official datastore save contract")
        let removal = CloudPolicy.changes(entries:[],bookmarks:[],remote:rows,bookmarkChanges:["tt1":false])
        try check(removal.first?["removed"] as? Bool == true,"bookmark removal sync preserves item")
        let json = Data("{\"id\":\"channel\",\"name\":\"Sports\"}".utf8)
        try check(try JSONDecoder().decode(MediaItem.self,from:json).type == "movie","optional metadata type decodes")
        try check(VideoFilePolicy.isVideo(Data([0x1A,0x45,0xDF,0xA3]+Array(repeating:0,count:20))),"MKV file signature accepted")
        try check(!VideoFilePolicy.isVideo(Data("<html>not a video even if MIME is wrong</html>".utf8)),"fake video download rejected")
        let headerStream = MediaStream(url:"https://example.org/live.m3u8",behaviorHints:StreamHints(proxyHeaders:ProxyHeaders(request:["Referer":"https://example.org/","User-Agent":"Streamline"])))
        try check(headerStream.playableURL != nil,"live source referer and user-agent supported")
        let badHeader = MediaStream(url:"https://example.org/live.m3u8",behaviorHints:StreamHints(proxyHeaders:ProxyHeaders(request:["Referer":"test\r\nInjected: value"])))
        try check(badHeader.playableURL == nil,"header injection rejected")
        let episodes = (1...8).map { (number: Int) in Episode(id:"tt2934286:1:\(number)",season:1,episode:number) }
        let series = MediaItem(id:"tt2934286",type:"series",name:"Watched test",videos:episodes)
        let merged = WatchedCodec.completing("tt2934286:1:6",item:series,previous:"tt2934286:1:5:5:eJyTZwAAAEAAIA==")
        try check(merged == "tt2934286:1:6:6:eJyzZwAAAIAAQA==","completed episode merges official watched bitmap without losing prior episodes")
        try check(WatchedCodec.completing("tt2934286:1:6",item:series,previous:"unknown:1:") == nil,"invalid watched field preserved safely")
        let complete = WatchEntry(id:"tt2934286:1:6",item:series,videoID:"tt2934286:1:6",label:"Sixth",seconds:59,duration:60,updated:Date())
        let completion = CloudPolicy.changes(entries:[complete],bookmarks:[],remote:[]).first?["state"] as? [String:Any]
        try check(completion?["timeOffset"] as? Int == 0 && completion?["watched"] as? String != nil,"completed episodes stop appearing as unfinished in Stremio")
        let completedRows: [[String:Any]] = [["_id":series.id,"name":series.name,"type":"series","state":["timeOffset":0,"duration":60000,"watched":merged!]]]
        let completedHistory = CloudPolicy.entries(completedRows)
        try check(completedHistory.first?.videoID == "tt2934286:1:6" && completedHistory.first?.seconds == 60,"completed cloud episodes import into recommendation history")
        try check(WatchedCodec.lastWatched("unknown:1:") == nil,"malformed watched anchors are not imported")
        let realEpisode = try JSONDecoder().decode(Episode.self,from:Data("{\"id\":\"tt8740790:1:4\",\"name\":\"An Affair of Honor\",\"season\":1,\"episode\":4,\"thumbnail\":\"https://example.org/episode.jpg\",\"overview\":\"Episode summary\"}".utf8))
        try check(realEpisode.title == "An Affair of Honor" && realEpisode.description == "Episode summary" && realEpisode.thumbnail != nil,"Cinemeta episode names, summaries and artwork decode")
        let roundTrip = try JSONDecoder().decode(Episode.self,from:JSONEncoder().encode(realEpisode))
        try check(roundTrip == realEpisode,"episode details persist with watch history")
        try check(RecommendationEngine.requestedGenre("A funny feel-good comedy") == "Comedy","explicit comedy request chooses comedy catalog")
        try check(RecommendationEngine.requestedGenre("Not horror, a romance please") == "Romance","negated genre is not selected")
        let engine = RecommendationEngine()
        let romantic = MediaItem(id:"romance",name:"A Regency Romance",description:"A love story in period England, courtship, marriage and romance.",genres:["Romance","Drama"])
        let action = MediaItem(id:"action",name:"Robot Battle",description:"Explosive war with robots in space.",genres:["Action"])
        let ranked = await engine.rank([action,romantic],history:[],bookmarks:[MediaItem(id:"seed",name:"Period romance",genres:["Romance"])],mood:"Period romance and love")
        try check(ranked.first?.id == "romance","recommendations match mood and saved interests")
        let legacy = Data("{\"id\":\"00000000-0000-0000-0000-000000000004\",\"title\":\"Mad Men · S1 · E4\",\"videoID\":\"tt0804503:1:4\",\"filename\":\"episode.mkv\",\"progress\":1,\"state\":\"Ready\"}".utf8)
        let offline = try JSONDecoder().decode(OfflineItem.self,from:legacy)
        try check(offline.media == nil && offline.state == "Ready","legacy download index survives metadata upgrade")
        try check(OfflinePolicy.groupID(offline,history:[]) == "series:tt0804503","legacy episodes group by stable show ID without history")
        try check(OfflinePolicy.episodeLabel(offline,history:[]) == "Season 1 · Episode 4","legacy episode number recovered without history")
        let persisted = OfflineItem(id:UUID(),title:"Mad Men",videoID:"tt0804503:2:1",media:MediaItem(id:"tt0804503",type:"series",name:"Mad Men"),episodeLabel:"S2 · E1")
        try check(OfflinePolicy.groupID(persisted,history:[]) == OfflinePolicy.groupID(offline,history:[]),"new and old download formats share the same show group")
        let restored = try JSONDecoder().decode(OfflineItem.self,from:JSONEncoder().encode(persisted))
        try check(restored.media?.id == "tt0804503" && restored.episodeLabel == "S2 · E1","show metadata and episode labels persist with downloads")
        try check(SubtitlePolicy.language("English [SDH]") == SubtitlePolicy.language("eng"),"embedded and external subtitle languages deduplicate")
        try check(SubtitlePolicy.language("jpn") == "Japanese","subtitle language labels readable")
        try check(SubtitlePolicy.priority("English") < SubtitlePolicy.priority("English forced"),"full subtitles preferred over forced-only tracks")
        let viewed = WatchEntry(id:romantic.id,item:romantic,videoID:romantic.id,label:"Movie",seconds:900,duration:3000,updated:Date())
        let watchedRank = await engine.rank([romantic,action,action],history:[viewed],bookmarks:[],mood:"")
        try check(watchedRank.count == 1 && watchedRank.first?.id == "action","recommendations exclude watched titles and duplicate candidates")
        let requested = await engine.rank([romantic,action],history:[],bookmarks:[],mood:"romance movies, not action")
        try check(requested.map(\.id) == ["romance"],"explicit genre and negative preferences filter results")
        let unrelated = MediaItem(id:"unrelated",type:"series",name:"Space Patrol",description:"A crew battles alien fleets in deep space.",genres:["Science Fiction","Action"])
        let similar = MediaItem(id:"similar",type:"series",name:"The Agency",description:"Ambitious advertising executives navigate office politics and personal relationships in 1960s New York.",genres:["Drama"])
        let seed = MediaItem(id:"madmen",type:"series",name:"Mad Men",description:"Advertising executives and their personal lives in 1960s New York.",genres:["Drama"])
        let related = await engine.rank([unrelated,seed,similar],history:[],bookmarks:[],mood:"",seed:seed)
        try check(related.first?.id == "similar" && !related.contains(where:{$0.id == seed.id}),"related titles use plot similarity and exclude the seed")
        var short=viewed;short.seconds=5
        try check(!ViewingSignal.meaningful(short),"brief starts and failed streams do not teach taste")
        let retryRank=await engine.rank([romantic,action],history:[short],bookmarks:[],mood:"")
        try check(retryRank.contains(where:{$0.id==romantic.id}),"a failed stream does not blacklist the title")
        var taste=TasteSnapshot(entries:[TasteEntry(item:action,opinion:.dislike)])
        let filtered=await engine.rank([action,romantic],history:[],bookmarks:[],mood:"",taste:taste)
        try check(filtered.map(\.id)==[romantic.id],"explicit rejection is a hard exclusion")
        taste.snoozed[romantic.id]=Date().addingTimeInterval(60)
        try check(taste.excludes(romantic.id) && !taste.excludes(romantic.id,now:Date().addingTimeInterval(61)),"not tonight expires without becoming a dislike")
        try check(taste.negatives.map(\.id)==[action.id],"temporary mood does not change permanent dislikes")
        var context=WatchIntent.refining("shows like Mad Men",previous:WatchIntent())
        context=WatchIntent.refining("less serious, shorter episodes",previous:context)
        try check(context.seedTitle=="Mad Men" && context.type=="series" && context.genre=="Comedy" && context.maxMinutes==35,"follow-up preserves title and adds mood and runtime")
        var brief=similar;brief.genres=["Comedy"];brief.runtime="25 min"
        var long=brief;long.runtime="1h 10m"
        try check(context.accepts(brief) && !context.accepts(long),"runtime filters use actual metadata")
        long.runtime=nil;try check(!context.accepts(long),"unknown runtime does not claim to fit a time limit")
        try check(WatchIntent.refining("start over",previous:context)==WatchIntent(),"new conversation clears session constraints")
        context=WatchIntent.refining("no horror",previous:context)
        try check(context.excludedGenres.contains("Horror"),"follow-up exclusions persist")
        var session=RecommendationSession();session.intent=context;session.turns=[RecommendationTurn(text:"shorter episodes")];session.picks=[brief];session.reasons=[brief.id:"A saved reason"]
        let restoredSession=try JSONDecoder().decode(RecommendationSession.self,from:JSONEncoder().encode(session))
        try check(restoredSession.intent==context && restoredSession.picks.first?.id==brief.id && restoredSession.turns.first?.text=="shorter episodes","conversation and usable picks survive persistence")
        let index=NeighbourIndex.load(URL(fileURLWithPath:"Streamline/Resources/MovieNeighbours.json"))!
        try check(index.neighbours.count>2000 && index.neighbours.allSatisfy {id,links in links.allSatisfy {$0.id != id && $0.score.isFinite && $0.score>0 && index.catalog[$0.id] != nil}},"bundled collaborative table has valid, non-self movie neighbours")
        let pair=index.neighbours.first!;let linkedID=pair.value.first!.id
        let collaborative=RecommendationEngine(index:index)
        let linkedMovie=MediaItem(id:linkedID,name:"Candidate")
        let random=MediaItem(id:"unrelated-crowd",name:"Candidate")
        let crowdRank=await collaborative.rank([random,linkedMovie],history:[],bookmarks:[MediaItem(id:pair.key,name:"Seed")],mood:"")
        try check(crowdRank.first?.id==linkedID,"audience-rating connections influence ranking independently of genre")
        let decodedOld=try JSONDecoder().decode(TasteEntry.self,from:Data("{\"item\":{\"id\":\"old\",\"name\":\"Old favourite\"},\"opinion\":\"love\",\"updated\":0}".utf8))
        try check(decodedOld.rating==nil && decodedOld.weight>0,"existing feedback survives added rating fields")
        let animeIntent=WatchIntent.refining("anime shows",previous:WatchIntent())
        var japan=similar;japan.genres=["Animation"];japan.country="Japan"
        var western=japan;western.country="United States"
        try check(animeIntent.accepts(japan) && !animeIntent.accepts(western),"explicit anime requests distinguish Japanese animation")
        try check(!RecommendationEngine.released(MediaItem(id:"future",name:"Future",releaseInfo:"2099–")),"future releases do not become recommendations")
        var guessed=WatchIntent();guessed.genre="Drama";guessed.maxMinutes=60
        let previous=WatchIntent.refining("shows like Mad Men",previous:WatchIntent())
        let explicitChange=WatchIntent.refining("less serious, shorter episodes",previous:previous)
        let constrained=WatchIntent.merging(model:guessed,fallback:explicitChange,previous:previous)
        try check(constrained.genre=="Comedy" && constrained.maxMinutes==35 && constrained.seedTitle=="Mad Men","language model cannot override explicit follow-up constraints")
        let pirate=WatchIntent.refining("Pirate anime",previous:WatchIntent())
        var mistaken=WatchIntent();mistaken.seedTitle="Pirate anime";mistaken.maxMinutes=35
        let corrected=WatchIntent.merging(model:mistaken,fallback:pirate,previous:WatchIntent())
        try check(corrected.seedTitle==nil && corrected.maxMinutes==nil && corrected.theme=="pirate" && corrected.animeOnly==true,"theme request cannot become an invented title or runtime limit")
        try check(WatchIntent.refining("I'd like pirate anime",previous:WatchIntent()).seedTitle==nil,"polite request is not a title comparison")
        try check(WatchIntent.refining("similar to One Piece",previous:WatchIntent()).seedTitle=="One Piece","explicit reference titles still resolve")
        let vinland=WatchIntent.refining("dark anime like Vinland Saga",previous:WatchIntent())
        let gentlemen=WatchIntent.refining("what tv shows are like the gentlemen?",previous:vinland)
        try check(vinland.animeOnly==true && vinland.seedTitle=="Vinland Saga","anime comparison sets anime and title")
        try check(gentlemen.seedTitle=="the gentlemen" && gentlemen.animeOnly==nil && gentlemen.genre==nil && gentlemen.type=="series","new title comparison drops the previous anime filter")
        var crime=WatchIntent();crime.genre="Crime";crime.type="series";crime.animeOnly=true;crime.seedTitle="Vinland Saga"
        let crimeMerged=WatchIntent.merging(model:crime,fallback:gentlemen,previous:vinland)
        var peaky=MediaItem(id:"peaky",type:"series",name:"Peaky Blinders",genres:["Crime","Drama"]);peaky.country="United Kingdom"
        try check(crimeMerged.accepts(peaky) && crimeMerged.seedTitle=="the gentlemen","live-action matches survive after an anime request")
        try check(WatchIntent.refining("darker",previous:vinland).animeOnly==true,"follow-up without a new title keeps the anime filter")
        let sent=try ChatGPTWatchReply.context(input:"what tv shows are like the gentlemen?",previous:vinland,turns:[],taste:TasteSnapshot())
        try check(!sent.contains("Vinland") && !sent.contains("\"animeOnly\":true"),"ChatGPT is not told the previous anime filter after a new title")
        var pirateShow=MediaItem(id:"pirate-fixture",type:"series",name:"Space Pirate Captain Harlock",description:"An adventure",genres:["Animation"]);pirateShow.runtime="115 min";pirateShow.country="Japan"
        try check(corrected.accepts(pirateShow),"pirate anime is not arbitrarily limited to short episodes")
        var schoolShow=MediaItem(id:"school-fixture",type:"series",name:"School Days",description:"Friends at school",genres:["Animation"]);schoolShow.country="Japan"
        try check(!corrected.accepts(schoolShow),"animation alone does not satisfy a pirate theme")
        var liveAction=pirateShow;liveAction.country="United States";liveAction.genres=["Adventure"]
        try check(!corrected.accepts(liveAction),"pirate anime excludes live action pirates")
        let followUp=WatchIntent.refining("shorter episodes",previous:corrected)
        try check(followUp.theme=="pirate" && followUp.maxMinutes==35,"theme survives conversational refinements")
        var legacySession=RecommendationSession();legacySession.intentVersion=nil;legacySession.intent=mistaken;legacySession.turns=[RecommendationTurn(text:"Pirate anime")];legacySession.picks=[pirateShow]
        let oldData=try JSONEncoder().encode(legacySession)
        var repaired=try JSONDecoder().decode(RecommendationSession.self,from:oldData);repaired.repairLegacyIntent()
        try check(repaired.intent.theme=="pirate" && repaired.intent.seedTitle==nil && repaired.intent.maxMinutes==nil && repaired.picks.count==1,"saved broken session repairs without losing previous picks")
        let cloudReply="""
        {"message":"Try a pirate adventure.","titles":[{"name":"Fena: Pirate Princess","type":"series","year":2021}],"intent":{"type":null,"genre":"Animation","excludedGenres":[],"seedTitle":"Pirate anime","maxMinutes":35,"animeOnly":true,"mood":"Pirate adventure","avoidIDs":[]}}
        """
        let decodedReply=try ChatGPTWatchReply.decode(cloudReply,input:"Pirate anime",previous:WatchIntent())
        try check(decodedReply.intent.seedTitle==nil && decodedReply.intent.maxMinutes==nil && decodedReply.intent.catalogTitles?.first?.name=="Fena: Pirate Princess","ChatGPT suggestions retain grounded constraints and verified-catalog candidates")
        let urlReply=try ChatGPTWatchReply.decode(cloudReply.replacingOccurrences(of:"Fena: Pirate Princess",with:"https://untrusted.example/stream"),input:"Pirate anime",previous:WatchIntent())
        try check(urlReply.titles.isEmpty,"model URLs cannot enter catalog retrieval")
        // Oct 24: "dark anime like Vinland Saga" failed as an unsupported response.
        let animeTyped=try ChatGPTWatchReply.decode(#"{"message":"Try these.","titles":[{"name":"Berserk","type":"anime","year":"1997"},{"name":"Vinland Saga","type":"TV"},{"name":"","type":"series"}],"intent":{"type":"anime","genre":"Action"}}"#,input:"dark anime like Vinland Saga",previous:WatchIntent())
        try check(animeTyped.titles.map(\.name)==["Berserk","Vinland Saga"] && animeTyped.titles.allSatisfy {$0.type=="series"} && animeTyped.titles.first?.year==1997 && animeTyped.intent.type=="series","anime and TV labels are normalised instead of failing the reply")
        var privateItem=pirateShow;privateItem.sourceID="private-addon-token";privateItem.description="private-source-description"
        let share=try ChatGPTWatchReply.context(input:"Pirate anime",previous:WatchIntent(),turns:[],taste:TasteSnapshot(entries:[TasteEntry(item:privateItem,opinion:.love)]))
        try check(!share.contains("private-addon-token") && !share.contains("private-source-description") && share.contains("Space Pirate Captain Harlock"),"ChatGPT context shares rated titles without source credentials or full metadata")
        let sportsReply="""
        {"message":"Try a team-focused sports anime.","titles":[{"name":"Blue Lock","type":"series","year":2022}],"intent":{"type":"series","genre":"Sports","excludedGenres":null,"seedTitle":"Aoashi","animeOnly":true,"mood":null}}
        """
        let sports=try ChatGPTWatchReply.decode(sportsReply,input:"sports anime like ao ashi",previous:corrected)
        try check(sports.intent.seedTitle=="ao ashi" && sports.intent.theme=="sports" && sports.intent.animeOnly==true && sports.intent.genre=="Sport","sports response accepts genre aliases and omitted or null optional fields")
        try check(RecommendationEngine.sameTitle("Aoashi","ao ashi") && RecommendationEngine.sameTitle("Haikyu!!","Haikyu") && !RecommendationEngine.sameTitle("Aoashi","Blue Lock"),"catalog title matching tolerates spacing and punctuation without fuzzy unrelated matches")
        var sportsShow=schoolShow;sportsShow.genres=["Animation","Sport"];sportsShow.description="A young athlete joins a team."
        try check(sports.intent.accepts(sportsShow) && !sports.intent.accepts(pirateShow),"sports comparison replaces the previous pirate theme and requires sports evidence")
        let sparse=try ChatGPTWatchReply.decode("{\"message\":\"Try this.\",\"titles\":[],\"intent\":{}}",input:"sports anime like ao ashi",previous:WatchIntent())
        try check(sparse.intent.seedTitle=="ao ashi" && sparse.intent.animeOnly==true,"missing optional model filters use grounded user intent")
        print("On-device semantic model available: \(await engine.usesMachineLearning)")
    }
}
