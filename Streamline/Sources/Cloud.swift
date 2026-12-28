import Foundation

actor StremioAPI {
    private let session: URLSession
    init(session: URLSession? = nil) { self.session = session ?? {
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = ["User-Agent":"Streamline/1.0 (iOS)"]
        config.timeoutIntervalForRequest = 20; config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }() }
    func call(_ endpoint: String, body: [String:Any]) async throws -> Any {
        var request = URLRequest(url:URL(string:"https://api.strem.io/api/\(endpoint)")!)
        request.httpMethod = "POST"; request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject:body)
        do {
            let (data,response) = try await session.data(for:request)
            guard data.count < 20_000_000, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let result = try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
                throw AppFailure(message:"Stremio could not respond. Try again shortly.")
            }
            if result["error"] != nil { throw AppFailure(message: endpoint == "login" ? "Sign-in failed. Check your email and password, or use your private addon link instead." : "Stremio could not sync. Your local progress is safe; try refreshing your connection.") }
            guard let value = result["result"] else { throw AppFailure(message:"Stremio returned an incomplete response.") }
            return value
        } catch let error as AppFailure { throw error }
        catch { throw AppFailure(message:"Stremio could not connect. Your local data is safe.") }
    }
    func login(email: String, password: String) async throws -> String {
        let value = try await call("login",body:["type":"Login","email":email,"password":password,"facebook":false])
        guard let key = (value as? [String:Any])?["authKey"] as? String, !key.isEmpty else { throw AppFailure(message:"Stremio did not return a sign-in token.") }
        return key
    }
    struct LoginLink { let code: String; let url: URL }
    private func link(_ action: String, code: String? = nil) async throws -> [String:Any]? {
        var url = URLComponents(string:"https://link.stremio.com/api/v2/\(action.lowercased())")!
        url.queryItems = [URLQueryItem(name:"type",value:action)]
        if let code { url.queryItems?.append(URLQueryItem(name:"code",value:code)) }
        do {
            let (data,response) = try await session.data(from:url.url!)
            guard data.count < 1_000_000, let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw AppFailure(message:"Stremio sign-in could not connect.") }
            return (try JSONSerialization.jsonObject(with:data) as? [String:Any])?["result"] as? [String:Any]
        } catch is CancellationError { throw CancellationError() }
        catch { throw AppFailure(message:"Stremio sign-in could not connect. Try again.") }
    }
    func createLoginLink() async throws -> LoginLink {
        guard let response = try await link("Create"), let code = response["code"] as? String, let text = response["link"] as? String,
              let url = URL(string:text), url.scheme == "https", let host = url.host,
              host == "stremio.com" || host.hasSuffix(".stremio.com"), url.user == nil, url.password == nil else { throw AppFailure(message:"Stremio did not return a valid sign-in page.") }
        return LoginLink(code:code,url:url)
    }
    func linkedAccount(_ code: String) async throws -> (token:String,email:String)? {
        guard let result = try await link("Read",code:code), let token = result["authKey"] as? String else { return nil }
        let value = try await call("loginWithToken",body:["type":"LoginWithToken","token":token]) as? [String:Any]
        guard let auth = value?["authKey"] as? String else { throw AppFailure(message:"Stremio did not complete sign-in.") }
        return (auth,(value?["user"] as? [String:Any])?["email"] as? String ?? "Stremio account")
    }
    func addons(key: String) async throws -> [AddonDescriptor] {
        let value = try await call("addonCollectionGet",body:["type":"AddonCollectionGet","authKey":key,"update":true])
        guard let list = (value as? [String:Any])?["addons"] else { throw AppFailure(message:"Could not load your addons.") }
        let data = try JSONSerialization.data(withJSONObject:list)
        return try JSONDecoder().decode([AddonDescriptor].self,from:data).filter { (try? AddonAddress.normalize($0.transportUrl)) != nil }
    }
    func library(key: String, ids: [String] = []) async throws -> [[String:Any]] {
        let result = try await call("datastoreGet",body:["authKey":key,"collection":"libraryItem","ids":ids,"all":ids.isEmpty])
        guard let entries = result as? [[String:Any]] else { throw AppFailure(message:"Could not load your library.") }
        return entries
    }
    func save(key: String, entries: [WatchEntry], bookmarks: [MediaItem], bookmarkChanges: [String:Bool], ratings:[String:ViewerRating] = [:], partner:Bool=false) async throws {
        let ids = Array(Set(entries.map {$0.item.id} + Array(bookmarkChanges.keys) + Array(ratings.keys)))
        guard !ids.isEmpty else { return }
        let remote = try await library(key:key,ids:ids)
        let accepted = partner ? entries.filter { CloudPolicy.canShare($0,remote:remote) } : entries
        let changes = CloudPolicy.changes(entries:accepted,bookmarks:bookmarks,remote:remote,bookmarkChanges:bookmarkChanges,ratings:ratings)
        guard !changes.isEmpty else { return }
        _ = try await call("datastorePut",body:["authKey":key,"collection":"libraryItem","changes":changes])
    }
}

struct ViewerRating:Codable {
    var item:MediaItem
    var value:String
    var at:Date
    static func read(_ row:[String:Any])->Self? {
        guard let id=row["_id"] as? String, let name=row["name"] as? String,
              let value=row["blackboxTaste"] as? String, ["liked","loved","disliked","cleared"].contains(value),
              let at=CloudPolicy.date(row["blackboxTasteAt"] as? String) else {return nil}
        return Self(item:MediaItem(id:id,type:row["type"] as? String ?? "movie",name:name,poster:row["poster"] as? String),value:value,at:at)
    }
}

// Short-lived pairing. Only actual playback checkpoints can cross into the second viewer.
@MainActor final class SharedViewing {
    private var ticket=""
    private var pending=[String:WatchEntry]()
    private var sending=false
    func start(_ key:String) {ticket=key; pending=[:]}
    func record(_ entry:WatchEntry) {
        guard !ticket.isEmpty,entry.seconds>0,!entry.item.id.hasPrefix("local:") else {return}
        pending[entry.item.id]=entry
    }
    func flush(_ api:StremioAPI) async throws {
        let session=ticket
        while sending {try await Task.sleep(for:.milliseconds(50))}
        guard session==ticket else {throw CancellationError()}
        guard !ticket.isEmpty else {return}
        sending=true
        defer {sending=false}
        while !pending.isEmpty {
            let batch=Array(pending.values),key=ticket
            try await api.save(key:key,entries:batch,bookmarks:[],bookmarkChanges:[:],partner:true)
            guard key==ticket else {return}
            for e in batch where pending[e.item.id]?.updated==e.updated {pending[e.item.id]=nil}
        }
    }
}
enum CloudPolicy {
    static func canShare(_ e:WatchEntry,remote:[[String:Any]])->Bool {
        guard let row=remote.first(where:{$0["_id"] as? String==e.item.id}) else {return true}
        guard let old=entries([row]).first else {
            let state=row["state"] as? [String:Any]
            return state?["video_id"] == nil && state?["watched"] == nil
        }
        if old.videoID==e.videoID {return !ContinueWatchingPolicy.finished(old) && e.seconds>old.seconds}
        let ids=EpisodePolicy.available(in:e.item).map(\.id)
        if let a=ids.firstIndex(of:old.videoID),let b=ids.firstIndex(of:e.videoID) {return b>a}
        func number(_ id:String)->(Int,Int)? {
            let parts=id.split(separator:":")
            guard parts.count>=3,let s=Int(parts[parts.count-2]),let n=Int(parts.last!) else {return nil}
            return (s,n)
        }
        guard let a=number(old.videoID),let b=number(e.videoID) else {return false}
        return b>a
    }
    static func date(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return formatter.date(from:value) ?? ISO8601DateFormatter().date(from:value)
    }
    static func entries(_ rows: [[String:Any]]) -> [WatchEntry] {
        rows.compactMap { row in
            guard let id = row["_id"] as? String, let name = row["name"] as? String,
                  let state = row["state"] as? [String:Any], let offset = (state["timeOffset"] as? NSNumber)?.doubleValue, offset.isFinite, offset >= 0, offset < 31_536_000_000 else { return nil }
            let anchor = WatchedCodec.lastWatched(state["watched"] as? String)
            let complete = offset == 0 && ((state["flaggedWatched"] as? Int ?? 0) > 0 || (state["timesWatched"] as? Int ?? 0) > 0 || anchor != nil)
            guard offset > 0 || complete else { return nil }
            let rawDuration = (state["duration"] as? NSNumber)?.doubleValue ?? 0
            guard rawDuration.isFinite, rawDuration >= 0, rawDuration < 31_536_000_000 else { return nil }
            let duration = rawDuration/1000
            let videoID = (state["video_id"] as? String) ?? (complete ? anchor : nil) ?? id
            let item = MediaItem(id:id,type:row["type"] as? String ?? "movie",name:name,poster:row["poster"] as? String)
            let components = videoID.split(separator:":")
            let label = components.count >= 3 ? "Season \(components[components.count-2]) · Episode \(components.last!)" : name
            return WatchEntry(id:videoID,item:item,videoID:videoID,label:label,seconds:complete ? duration : offset/1000,duration:duration,updated:date(row["_mtime"] as? String) ?? .distantPast,markedWatched:complete ? true : nil)
        }
    }
    static func changes(entries: [WatchEntry], bookmarks: [MediaItem], remote: [[String:Any]], bookmarkChanges: [String:Bool]? = nil, ratings:[String:ViewerRating] = [:]) -> [[String:Any]] {
        let grouped = Dictionary(grouping:entries,by:{$0.item.id})
        let desired = bookmarkChanges ?? Dictionary(bookmarks.map { ($0.id,true) },uniquingKeysWith:{$1})
        let ids = Set(grouped.keys).union(desired.keys).union(ratings.keys)
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return ids.compactMap { id in
            let entry = grouped[id]?.max(by:{$0.updated < $1.updated})
            let old = remote.first(where:{$0["_id"] as? String == id})
            let rating=ratings[id].flatMap { $0.at >= (date(old?["blackboxTasteAt"] as? String) ?? .distantPast) ? $0 : nil }
            guard let item = entry?.item ?? rating?.item ?? bookmarks.first(where:{$0.id == id}) ?? old.flatMap({ row in (row["name"] as? String).map { MediaItem(id:id,type:row["type"] as? String ?? "movie",name:$0) } }) else { return nil }
            // Never replace newer remote progress or opaque episode watched flags.
            let updateProgress = entry.map { $0.updated >= (date(old?["_mtime"] as? String) ?? .distantPast) } ?? false
            let bookmarked = desired[id]
            guard updateProgress || bookmarked != nil || rating != nil else { return nil }
            var row = old ?? ["_id":id,"name":item.name,"type":item.type,"posterShape":"poster","removed":true,"temp":true,"_ctime":formatter.string(from:Date())]
            if let rating {
                row["blackboxTaste"]=rating.value
                row["blackboxTasteAt"]=formatter.string(from:rating.at)
            }
            if let poster = item.poster { row["poster"] = poster }
            if let bookmarked { row["removed"] = !bookmarked; row["temp"] = !bookmarked && (entry?.seconds ?? 0) > 0 }
            if updateProgress, let entry {
                var state = row["state"] as? [String:Any] ?? ["timeWatched":0,"overallTimeWatched":0,"timesWatched":0,"flaggedWatched":0,"noNotif":false]
                let complete = ContinueWatchingPolicy.finished(entry)
                state["video_id"] = entry.videoID; state["timeOffset"] = complete ? 0 : Int(entry.seconds * 1000); state["duration"] = Int(entry.duration * 1000)
                if complete {
                    if item.type == "series" || item.type == "anime", let field = WatchedCodec.completing(entry.videoID,item:item,previous:state["watched"] as? String) { state["watched"] = field }
                    if item.type == "movie" || state["watched"] == nil { state["flaggedWatched"] = 1 }
                }
                state["lastWatched"] = formatter.string(from:entry.updated)
                row["state"] = state
            }
            if row["state"] == nil { row["state"] = ["timeWatched":0,"overallTimeWatched":0,"timesWatched":0,"flaggedWatched":0,"timeOffset":0,"duration":0,"noNotif":false] }
            if updateProgress || bookmarked != nil || old == nil {
                row["_mtime"] = formatter.string(from:bookmarked == nil ? (entry?.updated ?? Date()) : Date())
            }
            return row
        }
    }
}

// Profile IDs, never display names, are the local storage boundaries.
// The household session supplies add-ons, never another viewer's progress.
struct TVViewer: Identifiable, Equatable {
    let id: String
    let name: String
    let owner: Bool
    let locked: Bool
    static let local = TVViewer(id: "Home", name: "My Profile", owner: true, locked: false)
    var storage: String { self == Self.local ? "Home" : "stremio." + id }

    static func roster(_ user: [String: Any]) throws -> [TVViewer] {
        guard let ownerID = user["_id"] as? String, !ownerID.isEmpty else {
            throw AppFailure(message: "Couldn’t verify the account.")
        }
        let raw = (user["premiumPrefs"] as? [String: Any])?["userProfiles"]
        var rows = [[String: Any]]()
        if let map = raw as? [String: [String: Any]] {
            rows = map.map { id, data in var row = data; row["_id"] = id; return row }
        } else if let list = raw as? [[String: Any]] { rows = list }
        else if raw != nil && !(raw is NSNull) { throw AppFailure(message: "Couldn’t read profiles.") }
        var viewers = [TVViewer]()
        var seen = Set<String>()
        for row in rows {
            guard let id = row["_id"] as? String, !id.isEmpty, seen.insert(id).inserted else { continue }
            let owner = id == ownerID
            let name = (row["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            viewers.append(TVViewer(id: id, name: name.isEmpty ? (owner ? "My Profile" : "Profile") : name,
                                    owner: owner, locked: row["hasPin"] as? Bool == true || row["locked"] as? Bool == true))
        }
        if !seen.contains(ownerID) {
            viewers.append(TVViewer(id: ownerID, name: "My Profile", owner: true, locked: false))
        }
        return viewers.sorted { $0.owner == $1.owner ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending : $0.owner }
    }
}

extension StremioAPI {
    func viewers(_ key: String) async throws -> [TVViewer] {
        let response = try await call("getUser", body: ["type":"GetUser", "authKey":key])
        guard let user = response as? [String: Any] else { throw AppFailure(message:"Couldn’t load profiles.") }
        return try TVViewer.roster(user)
    }
    func openViewer(_ viewer: TVViewer, key: String, pin: String) async throws -> String {
        if viewer.owner && !viewer.locked { return key }
        let result = try await call("premiumPrefs/authenticateProfile",
                                    body:["type":"AuthenticateProfile", "profileId":viewer.id, "authKey":key, "pin":pin])
        guard let row = result as? [String: Any], let token = row["authKey"] as? String, !token.isEmpty,
              (row["user"] as? [String: Any])?["_id"] as? String == viewer.id,
              viewer.owner || token != key else { throw AppFailure(message:"Couldn’t verify this profile.") }
        return token
    }
    func createViewer(_ name: String, key: String) async throws {
        _ = try await call("premiumPrefs/createProfile", body:["type":"CreateProfile", "authKey":key, "name":name,
            "cloneAddons":true, "canManageAddons":false, "pin":NSNull(), "avatar":NSNull(), "gravatarHash":NSNull()])
    }
}
