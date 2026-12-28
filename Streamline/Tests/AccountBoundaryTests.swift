import Foundation

// Use the real library and Stremio encoder with an ephemeral, closed transport.
private final class Fixture: URLProtocol {
    static let lock = NSLock()
    static var records = [String:[[String:Any]]]()
    static var offline = false
    static var writes = [String]()
    static var waiter: (() -> Void)?
    static var holdFirstLibrary = false
    static func update(_ body:()->Void) { lock.lock(); defer { lock.unlock() }; body() }
    override class func canInit(with request:URLRequest)->Bool { true }
    override class func canonicalRequest(for request:URLRequest)->URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var bytes = request.httpBody ?? Data()
        if bytes.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buf = [UInt8](repeating:0,count:4096)
            while true {
                let count = stream.read(&buf,maxLength:buf.count)
                if count <= 0 { break }
                bytes.append(contentsOf:buf.prefix(count))
            }
        }
        let obj = try! JSONSerialization.jsonObject(with:bytes) as! [String:Any]
        let key = obj["authKey"] as! String
        let endpoint = request.url!.lastPathComponent
        func respond(_ result: Any) {
            let data = try! JSONSerialization.data(withJSONObject:["result":result])
            client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
            client?.urlProtocol(self,didLoad:data)
            client?.urlProtocolDidFinishLoading(self)
        }
        Self.update {
            if Self.offline { client?.urlProtocol(self,didFailWithError:URLError(.notConnectedToInternet)); return }
            let owner = String(key.prefix(1))
            switch endpoint {
            case "getUser": respond(["_id":owner,"premiumPrefs":["userProfiles":[["name":"Owner","_id":owner],["name":"Second","_id":"C","hasPin":true]]]])
            case "authenticateProfile":
                if obj["pin"] as? String == "valid" {respond(["authKey":"C1","user":["_id":"C"]])}
                else {respond(["authKey":key,"user":["_id":owner]])}
            case "addonCollectionGet": respond(["addons":[]])
            case "datastoreGet":
                let rows = Self.records[owner] ?? []
                if owner=="A" && Self.holdFirstLibrary {
                    Self.holdFirstLibrary = false
                    Self.waiter = { respond(rows) }
                } else { respond(rows) }
            case "datastorePut":
                Self.writes.append(owner)
                let rows = obj["changes"] as! [[String:Any]]
                for row in rows {
                    Self.records[owner,default:[]].removeAll { $0["_id"] as? String == row["_id"] as? String }
                    Self.records[owner,default:[]].append(row)
                }
                respond(true)
            default: fatalError("Unexpected endpoint")
            }
        }
    }
}

@main struct AccountBoundaryTests {
    @MainActor static func main() async throws {
        let results=["The Night Agent","The Gentleman","JoJo’s Bizarre Adventure","Enter the Dragon","Entourage","Entourage"].map {MediaItem(id:$0,name:$0)}
        precondition(SearchRanking.sorted(results,"ENT").map(\.name)==["Enter the Dragon","Entourage"])
        precondition(SearchRanking.sorted(results,"  entourage ").first?.name=="Entourage")
        precondition(SearchRanking.sorted(results,"night ag").first?.name=="The Night Agent")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Fixture.self]
        config.timeoutIntervalForRequest = 5
        let client = StremioAPI(session:URLSession(configuration:config))
        let suite = "blackbox.qa." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        var secrets = [String:String]()
        let vault = LibraryVault(read:{secrets[$0] ?? ""},write:{secrets[$1]=$0},remove:{secrets[$0]=nil})
        func fresh() -> MediaLibrary { MediaLibrary(defaults:defaults,vault:vault,cloud:client) }
        let series = MediaItem(id:"tt1486217",type:"series",name:"Archer")
        let ep = "tt1486217:10:4"
        var row:[String:Any] = ["_id":series.id,"name":series.name,"type":series.type,"removed":false,"_mtime":"2024-12-25T10:00:00Z","state":["video_id":ep,"timeOffset":930000,"duration":1500000]]
        Fixture.update { Fixture.records["A"] = [row] }
        let a = fresh()
        try await a.acceptLinkedAccount(token:"A1",email:"Stremio account")
        precondition(a.resume(ep)==930 && a.bookmarks.count==1)
        let firstScope=a.scope
        a.signOut()
        precondition(a.history.isEmpty && a.bookmarks.isEmpty && a.addons.isEmpty)
        try await a.acceptLinkedAccount(token:"B1",email:"Stremio account")
        let b = fresh()
        await b.restoreConnection()
        precondition(b.scope != firstScope && b.history.isEmpty && b.bookmarks.isEmpty)
        print("PASS 1 · switching and reopening an empty account reveals no Archer record")
        b.signOut()
        try await b.acceptLinkedAccount(token:"A2",email:"Renamed")
        precondition(b.scope==firstScope && b.resume(ep)==930 && b.bookmarks.count==1)
        row["removed"]=true
        Fixture.update { Fixture.records["A"]=[row] }
        await b.refreshAccount()
        precondition(b.bookmarks.isEmpty && b.resume(ep)==930)
        print("PASS 2 · stable viewer ID survives token rotation and remote unsave retains progress")
        Fixture.update { Fixture.offline=true }
        b.progress(videoID:ep,seconds:950,duration:1500)
        b.toggleBookmark(series)
        await b.flushSync()
        let disconnected = fresh()
        await disconnected.restoreConnection()
        precondition(disconnected.resume(ep)==950 && disconnected.bookmarks.count==1)
        b.signOut()
        Fixture.update { Fixture.offline=false }
        try await b.acceptLinkedAccount(token:"B2",email:"Stremio account")
        precondition(b.history.isEmpty && b.bookmarks.isEmpty && Fixture.writes.isEmpty)
        b.signOut()
        try await b.acceptLinkedAccount(token:"A3",email:"Renamed")
        await b.refreshAccount()
        precondition(b.resume(ep)==950 && b.bookmarks.count==1 && Fixture.writes==["A"])
        print("PASS 3 · offline edit survives restart and flushes once only for its owner")
        Fixture.update { Fixture.holdFirstLibrary=true }
        let delayed = Task { await b.refreshAccount() }
        var reply:(()->Void)?
        for _ in 0..<150 {
            Fixture.update { reply = Fixture.waiter }
            if reply != nil { break }
            try await Task.sleep(nanoseconds:10_000_000)
        }
        precondition(reply != nil)
        b.signOut()
        try await b.acceptLinkedAccount(token:"B3",email:"Stremio account")
        reply?()
        await delayed.value
        precondition(b.history.isEmpty && b.bookmarks.isEmpty && !b.syncing)
        print("PASS 4 · delayed A response cannot overwrite B")
        b.signOut()
        let legacySuite = suite + ".legacy"
        let legacyDefaults = UserDefaults(suiteName:legacySuite)!
        defer {legacyDefaults.removePersistentDomain(forName:legacySuite)}
        let record = WatchEntry(id:ep,item:series,videoID:ep,label:"Archer",seconds:960,duration:1500,updated:Date().addingTimeInterval(5))
        legacyDefaults.set(try JSONEncoder().encode([record]),forKey:"streamline.history.v1")
        legacyDefaults.set([ep],forKey:"streamline.pendingSync")
        secrets["authKey"]="A4"
        let migrated=MediaLibrary(defaults:legacyDefaults,vault:vault,cloud:client)
        await migrated.restoreConnection()
        precondition(migrated.resume(ep)==960 && migrated.scope==firstScope)
        migrated.signOut()
        try await migrated.acceptLinkedAccount(token:"B4",email:"Stremio account")
        precondition(migrated.history.isEmpty && Fixture.writes==["A","A"])
        print("PASS 5 · verified legacy session recovers pending progress once")
        let shelf = fresh()
        try await shelf.acceptLinkedAccount(token:"A5",email:"Stremio account")
        var archer = series
        archer.videos = [Episode(id:ep,season:10,episode:4),
            Episode(id:"tt1486217:10:5",season:10,episode:5),
            Episode(id:"tt1486217:10:6",season:10,episode:6,released:"2099-01-01T00:00:00Z")]
        shelf.remember(archer,videoID:ep,label:"S10 E4")
        let current = shelf.continueWatching[0]
        precondition(current.targetID == ep && current.episodeChoices.count == 2)
        shelf.dismissCard(current)
        let after = fresh()
        precondition(after.continueWatching.isEmpty && after.resume(ep)==960)
        after.progress(videoID:ep,seconds:1000,duration:1500)
        precondition(after.continueWatching.first?.targetID == ep)
        after.markWatched(after.continueWatching[0])
        await after.flushSync()
        let card = after.continueWatching[0]
        precondition(card.targetID=="tt1486217:10:5" && card.shelfLabel=="Up next · S10 E5")
        after.markWatched(card)
        await after.flushSync()
        precondition(after.continueWatching.isEmpty && after.resume(card.targetID)==0)
        print("PASS 6 · dismiss, resume, mark watched, queued S10E5 and no unaired S10E6")
        let scheduleTime=EpisodePolicy.releaseDate("2019-06-21T12:00:00.000Z")!
        archer.videos = [
            Episode(id:ep,season:10,episode:4,released:"2019-06-19"),
            Episode(id:card.targetID,season:10,episode:5,released:"2019-06-26"),
            Episode(id:"tt1486217:10:6",season:10,episode:6,released:"2019-07-10T00:00:00Z"),
            Episode(id:"no-date",season:10,episode:7,released:"TBA")]
        let candidates=ScheduledEpisode.series(after.history,[archer,archer])
        precondition(candidates.count==1)
        let scheduled=ScheduledEpisode.upcoming(candidates,details:[archer.id:archer],now:scheduleTime)
        precondition(scheduled.count==1 && scheduled[0].episode.id==card.targetID)
        precondition(EpisodePolicy.next(in:archer,after:card.targetID,now:scheduleTime)==nil)
        precondition(ScheduledEpisode.upcoming([archer],details:[:],now:Date()).isEmpty)
        print("PASS 7 · confirmed Archer schedule date, no duplicates, expired or undated episodes")
        let directory = URL(fileURLWithPath:"build/qc",isDirectory:true).appendingPathComponent(suite)
        let files = DownloadStore(location:directory, defaults:defaults)
        let owner = MediaLibrary(defaults:defaults,vault:vault,cloud:client,activate:files.activate)
        files.connectQueue(owner)
        let clip = directory.appendingPathComponent("Archer S10E4.mp4")
        let input = URL(fileURLWithPath:"build/qc/silent.mp4")
        if FileManager.default.fileExists(atPath:input.path) {
            try FileManager.default.copyItem(at:input,to:clip)
        } else {
            // Offline index/import validation only. Decoding is checked separately in the player.
            try Data([0,0,0,20,102,116,121,112,105,115,111,109,0,0,0,0,105,115,111,109]).write(to:clip)
        }
        let imported = try files.importVideo(clip)
        let file = files.localURL(imported)!
        precondition(files.usedBytes > 0 && imported.owner == owner.scope)
        let otherViewer = "B"
        let first = owner.scope
        owner.signOut()
        precondition(files.items.isEmpty && files.ready(imported.videoID) == nil)
        try await owner.acceptLinkedAccount(token:otherViewer+"7",email:"")
        precondition(owner.scope != first && files.usedBytes == 0)
        files.remove(imported)
        files.resume(imported)
        files.pause(imported)
        try await files.retry(imported,library:owner)
        precondition(files.localURL(imported) == nil && FileManager.default.fileExists(atPath:file.path))
        let other = try files.importVideo(clip)
        precondition(files.items.map(\.id) == [other.id])
        let reopened = DownloadStore(location:directory, defaults:defaults)
        let nextOwner = MediaLibrary(defaults:defaults,vault:vault,cloud:client,activate:reopened.activate)
        precondition(reopened.items.map(\.id) == [other.id])
        try await nextOwner.acceptLinkedAccount(token:"A7",email:"")
        precondition(nextOwner.scope == first && reopened.items.map(\.id) == [imported.id])
        precondition(reopened.localURL(imported) == file && reopened.localURL(other) == nil)
        print("PASS 8 · offline import, stale controls, sign-out, restart and original viewer recovery")
        let broken = directory.appendingPathComponent("unavailable")
        try FileManager.default.createDirectory(at:broken,withIntermediateDirectories:true)
        let index = broken.appendingPathComponent("index.json")
        let truncated = Data("[{".utf8)
        try truncated.write(to:index)
        let saved = DownloadStore(location:broken,defaults:defaults)
        saved.activate(first)
        precondition(saved.indexUnavailable)
        precondition((try? saved.importVideo(clip)) == nil)
        let original = try Data(contentsOf:index)
        precondition(original == truncated)
        print("PASS 9 · an unreadable download index is never replaced by an empty library")
        let household=fresh()
        try await household.acceptLinkedAccount(token:"A4",email:"household")
        household.autoplayNext=false; household.showSkipButtons=false
        let ownerScope=household.scope, ownerPicture=household.pictureAccount
        let primary=household.profiles[0], second=household.profiles[1]
        do {try await household.chooseProfile(second,pin:"wrong");fatalError("accepted wrong ticket")} catch {}
        precondition(household.scope == ownerScope)
        try await household.chooseProfile(second,pin:"valid")
        precondition(household.selectedProfile=="C" && household.history.isEmpty && household.pictureAccount != ownerPicture)
        let restored=fresh()
        await restored.restoreConnection()
        precondition(restored.autoplayNext && restored.showSkipButtons)
        precondition(restored.selectedProfile=="C" && restored.profiles.contains(primary))
        try await restored.chooseProfile(primary,pin:"")
        precondition(!restored.autoplayNext && !restored.showSkipButtons)
        precondition(restored.scope == ownerScope && restored.pictureAccount == ownerPicture)
        let partnerBefore=restored.scope
        try await restored.watchTogether(second,pin:"valid")
        restored.remember(series,videoID:ep,label:"S10E4")
        restored.progress(videoID:ep,seconds:731,duration:1500)
        await restored.flushSync()
        precondition(restored.scope == partnerBefore && restored.partner?.id=="C")
        precondition(CloudPolicy.entries(Fixture.records["C"] ?? []).first?.seconds==731)
        restored.progress(videoID:ep,seconds:300,duration:1500)
        await restored.flushSync()
        precondition(CloudPolicy.entries(Fixture.records["C"] ?? []).first?.seconds==731)
        try await restored.endTogether()
        let before=Fixture.records["C"]!.first!
        let rating=ViewerRating(item:series,value:"liked",at:Date())
        try await client.save(key:"C1",entries:[],bookmarks:[],bookmarkChanges:[:],ratings:[series.id:rating])
        let ratedRow=Fixture.records["C"]!.first!
        precondition(ViewerRating.read(ratedRow)?.value=="liked" && before["_mtime"] as? String == ratedRow["_mtime"] as? String)
        precondition(CloudPolicy.entries([ratedRow]).first?.seconds==731)
        let cleared=ViewerRating(item:series,value:"cleared",at:rating.at.addingTimeInterval(1))
        try await client.save(key:"C1",entries:[],bookmarks:[],bookmarkChanges:[:],ratings:[series.id:cleared])
        try await client.save(key:"C1",entries:[],bookmarks:[],bookmarkChanges:[:],ratings:[series.id:rating])
        let finalRow=Fixture.records["C"]!.first!
        precondition(ViewerRating.read(finalRow)?.value=="cleared" && CloudPolicy.entries([finalRow]).first?.seconds==731)
        print("PASS shared viewing, no partner rewind, isolated rating with unchanged progress")
        print("PASS 10 · shared sign-in, invalid PIN, profile change, isolated restart and owner return")

    }
}
