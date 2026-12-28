import SwiftUI

struct TVFeed: Decodable {
    struct Row: Decodable {
        let id, title, type, url: String
        let poster, description, series: String?
        let season, episode: Int?
    }
    var items: [Row]

    static func source(_ text: String) -> URL? {
        guard let u = URL(string: text), u.host != nil, u.user == nil, u.password == nil else { return nil }
        #if DEBUG
        if u.host == "127.0.0.1", u.scheme == "http" { return u }
        #endif
        return u.scheme == "https" ? u : nil
    }
    func catalogue() -> (items:[MediaItem], links:[String:URL]) {
        var list = [MediaItem](), links = [String:URL]()
        for row in items.prefix(2000) {
            let id = "feed:\(row.id)"
            guard !row.id.isEmpty, !row.title.isEmpty, links[id] == nil,
                  let url = Self.source(row.url), ["live","movie","series"].contains(row.type) else { continue }
            if row.type == "series" {
                guard let name = row.series, let season = row.season, let number = row.episode else { continue }
                let key = "show:" + name
                if !list.contains(where: { $0.id == key }) {
                    list.append(MediaItem(id:key,type:"series",name:name,poster:row.poster,videos:[]))
                }
                let i = list.firstIndex { $0.id == key }!
                list[i].videos?.append(Episode(id:id,title:row.title,season:season,episode:number,description:row.description))
            } else {
                list.append(MediaItem(id:id,type:row.type == "live" ? "tv" : "movie",name:row.title,poster:row.poster,description:row.description))
            }
            links[id] = url
        }
        for i in list.indices {
            list[i].videos?.sort { ($0.season ?? 0,$0.episode ?? 0) < ($1.season ?? 0,$1.episode ?? 0) }
        }
        return (list,links)
    }
}

extension MediaItem {
    var live: Bool { ["tv","channel","live"].contains(type) || behaviorHints?.isLive == true }
    var fromFeed: Bool { id.hasPrefix("feed:") || id.hasPrefix("show:") }
}

struct Viewer: Codable {
    var history = [WatchEntry]()
    var saved = [MediaItem]()
    var hidden = Set<String>()
    var pending = Set<String>()
    var edits = [String:Bool]()
    var removed: [String:Date]?
    var gridIDs:[String]?
    var gridSound:String?
    func restoreGrid(from live:[MediaItem])->[MediaItem] {
        (gridIDs ?? []).compactMap {id in live.first {$0.live && $0.id==id}}
    }
    mutating func rememberGrid(_ items:[MediaItem],sound:String) {
        let ids = items.filter(\.live).prefix(4).map(\.id)
        guard ids.count>1,ids.contains(sound) else {return}
        gridIDs=ids
        gridSound=sound
    }
    var recent: [MediaItem] { ContinueWatchingPolicy.shelf(history,hidden:removed ?? [:]).map(\.item) }
    mutating func dismiss(_ entry:WatchEntry) {
        if removed == nil { removed = [:] }
        removed?[entry.item.id] = entry.updated
    }
    mutating func merge(_ rows: [[String:Any]]) {
        for entry in CloudPolicy.entries(rows) {
            if let local = history.first(where: { $0.item.id == entry.item.id }), local.updated > entry.updated { continue }
            history.removeAll { $0.item.id == entry.item.id }
            history.append(entry)
            pending.remove(entry.item.id)
        }
        saved = saved.filter { $0.fromFeed || edits[$0.id] == true }
        for row in rows where row["removed"] as? Bool != true && row["temp"] as? Bool != true {
            guard let id = row["_id"] as? String, let title = row["name"] as? String,
                  edits[id] == nil, !saved.contains(where: { $0.id == id }) else { continue }
            saved.append(MediaItem(id:id,type:row["type"] as? String ?? "movie", name:title,poster:row["poster"] as? String))
        }
    }
    func picks(_ items:[MediaItem]) -> [MediaItem] {
        let watched = Set(history.map { $0.item.id })
        let genres = Set((history.map(\.item) + saved).flatMap { $0.genres ?? [] })
        return items.filter { !$0.live && !hidden.contains($0.id) && !watched.contains($0.id) }
            .sorted { genres.intersection($0.genres ?? []).count > genres.intersection($1.genres ?? []).count }
    }
}

@MainActor final class TVLibrary: ObservableObject {
    let cloud = StremioAPI(), media = MediaAPI()
    let profile: String
    private let sessionKey: String
    private let owner: Bool
    // Only the first verified owner can adopt unsent progress from build 40.
    static func adoptHomeCache(for viewer: TVViewer) {
        let defaults = UserDefaults.standard
        guard viewer.owner, viewer != .local, defaults.string(forKey: "originalOwner") == nil else { return }
        defaults.set(viewer.storage, forKey: "originalOwner")
        let target = "viewer." + viewer.storage
        if defaults.data(forKey: target) == nil, let old = defaults.data(forKey: "viewer.Home") {
            defaults.set(old, forKey: target)
            defaults.removeObject(forKey: "viewer.Home")
        }
    }
    private var connectionID: String {
        owner && UserDefaults.standard.string(forKey: "originalOwner") == profile ? "Home" : profile
    }
    static var householdKey: String { SecretStore.read("cloud.Home") }
    private var addons = [AddonDescriptor]()
    private var links = [String:URL]()
    private var sending = false
    private var revision = 0
    @Published var catalogue = [MediaItem]()
    @Published var viewer: Viewer
    @Published var details: [String:MediaItem] = [:]
    var cards:[WatchEntry] {
        ContinueWatchingPolicy.shelf(viewer.history,hidden:viewer.removed ?? [:],details:details)
    }
    var recent:[MediaItem] { cards.map(\.item) }
    var scheduleKey:[String] { ContinueWatchingPolicy.lookupKey(viewer.history) + viewer.saved.map(\.id) }
    var comingUp:[ScheduledEpisode] {
        ScheduledEpisode.upcoming(ScheduledEpisode.series(viewer.history,viewer.saved),details:details)
    }
    func loadEpisodeDetails() async {
        for item in ScheduledEpisode.series(viewer.history,viewer.saved) {
            guard !Task.isCancelled else {return}
            guard details[item.id] == nil else {continue}
            let result = await enriched(item)
            guard !Task.isCancelled else {return}
            if result.id == item.id, result.videos?.isEmpty == false {details[item.id] = result}
        }
    }
    func dismissCard(_ entry:WatchEntry) { viewer.dismiss(entry); persist() }
    func markWatched(_ entry:WatchEntry) {
        viewer.removed?[entry.item.id] = nil
        let duration = entry.upNext == nil ? entry.duration : 0
        let mark = WatchEntry(id:entry.targetID,item:summary(entry.item),videoID:entry.targetID,
                              label:entry.upNext?.label ?? entry.label,seconds:duration,duration:duration,
                              updated:Date(),markedWatched:true)
        viewer.history.removeAll { $0.item.id == entry.item.id }
        viewer.history.insert(mark,at:0)
        if connected && !entry.item.fromFeed { viewer.pending.insert(entry.item.id) }
        persist()
        Task { await flush() }
    }
    @Published var notice = ""
    @Published var busy = false
    // A saved credential lets us queue offline edits, but only a round trip
    // to both endpoints establishes that this TV has a usable session.
    enum Account: String {
        case local = "Stremio not linked"
        case checking = "Checking Stremio…"
        case verified = "Stremio connected"
        case unavailable = "Stremio sync unavailable"
    }
    @Published private(set) var account: Account = .local
    @Published private(set) var connected = false
    var sourceCount: Int {
        addons.filter { $0.manifest.resources?.contains { $0.name == "stream" } == true }.count
            + (links.isEmpty ? 0 : 1)
    }
    func hasSource(for item: MediaItem, video: String) -> Bool {
        if item.fromFeed { return links[video] != nil }
        return addons.contains { $0.manifest.supports("stream", type: item.type, videoID: video) }
    }
    @Published var code = ""
    var token: String { revision == 0 ? sessionKey : "" }
    var feedKey: String { "feed." + connectionID }
    var cache: String { "viewer." + profile }
    init(_ profile:String, session: String = "", owner: Bool = false) {
        self.owner = owner
        self.profile = profile
        self.sessionKey = session
        viewer = (try? JSONDecoder().decode(Viewer.self, from:UserDefaults.standard.data(forKey:"viewer." + profile) ?? Data())) ?? Viewer()
    }
    func persist() {
        if let data = try? JSONEncoder().encode(viewer) { UserDefaults.standard.set(data,forKey:cache) }
    }
    func link() async -> Bool {
        do {
            let link = try await cloud.createLoginLink()
            try Task.checkCancellation()
            code = link.code
            defer { code = "" }
            for _ in 0..<90 {
                try await Task.sleep(for:.seconds(3))
                if let account = try await cloud.linkedAccount(link.code) {
                    try Task.checkCancellation()
                    try SecretStore.save(account.token,account:"cloud.Home")
                    return true
                }
            }
            notice = "Link expired. Try again."
        } catch { if !Task.isCancelled { notice = "Couldn’t connect. Try again." } }
        return false
    }
    func disconnect() {
        revision += 1
        SecretStore.remove("cloud.Home")
        SecretStore.remove(feedKey)
        SecretStore.remove("addon." + connectionID)
        viewer = Viewer()
        addons = []; links = [:]; catalogue = []; connected = false; account = .local; notice = ""; persist()
    }
    func connect(_ text:String) async throws {
        let current = revision
        let input = text.trimmingCharacters(in:.whitespacesAndNewlines)
        if TVFeed.source(input)?.lastPathComponent == "manifest.json" {
            let addon = try await media.addon(input)
            try Task.checkCancellation()
            guard current == revision else { return }
            try SecretStore.save(addon.transportUrl,account:"addon." + connectionID)
            await load()
        } else {
            try await setFeed(input)
        }
    }
    func setFeed(_ text:String) async throws {
        let current = revision
        let input = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let url = TVFeed.source(input) else { throw AppFailure(message:"Use an HTTPS feed.") }
        let feed = try await media.decode(TVFeed.self,url:url,cachePolicy:.reloadIgnoringLocalCacheData)
        let result = feed.catalogue()
        guard !result.items.isEmpty else { throw AppFailure(message:"No compatible titles found.") }
        try Task.checkCancellation()
        guard current == revision else { return }
        try SecretStore.save(input,account:feedKey)
        accept(result)
    }
    private func accept(_ result: (items:[MediaItem], links:[String:URL])) {
        links = result.links
        catalogue = result.items + catalogue.filter { !$0.fromFeed }
        notice = ""
    }
    func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        notice = ""
        let key = token
        connected = !key.isEmpty
        account = connected ? .checking : .local
        let feed = SecretStore.read(feedKey)
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["BB_QA"], let url = TVFeed.source(test) {
            if let items = try? await media.decode(TVFeed.self,url:url) { accept(items.catalogue()) }
            return
        }
        #endif
        if !feed.isEmpty {
            do { try await setFeed(feed) } catch { notice = "Feed unavailable. Try Refresh." }
        }
        guard !Task.isCancelled else { return }
        if connected {
            do {
                async let sources = cloud.addons(key:Self.householdKey)
                let remote = try await cloud.library(key:key)
                guard key == token else { return }
                viewer.merge(remote); persist()
                let newAddons = try await sources
                guard key == token else { return }
                addons = newAddons
                account = .verified
                await flush()
            } catch {
                guard key == token, !Task.isCancelled else { return }
                account = .unavailable
                notice = "Sync paused. Your library is saved on this TV."
            }
        }
        let manifest = SecretStore.read("addon." + connectionID)
        if !manifest.isEmpty, let addon = try? await media.addon(manifest) {
            guard key == token, !Task.isCancelled else { return }
            addons.removeAll { $0.id == addon.id }
            addons.insert(addon,at:0)
        }
        async let series = try? media.browse("series")
        async let movies = try? media.browse("movie")
        var featured = (await series ?? []).prefix(24).map { $0 }
        featured += (await movies ?? []).prefix(24)
        guard key == token else { return }
        if !featured.isEmpty { catalogue = catalogue.filter(\.fromFeed) + featured }
        if catalogue.isEmpty && notice.isEmpty { notice = "Couldn’t load titles. Try Refresh." }
        let choices = addons.flatMap { a in (a.manifest.catalogs ?? []).map { CatalogChoice(addon:a,catalog:$0) } }
        for choice in choices.filter(SportsPolicy.isLiveCatalog).prefix(6) {
            let genre = choice.catalog.extra?.first { $0.name == "genre" }?.options?.first { $0.lowercased().contains("sport") } ?? ""
            if let channels = try? await media.catalog(choice,genre:genre) {
                guard key == token, !Task.isCancelled else { return }
                for var channel in channels.prefix(150) where !catalogue.contains(where: { $0.id == channel.id }) {
                    channel.sourceID = choice.addon.id
                    channel.behaviorHints = MetadataHints(isLive:true)
                    catalogue.append(channel)
                }
            }
        }
    }
    func enriched(_ item:MediaItem) async -> MediaItem {
        if item.fromFeed { return catalogue.first { $0.id == item.id } ?? item }
        if item.live { return item }
        return (try? await media.metadata(item)) ?? item
    }
    func streams(_ item:MediaItem, _ id:String) async -> [URL] {
        if let local = links[id] {return [local]}
        return await streamOptions(item,id).compactMap(\.playableURL)
    }
    func streamOptions(_ item:MediaItem,_ id:String) async -> [MediaStream] {
        if let local = links[id] { return [MediaStream(url:local.absoluteString)] }
        guard !item.fromFeed else { return [] }
        var urls = [MediaStream]()
        let candidates = addons.filter { $0.manifest.supports("stream",type:item.type,videoID:id) }
        let preferred = candidates.filter { $0.id == item.sourceID }
        for a in preferred + candidates.filter({ $0.id != item.sourceID }) {
            if Task.isCancelled { break }
            if let streams = try? await media.streams(manifest:a.transportUrl,type:item.type,videoID:id) {
                urls += streams.filter { ($0.behaviorHints?.proxyHeaders?.request ?? [:]).isEmpty && $0.playableURL != nil }
                if urls.contains(where:PlaybackEfficiencyPolicy.isNative) { break }
            }
        }
        let eligible=PlaybackEfficiencyPolicy.candidates(StreamPolicy.candidates(urls))
        if item.live {return eligible}
        return PlaybackMemory(scope:profile,series:item.id).ordered(eligible,videoID:id,title:item.videos?.first(where:{$0.id==id})?.title)
    }
    func toggle(_ item: MediaItem) {
        let add = !viewer.saved.contains { $0.id == item.id }
        viewer.saved.removeAll { $0.id == item.id }
        if add { viewer.saved.insert(summary(item),at:0) }
        if connected && !item.fromFeed && !item.live { viewer.edits[item.id] = add }
        persist()
        Task { await flush() }
    }
    private func summary(_ item:MediaItem) -> MediaItem {
        MediaItem(id:item.id,type:item.type,name:item.name,poster:item.fromFeed ? nil : item.poster,
                  genres:item.genres,sourceID:item.sourceID,behaviorHints:item.behaviorHints)
    }
    func progress(_ item:MediaItem, id:String, seconds:Double, duration:Double) {
        guard !item.live, seconds.isFinite, seconds > 0, duration.isFinite, duration > 0 else { return }
        viewer.removed?[item.id] = nil
        if item.videos?.isEmpty == false && details[item.id] == nil { details[item.id] = item }
        let entry = WatchEntry(id:id,item:summary(item),videoID:id,label:item.name,seconds:seconds,duration:duration,updated:Date())
        viewer.history.removeAll { $0.item.id == item.id }
        viewer.history.insert(entry,at:0)
        if connected && !item.fromFeed { viewer.pending.insert(item.id) }
        persist()
        Task { await flush() }
    }
    func flush() async {
        guard connected, !sending else { return }
        sending = true
        defer { sending = false }
        let key = token
        while !key.isEmpty, key == token, !viewer.pending.isEmpty || !viewer.edits.isEmpty {
            let entries = viewer.history.filter { viewer.pending.contains($0.item.id) }
            let edits = viewer.edits
            guard !entries.isEmpty || !edits.isEmpty else { return }
            do {
                let payload = entries.map { entry -> WatchEntry in
                    var enriched = entry
                    if let detail = details[entry.item.id] { enriched.item = detail }
                    return enriched
                }
                try await cloud.save(key:key,entries:payload,bookmarks:viewer.saved.filter { edits[$0.id] == true },bookmarkChanges:edits)
                guard key == token else { return }
                for e in entries where viewer.history.contains(where: { $0.item.id == e.item.id && $0.updated == e.updated }) { viewer.pending.remove(e.item.id) }
                for (id,value) in edits where viewer.edits[id] == value { viewer.edits[id] = nil }
                persist()
            } catch { if key == token { account = .unavailable; notice = "Sync paused. Refresh to retry." }; return }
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

enum ViewerReturn {
    static func canResume(leftAt: Double, now: Double) -> Bool {
        leftAt > 0 && now >= leftAt && now - leftAt < 15 * 60
    }
}
