import Foundation
import SwiftUI
import CryptoKit

struct LibraryVault {
    var read: (String) -> String
    var write: (String, String) throws -> Void
    var remove: (String) -> Void
    static let device = LibraryVault(read: SecretStore.read, write: SecretStore.save, remove: SecretStore.remove)
}

private struct LibraryState: Codable {
    var history: [WatchEntry] = []
    var bookmarks: [MediaItem] = []
    var edits: [String:Bool] = [:]
    var pending: Set<String> = []
    var hidden: [String:Date]?
    var ratings:[String:ViewerRating]?
}

private struct LinkedAccount: Codable {
    let token: String
    let email: String
    let viewer: String
    var householdToken: String?
    var ownerID: String?
    var name: String?
    var household: String { householdToken ?? token }
    var owner: String { ownerID ?? viewer }
    var scope: String {
        SHA256.hash(data:Data(viewer.utf8)).map { String(format:"%02x",$0) }.joined()
    }
}

@MainActor final class MediaLibrary: ObservableObject {
    @Published var manifest = ""
    @Published var history: [WatchEntry] = []
    @Published var addons: [AddonDescriptor] = []
    @Published var bookmarks: [MediaItem] = []
    @Published var accountEmail = ""
    private let joint=SharedViewing()
    @Published private(set) var partner:TVViewer?
    private var pendingRatings=[String:ViewerRating]()
    var receiveRatings:([ViewerRating])->Void = {_ in}
    func rate(_ rating:ViewerRating) {
        guard account != nil,!rating.item.id.hasPrefix("local:") else {return}
        pendingRatings[rating.item.id]=rating
        save()
        Task {await flushSync()}
    }
    func watchTogether(_ person:TVViewer,pin:String) async throws {
        guard let account,profiles.contains(person),person.id != selectedProfile else {throw CancellationError()}
        let epoch=generation
        let ticket=try await cloud.openViewer(person,key:account.household,pin:pin)
        guard epoch == generation,!Task.isCancelled,ticket != account.token else {throw CancellationError()}
        joint.start(ticket); partner=person
    }
    func endTogether() async throws {
        try await joint.flush(cloud)
        joint.start("");partner=nil
    }
    @Published private(set) var profiles:[TVViewer] = []
    @Published private(set) var profileIssue = ""
    var selectedProfile:String { account?.viewer ?? "" }
    var profileName:String {
        profiles.first { $0.id == selectedProfile }?.name ?? account?.name ?? (account == nil ? "Account" : "My Profile")
    }
    var pictureAccount:String { pictureKey(selectedProfile) }
    func pictureKey(_ id:String) -> String {
        guard let account else {return ""}
        return id == account.owner ? account.email : "viewer." + id
    }
    func reloadProfiles() async {
        guard let account else {return}
        let epoch=generation
        do {
            let list=try await cloud.viewers(account.household)
            guard epoch == generation, !Task.isCancelled else {return}
            guard list.first(where:{$0.owner})?.id == account.owner else {throw CancellationError()}
            profiles=list
            profileIssue=""
            if ProfilePictures.shared.syncEnabled {
                for person in list { ProfilePictures.shared.link(account:pictureKey(person.id),viewer:person.id) }
            }
        } catch {
            if generation == epoch && !Task.isCancelled { profileIssue="Couldn’t refresh profiles. Try again." }
        }
    }
    func chooseProfile(_ person:TVViewer,pin:String) async throws {
        guard let account,profiles.contains(person),person.id != selectedProfile else {return}
        let epoch=generation
        let ticket=try await cloud.openViewer(person,key:account.household,pin:pin)
        guard generation == epoch,!Task.isCancelled,profiles.contains(person) else {throw CancellationError()}
        let target=LinkedAccount(token:ticket,email:account.email,viewer:person.id,
                                 householdToken:account.household,ownerID:account.owner,name:person.name)
        save()
        try vault.write(String(decoding:try JSONEncoder().encode(target),as:UTF8.self),Self.sessionKey)
        switchTo(target)
        await refreshAccount()
    }
    func addProfile(_ name:String) async throws {
        let label=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let account,!label.isEmpty else {throw AppFailure(message:"Enter a profile name.")}
        let epoch=generation
        try await cloud.createViewer(label,key:account.household)
        guard epoch == generation else {throw CancellationError()}
        await reloadProfiles()
    }
    @Published var syncMessage = ""
    @Published var syncing = false
    @Published private(set) var scope = "local"
    let cloud: StremioAPI
    let api = MediaAPI()
    private let defaults: UserDefaults
    private let vault: LibraryVault
    private var account: LinkedAccount?
    private var generation = UUID()
    private var sending = false
    private var acknowledgedWrites = 0
    private var syncTask: Task<Void,Never>?
    private var bookmarkChanges: [String:Bool] = [:]
    private var dirty: Set<String> = []
    private var storageKey: String { "blackbox.library.v2." + scope }
    private var providerKey: String { "blackbox.providers." + scope }
    private var manifestKey: String { "blackbox.manifest." + scope }
    private static let sessionKey = "blackbox.session.v2"
    private let activate: (String) -> Void
    var connected: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--season-download-demo") { return true }
        #endif
        return !manifest.isEmpty || addons.contains { $0.manifest.resources?.contains(where: {$0.name == "stream"}) == true }
    }
    var catalogs: [CatalogChoice] { addons.flatMap { addon in (addon.manifest.catalogs ?? []).filter {$0.required.isEmpty || $0.required == ["genre"] && $0.extra?.first(where:{$0.name == "genre"})?.options?.isEmpty == false}.map { CatalogChoice(addon:addon,catalog:$0) } } }
    @Published private(set) var shelfDetails:[String:MediaItem] = [:]
    @Published private var removed:[String:Date] = [:]
    var continueWatching: [WatchEntry] {
        ContinueWatchingPolicy.shelf(history,hidden:removed,details:shelfDetails)
    }
    var scheduleKey:[String] { ContinueWatchingPolicy.lookupKey(history) + bookmarks.map(\.id) }
    var comingUp:[ScheduledEpisode] {
        ScheduledEpisode.upcoming(ScheduledEpisode.series(history,bookmarks),details:shelfDetails)
    }
    func loadEpisodeDetails() async {
        let epoch = generation
        let items = ScheduledEpisode.series(history,bookmarks)
        for item in items {
            guard !Task.isCancelled, epoch == generation else {return}
            guard shelfDetails[item.id] == nil else {continue}
            if let data = try? await metadata(item), data.id == item.id, data.videos?.isEmpty == false,
               epoch == generation, !Task.isCancelled { shelfDetails[item.id] = data }
        }
    }
    func dismissCard(_ entry: WatchEntry) {
        removed[entry.item.id] = entry.updated
        save()
    }
    func markWatched(_ card: WatchEntry) {
        removed[card.item.id] = nil
        let id = card.targetID
        let duration = history.first(where:{$0.id == id})?.duration ?? 0
        let entry = WatchEntry(id:id,item:card.item,videoID:id,label:card.upNext?.label ?? card.label,
                               seconds:duration,duration:duration,updated:Date(),markedWatched:true)
        history.removeAll { $0.id == id }
        history.insert(entry,at:0)
        if account != nil && !entry.item.id.hasPrefix("local:") { dirty.insert(id) }
        save()
        Task { await flushSync() }
    }
    func playCard(_ card:WatchEntry, episode:Episode? = nil, startOver:Bool = false) async throws -> PlaybackRequest {
        let epoch = generation
        let video = episode?.id ?? card.targetID
        let label = episode?.label ?? card.upNext?.label ?? card.label
        let item = card.item
        let file = DownloadStore.shared.ready(video).flatMap { DownloadStore.shared.localURL($0) }
        var candidates:[MediaStream] = []
        if file == nil {
            candidates = StreamPolicy.candidates(try await streams(item,videoID:video))
            guard !candidates.isEmpty else { throw AppFailure(message:"No playable source. Open this title to choose a source or check Settings.") }
        }
        guard generation == epoch, !Task.isCancelled else { throw CancellationError() }
        remember(item,videoID:video,label:label)
        return PlaybackRequest(title:label,videoID:video,streams:candidates,localURL:file,item:item,startOver:startOver)
    }
    @ViewBuilder func cardMenu(_ entry:WatchEntry, play:@escaping (Episode?,Bool)->Void) -> some View {
        Button("Start Over",systemImage:"arrow.counterclockwise") { play(nil,true) }
        if !entry.episodeChoices.isEmpty {
            Menu("Choose Episode",systemImage:"list.bullet") {
                ForEach(entry.episodeChoices) { episode in
                    Button(episode.label) { play(episode,false) }
                }
            }
        }
        Button("Mark as Watched",systemImage:"checkmark") { self.markWatched(entry) }
        Button("Remove from Continue Watching",systemImage:"minus.circle") { self.dismissCard(entry) }
    }

    @Published var autoplayNext=true {
        didSet {defaults.set(autoplayNext,forKey:"streamline.autoplayNext." + scope)}
    }
    @Published var showSkipButtons=true {
        didSet {defaults.set(showSkipButtons,forKey:"blackbox.showSkipButtons." + scope)}
    }

    init(defaults:UserDefaults = .standard, vault:LibraryVault = .device,
         cloud:StremioAPI = StremioAPI(), activate:@escaping (String)->Void = { _ in }) {
        self.defaults = defaults
        self.vault = vault
        self.cloud = cloud
        self.activate = activate
        let data = Data(vault.read(Self.sessionKey).utf8)
        if let existing = try? JSONDecoder().decode(LinkedAccount.self,from:data),
           !existing.viewer.isEmpty, !existing.token.isEmpty {
            switchTo(existing)
        } else {
            switchTo(nil)
            if vault.read("authKey").isEmpty && !defaults.bool(forKey:"blackbox.migrated.v2") {
                // A signed-out legacy cache may still contain the last user's titles.
                // Keep the original intact and claim only device-local imports.
                if history.isEmpty { history = legacyHistory.filter { $0.item.id.hasPrefix("local:") } }
                if manifest.isEmpty { manifest = vault.read("manifest") }
                if addons.isEmpty { addons = decodeAddons(vault.read("addons")) }
                if !manifest.isEmpty || !addons.isEmpty {
                    try? saveAddons()
                    try? vault.write(manifest,manifestKey)
                }
                save()
            }
        }
    }

    private var legacyHistory: [WatchEntry] {
        defaults.data(forKey:"streamline.history.v1").flatMap {
            try? JSONDecoder().decode([WatchEntry].self,from:$0)
        } ?? []
    }

    private func decodeAddons(_ text:String) -> [AddonDescriptor] {
        (try? JSONDecoder().decode([AddonDescriptor].self,from:Data(text.utf8))) ?? []
    }

    private func switchTo(_ target: LinkedAccount?) {
        generation = UUID()
        syncTask?.cancel()
        syncTask = nil
        syncing = false
        sending = false
        if account?.owner != target?.owner {
            for p in profiles { ProfilePictures.shared.unlink(account:pictureKey(p.id)) }
            profiles=[]; profileIssue=""
        }
        joint.start("");partner=nil
        account = target
        accountEmail = target?.email ?? ""
        scope = target?.scope ?? "local"
        let useLegacy = target?.owner == target?.viewer
        func preference(_ key:String) -> Bool {
            if let value=defaults.object(forKey:key+"."+scope) as? Bool {return value}
            return useLegacy ? (defaults.object(forKey:key) as? Bool ?? true) : true
        }
        autoplayNext=preference("streamline.autoplayNext")
        showSkipButtons=preference("blackbox.showSkipButtons")
        let state = defaults.data(forKey:storageKey).flatMap {
            try? JSONDecoder().decode(LibraryState.self,from:$0)
        } ?? LibraryState()
        history = state.history
        shelfDetails = [:]
        removed = state.hidden ?? [:]
        bookmarks = state.bookmarks
        bookmarkChanges = state.edits
        pendingRatings=state.ratings ?? [:]
        dirty = state.pending
        addons = decodeAddons(vault.read(providerKey))
        manifest = vault.read(manifestKey)
        syncMessage = ""
        activate(scope)
    }

    func restoreConnection() async {
        if account != nil {
            async let roster:Void=reloadProfiles()
            await refreshAccount()
            await roster
            return
        }
        let old = vault.read("authKey")
        if !old.isEmpty && !defaults.bool(forKey:"blackbox.migrated.v2") {
            do { try await link(token:old,email:vault.read("email"),migrating:true) }
            catch { syncMessage = "Connect to verify your saved account. Your offline files are safe." }
            return
        }
        let epoch = generation
        if !manifest.isEmpty && addons.isEmpty, let addon = try? await api.addon(manifest), epoch == generation {
            addons = [addon]
        }
    }

    func signIn(email: String, password: String) async throws {
        let epoch = generation
        let token = try await cloud.login(email:email.trimmingCharacters(in:.whitespacesAndNewlines),password:password)
        guard generation == epoch else { throw CancellationError() }
        try await acceptLinkedAccount(token:token,email:email)
    }
    func acceptLinkedAccount(token:String,email:String) async throws {
        try await link(token:token,email:email,migrating:false)
    }
    private func link(token:String,email:String,migrating:Bool) async throws {
        let epoch = generation
        let user = try await cloud.call("getUser",body:["type":"GetUser","authKey":token]) as? [String:Any]
        guard let id = user?["_id"] as? String, !id.isEmpty, !token.isEmpty else {
            throw AppFailure(message:"Could not verify this profile. Please sign in again.")
        }
        guard epoch == generation, !Task.isCancelled else { throw CancellationError() }
        let label = user?["email"] as? String ?? email
        let roster=(try? TVViewer.roster(user ?? [:])) ?? []
        let target = LinkedAccount(token:token,email:label.isEmpty ? "Stremio account" : label,viewer:id,name:roster.first(where:{$0.owner})?.name)
        // Commit credentials and ownership together. A failed write keeps the old session usable.
        try vault.write(String(decoding:try JSONEncoder().encode(target),as:UTF8.self),Self.sessionKey)
        if migrating && defaults.string(forKey:DownloadStore.legacyOwnerKey) == nil {
            defaults.set(target.scope, forKey:DownloadStore.legacyOwnerKey)
        }
        switchTo(target)
        profiles=roster
        if migrating && defaults.data(forKey:storageKey) == nil {
            // Only the original verified session can recover unsent edits. Old clean
            // cloud rows are re-read from its server, never blindly reassigned.
            let pending = Set(defaults.stringArray(forKey:"streamline.pendingSync") ?? [])
            history = legacyHistory.filter { pending.contains($0.id) || $0.item.id.hasPrefix("local:") }
            dirty = Set(history.map(\.id)).intersection(pending)
            bookmarkChanges = defaults.dictionary(forKey:"streamline.bookmarkChanges") as? [String:Bool] ?? [:]
            if let data = defaults.data(forKey:"streamline.bookmarks"),
               let old = try? JSONDecoder().decode([MediaItem].self,from:data) {
                bookmarks = old.filter { bookmarkChanges[$0.id] == true || $0.id.hasPrefix("local:") }
            }
            manifest = vault.read("manifest")
            addons = decodeAddons(vault.read("addons"))
            try? vault.write(manifest,manifestKey)
            try? saveAddons()
            save()
        }
        defaults.set(true,forKey:"blackbox.migrated.v2")
        await refreshAccount()
    }
    func signOut() {
        save()
        if !accountEmail.isEmpty { ProfilePictures.shared.unlink(account:accountEmail) }
        // Discard authentication and provider addresses. Offline edits remain
        // in the old viewer's namespace until that person signs in again.
        for key in [Self.sessionKey,"authKey","email","addons","manifest",providerKey,manifestKey] {
            vault.remove(key)
        }
        defaults.set(true,forKey:"blackbox.migrated.v2")
        switchTo(nil)
        syncMessage = "Signed out"
    }
    func connectAddon(_ link: String) async throws {
        let epoch = generation
        let addon = try await api.addon(link)
        guard epoch == generation else { throw CancellationError() }
        addons.removeAll { $0.id == addon.id }; addons.append(addon)
        try saveAddons()
        if addon.manifest.name.localizedCaseInsensitiveContains("aiostreams") || manifest.isEmpty {
            try vault.write(addon.transportUrl,manifestKey); manifest = addon.transportUrl
        }
    }
    private func saveAddons() throws {
        try vault.write(String(decoding:JSONEncoder().encode(addons),as:UTF8.self),providerKey)
    }
    func refreshAccount() async {
        guard let account, !syncing, !sending else { return }
        let epoch = generation
        syncing = true
        defer { if generation == epoch { syncing = false } }
        if ProfilePictures.shared.syncEnabled {
            ProfilePictures.shared.link(account:pictureAccount,viewer:account.viewer)
        }
        do {
            async let imported = cloud.addons(key:account.household)
            let writes = acknowledgedWrites
            let rows = try await cloud.library(key:account.token)
            guard generation == epoch else { return }
            // A save may have completed while the network was returning an older snapshot.
            if writes == acknowledgedWrites {
                merge(rows)
                let ratings=rows.compactMap(ViewerRating.read).filter { $0.at > (pendingRatings[$0.item.id]?.at ?? .distantPast) }
                for rating in ratings {pendingRatings[rating.item.id]=nil}
                receiveRatings(ratings)
            }
            let fresh = try await imported
            guard generation == epoch else { return }
            addons = fresh
            try saveAddons()
            if let aio = addons.first(where:{$0.manifest.name.localizedCaseInsensitiveContains("aiostreams")}) {
                try vault.write(aio.transportUrl,manifestKey)
                manifest = aio.transportUrl
            }
            syncMessage = "Connected · \(addons.count) addons imported"
        } catch {
            guard generation == epoch else { return }
            syncMessage = error.localizedDescription
        }
        await flushSync()
    }

    private func merge(_ rows:[[String:Any]]) {
        for entry in CloudPolicy.entries(rows) {
            if let i = history.firstIndex(where: { $0.id == entry.id }) {
                if entry.updated > history[i].updated {
                    dirty.remove(entry.id)
                    var newer = entry
                    if history[i].item.videos != nil { newer.item = history[i].item }
                    history[i] = newer
                }
            } else { history.append(entry) }
        }
        // This is a full library read. Drop deleted cloud saves while offline
        // additions and removals take precedence until acknowledged.
        bookmarks = bookmarks.filter { $0.id.hasPrefix("local:") || bookmarkChanges[$0.id] == true }
        var seen = Set(bookmarks.map(\.id))
        for row in rows where row["removed"] as? Bool != true && row["temp"] as? Bool != true {
            guard let id = row["_id"] as? String, let name = row["name"] as? String,
                  bookmarkChanges[id] == nil, seen.insert(id).inserted else { continue }
            bookmarks.append(MediaItem(id:id,type:row["type"] as? String ?? "movie",name:name,poster:row["poster"] as? String))
        }
        history.sort { $0.updated > $1.updated }
        save()
    }

    func flushSync() async {
        guard let account, !sending else { return }
        let epoch = generation
        sending = true
        defer { if generation == epoch { sending = false } }
        do {try await joint.flush(cloud)} catch {if generation==epoch {profileIssue="Shared progress pending. Retry sync."}}
        while generation == epoch && (!dirty.isEmpty || !bookmarkChanges.isEmpty || !pendingRatings.isEmpty) {
            let ratings=pendingRatings
            let pendingBookmarks = bookmarkChanges
            let snapshot = history.filter { dirty.contains($0.id) }
            guard !snapshot.isEmpty || !pendingBookmarks.isEmpty || !ratings.isEmpty else { return }
            do {
                try await cloud.save(key:account.token,entries:snapshot,bookmarks:bookmarks,bookmarkChanges:pendingBookmarks,ratings:ratings)
                guard generation == epoch else { return }
                for (id,r) in ratings where pendingRatings[id]?.at==r.at {pendingRatings[id]=nil}
                acknowledgedWrites += 1
                for entry in snapshot where history.first(where:{$0.id == entry.id})?.updated == entry.updated { dirty.remove(entry.id) }
                for (id,value) in pendingBookmarks where bookmarkChanges[id] == value { bookmarkChanges.removeValue(forKey:id) }
                save()
                syncMessage = "Progress synced"
            } catch {
                if generation == epoch { syncMessage = "Progress saved locally · cloud sync will retry" }
                return
            }
        }
    }
    func toggleBookmark(_ item: MediaItem) {
        if bookmarks.contains(where:{$0.id == item.id}) { bookmarks.removeAll {$0.id == item.id} }
        else { bookmarks.append(item) }
        if account != nil && !item.id.hasPrefix("local:") {
            bookmarkChanges[item.id] = bookmarks.contains(where:{$0.id == item.id})
        }
        save(); Task { await flushSync() }
    }
    func metadata(_ item: MediaItem) async throws -> MediaItem {
        #if DEBUG
        if item.id == "fixture-season" && ProcessInfo.processInfo.arguments.contains("--season-download-demo") { return item }
        #endif
        if let source = addons.first(where:{$0.id == item.sourceID}), source.manifest.supports("meta",type:item.type,videoID:item.id) {
            return try await api.metadata(item,addon:source)
        }
        if item.id.hasPrefix("tt") { return try await api.metadata(item) }
        for addon in addons where addon.manifest.supports("meta",type:item.type,videoID:item.id) {
            if let result = try? await api.metadata(item,addon:addon) { return result }
        }
        return item
    }
    func streams(_ item: MediaItem, videoID: String) async throws -> [MediaStream] {
        #if DEBUG
        if item.id == "fixture-season" && ProcessInfo.processInfo.arguments.contains("--season-download-demo") {
            if videoID.hasSuffix(":2") { return [] }
            return [MediaStream(name:"Public Blender trailer",url:"https://download.blender.org/peach/trailer/trailer_480p.mov")]
        }
        if item.id == "fixture-live" && ProcessInfo.processInfo.arguments.contains("--live-recovery-demo") {
            return [MediaStream(name:"Apple public HLS example",url:"https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_adv_example_hevc/master.m3u8")]
        }
        if item.id == "fixture-series" && ProcessInfo.processInfo.arguments.contains("--next-demo") {
            return [MediaStream(name:"Public Blender test film",url:"https://download.blender.org/peach/trailer/trailer_480p.mov")]
        }
        #endif
        let primary = addons.first(where:{$0.id == item.sourceID && $0.manifest.supports("stream",type:item.type,videoID:videoID)})
        if let primary, !primary.manifest.name.localizedCaseInsensitiveContains("cinemeta") {
            if let result = try? await api.streams(manifest:primary.transportUrl,type:item.type,videoID:videoID), !StreamPolicy.candidates(result).isEmpty { return result }
        }
        if !manifest.isEmpty && ["movie","series","anime"].contains(item.type) {
            if let result = try? await api.streams(manifest:manifest,type:item.type,videoID:videoID), !StreamPolicy.candidates(result).isEmpty { return result }
        }
        var all: [MediaStream] = []
        await withTaskGroup(of:[MediaStream].self) { group in
            for addon in addons where addon.manifest.supports("stream",type:item.type,videoID:videoID) && addon.id != primary?.id && addon.transportUrl != manifest {
                group.addTask { (try? await self.api.streams(manifest:addon.transportUrl,type:item.type,videoID:videoID)) ?? [] }
            }
            for await result in group { all.append(contentsOf:result) }
        }
        return all
    }
    func sportsStreams(_ items: [MediaItem]) async -> [MediaStream] {
        // Resolve the grouped variants concurrently, preserving their preference order.
        // Keep this bounded: a tap must not open every channel in the directory.
        let results = await withTaskGroup(of:(Int,[MediaStream]).self,returning:[(Int,[MediaStream])].self) { group in
            for (index,item) in items.prefix(4).enumerated() {
                group.addTask { (index,(try? await self.streams(item,videoID:item.behaviorHints?.defaultVideoId ?? item.id)) ?? []) }
            }
            var values:[(Int,[MediaStream])] = []
            for await value in group { values.append(value) }
            return values
        }
        guard !Task.isCancelled else { return [] }
        return StreamPolicy.candidates(results.sorted { $0.0 < $1.0 }.flatMap { $0.1 })
    }
    func remember(_ item: MediaItem, videoID: String, label: String) {
        if let i = history.firstIndex(where: { $0.id == videoID }) { history[i].item = item; history[i].label = label; save(); return }
        history.insert(WatchEntry(id: videoID, item: item, videoID: videoID, label: label, seconds: 0, duration: 0, updated: Date()), at: 0)
        save()
    }
    func progress(videoID: String, seconds: Double, duration: Double) {
        guard let index = history.firstIndex(where: { $0.id == videoID }), seconds > 0 else { return }
        removed[history[index].item.id] = nil
        history[index].markedWatched = nil
        history[index].seconds = seconds; history[index].duration = duration; history[index].updated = Date()
        joint.record(history[index])
        if account != nil && !history[index].item.id.hasPrefix("local:") { dirty.insert(videoID) }; history.sort { $0.updated > $1.updated }
        save()
        if syncTask == nil && account != nil {
            let epoch = generation
            syncTask = Task { [weak self] in
                try? await Task.sleep(for:.seconds(25))
                guard let self, !Task.isCancelled, self.generation == epoch else { return }
                self.syncTask = nil
                await self.flushSync()
            }
        }
    }
    /// Test playback from development ("Player Test Pattern", "Public playback verification") is not viewing.
    static let demoTitles: Set<String> = ["Player Test Pattern","Public playback verification"]
    func removeDemoHistory() {
        let before = history.count
        history.removeAll { Self.demoTitles.contains($0.item.name) || Self.demoTitles.contains($0.label) || $0.videoID == "mac-test" }
        if history.count != before { save() }
    }
    func resume(_ videoID: String) -> Double {
        guard let entry = history.first(where: { $0.id == videoID }), !ContinueWatchingPolicy.finished(entry) else { return 0 }
        return entry.seconds
    }
    private func save() {
        let retained = history.enumerated().compactMap { i,entry in
            i < 60 || dirty.contains(entry.id) ? entry : nil
        }
        let state = LibraryState(history:retained, bookmarks:bookmarks, edits:bookmarkChanges, pending:dirty,hidden:removed,ratings:pendingRatings)
        if let data = try? JSONEncoder().encode(state) { defaults.set(data,forKey:storageKey) }
    }
}

final class DownloadStore: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared:DownloadStore = {
        #if DEBUG && os(macOS)
        if ProcessInfo.processInfo.arguments.contains("--sports-layout-demo") {
            return DownloadStore(location:FileManager.default.temporaryDirectory.appendingPathComponent("BlackBox-Layout/Offline"))
        }
        #endif
        return DownloadStore()
    }()
    static let legacyOwnerKey = "blackbox.offline.legacyOwner"
    @Published private var records: [OfflineItem] = []
    @Published private var scope = "local"
    private let defaults:UserDefaults
    private var generation = UUID()
    private func belongs(_ item:OfflineItem) -> Bool {
        if let owner = item.owner { return owner == scope }
        if item.videoID.hasPrefix("local:") { return scope == "local" }
        // Never let a new sign-in claim another viewer's pre-upgrade downloads.
        return defaults.string(forKey:Self.legacyOwnerKey) == scope
    }
    var items:[OfflineItem] { records.filter(belongs) }
    private func visible(_ item:OfflineItem) -> OfflineItem? {
        records.first { $0.id == item.id && belongs($0) }
    }
    @MainActor func activate(_ newScope:String) {
        guard scope != newScope else { return }
        generation = UUID()
        for task in resolving.values { task.cancel() }
        resolving.removeAll()
        for i in records.indices where records[i].state == "Finding stream…" {
            records[i].state = "Queued"
        }
        scope = newScope
        persist()
        pumpQueue()
    }
    var backgroundCompletion: (() -> Void)?
    private var session: URLSession!
    private let folder: URL
    private let index: URL
    private(set) var indexUnavailable = false
    let indexError = "Reopen BlackBox after unlocking your device. Your files are unchanged."
    private weak var queueLibrary: MediaLibrary?
    private var resolving: [UUID:Task<Void,Never>] = [:]
    private var pumping = false
    #if DEBUG
    private var fixturePeakTransfers = 0
    #endif
    override convenience init() { self.init(location:nil) }
    init(location:URL?, defaults:UserDefaults = .standard) {
        self.defaults = defaults
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if os(macOS)
        folder = location ?? root.appendingPathComponent("BlackBox/Offline", isDirectory: true)
        #else
        folder = location ?? root.appendingPathComponent("Offline", isDirectory: true)
        #endif
        index = folder.appendingPathComponent("index.json")
        super.init()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var target = folder; try? target.setResourceValues(values)
        if FileManager.default.fileExists(atPath:index.path) {
            do { records = try JSONDecoder().decode([OfflineItem].self, from:Data(contentsOf:index)) }
            catch { indexUnavailable = true }
        }
        #if targetEnvironment(simulator)
        let config = URLSessionConfiguration.default
        #else
        let config = location != nil ? URLSessionConfiguration.ephemeral : URLSessionConfiguration.background(withIdentifier: "ca.milan.streamline.downloads.v1")
        #endif
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = 3600
        config.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        let restoredIDs = Set(records.map(\.id))
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                for i in self.records.indices where restoredIDs.contains(self.records[i].id) && ["Downloading","Finding stream…","Queued"].contains(self.records[i].state) {
                    if !tasks.contains(where: { $0.taskIdentifier == self.records[i].taskID && $0.taskDescription == self.records[i].id.uuidString }) {
                        self.records[i].state = self.records[i].state == "Downloading" ? "Interrupted — tap Retry" : "Queued"; self.records[i].taskID = nil
                    }
                }
                self.persist(); Task { @MainActor in self.pumpQueue() }
            }
        }
    }
    var usedBytes:Int64 { bytesUsed(by:items) }
    private func bytesUsed(by files:[OfflineItem]) -> Int64 { files.reduce(0) {total,item in
        guard let url=fileURL(item) else {return total}
        return total+Int64((try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)
    }}
    func checkCapacity(_ bytes:Int64,temporaryCopies:Int64=1,excluding:UUID?=nil) throws {
        try checkIndex()
        guard bytes>0,bytes<500_000_000_000 else {throw AppFailure(message:"Invalid video size.")}
        let limit=Int64(max(5,UserDefaults.standard.integer(forKey:"blackbox.offline.limitGB")==0 ? 50 : UserDefaults.standard.integer(forKey:"blackbox.offline.limitGB")))*1_000_000_000
        let reserved=records.filter {$0.id != excluding && ($0.state=="Downloading" || $0.state=="Paused" || $0.state=="Queued")}.reduce(Int64(0)) {$0+($1.expectedBytes ?? 0)}
        guard bytesUsed(by:records)+reserved+bytes<=limit else {throw AppFailure(message:"Your offline storage limit would be exceeded. Remove a local copy or increase the limit in Settings.")}
        let values=try folder.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        let available=values.volumeAvailableCapacityForImportantUsage ?? Int64(values.volumeAvailableCapacity ?? 0)
        guard available>bytes*temporaryCopies+300_000_000 else {throw AppFailure(message:"Not enough free space for this offline copy.")}
    }
    @MainActor func connectQueue(_ library: MediaLibrary) {
        queueLibrary = library
        activate(library.scope)
        pumpQueue()
    }
    @MainActor @discardableResult func enqueueSeason(_ media: MediaItem, season: Int, library: MediaLibrary) -> Int {
        guard !indexUnavailable, scope == library.scope else { return 0 }
        queueLibrary = library
        let episodes = SeasonDownloadPolicy.episodes(media,season:season,items:items)
        for episode in episodes {
            // Replace a failed job rather than creating a second entry for that episode.
            for old in items.filter({$0.videoID == episode.id && !SeasonDownloadPolicy.blocksDuplicate($0.state)}) { remove(old) }
            records.append(OfflineItem(id:UUID(),title:media.name+" · "+episode.label,videoID:episode.id,state:"Queued",media:media,episodeLabel:episode.label,owner:scope))
        }
        persist(); pumpQueue(); return episodes.count
    }
    /// One episode into the queue (Suggested downloads). False when it's already saved or queued.
    @MainActor @discardableResult func enqueue(_ media: MediaItem, episode: Episode, library: MediaLibrary) -> Bool {
        guard !indexUnavailable, scope == library.scope else { return false }
        queueLibrary = library
        guard !items.contains(where:{$0.videoID == episode.id && SeasonDownloadPolicy.blocksDuplicate($0.state)}) else { return false }
        for old in items.filter({$0.videoID == episode.id}) { remove(old) }
        records.append(OfflineItem(id:UUID(),title:media.name+" · "+episode.label,videoID:episode.id,state:"Queued",media:media,episodeLabel:episode.label,owner:scope))
        persist(); pumpQueue(); return true
    }
    @MainActor private func pumpQueue() {
        guard !pumping else { return }; pumping = true
        Task { @MainActor in
            let tasks = await session.allTasks
            pumping = false
            var slots = max(0,SeasonDownloadPolicy.parallelTransfers-records.filter {SeasonDownloadPolicy.occupiesSlot($0.state)}.count)
            for job in items.filter({$0.state == "Queued"}) where slots > 0 {
                guard let i = records.firstIndex(where:{$0.id == job.id && $0.state == "Queued"}) else { continue }
                if let task = tasks.first(where:{$0.taskIdentifier == job.taskID && $0.taskDescription == job.id.uuidString}) {
                    records[i].state = "Downloading"; task.resume(); slots -= 1
                } else if let library = queueLibrary, library.scope == scope, let media = job.media {
                    records[i].state = "Finding stream…"; slots -= 1
                    let epoch = generation
                    resolving[job.id] = Task { @MainActor in
                        defer {
                            if generation == epoch { resolving[job.id] = nil; pumpQueue() }
                        }
                        guard epoch == generation, library.scope == scope, !Task.isCancelled else { return }
                        do {
                            let sources = SeasonDownloadPolicy.sources(try await library.streams(media,videoID:job.videoID))
                            try Task.checkCancellation()
                            guard epoch == generation, library.scope == scope, items.contains(where:{$0.id == job.id && $0.state == "Finding stream…"}) else { return }
                            guard !sources.isEmpty else { throw AppFailure(message:"No downloadable file is available. Choose a stream or retry later.") }
                            var started = false
                            var lastError: Error?
                            for source in sources {
                                do { try begin(stream:source,job:job,immediate:true); started = true; break } catch { lastError = error }
                            }
                            guard started else { throw lastError ?? AppFailure(message:"No downloadable source could be started.") }
                        } catch {
                            if !Task.isCancelled, let index = records.firstIndex(where:{$0.id == job.id}) {
                                records[index].state = "Failed — "+error.localizedDescription; persist()
                            }
                        }
                    }
                }
            }
            persist()
        }
    }
    func start(stream: MediaStream, title: String, videoID: String, media: MediaItem? = nil, episodeLabel: String? = nil) throws {
        guard !items.contains(where:{$0.videoID == videoID && SeasonDownloadPolicy.blocksDuplicate($0.state)}) else { throw AppFailure(message:"This episode is already saved or in your download queue.") }
        let job = OfflineItem(id:UUID(),title:title,videoID:videoID,state:"Queued",media:media,episodeLabel:episodeLabel,owner:scope)
        try begin(stream:stream,job:job,immediate:false)
        Task { @MainActor in pumpQueue() }
    }
    private func begin(stream: MediaStream, job: OfflineItem, immediate: Bool) throws {
        try checkIndex()
        guard let url = stream.playableURL, !SeasonDownloadPolicy.sources([stream]).isEmpty else { throw AppFailure(message:"Choose a direct HTTPS video file for offline viewing.") }
        if let bytes = stream.behaviorHints?.videoSize {
            guard bytes.isFinite && bytes >= 0 && bytes < 500_000_000_000 else { throw AppFailure(message:"The source reported an invalid file size.") }
            if bytes > 0 { try checkCapacity(Int64(bytes),excluding:job.id) }
        }
        #if DEBUG
        // Unsigned simulator fixture has no credentials and cannot write to Keychain.
        let publicFixture = job.media?.id == "fixture-season" && ProcessInfo.processInfo.arguments.contains("--season-download-demo")
        #else
        let publicFixture = false
        #endif
        if !publicFixture { try SecretStore.save(String(decoding:JSONEncoder().encode(stream),as:UTF8.self),account:"download-\(job.id.uuidString)") }
        var request = URLRequest(url:url)
        request.allowsCellularAccess = !(UserDefaults.standard.object(forKey:"blackbox.download.wifiOnly") as? Bool ?? true)
        for (name,value) in stream.behaviorHints?.proxyHeaders?.request ?? [:] { request.setValue(value,forHTTPHeaderField:name) }
        let task = session.downloadTask(with:request); task.taskDescription = job.id.uuidString
        var entry = job
        entry.filename = StreamPolicy.filename(id:job.id,hint:stream.behaviorHints?.filename,url:url)
        entry.taskID = task.taskIdentifier; entry.state = immediate ? "Downloading" : "Queued"
        entry.expectedBytes = stream.behaviorHints?.videoSize.map {Int64($0)}
        if let i = records.firstIndex(where:{$0.id == job.id}) { records[i] = entry } else { records.insert(entry,at:0) }
        persist(); if immediate { task.resume() }
    }
    func importVideo(_ source: URL) throws -> OfflineItem {
        let ext = source.pathExtension.lowercased()
        guard ["mkv","mp4","mov","m4v","webm","avi","ts"].contains(ext) else { throw AppFailure(message:"Choose a video file such as MKV or MP4.") }
        let handle=try FileHandle(forReadingFrom:source);defer {try? handle.close()}
        guard VideoFilePolicy.isVideo(try handle.read(upToCount:512) ?? Data()) else {throw AppFailure(message:"That file does not contain a supported video.")}
        let bytes=Int64(try source.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
        try checkCapacity(bytes)
        let id = UUID(); let filename = "\(id.uuidString).\(ext)"
        let target = folder.appendingPathComponent(filename)
        try FileManager.default.copyItem(at:source,to:target)
        #if os(iOS)
        try? FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:target.path)
        #endif
        let item = OfflineItem(id:id,title:source.deletingPathExtension().lastPathComponent,videoID:"local:\(id.uuidString)",filename:filename,progress:1,state:"Ready",owner:scope)
        records.insert(item,at:0); persist(); return item
    }
    @MainActor func retry(_ item: OfflineItem, library: MediaLibrary) async throws {
        guard library.scope == scope, let item = visible(item), !SeasonDownloadPolicy.blocksDuplicate(item.state) else { return }
        if let media = OfflinePolicy.media(item,history:library.history), let i = records.firstIndex(where:{$0.id == item.id}) {
            records[i].media = media; records[i].state = "Queued"; records[i].progress = 0; records[i].taskID = nil; records[i].expectedBytes = nil
            queueLibrary = library; persist(); pumpQueue(); return
        }
        guard let data = SecretStore.read("download-\(item.id.uuidString)").data(using:.utf8), let stream = try? JSONDecoder().decode(MediaStream.self,from:data) else { throw AppFailure(message:"Open the title to choose a new download stream.") }
        try begin(stream:stream,job:item,immediate:false); pumpQueue()
    }
    func ready(_ videoID: String) -> OfflineItem? { items.first { $0.videoID == videoID && localURL($0) != nil } }
    func localURL(_ item: OfflineItem) -> URL? {
        guard let current = visible(item) else { return nil }
        return fileURL(current)
    }
    private func fileURL(_ item:OfflineItem) -> URL? {
        guard item.state == "Ready", let filename = item.filename else { return nil }
        let url = folder.appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    func pause(_ item: OfflineItem) {
        guard let item = visible(item) else { return }
        guard let i = records.firstIndex(where: {$0.id == item.id}), records[i].state == "Downloading" else { return }
        records[i].state = "Pausing…"; persist()
        session.getAllTasks { tasks in
            guard let task = tasks.first(where: {$0.taskIdentifier == item.taskID && $0.taskDescription == item.id.uuidString}) as? URLSessionDownloadTask else {
                DispatchQueue.main.async { if let i = self.records.firstIndex(where:{$0.id == item.id}) { self.records[i].state = "Interrupted — tap Retry"; self.persist() } }; return
            }
            task.cancel { data in
                DispatchQueue.main.async {
                    guard let index = self.records.firstIndex(where: {$0.id == item.id}), self.records[index].state == "Pausing…" else { return }
                    if let data {
                        try? data.write(to:self.folder.appendingPathComponent("\(item.id.uuidString).resume"),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                        self.records[index].state = "Paused"
                    } else { self.records[index].state = "Interrupted — tap Retry" }
                    self.persist(); Task { @MainActor in self.pumpQueue() }
                }
            }
        }
    }
    func resume(_ item: OfflineItem) {
        guard let item = visible(item), item.state == "Paused" else { return }
        guard let i = records.firstIndex(where: {$0.id == item.id}),
              let data = try? Data(contentsOf:folder.appendingPathComponent("\(item.id.uuidString).resume")) else { return }
        let task = session.downloadTask(withResumeData:data)
        task.taskDescription = item.id.uuidString
        records[i].taskID = task.taskIdentifier; records[i].state = "Queued"; persist(); Task { @MainActor in pumpQueue() }
    }
    func remove(_ item: OfflineItem) {
        guard let item = visible(item) else { return }
        resolving.removeValue(forKey:item.id)?.cancel()
        session.getAllTasks { tasks in tasks.first(where: { $0.taskIdentifier == item.taskID && $0.taskDescription == item.id.uuidString })?.cancel() }
        if let filename = item.filename { try? FileManager.default.removeItem(at: folder.appendingPathComponent(filename)) }
        try? FileManager.default.removeItem(at:folder.appendingPathComponent("\(item.id.uuidString).resume"))
        SecretStore.remove("download-\(item.id.uuidString)")
        records.removeAll { $0.id == item.id }; persist(); Task { @MainActor in pumpQueue() }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if let i = records.firstIndex(where: { $0.id.uuidString == downloadTask.taskDescription && $0.taskID == downloadTask.taskIdentifier }), totalBytesExpectedToWrite > 0 {
            records[i].progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let i = records.firstIndex(where: { $0.id.uuidString == downloadTask.taskDescription && $0.taskID == downloadTask.taskIdentifier }), let filename = records[i].filename else { return }
        let response = downloadTask.response as? HTTPURLResponse
        let mime = response?.mimeType?.lowercased() ?? ""
        guard let response, (200...299).contains(response.statusCode), !mime.contains("html"), !mime.contains("json"), !mime.contains("mpegurl"), !mime.contains("text") else {
            records[i].state = "Failed — the link did not return a video"; persist(); return
        }
        do {
            let file = try FileHandle(forReadingFrom:location); defer { try? file.close() }
            let prefix = try file.read(upToCount:512) ?? Data()
            guard VideoFilePolicy.isVideo(prefix) else { records[i].state = "Failed — the file is not a supported video"; persist(); return }
            let bytes=Int64(try location.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
            try checkCapacity(bytes,excluding:records[i].id)
            try FileManager.default.moveItem(at: location, to: folder.appendingPathComponent(filename))
            #if os(iOS)
            try? FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:folder.appendingPathComponent(filename).path)
            #endif
            try? FileManager.default.removeItem(at:folder.appendingPathComponent("\(records[i].id.uuidString).resume"))
            records[i].state = "Ready"; records[i].progress = 1
            #if DEBUG
            let proof:[String:Any] = ["videoID":records[i].videoID,"bytes":(try? FileManager.default.attributesOfItem(atPath:folder.appendingPathComponent(filename).path)[.size] as? Int64) ?? 0,"backgroundSession":session.configuration.identifier != nil]
            if let data = try? JSONSerialization.data(withJSONObject:proof) { try? data.write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("download-runtime-proof.json"),options:.atomic) }
            #endif
            SecretStore.remove("download-\(records[i].id.uuidString)")
        } catch { records[i].state = "Failed — "+error.localizedDescription }
        persist()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { Task { @MainActor in pumpQueue() } }
        guard let error, let i = records.firstIndex(where: { $0.id.uuidString == task.taskDescription && $0.taskID == task.taskIdentifier }) else { return }
        #if DEBUG
        let payload:[String:Any] = ["code":(error as NSError).code,"domain":(error as NSError).domain,"title":records[i].title]
        if let data = try? JSONSerialization.data(withJSONObject:payload) {
            try? data.write(to:folder.appendingPathComponent("download-error-\(records[i].id.uuidString).json"),options:.atomic)
        }
        #endif
        guard records[i].state != "Paused", records[i].state != "Pausing…" else { return }
        records[i].state = (error as NSError).code == NSURLErrorCancelled ? "Cancelled" : "Failed — tap Retry for a fresh stream"
        persist()
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async { self.backgroundCompletion?(); self.backgroundCompletion = nil }
    }
    #if DEBUG
    func seedLayoutDownloads() {
        guard ProcessInfo.processInfo.arguments.contains("--library-layout-demo"), let source = Bundle.main.url(forResource:"Demo",withExtension:"mkv") else { return }
        let media = MediaItem(id:"fixture-download-show",type:"series",name:"Playback Test Series",videos:[Episode(id:"fixture-download-show:1:1",title:"First Episode",season:1,episode:1),Episode(id:"fixture-download-show:1:4",title:"Fourth Episode",season:1,episode:4)])
        for number in [1,4] where !items.contains(where:{$0.videoID == "fixture-download-show:1:\(number)"}) {
            let id = UUID(); let filename = "\(id.uuidString).mkv"
            do {
                try FileManager.default.copyItem(at:source,to:folder.appendingPathComponent(filename))
                records.insert(OfflineItem(id:id,title:"Playback Test Series · Episode \(number)",videoID:"fixture-download-show:1:\(number)",filename:filename,progress:1,state:"Ready",media:media,episodeLabel:"S1 · E\(number)",owner:scope),at:0)
            } catch { }
        }
        persist()
    }
    #endif
    private func checkIndex() throws {
        if indexUnavailable {
            throw AppFailure(message:"Can’t open saved downloads. " + indexError)
        }
    }
    private func persist() {
        guard !indexUnavailable else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--season-download-demo") {
            let jobs = records.filter {$0.media?.id == "fixture-season"}
            fixturePeakTransfers = max(fixturePeakTransfers,jobs.filter {SeasonDownloadPolicy.occupiesSlot($0.state)}.count)
            let proof: [String:Any] = ["peakTransfers":fixturePeakTransfers,"jobs":jobs.map {["videoID":$0.videoID,"state":$0.state,"progress":$0.progress] as [String:Any]}]
            if let data = try? JSONSerialization.data(withJSONObject:proof) { try? data.write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("season-download-proof.json"),options:.atomic) }
        }
        #endif
        if let data = try? JSONEncoder().encode(records) { try? data.write(to: index, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
}

#if !os(tvOS) && !ACCOUNT_TESTS
struct HouseholdProfiles:View {
    @EnvironmentObject private var library:MediaLibrary
    @State private var pending:TVViewer?
    @State private var pairing=false
    @State private var adding=false
    @State private var input=""
    @State private var busy=false
    @State private var issue=""
    var changePicture:(()->Void)? = nil
    #if os(macOS)
    @State private var hoveredProfile:String?
    private var macProfiles:some View {
        BBGroup(title:"Profiles",footer:issue.isEmpty ? nil : issue) {
            ForEach(library.profiles) { person in
                let active=person.id == library.selectedProfile
                let watching=library.partner?.id == person.id
                HStack(spacing:12) {
                    let identity = HStack(spacing:12) {
                            Image(systemName:"person.crop.circle.fill").font(.largeTitle)
                                .frame(width:36,height:36).overlay {ProfilePortrait(library.pictureKey(person.id),size:36)}
                            VStack(alignment:.leading,spacing:2) {
                                Text(person.name).font(.system(size:13,weight:.semibold)).lineLimit(1)
                                if active || watching {
                                    Text(active ? "Current profile" : "Watching together").font(.system(size:12)).foregroundStyle(BB.faint)
                                }
                            }
                            if person.locked {Image(systemName:"lock.fill").foregroundStyle(BB.faint)}
                            Spacer(minLength:0)
                        }.contentShape(Rectangle())
                    if active || watching {
                        identity.accessibilityAddTraits(.isSelected)
                    } else {
                        Button {
                            input=""
                            if person.locked {pending=person} else {submit(person)}
                        } label: {identity}.buttonStyle(.plain).disabled(busy)
                    }
                    if active {
                        if let changePicture {Button("Change Picture",action:changePicture).buttonStyle(BBSoftButton())}
                    } else if !watching {
                        Button(pairing ? "Watch Together" : "Switch") {
                            input=""
                            if person.locked {pending=person} else {submit(person)}
                        }.buttonStyle(BBSoftButton()).disabled(busy)
                    }
                }
                .padding(.horizontal,16).padding(.vertical,11)
                .background(hoveredProfile==person.id && !active && !watching ? BB.hover : .clear)
                .onHover {hoveredProfile=$0 ? person.id : nil}
            }
            if !library.profileIssue.isEmpty {
                BBRowButton(title:"Retry loading profiles",icon:"arrow.clockwise") {Task {await library.reloadProfiles()}}
            } else if library.profiles.isEmpty {
                BBRow(title:"Loading profiles…") {ProgressView().controlSize(.small)}
            }
            HStack(spacing:12) {
                if let partner=library.partner {
                    Button("Stop Watching Together",systemImage:"person.2") {
                        Task {do {try await library.endTogether();issue=""} catch {issue="Retry when online to finish syncing."}}
                    }.help("Watching with "+partner.name)
                } else if library.profiles.count>1 {
                    Button(pairing ? "Cancel" : "Watch Together",systemImage:"person.2") {pairing.toggle();issue=""}
                }
                if busy {ProgressView().controlSize(.small)}
                Spacer()
                if !pairing {Button("Add Profile",systemImage:"plus") {input="";adding=true}}
                else {Text("Choose a second viewer").font(.system(size:12)).foregroundStyle(BB.faint)}
            }.buttonStyle(BBSoftButton()).disabled(busy).padding(.horizontal,16).padding(.vertical,11)
        }
    }
    #endif
    var body:some View {
        Group {
        #if os(macOS)
            macProfiles
        #else
            Section("Profiles") {
                ForEach(library.profiles) { person in
                    let active=person.id == library.selectedProfile
                    let watching=library.partner?.id == person.id
                    let identity=HStack(spacing:12) {
                        Image(systemName:"person.crop.circle.fill").font(.largeTitle)
                            .frame(width:44,height:44).overlay {ProfilePortrait(library.pictureKey(person.id),size:44)}
                        VStack(alignment:.leading,spacing:4) {
                            Text(person.name).font(.headline).foregroundStyle(.primary)
                            if active || watching {
                                Text(active ? "Current profile" : "Watching together").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if person.locked {Image(systemName:"lock.fill").foregroundStyle(.secondary)}
                    }
                    if active || watching {
                        HStack {
                            identity.accessibilityAddTraits(.isSelected)
                            Spacer()
                            if active, let changePicture {
                                Button("Change Picture",action:changePicture).font(.subheadline).buttonStyle(.borderless)
                            }
                        }
                    } else {
                        Button {
                            input=""
                            if person.locked {pending=person} else {submit(person)}
                        } label: {
                            HStack {
                                identity.foregroundStyle(.primary)
                                Spacer()
                                Text(pairing ? "Watch Together" : "Switch").font(.subheadline).foregroundStyle(.tint)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(busy)
                    }
                }
                if !library.profileIssue.isEmpty {
                    Button("Retry loading profiles") {Task {await library.reloadProfiles()}}
                } else if library.profiles.isEmpty {ProgressView("Loading profiles…")}
                if library.partner != nil {
                    Button("Stop Watching Together",systemImage:"person.2") {
                        Task {do {try await library.endTogether();issue=""} catch {issue="Retry when online to finish syncing."}}
                    }.disabled(busy)
                } else if library.profiles.count>1 {
                    Button(pairing ? "Cancel" : "Watch Together",systemImage:"person.2") {pairing.toggle();issue=""}.disabled(busy)
                }
                if pairing {Text("Choose a second viewer").font(.caption).foregroundStyle(.secondary)}
                else {Button("Add Profile",systemImage:"plus") {input="";adding=true}.disabled(busy)}
                if busy {ProgressView()}
                if !issue.isEmpty {Text(issue).font(.caption).foregroundStyle(.secondary)}
            }
        #endif
        }
        .task {await library.reloadProfiles()}
        .alert("Add Profile",isPresented:$adding) {
            TextField("Name",text:$input)
            Button("Cancel",role:.cancel) {input=""}
            Button("Create") {submit(nil)}.disabled(input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        } message: {Text("Create a profile on the linked Stremio account.")}
        .alert("Profile PIN",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}}),presenting:pending) { person in
            SecureField("PIN",text:$input)
            Button("Cancel",role:.cancel) {input=""}
            Button("Continue") {submit(person)}
        }
    }
    private func submit(_ person:TVViewer?) {
        guard !busy else {return}
        busy=true;issue=""
        let value=input
        input=""
        Task {
            defer {busy=false}
            do {
                if let person, pairing {try await library.watchTogether(person,pin:value);pairing=false}
                else if let person {try await library.chooseProfile(person,pin:value)}
                else {try await library.addProfile(value)}
            } catch {issue=person == nil ? "Couldn’t add profile." : "Couldn’t open this profile. Check the PIN or connection."}
        }
    }
}
#endif
