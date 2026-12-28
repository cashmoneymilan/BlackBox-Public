import Foundation
import SwiftUI

@MainActor final class MediaLibrary: ObservableObject {
    @Published var manifest = SecretStore.read()
    @Published var history: [WatchEntry] = []
    @Published var addons: [AddonDescriptor] = []
    @Published var bookmarks: [MediaItem] = []
    @Published var accountEmail = SecretStore.read("email")
    @Published var syncMessage = ""
    @Published var syncing = false
    let cloud = StremioAPI()
    let api = MediaAPI()
    private var syncTask: Task<Void,Never>?
    private var bookmarkChanges = UserDefaults.standard.dictionary(forKey:"streamline.bookmarkChanges") as? [String:Bool] ?? [:]
    private var dirty = Set(UserDefaults.standard.stringArray(forKey:"streamline.pendingSync") ?? [])
    var connected: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--season-download-demo") { return true }
        #endif
        return !manifest.isEmpty || addons.contains { $0.manifest.resources?.contains(where: {$0.name == "stream"}) == true }
    }
    var catalogs: [CatalogChoice] { addons.flatMap { addon in (addon.manifest.catalogs ?? []).filter {$0.required.isEmpty || $0.required == ["genre"] && $0.extra?.first(where:{$0.name == "genre"})?.options?.isEmpty == false}.map { CatalogChoice(addon:addon,catalog:$0) } } }
    var continueWatching: [WatchEntry] { ContinueWatchingPolicy.entries(history) }
    var autoplayNext: Bool { UserDefaults.standard.object(forKey:"streamline.autoplayNext") as? Bool ?? true }

    private let key = "streamline.history.v1"
    init() {
        if let data = UserDefaults.standard.data(forKey: key), let entries = try? JSONDecoder().decode([WatchEntry].self, from: data) { history = entries }
    }
    func restoreConnection() async {
        if let data = SecretStore.read("addons").data(using:.utf8), let saved = try? JSONDecoder().decode([AddonDescriptor].self,from:data) { addons = saved }
        if let data = UserDefaults.standard.data(forKey:"streamline.bookmarks"), let saved = try? JSONDecoder().decode([MediaItem].self,from:data) { bookmarks = saved }
        if !SecretStore.read("authKey").isEmpty { await refreshAccount() }
        else if !manifest.isEmpty && addons.isEmpty { if let addon = try? await api.addon(manifest) { addons = [addon] } }
    }
    func signIn(email: String, password: String) async throws {
        let token = try await cloud.login(email:email.trimmingCharacters(in:.whitespacesAndNewlines),password:password)
        try SecretStore.save(token,account:"authKey"); try SecretStore.save(email,account:"email")
        accountEmail = email; await refreshAccount()
    }
    func acceptLinkedAccount(token: String, email: String) async throws {
        try SecretStore.save(token,account:"authKey"); try SecretStore.save(email,account:"email")
        accountEmail = email; await refreshAccount()
    }
    func signOut() {
        syncTask?.cancel(); syncTask = nil
        for key in ["authKey","email","addons","manifest"] { SecretStore.remove(key) }
        dirty = []; bookmarkChanges = [:]; UserDefaults.standard.removeObject(forKey:"streamline.pendingSync"); UserDefaults.standard.removeObject(forKey:"streamline.bookmarkChanges")
        ProfilePictures.shared.unlink(account:accountEmail)
        addons = []; accountEmail = ""; manifest = ""; syncMessage = "Signed out"
    }
    func connectAddon(_ link: String) async throws {
        let addon = try await api.addon(link)
        addons.removeAll { $0.id == addon.id }; addons.append(addon)
        try saveAddons()
        if addon.manifest.name.localizedCaseInsensitiveContains("aiostreams") || manifest.isEmpty {
            try SecretStore.save(addon.transportUrl); manifest = addon.transportUrl
        }
    }
    private func saveAddons() throws {
        try SecretStore.save(String(decoding:JSONEncoder().encode(addons),as:UTF8.self),account:"addons")
    }
    func refreshAccount() async {
        let key = SecretStore.read("authKey"); guard !key.isEmpty, !syncing else { return }
        syncing = true; defer { syncing = false }
        if ProfilePictures.shared.syncEnabled {
            Task {
                guard let user = try? await cloud.call("getUser",body:["type":"GetUser","authKey":key]) as? [String:Any],
                      let id = user["_id"] as? String, SecretStore.read("authKey") == key else { return }
                ProfilePictures.shared.link(account:accountEmail,viewer:id)
            }
        }
        do {
            let imported = try await cloud.addons(key:key)
            let rows = try await cloud.library(key:key)
            guard SecretStore.read("authKey") == key else { return }
            addons = imported; try saveAddons()
            if let aio = imported.first(where:{$0.manifest.name.localizedCaseInsensitiveContains("aiostreams")}) { manifest = aio.transportUrl; try SecretStore.save(manifest) }
            for entry in CloudPolicy.entries(rows) {
                if let i = history.firstIndex(where:{$0.id == entry.id}) {
                    if history[i].updated < entry.updated && !dirty.contains(entry.id) { history[i] = entry }
                } else { history.append(entry) }
            }
            for row in rows where row["removed"] as? Bool == false && row["temp"] as? Bool != true {
                if let id = row["_id"] as? String, let name = row["name"] as? String, !bookmarks.contains(where:{$0.id == id}) { bookmarks.append(MediaItem(id:id,type:row["type"] as? String ?? "movie",name:name,poster:row["poster"] as? String)) }
            }
            history.sort { $0.updated > $1.updated }; save()
            syncMessage = "Connected · \(addons.count) addons imported"
            await flushSync()
        } catch { syncMessage = error.localizedDescription }
    }
    func flushSync() async {
        let key = SecretStore.read("authKey"); guard !key.isEmpty, !dirty.isEmpty || !bookmarkChanges.isEmpty else { return }
        let pendingBookmarks = bookmarkChanges
        let snapshot = history.filter { dirty.contains($0.id) }
        do {
            try await cloud.save(key:key,entries:snapshot,bookmarks:bookmarks,bookmarkChanges:pendingBookmarks)
            guard key == SecretStore.read("authKey") else { return }
            for entry in snapshot where history.first(where:{$0.id == entry.id})?.updated == entry.updated { dirty.remove(entry.id) }
            for (id,value) in pendingBookmarks where bookmarkChanges[id] == value { bookmarkChanges.removeValue(forKey:id) }
            UserDefaults.standard.set(bookmarkChanges,forKey:"streamline.bookmarkChanges")
            UserDefaults.standard.set(Array(dirty),forKey:"streamline.pendingSync")
            syncMessage = "Progress synced"
        } catch { syncMessage = "Progress saved locally · cloud sync will retry" }
    }
    func toggleBookmark(_ item: MediaItem) {
        if bookmarks.contains(where:{$0.id == item.id}) { bookmarks.removeAll {$0.id == item.id} }
        else { bookmarks.append(item) }
        bookmarkChanges[item.id] = bookmarks.contains(where:{$0.id == item.id})
        UserDefaults.standard.set(bookmarkChanges,forKey:"streamline.bookmarkChanges")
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
        history[index].seconds = seconds; history[index].duration = duration; history[index].updated = Date()
        if !history[index].item.id.hasPrefix("local:") { dirty.insert(videoID) }; history.sort { $0.updated > $1.updated }
        UserDefaults.standard.set(Array(dirty),forKey:"streamline.pendingSync"); save()
        if syncTask == nil { syncTask = Task { try? await Task.sleep(for:.seconds(25)); if !Task.isCancelled { await flushSync() }; syncTask = nil } }
    }
    /// Test playback from development ("Player Test Pattern", "Public playback verification") is not viewing.
    static let demoTitles: Set<String> = ["Player Test Pattern","Public playback verification"]
    func removeDemoHistory() {
        let before = history.count
        history.removeAll { Self.demoTitles.contains($0.item.name) || Self.demoTitles.contains($0.label) || $0.videoID == "mac-test" }
        if history.count != before { save() }
    }
    func resume(_ videoID: String) -> Double {
        guard let entry = history.first(where: { $0.id == videoID }), entry.duration == 0 || entry.seconds < entry.duration * 0.95 else { return 0 }
        return entry.seconds
    }
    private func save() { if let data = try? JSONEncoder().encode(bookmarks) { UserDefaults.standard.set(data,forKey:"streamline.bookmarks") }; if let data = try? JSONEncoder().encode(Array(history.prefix(60))) { UserDefaults.standard.set(data, forKey: key) } }
}

final class DownloadStore: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DownloadStore()
    @Published var items: [OfflineItem] = []
    var backgroundCompletion: (() -> Void)?
    private var session: URLSession!
    private let folder: URL
    private let index: URL
    private weak var queueLibrary: MediaLibrary?
    private var resolving: [UUID:Task<Void,Never>] = [:]
    private var pumping = false
    #if DEBUG
    private var fixturePeakTransfers = 0
    #endif
    override init() {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if os(macOS)
        folder = root.appendingPathComponent("BlackBox/Offline", isDirectory: true)
        #else
        folder = root.appendingPathComponent("Offline", isDirectory: true)
        #endif
        index = folder.appendingPathComponent("index.json")
        super.init()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        var target = folder; try? target.setResourceValues(values)
        if let data = try? Data(contentsOf: index), let saved = try? JSONDecoder().decode([OfflineItem].self, from: data) { items = saved }
        #if targetEnvironment(simulator)
        let config = URLSessionConfiguration.default
        #else
        let config = URLSessionConfiguration.background(withIdentifier: "ca.milan.streamline.downloads.v1")
        #endif
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = 3600
        config.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        let restoredIDs = Set(items.map(\.id))
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                for i in self.items.indices where restoredIDs.contains(self.items[i].id) && ["Downloading","Finding stream…","Queued"].contains(self.items[i].state) {
                    if !tasks.contains(where: { $0.taskIdentifier == self.items[i].taskID && $0.taskDescription == self.items[i].id.uuidString }) {
                        self.items[i].state = self.items[i].state == "Downloading" ? "Interrupted — tap Retry" : "Queued"; self.items[i].taskID = nil
                    }
                }
                self.persist(); Task { @MainActor in self.pumpQueue() }
            }
        }
    }
    var usedBytes:Int64 { items.reduce(0) {total,item in
        guard let url=localURL(item) else {return total}
        return total+Int64((try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)
    }}
    func checkCapacity(_ bytes:Int64,temporaryCopies:Int64=1,excluding:UUID?=nil) throws {
        guard bytes>0,bytes<500_000_000_000 else {throw AppFailure(message:"Invalid video size.")}
        let limit=Int64(max(5,UserDefaults.standard.integer(forKey:"blackbox.offline.limitGB")==0 ? 50 : UserDefaults.standard.integer(forKey:"blackbox.offline.limitGB")))*1_000_000_000
        let reserved=items.filter {$0.id != excluding && ($0.state=="Downloading" || $0.state=="Paused" || $0.state=="Queued")}.reduce(Int64(0)) {$0+($1.expectedBytes ?? 0)}
        guard usedBytes+reserved+bytes<=limit else {throw AppFailure(message:"Your offline storage limit would be exceeded. Remove a local copy or increase the limit in Settings.")}
        let values=try folder.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey,.volumeAvailableCapacityKey])
        let available=values.volumeAvailableCapacityForImportantUsage ?? Int64(values.volumeAvailableCapacity ?? 0)
        guard available>bytes*temporaryCopies+300_000_000 else {throw AppFailure(message:"Not enough free space for this offline copy.")}
    }
    @MainActor func connectQueue(_ library: MediaLibrary) { queueLibrary = library; pumpQueue() }
    @MainActor @discardableResult func enqueueSeason(_ media: MediaItem, season: Int, library: MediaLibrary) -> Int {
        queueLibrary = library
        let episodes = SeasonDownloadPolicy.episodes(media,season:season,items:items)
        for episode in episodes {
            // Replace a failed job rather than creating a second entry for that episode.
            for old in items.filter({$0.videoID == episode.id && !SeasonDownloadPolicy.blocksDuplicate($0.state)}) { remove(old) }
            items.append(OfflineItem(id:UUID(),title:media.name+" · "+episode.label,videoID:episode.id,state:"Queued",media:media,episodeLabel:episode.label))
        }
        persist(); pumpQueue(); return episodes.count
    }
    /// One episode into the queue (Suggested downloads). False when it's already saved or queued.
    @MainActor @discardableResult func enqueue(_ media: MediaItem, episode: Episode, library: MediaLibrary) -> Bool {
        queueLibrary = library
        guard !items.contains(where:{$0.videoID == episode.id && SeasonDownloadPolicy.blocksDuplicate($0.state)}) else { return false }
        for old in items.filter({$0.videoID == episode.id}) { remove(old) }
        items.append(OfflineItem(id:UUID(),title:media.name+" · "+episode.label,videoID:episode.id,state:"Queued",media:media,episodeLabel:episode.label))
        persist(); pumpQueue(); return true
    }
    @MainActor private func pumpQueue() {
        guard !pumping else { return }; pumping = true
        Task { @MainActor in
            let tasks = await session.allTasks
            pumping = false
            var slots = max(0,SeasonDownloadPolicy.parallelTransfers-items.filter {SeasonDownloadPolicy.occupiesSlot($0.state)}.count)
            for job in items.filter({$0.state == "Queued"}) where slots > 0 {
                guard let i = items.firstIndex(where:{$0.id == job.id && $0.state == "Queued"}) else { continue }
                if let task = tasks.first(where:{$0.taskIdentifier == job.taskID && $0.taskDescription == job.id.uuidString}) {
                    items[i].state = "Downloading"; task.resume(); slots -= 1
                } else if let library = queueLibrary, let media = job.media {
                    items[i].state = "Finding stream…"; slots -= 1
                    resolving[job.id] = Task { @MainActor in
                        defer { resolving[job.id] = nil; pumpQueue() }
                        do {
                            let sources = SeasonDownloadPolicy.sources(try await library.streams(media,videoID:job.videoID))
                            try Task.checkCancellation()
                            guard items.contains(where:{$0.id == job.id && $0.state == "Finding stream…"}) else { return }
                            guard !sources.isEmpty else { throw AppFailure(message:"No downloadable file is available. Choose a stream or retry later.") }
                            var started = false
                            var lastError: Error?
                            for source in sources {
                                do { try begin(stream:source,job:job,immediate:true); started = true; break } catch { lastError = error }
                            }
                            guard started else { throw lastError ?? AppFailure(message:"No downloadable source could be started.") }
                        } catch {
                            if !Task.isCancelled, let index = items.firstIndex(where:{$0.id == job.id}) {
                                items[index].state = "Failed — "+error.localizedDescription; persist()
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
        let job = OfflineItem(id:UUID(),title:title,videoID:videoID,state:"Queued",media:media,episodeLabel:episodeLabel)
        try begin(stream:stream,job:job,immediate:false)
        Task { @MainActor in pumpQueue() }
    }
    private func begin(stream: MediaStream, job: OfflineItem, immediate: Bool) throws {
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
        if let i = items.firstIndex(where:{$0.id == job.id}) { items[i] = entry } else { items.insert(entry,at:0) }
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
        let item = OfflineItem(id:id,title:source.deletingPathExtension().lastPathComponent,videoID:"local:\(id.uuidString)",filename:filename,progress:1,state:"Ready")
        items.insert(item,at:0); persist(); return item
    }
    @MainActor func retry(_ item: OfflineItem, library: MediaLibrary) async throws {
        guard !SeasonDownloadPolicy.blocksDuplicate(item.state) else { return }
        if let media = OfflinePolicy.media(item,history:library.history), let i = items.firstIndex(where:{$0.id == item.id}) {
            items[i].media = media; items[i].state = "Queued"; items[i].progress = 0; items[i].taskID = nil; items[i].expectedBytes = nil
            queueLibrary = library; persist(); pumpQueue(); return
        }
        guard let data = SecretStore.read("download-\(item.id.uuidString)").data(using:.utf8), let stream = try? JSONDecoder().decode(MediaStream.self,from:data) else { throw AppFailure(message:"Open the title to choose a new download stream.") }
        try begin(stream:stream,job:item,immediate:false); pumpQueue()
    }
    func ready(_ videoID: String) -> OfflineItem? { items.first { $0.videoID == videoID && localURL($0) != nil } }
    func localURL(_ item: OfflineItem) -> URL? {
        guard item.state == "Ready", let filename = item.filename else { return nil }
        let url = folder.appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    func pause(_ item: OfflineItem) {
        guard let i = items.firstIndex(where: {$0.id == item.id}), items[i].state == "Downloading" else { return }
        items[i].state = "Pausing…"; persist()
        session.getAllTasks { tasks in
            guard let task = tasks.first(where: {$0.taskIdentifier == item.taskID && $0.taskDescription == item.id.uuidString}) as? URLSessionDownloadTask else {
                DispatchQueue.main.async { if let i = self.items.firstIndex(where:{$0.id == item.id}) { self.items[i].state = "Interrupted — tap Retry"; self.persist() } }; return
            }
            task.cancel { data in
                DispatchQueue.main.async {
                    guard let index = self.items.firstIndex(where: {$0.id == item.id}), self.items[index].state == "Pausing…" else { return }
                    if let data {
                        try? data.write(to:self.folder.appendingPathComponent("\(item.id.uuidString).resume"),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                        self.items[index].state = "Paused"
                    } else { self.items[index].state = "Interrupted — tap Retry" }
                    self.persist(); Task { @MainActor in self.pumpQueue() }
                }
            }
        }
    }
    func resume(_ item: OfflineItem) {
        guard let i = items.firstIndex(where: {$0.id == item.id}),
              let data = try? Data(contentsOf:folder.appendingPathComponent("\(item.id.uuidString).resume")) else { return }
        let task = session.downloadTask(withResumeData:data)
        task.taskDescription = item.id.uuidString
        items[i].taskID = task.taskIdentifier; items[i].state = "Queued"; persist(); Task { @MainActor in pumpQueue() }
    }
    func remove(_ item: OfflineItem) {
        resolving.removeValue(forKey:item.id)?.cancel()
        session.getAllTasks { tasks in tasks.first(where: { $0.taskIdentifier == item.taskID && $0.taskDescription == item.id.uuidString })?.cancel() }
        if let filename = item.filename { try? FileManager.default.removeItem(at: folder.appendingPathComponent(filename)) }
        try? FileManager.default.removeItem(at:folder.appendingPathComponent("\(item.id.uuidString).resume"))
        SecretStore.remove("download-\(item.id.uuidString)")
        items.removeAll { $0.id == item.id }; persist(); Task { @MainActor in pumpQueue() }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if let i = items.firstIndex(where: { $0.id.uuidString == downloadTask.taskDescription }), totalBytesExpectedToWrite > 0 {
            items[i].progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let i = items.firstIndex(where: { $0.id.uuidString == downloadTask.taskDescription }), let filename = items[i].filename else { return }
        let response = downloadTask.response as? HTTPURLResponse
        let mime = response?.mimeType?.lowercased() ?? ""
        guard let response, (200...299).contains(response.statusCode), !mime.contains("html"), !mime.contains("json"), !mime.contains("mpegurl"), !mime.contains("text") else {
            items[i].state = "Failed — the link did not return a video"; persist(); return
        }
        do {
            let file = try FileHandle(forReadingFrom:location); defer { try? file.close() }
            let prefix = try file.read(upToCount:512) ?? Data()
            guard VideoFilePolicy.isVideo(prefix) else { items[i].state = "Failed — the file is not a supported video"; persist(); return }
            let bytes=Int64(try location.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
            try checkCapacity(bytes,excluding:items[i].id)
            try FileManager.default.moveItem(at: location, to: folder.appendingPathComponent(filename))
            #if os(iOS)
            try? FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:folder.appendingPathComponent(filename).path)
            #endif
            try? FileManager.default.removeItem(at:folder.appendingPathComponent("\(items[i].id.uuidString).resume"))
            items[i].state = "Ready"; items[i].progress = 1
            #if DEBUG
            let proof:[String:Any] = ["videoID":items[i].videoID,"bytes":(try? FileManager.default.attributesOfItem(atPath:folder.appendingPathComponent(filename).path)[.size] as? Int64) ?? 0,"backgroundSession":session.configuration.identifier != nil]
            if let data = try? JSONSerialization.data(withJSONObject:proof) { try? data.write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("download-runtime-proof.json"),options:.atomic) }
            #endif
            SecretStore.remove("download-\(items[i].id.uuidString)")
        } catch { items[i].state = "Failed — "+error.localizedDescription }
        persist()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { Task { @MainActor in pumpQueue() } }
        guard let error, let i = items.firstIndex(where: { $0.id.uuidString == task.taskDescription }) else { return }
        #if DEBUG
        let payload:[String:Any] = ["code":(error as NSError).code,"domain":(error as NSError).domain,"title":items[i].title]
        if let data = try? JSONSerialization.data(withJSONObject:payload) {
            try? data.write(to:folder.appendingPathComponent("download-error-\(items[i].id.uuidString).json"),options:.atomic)
        }
        #endif
        guard items[i].state != "Paused", items[i].state != "Pausing…" else { return }
        items[i].state = (error as NSError).code == NSURLErrorCancelled ? "Cancelled" : "Failed — tap Retry for a fresh stream"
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
                items.insert(OfflineItem(id:id,title:"Playback Test Series · Episode \(number)",videoID:"fixture-download-show:1:\(number)",filename:filename,progress:1,state:"Ready",media:media,episodeLabel:"S1 · E\(number)"),at:0)
            } catch { }
        }
        persist()
    }
    #endif
    private func persist() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--season-download-demo") {
            let jobs = items.filter {$0.media?.id == "fixture-season"}
            fixturePeakTransfers = max(fixturePeakTransfers,jobs.filter {SeasonDownloadPolicy.occupiesSlot($0.state)}.count)
            let proof: [String:Any] = ["peakTransfers":fixturePeakTransfers,"jobs":jobs.map {["videoID":$0.videoID,"state":$0.state,"progress":$0.progress] as [String:Any]}]
            if let data = try? JSONSerialization.data(withJSONObject:proof) { try? data.write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("season-download-proof.json"),options:.atomic) }
        }
        #endif
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: index, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
}
