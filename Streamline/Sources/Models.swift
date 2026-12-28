import Foundation
import CoreGraphics
import CryptoKit

struct MediaItem: Codable, Identifiable, Hashable {
    let id: String
    var type: String = "movie"
    let name: String
    var poster: String?
    var background: String?
    var description: String?
    var releaseInfo: String?
    var genres: [String]?
    var videos: [Episode]?
    var logo: String?
    var cast: [String]?
    var runtime: String?
    var country: String?
    var anime: AnimeInfo?
    var sourceID: String?
    var behaviorHints: MetadataHints?
    init(id: String, type: String = "movie", name: String, poster: String? = nil, background: String? = nil, description: String? = nil, releaseInfo: String? = nil, genres: [String]? = nil, videos: [Episode]? = nil, sourceID: String? = nil, behaviorHints: MetadataHints? = nil) {
        self.id = id; self.type = type; self.name = name; self.poster = poster; self.background = background; self.description = description; self.releaseInfo = releaseInfo; self.genres = genres; self.videos = videos; self.sourceID = sourceID; self.behaviorHints = behaviorHints
    }
    enum CodingKeys: String, CodingKey { case id, type, name, poster, background, description, releaseInfo, genres, videos, sourceID, behaviorHints, logo, cast, runtime, country, anime }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "movie"
        poster = try c.decodeIfPresent(String.self, forKey: .poster); background = try c.decodeIfPresent(String.self, forKey: .background)
        description = try c.decodeIfPresent(String.self, forKey: .description); releaseInfo = try c.decodeIfPresent(String.self, forKey: .releaseInfo)
        genres = try c.decodeIfPresent([String].self, forKey: .genres); videos = try c.decodeIfPresent([Episode].self, forKey: .videos)
        logo = try c.decodeIfPresent(String.self,forKey:.logo); cast = try c.decodeIfPresent([String].self,forKey:.cast); runtime = try c.decodeIfPresent(String.self,forKey:.runtime); country = try c.decodeIfPresent(String.self,forKey:.country)
        anime = try c.decodeIfPresent(AnimeInfo.self,forKey:.anime)
        sourceID = try c.decodeIfPresent(String.self, forKey: .sourceID); behaviorHints = try c.decodeIfPresent(MetadataHints.self,forKey:.behaviorHints)
    }
}
struct MetadataHints: Codable, Hashable { var isLive: Bool?; var defaultVideoId: String? }
struct Episode: Codable, Identifiable, Hashable {
    let id: String
    var title: String?
    var season: Int?
    var episode: Int?
    var released: String?
    var thumbnail: String?
    var description: String?
    init(id:String,title:String? = nil,season:Int? = nil,episode:Int? = nil,released:String? = nil,thumbnail:String? = nil,description:String? = nil) {
        self.id = id; self.title = title; self.season = season; self.episode = episode; self.released = released; self.thumbnail = thumbnail; self.description = description
    }
    enum CodingKeys:String,CodingKey { case id,title,name,season,episode,number,released,thumbnail,description,overview }
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        id = try c.decode(String.self,forKey:.id)
        title = try c.decodeIfPresent(String.self,forKey:.title) ?? c.decodeIfPresent(String.self,forKey:.name)
        season = try c.decodeIfPresent(Int.self,forKey:.season)
        episode = try c.decodeIfPresent(Int.self,forKey:.episode) ?? c.decodeIfPresent(Int.self,forKey:.number)
        released = try c.decodeIfPresent(String.self,forKey:.released)
        thumbnail = try c.decodeIfPresent(String.self,forKey:.thumbnail)
        description = try c.decodeIfPresent(String.self,forKey:.description) ?? c.decodeIfPresent(String.self,forKey:.overview)
    }
    func encode(to encoder:Encoder) throws {
        var c = encoder.container(keyedBy:CodingKeys.self)
        try c.encode(id,forKey:.id); try c.encodeIfPresent(title,forKey:.title); try c.encodeIfPresent(season,forKey:.season); try c.encodeIfPresent(episode,forKey:.episode); try c.encodeIfPresent(released,forKey:.released); try c.encodeIfPresent(thumbnail,forKey:.thumbnail); try c.encodeIfPresent(description,forKey:.description)
    }
    var label: String { "S\(season ?? 1) · E\(episode ?? 1)  \(title ?? "Episode")" }
}
struct CatalogResponse: Decodable { let metas: [MediaItem] }
struct MetaResponse: Decodable { let meta: MediaItem }
struct StreamResponse: Decodable { let streams: [MediaStream] }
struct MediaStream: Codable, Identifiable, Hashable {
    var name: String?
    var description: String?
    var title: String?
    var url: String?
    var behaviorHints: StreamHints?
    var id: String { url ?? "\(name ?? "")\(description ?? title ?? "")" }
    var detail: String { description ?? title ?? "Direct stream" }
    var playableURL: URL? {
        guard let url, let parsed = URL(string: url), parsed.scheme?.lowercased() == "https", parsed.host != nil,
              parsed.user == nil, parsed.password == nil,
              supportedHeaders else { return nil }
        return parsed
    }
    var supportedHeaders: Bool {
        (behaviorHints?.proxyHeaders?.request ?? [:]).allSatisfy { key, value in
            ["user-agent", "referer"].contains(key.lowercased()) && !value.unicodeScalars.contains(where: { $0.value == 10 || $0.value == 13 })
        }
    }
}
struct StreamHints: Codable, Hashable {
    var bingeGroup: String?
    var filename: String?
    var videoSize: Double?
    var proxyHeaders: ProxyHeaders?
}
struct ProxyHeaders: Codable, Hashable { var request: [String:String]? }
struct PlaybackRequest: Identifiable {
    let id = UUID()
    let title: String
    let videoID: String
    let streams: [MediaStream]
    var localURL: URL?
    var item: MediaItem?
    // Channel variants are metadata only; resolved signed URLs are never persisted here.
    var liveItems: [MediaItem] = []
    var startOver = false
    var isLive: Bool { localURL == nil && (item?.behaviorHints?.isLive == true || ["tv","channel"].contains(item?.type ?? "")) }
}
struct WatchEntry: Codable, Identifiable {
    let id: String
    var item: MediaItem
    var videoID: String
    var label: String
    var seconds: Double
    var duration: Double
    var updated: Date
    var markedWatched: Bool?
}
enum ContinueWatchingPolicy {
    static func entries(_ history: [WatchEntry]) -> [WatchEntry] {
        var seen = Set<String>()
        // Select the most recently watched episode before checking completion,
        // otherwise an older unfinished episode reappears after finishing a show.
        return history.sorted { $0.updated > $1.updated }.filter { entry in
            guard !entry.item.id.hasPrefix("local:"), entry.seconds > 0 || entry.markedWatched == true,
                  seen.insert(entry.item.type + ":" + entry.item.id).inserted else { return false }
            return !finished(entry)
        }
    }
    static func finished(_ entry: WatchEntry) -> Bool { entry.markedWatched == true || (entry.duration > 0 && entry.seconds >= entry.duration * 0.95) }
    // Keeps a series visible after its latest episode is finished, so its
    // card can offer the following episode. Finished movies still leave.
    static func entriesWithUpNext(_ history: [WatchEntry]) -> [WatchEntry] {
        var seen = Set<String>()
        return history.sorted { $0.updated > $1.updated }.filter { entry in
            guard !entry.item.id.hasPrefix("local:"), entry.seconds > 0 || entry.markedWatched == true,
                  seen.insert(entry.item.type + ":" + entry.item.id).inserted else { return false }
            return !finished(entry) || ["series","anime"].contains(entry.item.type)
        }
    }
}
extension WatchEntry {
    var upNext: Episode? {
        guard ContinueWatchingPolicy.finished(self) else { return nil }
        return EpisodePolicy.next(in:item,after:videoID)
    }
    var targetID: String { upNext?.id ?? videoID }
    var shelfLabel: String {
        if let next = upNext { return "Up next · S\(next.season ?? 1) E\(next.episode ?? 1)" }
        if let current = item.videos?.first(where: { $0.id == videoID }) { return current.label }
        return label
    }
    var episodeChoices: [Episode] {
        let list = EpisodePolicy.available(in:item)
        guard let index = list.firstIndex(where: { $0.id == targetID }) else { return [] }
        return Array(list[max(0,index-2)..<min(list.count,index+4)])
    }
}

extension ContinueWatchingPolicy {
    // Only offer Up Next if we have resolved the specific released episode.
    // A completed series must never default to replaying the last episode.
    static func shelf(_ history:[WatchEntry], hidden:[String:Date] = [:], details:[String:MediaItem] = [:]) -> [WatchEntry] {
        entriesWithUpNext(history).compactMap { entry in
            if let dismissed = hidden[entry.item.id], entry.updated <= dismissed { return nil }
            var card = entry
            if let enriched = details[card.item.id], enriched.videos?.isEmpty == false { card.item = enriched }
            if finished(card) && card.upNext == nil { return nil }
            return card
        }
    }

    static func seriesForLookup(_ history:[WatchEntry]) -> [MediaItem] {
        Array(entriesWithUpNext(history).filter {
            $0.item.type == "series" || $0.item.type == "anime"
        }.prefix(24).map(\.item))
    }
    static func lookupKey(_ history:[WatchEntry]) -> [String] {
        entriesWithUpNext(history).prefix(24).map { $0.videoID + (finished($0) ? ":done" : "") }
    }
}
enum PlayerOrientationPolicy {
    static func isLarge(_ size:CGSize) -> Bool { min(size.width,size.height) >= 600 }
}
enum PlaybackEnginePolicy {
    static func prefersNative(url: URL, filename: String?) -> Bool {
        let supported = Set(["mp4", "m4v", "mov", "m3u8", "mp3", "m4a"])
        let hint = filename.map { URL(fileURLWithPath:$0).pathExtension.lowercased() } ?? ""
        // Signed download endpoints often have no extension; the provider's
        // filename is authoritative. Matroska retains the established VLC path.
        return supported.contains(hint.isEmpty ? url.pathExtension.lowercased() : hint)
    }
}
// Google Cast (Default Media Receiver): what the TV can be handed. The TV fetches
// the URL itself, so it cannot send the provider's User-Agent/Referer headers;
// downloaded files are served from the phone over the local network.
enum CastPolicy {
    enum Source: Equatable {
        case remote(URL,contentType:String)
        case localFile(URL,contentType:String)
        case unsupported(String)
    }
    static func contentType(path:String) -> String {
        switch URL(fileURLWithPath:path).pathExtension.lowercased() {
        case "m3u8": return "application/x-mpegURL"
        case "mpd": return "application/dash+xml"
        case "mkv": return "video/x-matroska"
        case "webm": return "video/webm"
        case "mov": return "video/quicktime"
        case "ts": return "video/mp2t"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        default: return "video/mp4"
        }
    }
    static func source(localURL:URL?,stream:MediaStream?) -> Source {
        if let localURL {
            guard localURL.isFileURL else { return .unsupported("This download can’t be sent to a TV.") }
            return .localFile(localURL,contentType:contentType(path:localURL.lastPathComponent))
        }
        guard let stream, let url = stream.playableURL else { return .unsupported("This source can’t be sent to a TV.") }
        if !(stream.behaviorHints?.proxyHeaders?.request ?? [:]).isEmpty {
            return .unsupported("This source only plays inside BlackBox, so it can’t be sent to a TV. Pick another stream, or use AirPlay.")
        }
        let name = stream.behaviorHints?.filename.flatMap { URL(fileURLWithPath:$0).pathExtension.isEmpty ? nil : $0 } ?? url.path
        return .remote(url,contentType:contentType(path:name))
    }
    /// Live pages: only a real network URL can be cast, never a page-local blob.
    static func liveMedia(_ candidates:[String]) -> URL? {
        let urls = candidates.compactMap { URL(string:$0) }.filter { $0.scheme?.lowercased() == "https" && $0.host != nil }
        return urls.first { $0.pathExtension.lowercased() == "m3u8" } ?? urls.first { ["mp4","m4v","mpd"].contains($0.pathExtension.lowercased()) }
    }
}
// Playback-only ranking: retain the provider's order within an efficiency class.
// Downloads and explicitly selected single sources keep their existing behavior.
enum PlaybackEfficiencyPolicy {
    // desktop: the Mac plays every container through VLC and decodes 4K HEVC in
    // hardware, so only formats VLC must decode in software are demoted there.
    static func risk(_ stream:MediaStream,desktop:Bool = false) -> Int {
        let text = [stream.name,stream.description,stream.title,stream.behaviorHints?.filename].compactMap{$0}.joined(separator:" ").lowercased()
        guard let url = stream.playableURL else { return 2 }
        if !desktop && PlaybackEnginePolicy.prefersNative(url:url,filename:stream.behaviorHints?.filename) { return 0 }
        // MobileVLCKit 3 cannot use iPhone's AV1 hardware decoder. Hi10 H.264
        // and 4:4:4 releases also require software decoding in this player.
        if ["av1","av01","hi10","h264 10bit","h264 10-bit","x264 10bit","x264 10-bit","4:4:4"].contains(where:text.contains) { return 2 }
        // Real-device HEVC testing on the pinned VLC build showed sustained
        // multi-core decoding at 2160p. Prefer HD on this compatibility path;
        // native 4K above remains eligible and manual 4K is always available.
        if !desktop && ["2160","4k","uhd"].contains(where:text.contains) { return 1 }
        return 0
    }
    static func candidates(_ streams:[MediaStream],desktop:Bool = false) -> [MediaStream] {
        var ranked = streams.enumerated().sorted {
            let left = risk($0.element,desktop:desktop), right = risk($1.element,desktop:desktop)
            return left == right ? $0.offset < $1.offset : left < right
        }.map(\.element)
        // iPhone only: prefer a natively playable file (PiP, hardware decoding) over
        // the leading VLC file at the same known resolution. A file far smaller than
        // the leader is often mislabelled or a different episode, so it never jumps
        // the queue; without sizes, only the provider's top three are considered.
        guard !desktop, let first = ranked.first, !isNative(first), let tier = resolution(first) else { return ranked }
        let leaderSize = bytes(first), top = Set(streams.prefix(3).map(\.id))
        if let index = ranked.firstIndex(where:{ candidate in
            guard isNative(candidate), risk(candidate) <= risk(first), (resolution(candidate) ?? 0) >= tier else { return false }
            if let leaderSize, let size = bytes(candidate) { return size >= leaderSize / 2 }
            return top.contains(candidate.id)
        }) { ranked.insert(ranked.remove(at:index), at:0) }
        return ranked
    }
    static func bytes(_ stream:MediaStream) -> Double? {
        let text = [stream.name,stream.description,stream.title].compactMap{$0}.joined(separator:" ").lowercased()
        guard let range = text.range(of:#"\d+(\.\d+)?\s*(gb|mb|gib|mib)\b"#,options:.regularExpression) else { return nil }
        let token = text[range], unit = token.drop(while:{ $0.isNumber || $0 == "." || $0 == " " })
        guard let value = Double(token.prefix(while:{ $0.isNumber || $0 == "." })) else { return nil }
        return value * (unit.hasPrefix("g") ? 1_073_741_824 : 1_048_576)
    }
    static func isNative(_ stream:MediaStream) -> Bool {
        stream.playableURL.map { PlaybackEnginePolicy.prefersNative(url:$0,filename:stream.behaviorHints?.filename) } ?? false
    }
    static func resolution(_ stream:MediaStream) -> Int? {
        let text = [stream.name,stream.description,stream.title,stream.behaviorHints?.filename].compactMap{$0}.joined(separator:" ").lowercased()
        if ["2160","4k","uhd"].contains(where:text.contains) { return 2160 }
        return [1440,1080,720,576,480].first { text.contains("\($0)p") }
    }
}
// Remembers per show whether Milan watches the dub (English) or the original
// (Japanese). Learned from a source he picks or an audio track he switches to;
// later episodes try matching sources first and select the matching track.
// A preference describes a repeatable stream family. Never persist signed URLs,
// provider names, account details, file names or episode-specific track numbers.
struct PlaybackMemory {
    let key:String
    var defaults = UserDefaults.standard
    init(scope:String, series:String, defaults:UserDefaults = .standard) {
        key = "blackbox.playback.v2." + Self.digest(scope + "|" + series)
        self.defaults = defaults
    }
    private static func digest(_ value:String) -> String {
        SHA256.hash(data:Data(value.utf8)).prefix(16).map { String(format:"%02x",$0) }.joined()
    }
    private func family(_ stream:MediaStream) -> String? {
        guard let url = stream.playableURL, let host = url.host else { return nil }
        let group = stream.behaviorHints?.bingeGroup ?? host
        return Self.digest(group + "|" + url.pathExtension.lowercased() + "|" + String(PlaybackEfficiencyPolicy.resolution(stream) ?? 0))
    }
    private var record:[String:Any] { defaults.dictionary(forKey:key) ?? [:] }
    var language:String? { record["audio"] as? String }
    var subtitle:String? { record["subtitle"] as? String }
    func prefer(_ language:String, subtitle:Bool = false) {
        guard !language.isEmpty, language.count <= 48, !language.contains("://") else { return }
        var value=record
        value[subtitle ? "subtitle" : "audio"]=language
        defaults.set(value,forKey:key)
    }
    func remember(_ stream:MediaStream, manual:Bool, now:Date = Date()) {
        guard let id=family(stream) else {return}
        var value=record
        value["family"]=id
        value["last"]=now.timeIntervalSince1970
        if manual, let height=PlaybackEfficiencyPolicy.resolution(stream) { value["height"]=height }
        defaults.set(value,forKey:key)
    }
    func ordered(_ candidates:[MediaStream], videoID:String, title:String? = nil, now:Date = Date()) -> [MediaStream] {
        let prefs=record
        let fresh=now.timeIntervalSince1970 - (prefs["last"] as? Double ?? 0) < 30*86400
        let previous=fresh ? prefs["family"] as? String : nil
        let quality=prefs["height"] as? Int
        func score(_ stream:MediaStream) -> Int {
            let matched=previous != nil && family(stream)==previous
            let height=quality != nil && PlaybackEfficiencyPolicy.resolution(stream)==quality
            return (height ? 2 : 0) + (matched ? 1 : 0)
        }
        var ranked=candidates
        if previous != nil || quality != nil {
            ranked=candidates.map {($0,score($0))}.sorted { $0.1 > $1.1 }.map { $0.0 }
        }
        if let language { ranked=AudioLanguagePolicy.ordered(ranked,language:language) }
        return EpisodeMatchPolicy.ordered(ranked,videoID:videoID,episodeTitle:title)
    }
}

struct PlaybackSample {
    private var lastPosition:Double?
    private var elapsed = 0
    private var learned = false
    // Call once per second. Pauses, initial resume seeks and long jumps earn no credit.
    mutating func observe(_ position:Double, playing:Bool, audio:Bool) -> Bool {
        guard !learned, position.isFinite, position >= 0, playing, audio else {
            lastPosition=nil; elapsed=0; return false
        }
        defer {lastPosition=position}
        guard let lastPosition, position > lastPosition, position-lastPosition <= 3 else {elapsed=0;return false}
        elapsed += 1
        if elapsed < 15 {return false}
        learned=true
        return true
    }
}

enum AudioLanguagePolicy {
    static let known = ["English","Japanese"]
    private static let codes = ["English":["eng","en"],"Japanese":["jpn","ja","jap"]]
    static func languages(_ stream:MediaStream) -> Set<String> {
        let text = [stream.name,stream.description,stream.title,stream.behaviorHints?.filename].compactMap{$0}.joined(separator:" ").lowercased()
        var found = Set(known.filter { text.contains($0.lowercased()) })
        if ["dual audio","dual-audio"].contains(where:text.contains) { found.formUnion(["English","Japanese"]) }
        if ["dubbed","eng dub","english dub"].contains(where:text.contains) { found.insert("English") }
        return found
    }
    // A source naming a single known language decides it; dual-audio sources
    // are decided by the audio track actually playing.
    static func sourceLanguage(_ stream:MediaStream) -> String? {
        let values = languages(stream)
        return values.count == 1 ? values.first : nil
    }
    // A release labelled only with other languages (Japanese / French, Russian) usually carries
    // that language's subtitles and no English, so it waits behind everything else.
    static let foreign = ["french","russian","spanish","german","italian","portuguese","chinese","korean","arabic","hindi","polish","turkish","ukrainian","vietnamese","thai","indonesian","dutch","latino","castellano"]
    static func lacksEnglish(_ stream:MediaStream) -> Bool {
        let text = [stream.name,stream.description,stream.title,stream.behaviorHints?.filename].compactMap{$0}.joined(separator:" ").lowercased()
        return !languages(stream).contains("English") && foreign.contains(where:text.contains)
    }
    static func englishFirst(_ streams:[MediaStream]) -> [MediaStream] { streams.filter { !lacksEnglish($0) } + streams.filter(lacksEnglish) }
    // Original-language audio still needs English subtitles: a source that also names English
    // (dual audio, English subs) goes ahead of one whose only other language is, say, French.
    static func ordered(_ streams:[MediaStream],language:String) -> [MediaStream] {
        let matching = streams.filter { languages($0).contains(language) }
        let rest = streams.filter { !languages($0).contains(language) }
        guard language != "English" else { return matching + rest }
        return matching.filter { languages($0).contains("English") } + matching.filter { !languages($0).contains("English") } + rest
    }
    static func trackLanguage(_ name:String) -> String? {
        let text = name.lowercased()
        guard !text.contains("commentary") else { return nil }
        let words = text.split(whereSeparator:{ !$0.isLetter }).map(String.init)
        return known.first { text.contains($0.lowercased()) || words.contains(where:(codes[$0] ?? []).contains) }
    }
    static func trackIndex(_ names:[String],language:String) -> Int? { names.firstIndex { trackLanguage($0) == language } }
    static func showID(item:MediaItem?,videoID:String) -> String? {
        if let id = item?.id, !id.isEmpty, !id.hasPrefix("local:") { return id }
        let parts = videoID.split(separator:":")
        // IMDb episodes are show:season:episode; Kitsu episodes are kitsu:show:episode.
        let suffix = parts.first == "kitsu" ? 1 : 2
        return parts.count > suffix ? parts.dropLast(suffix).joined(separator:":") : nil
    }
    static func saved(for show:String,defaults:UserDefaults = .standard) -> String? { defaults.string(forKey:"blackbox.audioLanguage."+show) }
    static func save(_ language:String,for show:String,defaults:UserDefaults = .standard) { defaults.set(language,forKey:"blackbox.audioLanguage."+show) }
}
struct OfflineItem: Codable, Identifiable {
    let id: UUID
    let title: String
    let videoID: String
    var filename: String?
    var progress: Double = 0
    var state: String = "Downloading"
    var taskID: Int?
    var media: MediaItem?
    var episodeLabel: String?
    var created: Date? = Date()
    var expectedBytes: Int64?
    var owner: String?
}

struct AddonDescriptor: Codable, Identifiable {
    let transportUrl: String
    let manifest: AddonManifest
    var id: String { manifest.id }
}
struct AddonManifest: Codable {
    let id: String
    let name: String
    var types: [String]?
    var resources: [AddonResource]?
    var catalogs: [AddonCatalog]?
    var idPrefixes: [String]?
    func supports(_ resource: String, type: String, videoID: String) -> Bool {
        guard let match = resources?.first(where: {$0.name == resource}) else { return false }
        let allowed = match.types ?? types ?? []
        let prefixes = match.idPrefixes ?? idPrefixes ?? []
        return (allowed.isEmpty || allowed.contains(type)) && (prefixes.isEmpty || prefixes.contains(where: { videoID.hasPrefix($0) }))
    }
}
struct AddonResource: Codable {
    let name: String
    var types: [String]?
    var idPrefixes: [String]?
    init(name: String, types: [String]? = nil, idPrefixes: [String]? = nil) { self.name = name; self.types = types; self.idPrefixes = idPrefixes }
    enum CodingKeys: String, CodingKey { case name, types, idPrefixes }
    init(from decoder: Decoder) throws {
        if let value = try? decoder.singleValueContainer().decode(String.self) { self.init(name: value); return }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name:try c.decode(String.self,forKey:.name),types:try c.decodeIfPresent([String].self,forKey:.types),idPrefixes:try c.decodeIfPresent([String].self,forKey:.idPrefixes))
    }
}
struct AddonCatalog: Codable, Identifiable {
    let id: String
    let type: String
    var name: String?
    var extra: [CatalogExtra]?
    var extraSupported: [String]?
    var extraRequired: [String]?
    var required: [String] { extra?.filter {$0.isRequired == true}.map(\.name) ?? extraRequired ?? [] }
    func supports(_ name: String) -> Bool { extra?.contains(where: {$0.name == name}) == true || extraSupported?.contains(name) == true }
}
struct CatalogExtra: Codable { let name: String; var isRequired: Bool?; var options: [String]? }
struct CatalogChoice: Identifiable {
    let addon: AddonDescriptor
    let catalog: AddonCatalog
    var id: String { "\(addon.id):\(catalog.type):\(catalog.id)" }
    var name: String { "\(catalog.name ?? catalog.id) · \(addon.manifest.name)" }
}
struct ExternalSubtitle: Decodable, Identifiable { let id: String; let lang: String; let url: String }
struct SubtitlesResponse: Decodable { let subtitles: [ExternalSubtitle] }

struct ScheduledEpisode {
    let item:MediaItem
    let episode:Episode
    let release:Date
    var caption:String {
        let day = release.formatted(.dateTime.month(.abbreviated).day())
        return "S\(episode.season ?? 1) E\(episode.episode ?? 1) · \(day)"
    }
    static func series(_ history:[WatchEntry],_ saved:[MediaItem])->[MediaItem] {
        let recent = ContinueWatchingPolicy.seriesForLookup(history)
        var seen = Set(recent.map(\.id))
        let watchlist = saved.lazy.filter { $0.type=="series" || $0.type=="anime" }
        return recent + watchlist.filter {seen.insert($0.id).inserted}.prefix(24)
    }
    static func upcoming(_ items:[MediaItem], details:[String:MediaItem], now:Date = Date())->[Self] {
        let horizon = now.addingTimeInterval(60*86400)
        return items.compactMap { base -> Self? in
            let item = details[base.id] ?? base
            return item.videos?.compactMap {episode -> Self? in
                guard (episode.season ?? 1)>0, (episode.episode ?? 0)>0,
                      let day=EpisodePolicy.releaseDate(episode.released), day>now, day<=horizon else {return nil}
                return Self(item:item,episode:episode,release:day)
            }.min {($0.release,$0.episode.episode ?? 0)<($1.release,$1.episode.episode ?? 0)}
        }.sorted {($0.release,$0.item.name)<($1.release,$1.item.name)}
    }
}

enum EpisodePolicy {
    static func releaseDate(_ value:String?)->Date? {
        guard let value,!value.isEmpty else {return nil}
        if value.count==10 {
            let date = try? Date(value+"T00:00:00Z",strategy:.iso8601)
            guard let date else {return nil}
            var utc = Calendar(identifier:.gregorian)
            utc.timeZone = TimeZone(secondsFromGMT:0)!
            return Calendar.current.date(from:utc.dateComponents([.year,.month,.day],from:date))
        }
        return (try? Date(value,strategy:.iso8601)) ?? (try? Date(value,strategy:Date.ISO8601FormatStyle(includingFractionalSeconds:true)))
    }
    static func next(in item: MediaItem, after id: String, now: Date = Date()) -> Episode? {
        let episodes = available(in:item,now:now)
        guard let index = episodes.firstIndex(where: {$0.id == id}) else { return nil }
        return episodes[safe: index + 1]
    }
    static func available(in item:MediaItem,now:Date = Date()) -> [Episode] {
        (item.videos ?? []).filter {
            guard ($0.season ?? 1) > 0 else { return false }
            if let date=releaseDate($0.released) { return date <= now }
            return true
        }.sorted { ($0.season ?? 1, $0.episode ?? 0) < ($1.season ?? 1, $1.episode ?? 0) }
    }
}
extension Array { subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil } }

// Season packs make addons return files from the wrong episode (or even the
// wrong series), e.g. "Stone Ocean 38" for JoJo S2E12. Sources whose file name
// names another episode go last, so auto fallback never jumps to them first.
enum EpisodeMatchPolicy {
    enum Verdict { case match, unknown, mismatch }
    static func target(_ videoID:String) -> (season:Int?,episode:Int)? {
        let parts = videoID.split(separator:":").map(String.init)
        if parts.first == "kitsu", parts.count >= 3, let episode = Int(parts[parts.count-1]) { return (nil,episode) }
        guard parts.count >= 3, let season = Int(parts[parts.count-2]), let episode = Int(parts[parts.count-1]) else { return nil }
        return (season,episode)
    }
    static let videoExtensions = ["mkv","mp4","m4v","avi","webm","mov","ts"]
    // The file name, not the pack name: packs name ranges ("25-38") and every episode.
    static func fileName(_ stream:MediaStream) -> String? {
        if let name = stream.behaviorHints?.filename, !name.isEmpty { return name }
        let lines = [stream.description,stream.title].compactMap{$0}.flatMap { $0.split(separator:"\n").map(String.init) }
        return lines.first { line in videoExtensions.contains { line.lowercased().hasSuffix("."+$0) } }
    }
    static func normalized(_ name:String) -> String {
        var text = name.lowercased()
        if let ext = videoExtensions.first(where:{ text.hasSuffix("."+$0) }) { text.removeLast(ext.count+1) }
        if let slash = text.lastIndex(of:"/") { text = String(text[text.index(after:slash)...]) }
        return " " + text.replacingOccurrences(of:"_",with:" ").replacingOccurrences(of:".",with:" ") + " "
    }
    private static func numbers(_ pattern:String,in text:String) -> [[Int]] {
        guard let regex = try? NSRegularExpression(pattern:pattern) else { return [] }
        let range = NSRange(text.startIndex...,in:text)
        return regex.matches(in:text,range:range).map { match in
            (1..<match.numberOfRanges).compactMap { Range(match.range(at:$0),in:text).flatMap { Int(text[$0]) } }
        }
    }
    static func verdict(_ stream:MediaStream,season:Int?,episode:Int,episodeTitle:String? = nil) -> Verdict {
        guard let name = fileName(stream) else { return .unknown }
        let text = normalized(name)
        let pairs = numbers(#"(?<![a-z0-9])s(\d{1,2}) ?e(\d{1,4})(?![0-9])"#,in:text) + numbers(#"(?<![a-z0-9])(\d{1,2})x(\d{2,4})(?![0-9])"#,in:text)
        if !pairs.isEmpty {
            let same = pairs.filter { $0.count == 2 && $0[1] == episode }
            if same.isEmpty { return .mismatch }
            return season == nil || same.contains { $0[0] == season } ? .match : .unknown
        }
        if let title = episodeTitle?.lowercased().trimmingCharacters(in:.whitespaces), title.count >= 4,
           !title.hasPrefix("episode"), text.contains(title.replacingOccurrences(of:".",with:" ")) { return .match }
        let patterns = [
            #"(?:episode|ep) ?(\d{1,4})(?![0-9])"#,       // Episode 12, ep.12
            #" e(\d{1,3})(?![0-9a-z])"#,                  // S01 - E12
            #" - (\d{1,3})(?:v\d)? "#,                    // Show - 12 [1080p]
            #"^ (\d{1,3})(?:v\d)? - "#,                   // 38 - Episode title
            #"[a-z] (\d{1,3})(?:v\d)? (?=[(\[])"#,       // Show 12 (BD 1080p)
        ]
        let found = patterns.flatMap { numbers($0,in:text).flatMap{$0} }
        if found.isEmpty { return .unknown }
        return found.contains(episode) ? .match : .mismatch
    }
    static func ordered(_ streams:[MediaStream],videoID:String,episodeTitle:String? = nil) -> [MediaStream] {
        guard let target = target(videoID) else { return streams }
        let verdicts = streams.map { verdict($0,season:target.season,episode:target.episode,episodeTitle:episodeTitle) }
        return [Verdict.match,.unknown,.mismatch].flatMap { tier in zip(streams,verdicts).filter { $0.1 == tier }.map(\.0) }
    }
    static func mismatches(_ streams:[MediaStream],videoID:String,episodeTitle:String? = nil) -> Int {
        guard let target = target(videoID) else { return 0 }
        return streams.filter { verdict($0,season:target.season,episode:target.episode,episodeTitle:episodeTitle) == .mismatch }.count
    }
}
enum StreamPolicy {
    // AIOStreams owns quality/cache ranking. Keep its ordering and remove duplicate URLs.
    static func candidates(_ streams: [MediaStream]) -> [MediaStream] {
        var seen = Set<URL>()
        return streams.filter { stream in
            guard let url = stream.playableURL else { return false }
            return seen.insert(url).inserted
        }
    }
    static func filename(id: UUID, hint: String?, url: URL) -> String {
        let ext = ((hint as NSString?)?.pathExtension ?? "").lowercased()
        let urlExt = url.pathExtension.lowercased()
        let supported = ["mkv", "mp4", "m4v", "mov", "webm", "avi", "ts"]
        let suffix = supported.contains(ext) ? ext : (supported.contains(urlExt) ? urlExt : "mkv")
        return "\(id.uuidString).\(suffix)"
    }
}

// Season jobs contain catalog metadata only. Signed source URLs remain in Keychain.
enum SeasonDownloadPolicy {
    #if DEBUG
    static var fixture: MediaItem { MediaItem(id:"fixture-season",type:"series",name:"Season Download Test",description:"A silent download fixture using the public Big Buck Bunny trailer.",videos:(1...5).map {Episode(id:"fixture-season:1:\($0)",title:"Test Episode \($0)",season:1,episode:$0,released:$0 == 5 ? "2099-01-01" : "2020-01-01")}) }
    #endif
    static let parallelTransfers = 2
    static func occupiesSlot(_ state: String) -> Bool { ["Downloading","Finding stream…","Pausing…"].contains(state) }
    static func blocksDuplicate(_ state: String) -> Bool { state == "Ready" || state == "Queued" || state == "Paused" || occupiesSlot(state) }
    static func episodes(_ media: MediaItem, season: Int, items: [OfflineItem], now: Date = Date()) -> [Episode] {
        let excluded = Set(items.filter { blocksDuplicate($0.state) }.map(\.videoID))
        var seen = Set<String>()
        return (media.videos ?? []).filter { episode in
            guard (episode.season ?? 1) == season, !episode.id.isEmpty, !excluded.contains(episode.id), seen.insert(episode.id).inserted else { return false }
            if let release = episode.released, !release.isEmpty {
                let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
                let day = ISO8601DateFormatter(); day.formatOptions = [.withFullDate]
                guard let date = formatter.date(from:release) ?? ISO8601DateFormatter().date(from:release) ?? day.date(from:release), date <= now else { return false }
            }
            return true
        }.sorted { ($0.episode ?? 0, $0.id) < ($1.episode ?? 0, $1.id) }
    }
    static func sources(_ values: [MediaStream]) -> [MediaStream] {
        StreamPolicy.candidates(values).filter {
            guard let url = $0.playableURL else { return false }
            return !url.pathExtension.lowercased().contains("m3u") && !($0.behaviorHints?.filename?.lowercased().hasSuffix(".m3u8") ?? false)
        }
    }
}

enum VideoFilePolicy {
    static func isVideo(_ data: Data) -> Bool {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else { return false }
        if Array(bytes.prefix(4)) == [0x1A,0x45,0xDF,0xA3] { return true }
        if String(bytes:bytes[4..<8],encoding:.ascii).map({["ftyp","moov","mdat","wide","free"].contains($0)}) == true { return true }
        if String(bytes:bytes[0..<4],encoding:.ascii) == "RIFF", String(bytes:bytes[8..<12],encoding:.ascii) == "AVI " { return true }
        if bytes[0] == 0x47 && bytes.count > 188 && bytes[188] == 0x47 { return true }
        return Array(bytes.prefix(4)) == [0,0,1,0xBA]
    }
}

// League matching uses whole words; a channel is never advertised as a scheduled game.
enum SportsLeague: String, CaseIterable, Identifiable {
    case premier = "Premier League", laLiga = "La Liga", champions = "Champions League", nba = "NBA"
    var id: String { rawValue }
    var symbol: String { self == .nba ? "basketball.fill" : "soccerball" }
    var subtitle: String { self == .nba ? "Basketball" : "Soccer" }
    var aliases: [String] {
        switch self {
        case .premier: return ["premier league","premierleague","epl"]
        case .laLiga: return ["la liga","laliga","laliga tv","primera division"]
        case .champions: return ["champions league","uefa champions","ucl"]
        case .nba: return ["nba","national basketball association"]
        }
    }
    func matches(_ text: String) -> Bool {
        let otherCompetitions = self == .premier ? ["indian premier","saudi pro","russian premier","egyptian premier","south african premier","cricket"] : self == .champions ? ["afc champions","caf champions","concacaf champions"] : []
        guard !otherCompetitions.contains(where: { SportsPolicy.contains(text,phrase:$0) }) else { return false }
        return aliases.contains { SportsPolicy.contains(text,phrase:$0) }
    }
}
struct SportsCatalogRequest: Identifiable {
    let choice: CatalogChoice
    let genre: String
    var id: String { choice.id + ":" + genre }
}
struct SportsListing: Identifiable {
    let item: MediaItem
    let sourceName: String
    let league: SportsLeague?
    var id: String { "\(item.sourceID ?? sourceName):\(item.type):\(item.id)" }
}
struct SportsChannelGroup: Identifiable {
    let id: String
    let listings: [SportsListing]
    var item: MediaItem { listings[0].item }
    var items: [MediaItem] { listings.map(\.item) }
    var name: String { SportsPolicy.channelName(item.name) }
    var sourceName: String { Array(Set(listings.map(\.sourceName))).filter { !$0.isEmpty }.sorted().joined(separator:" · ") }
    var league: SportsLeague? { listings.compactMap(\.league).first }
}
enum LiveRecoveryPolicy {
    static func delay(attempt: Int) -> Double { min(60,pow(2,Double(min(max(0,attempt-1),6)))) }
}
enum SportsPolicy {
    static func channelName(_ name: String) -> String {
        name.replacingOccurrences(of:"(?i)\\s*\\[live during events only\\]",with:"",options:.regularExpression)
            .replacingOccurrences(of:"(?i)\\s+\\b(?:sd|hd|fhd|uhd|4k|1080p|720p)\\b\\s*$",with:"",options:.regularExpression)
            .replacingOccurrences(of:"(?i)\\bsky sport\\b",with:"SKY SPORTS",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func channelKey(_ item: MediaItem) -> String {
        // Region is essential: ESPN UK and ESPN US are not interchangeable.
        let group = item.id.components(separatedBy:"|group:").dropFirst().first ?? item.country ?? ""
        // If the provider gives no region, only merge identical IDs from that source.
        // Similar names alone cannot establish that two feeds carry the same broadcast.
        let region = group.isEmpty ? (item.sourceID ?? "") + ":" + item.type + ":" + item.id : normalized(group)
        return region + ":" + normalized(channelName(item.name))
    }
    static func groups(_ rows: [SportsListing], league: SportsLeague? = nil) -> [SportsChannelGroup] {
        let grouped = Dictionary(grouping:unique(rows),by:{ channelKey($0.item) })
        return grouped.map { key,values in
            let sorted = values.sorted {
                let a = contains($0.item.name,phrase:"live during events only"), b = contains($1.item.name,phrase:"live during events only")
                if a != b { return !a }
                let ahd = contains($0.item.name,phrase:"hd"), bhd = contains($1.item.name,phrase:"hd")
                if ahd != bhd { return ahd }
                return $0.id < $1.id
            }
            return SportsChannelGroup(id:key,listings:sorted)
        }.sorted {
            if let league {
                let a = broadcasterPriority($0.item,league:league), b = broadcasterPriority($1.item,league:league)
                if a != b { return a < b }
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
    // Discovery hints only, never proof that a broadcaster is showing this game.
    static func broadcasterPriority(_ item: MediaItem, league: SportsLeague) -> Int {
        let words: [String]
        switch league {
        case .nba: words = ["nba","basketball","espn","abc","nbc","peacock","sportsnet","tsn"]
        case .premier: words = ["premier league","sky sports main event","sky sports football","tnt sports","nbc","usa network","peacock","bein","dazn"]
        case .laLiga: words = ["laliga","la liga","dazn","movistar","bein","espn"]
        case .champions: words = ["champions league","tnt sports","cbs","paramount","bein","dazn","movistar"]
        }
        return words.firstIndex(where:{ contains(item.name,phrase:$0) || normalized(item.name).hasPrefix($0 + "1") || normalized(item.name).hasPrefix($0 + "2") }) ?? 100
    }
    static func normalized(_ text: String) -> String {
        text.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .components(separatedBy:CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator:" ")
    }
    static func contains(_ text: String, phrase: String) -> Bool { (" " + normalized(text) + " ").contains(" " + normalized(phrase) + " ") }
    static func isLiveCatalog(_ choice: CatalogChoice) -> Bool {
        guard choice.addon.id != "com.linvo.cinemeta" else { return false }
        let text = choice.name + " " + choice.catalog.id
        return ["tv","channel","sport","sports","live"].contains(choice.catalog.type.lowercased()) ||
            ["live","sports","sport","channels","soccer","football","basketball"].contains { contains(text,phrase:$0) } ||
            SportsLeague.allCases.contains { $0.matches(text) }
    }
    static func requests(_ choices: [CatalogChoice], league: SportsLeague) -> [SportsCatalogRequest] {
        var result: [SportsCatalogRequest] = []
        // League-specific catalogs first, then shared live directories. No arbitrary first-country fallback.
        let sorted = choices.filter(isLiveCatalog).sorted {
            let a = league.matches($0.catalog.name ?? $0.catalog.id), b = league.matches($1.catalog.name ?? $1.catalog.id)
            if a != b { return a }
            let ar = catalogRegionPriority($0,league:league), br = catalogRegionPriority($1,league:league)
            return ar == br ? $0.id < $1.id : ar < br
        }
        for choice in sorted {
            let label = choice.catalog.name ?? choice.catalog.id
            if SportsLeague.allCases.contains(where: { $0 != league && $0.matches(label) }) && !league.matches(label) { continue }
            let options = choice.catalog.extra?.first(where: { $0.name == "genre" })?.options ?? []
            let exact = options.filter { league.matches($0) }
            let sport = options.filter { option in
                (league == .nba ? ["basketball","sports","sport"] : ["soccer","football","sports","sport"]).contains { contains(option,phrase:$0) }
            }
            var genres = !exact.isEmpty ? exact : sport
            if genres.isEmpty && choice.catalog.required.contains("genre") {
                let regions = league == .laLiga ? ["spain","españa","united kingdom","uk","canada","united states","usa"] : ["united kingdom","uk","canada","united states","usa"]
                genres = regions.compactMap { region in options.first { contains($0,phrase:region) } }
                if genres.isEmpty { continue }
            }
            if genres.isEmpty { genres = [""] }
            var seen = Set<String>()
            result += genres.filter { seen.insert($0).inserted }.prefix(3).map { SportsCatalogRequest(choice:choice,genre:$0) }
        }
        return Array(result.prefix(12))
    }
    static func catalogRegionPriority(_ choice: CatalogChoice, league: SportsLeague) -> Int {
        let label = choice.catalog.name ?? choice.catalog.id
        let regions = league == .laLiga ? ["spain","united kingdom","canada","united states","usa"] : league == .nba ? ["canada","united states","usa","united kingdom","spain"] : ["united kingdom","canada","united states","usa","spain"]
        if let index = regions.firstIndex(where:{ contains(label,phrase:$0) }) { return index }
        // TvVoo exposes one catalogue per country, not one genre per country.
        // Check useful regions before the directory cap is filled by alphabetical countries.
        if choice.catalog.id.hasPrefix("vavoo_tv_") { return 100 }
        return 10
    }
    static func isGeneralSportsChannel(_ item: MediaItem, for league: SportsLeague) -> Bool {
        let title = item.name
        guard !SportsLeague.allCases.contains(where: { $0.matches(title) }) else { return false }
        let unrelated = ["cricket","tennis","golf","rugby","nfl","nhl","mlb","baseball","motorsport","f1","formula 1","racing","wwe","ufc"]
        guard !unrelated.contains(where: { contains(title,phrase:$0) }) else { return false }
        if league == .nba && ["soccer","football","futbol","fútbol"].contains(where: { contains(title,phrase:$0) }) { return false }
        let words = league == .nba ? ["basketball","sports","sport","sportsnet","espn","tsn","tnt","abc","nbc","peacock","supersport"] : ["soccer","football","futbol","sports","sport","espn","tsn","tnt","dazn","bein","supersport","usa network","cbs","paramount","movistar"]
        // Generic channel names are fallbacks only; never promise rights or a specific match.
        return words.contains { contains(title,phrase:$0) } || normalized(title).range(of:"\\b(?:espn|tsn|supersport)[0-9]+\\b",options:.regularExpression) != nil || (item.genres ?? []).contains { contains($0,phrase:league == .nba ? "basketball" : "soccer") }
    }
    static func listings(_ items: [MediaItem], request: SportsCatalogRequest, league: SportsLeague) -> [SportsListing] {
        let context = request.genre + " " + (request.choice.catalog.name ?? request.choice.catalog.id)
        return items.compactMap { item in
            let metadata = item.name + " " + (item.genres ?? []).joined(separator:" ")
            let exact = league.matches(metadata) || league.matches(context)
            guard exact || isGeneralSportsChannel(item,for:league) else { return nil }
            return SportsListing(item:item,sourceName:request.choice.addon.manifest.name,league:exact ? league : nil)
        }
    }
    static func unique(_ listings: [SportsListing]) -> [SportsListing] {
        var seen = Set<String>()
        return listings.sorted {
            if ($0.league != nil) != ($1.league != nil) { return $0.league != nil }
            return $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending
        }.filter { seen.insert($0.id).inserted }
    }
}

// Keep old download indexes readable; recover their show identity from history or episode IDs.
enum OfflinePolicy {
    static func media(_ download: OfflineItem, history: [WatchEntry]) -> MediaItem? {
        download.media ?? history.first(where: { $0.videoID == download.videoID })?.item
            ?? history.first(where: { download.videoID.hasPrefix($0.item.id + ":") })?.item
    }
    static func groupID(_ download: OfflineItem, history: [WatchEntry]) -> String {
        if let media = media(download,history:history) { return media.type + ":" + media.id }
        let parts = download.videoID.split(separator:":")
        if parts.count == 3, Int(parts[1]) != nil, Int(parts[2]) != nil { return "series:" + String(parts[0]) }
        return download.videoID
    }
    static func title(_ download: OfflineItem, history: [WatchEntry]) -> String {
        media(download,history:history)?.name ?? download.title.components(separatedBy:" · ").first ?? download.title
    }
    static func episodeLabel(_ download: OfflineItem, history: [WatchEntry]) -> String {
        if let label = download.episodeLabel { return label }
        if let entry = history.first(where:{$0.videoID == download.videoID}) { return entry.label }
        let parts = download.videoID.split(separator:":")
        if parts.count == 3, let season = Int(parts[1]), let episode = Int(parts[2]) { return "Season \(season) · Episode \(episode)" }
        return download.title
    }
}
enum SubtitlePolicy {
    static func language(_ name: String) -> String {
        let normalized = SportsPolicy.normalized(name)
        let aliases: [(String,[String])] = [("English",["en","eng","english"]),("Japanese",["ja","jpn","japanese"]),("French",["fr","fre","fra","french"]),("Spanish",["es","spa","spanish"]),("German",["de","deu","ger","german"]),("Italian",["it","ita","italian"]),("Portuguese",["pt","por","portuguese"]),("Korean",["ko","kor","korean"]),("Chinese",["zh","zho","chi","chinese"]),("Arabic",["ar","ara","arabic"]),("Hindi",["hi","hin","hindi"])]
        let words = Set(normalized.split(separator:" ").map(String.init))
        for (label,values) in aliases where !words.isDisjoint(with:values) { return label }
        if name.count <= 3, let value = Locale(identifier:"en").localizedString(forLanguageCode:name) { return value.capitalized }
        return "Other"
    }
    static func priority(_ name: String) -> Int {
        let text = name.lowercased()
        let words = Set(text.split(whereSeparator:{ !$0.isLetter }).map(String.init))
        // "Signs & Songs" tracks only translate on-screen text, so full dialogue tracks come first.
        let signs = !words.isDisjoint(with:["sign","signs","song","songs"])
        return (text.contains("forced") ? 20 : 0) + (signs ? 15 : 0) + (text.contains("sdh") || text.contains("hearing") ? 5 : 0) + (text.contains("commentary") ? 30 : 0)
    }
}

// Explicit opinions stay separate from progress and short-lived session requests.
enum TasteOpinion: String, Codable, CaseIterable {
    case love, like, dislike, watched, tonight, unrated
    var label:String { switch self { case .love:return "Love this"; case .like:return "Like this"; case .dislike:return "Not for me"; case .watched:return "Already watched"; case .unrated:return "Unrated"; case .tonight:return "Not tonight" } }
    var icon:String { switch self { case .love:return "heart.fill"; case .like:return "hand.thumbsup"; case .dislike:return "hand.thumbsdown"; case .watched:return "checkmark.circle"; case .unrated:return "circle"; case .tonight:return "moon" } }
}
struct ImportedTasteRating:Codable {
    var title:String
    var score:Int?
    var progress:String?
}
struct TasteEntry: Codable, Identifiable {
    var item:MediaItem
    var opinion:TasteOpinion
    var rating:Double?
    var notes:String?
    var sourceRatings:[ImportedTasteRating]?
    var updated:Date = Date()
    var id:String { item.id }
    var weight:Double {
        if opinion == .dislike {return 0}
        if let rating {return rating>=9 ? 1.4 : rating>=8 ? 1.0 : rating>=7 ? 0.45 : 0}
        return opinion == .love ? 1.4 : opinion == .like ? 1.1 : 0
    }
}
struct TasteSnapshot: Codable {
    var entries:[TasteEntry] = []
    var snoozed:[String:Date] = [:]
    var seen:[String:Date] = [:]
    func excludes(_ id:String,now:Date = Date()) -> Bool {
        entries.contains { $0.id == id && [.dislike,.watched,.love,.like].contains($0.opinion) } || (snoozed[id].map {$0 > now} ?? false)
    }
    var positives:[MediaItem] { entries.filter {$0.weight>0}.sorted {$0.opinion == .love && $1.opinion != .love || $0.opinion == $1.opinion && $0.updated > $1.updated}.map(\.item) }
    var negatives:[MediaItem] { entries.filter {$0.opinion == .dislike}.map(\.item) }
}
struct WatchIntent: Codable, Equatable {
    var type:String?
    var genre:String?
    var excludedGenres:[String] = []
    var seedTitle:String?
    var theme:String?
    var catalogTitles:[SuggestedCatalogTitle]?
    var maxMinutes:Int?
    var animeOnly:Bool?
    var mood:String = ""
    var avoidIDs:[String] = []
    func accepts(_ item:MediaItem) -> Bool {
        if let theme, !WatchTheme.matches(item, theme:theme) { return false }
        if let type, item.type != type { return false }
        if let genre, !(item.genres ?? []).contains(genre) { return false }
        if !(Set(item.genres ?? []).intersection(excludedGenres)).isEmpty { return false }
        if avoidIDs.contains(item.id) { return false }
        if animeOnly == false && (item.genres ?? []).contains("Animation") && (item.country ?? "").contains("Japan") {return false}
        if animeOnly == true && (!(item.genres ?? []).contains("Animation") || !(item.country ?? "").contains("Japan")) {return false}
        if let maxMinutes {
            guard let runtime = Self.minutes(item.runtime), runtime <= maxMinutes else { return false }
        }
        return true
    }
    static func minutes(_ text:String?) -> Int? {
        guard let text else { return nil }
        let nums=text.split(whereSeparator:{!$0.isNumber}).compactMap {Int($0)}
        guard let first=nums.first else { return nil }
        if text.lowercased().contains("h") { return first*60 + (nums.count>1 ? nums[1] : 0) }
        return first
    }
    static func refining(_ input:String,previous:WatchIntent) -> WatchIntent {
        var next=previous
        let text=input.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if ["start over","anything","surprise me"].contains(text) { return WatchIntent() }
        // A comparison to a different title is a new topic: the last request's
        // filters (anime only, genre, runtime) no longer apply unless restated.
        // Oct 24: "what tv shows are like the gentlemen?" kept "anime like
        // Vinland Saga" and filtered out every live-action match.
        let seed=comparisonTitle(input)
        next=carried(into:input,previous:previous)
        let tokens=Set(SportsPolicy.normalized(text).split(separator:" "))
        if !tokens.isDisjoint(with:["movie","movies","film","films"]) { next.type="movie" }
        if !tokens.isDisjoint(with:["show","shows","series","episodes","tv"]) { next.type="series" }
        for genre in ["Comedy","Drama","Horror","Romance","Action","Thriller","Mystery","Animation","Documentary","Science Fiction","Fantasy","Crime"] {
            let name=genre.lowercased()
            if text.contains(name) {
                if ["no ","not ","without ","avoid "].contains(where:{text.contains($0+name)}) {
                    if !next.excludedGenres.contains(genre) { next.excludedGenres.append(genre) }
                    if next.genre == genre { next.genre=nil }
                } else { next.genre=genre; next.excludedGenres.removeAll {$0==genre} }
            }
        }
        if tokens.contains("anime") {next.genre="Animation";next.animeOnly=true}
        if text.contains("not anime") || text.contains("no anime") {next.animeOnly=false;next.genre=nil}
        if tokens.contains("animated") {next.genre="Animation";next.animeOnly=nil}
        if text.contains("funny") || text.contains("lighter") || text.contains("less serious") { next.genre="Comedy" }
        if text.contains("shorter") || text.contains("short episodes") { next.maxMinutes=next.type == "movie" ? 100 : 35 }
        if text.contains("any length") || text.contains("no time limit") { next.maxMinutes=nil }
        if let range=text.range(of:#"(?:under|less than|max(?:imum)?)\s+(\d{1,3})\s*(?:min|minute)"#,options:.regularExpression) {
            let numbers=text[range].split(whereSeparator:{!$0.isNumber}); next.maxMinutes=numbers.first.flatMap {Int($0)}
        }
        if let seed {
            next.seedTitle=seed.title
            next.theme=WatchTheme.detect(seed.before.lowercased())
        } else if let theme=WatchTheme.detect(text) {
            next.theme=theme
            next.seedTitle=nil
        }
        next.mood=String((previous.mood + ". " + input).suffix(800))
        return next
    }
    // The filters still in force when a new message arrives; a new comparison title starts fresh.
    static func carried(into input:String,previous:WatchIntent) -> WatchIntent {
        guard let seed=comparisonTitle(input), seed.title.lowercased() != previous.seedTitle?.lowercased() else { return previous }
        var fresh=WatchIntent(); fresh.avoidIDs=previous.avoidIDs
        return fresh
    }
    // A comparison introduces a title; “I'd like pirate anime” is a request.
    // Covers “shows like X”, “what shows are like X?” and “similar to X”.
    static func comparisonTitle(_ input:String) -> (title:String,before:String)? {
        let comparison = #"(?i)(?:similar to|something like|(?:shows?|movies?|films?|series|anime)(?:\s+(?:are|is|that are|that's))?\s+like|^like)\s+(.+?)(?:[,?!.]| but |$)"#
        guard let regex=try? NSRegularExpression(pattern:comparison),
              let match=regex.firstMatch(in:input,range:NSRange(input.startIndex...,in:input)),
              let range=Range(match.range(at:1),in:input) else { return nil }
        let title=String(input[range]).trimmingCharacters(in:.whitespacesAndNewlines)
        return title.isEmpty ? nil : (title,String(input[..<range.lowerBound]))
    }
    static func merging(model:WatchIntent,fallback:WatchIntent,previous:WatchIntent) -> WatchIntent {
        var result=model
        // Deterministic, explicit changes outrank model guesses; omissions retain context.
        if fallback.type != previous.type || result.type == nil {result.type=fallback.type}
        if fallback.genre != previous.genre || result.genre == nil {result.genre=fallback.genre}
        // Hard constraints must be grounded in the user's words, not model guesses.
        result.seedTitle=fallback.seedTitle
        result.maxMinutes=fallback.maxMinutes
        result.theme=fallback.theme
        result.animeOnly=fallback.animeOnly
        result.avoidIDs=fallback.avoidIDs
        result.excludedGenres=Array(Set(result.excludedGenres+fallback.excludedGenres)).sorted()
        return result
    }
    var summary:String {
        var parts:[String] = []
        if animeOnly == true {parts.append("Anime")} else if let genre { parts.append(genre) }
        if let type { parts.append(type == "movie" ? "movies" : "shows") }
        if let theme {parts.append(theme.capitalized)}
        if let seedTitle { parts.append("like \(seedTitle)") }
        if let maxMinutes { parts.append("under \(maxMinutes) minutes") }
        if !excludedGenres.isEmpty { parts.append("without \(excludedGenres.joined(separator:", "))") }
        return parts.isEmpty ? "Picked around your taste" : parts.joined(separator:" · ")
    }
}
// Explicit themes supplement semantic ranking with catalog retrieval and evidence.
// Keep aliases bounded: related genres alone are not evidence of the requested theme.
enum WatchTheme {
    static let aliases:[String:[String]] = [
        "pirate":["pirate","pirates","piracy","buccaneer","buccaneers","swashbuckling"],
        "space":["space","spaceship","spaceships","interstellar","astronaut","astronauts"],
        "samurai":["samurai"], "vampire":["vampire","vampires"],
        "zombie":["zombie","zombies","undead"],
        "detective":["detective","detectives"], "heist":["heist","heists"],
        "basketball":["basketball"], "soccer":["soccer","football"],
        "volleyball":["volleyball"], "cycling":["cycling","cyclist","cyclists"]
        ,"sports":["sport","sports","soccer","football","basketball","volleyball","baseball","cycling","boxing","tennis","swimming","skating","rugby","badminton"]
    ]
    static func detect(_ text:String) -> String? {
        let words=Set(SportsPolicy.normalized(text).split(separator:" ").map(String.init))
        return aliases.keys.sorted().first {key in
            aliases[key]!.contains {alias in
                words.contains(alias) && !["no ","not ","without ","avoid "].contains(where:{text.contains($0+alias)})
            }
        }
    }
    static func matches(_ item:MediaItem,theme:String) -> Bool {
        let words=Set(SportsPolicy.normalized(item.name+" "+(item.description ?? "")+" "+(item.genres ?? []).joined(separator:" ")).split(separator:" ").map(String.init))
        return !(Set(aliases[theme] ?? [theme]).intersection(words)).isEmpty
    }
}
enum ViewingSignal {
    static func meaningful(_ entry:WatchEntry) -> Bool {
        // Progress is only a weak positive. A failed start is not a negative opinion.
        entry.seconds >= 600 || entry.duration > 0 && entry.seconds >= min(entry.duration*0.5,600)
    }
}
struct RecommendationTurn: Codable, Identifiable {
    var id=UUID()
    var text:String
    var date=Date()
}
struct RecommendationSession: Codable {
    var conversationID:String? = UUID().uuidString
    var intent=WatchIntent()
    var turns:[RecommendationTurn]=[]
    var picks:[MediaItem]=[]
    var reasons:[String:String]=[:]
    var updated=Date.distantPast
    var assistantReply:String?
    var notice:String?
    var intentVersion:Int? = 2
    // An empty successful response must never erase the last useful result.
    mutating func applyPicks(_ items:[MediaItem],reasons newReasons:[String:String],now:Date=Date()) {
        updated=now
        guard !items.isEmpty else {
            notice=picks.isEmpty ? "No matches for this request yet. Try changing the topic or removing a filter." : "No new matches for this request. Your saved picks are still here; try changing the topic or removing a filter."
            return
        }
        picks=items;reasons=newReasons;notice=nil
    }
    mutating func repairLegacyIntent() {
        guard intentVersion != 2 else {return}
        var grounded=WatchIntent()
        for turn in turns {grounded=WatchIntent.refining(turn.text,previous:grounded)}
        grounded.avoidIDs=intent.avoidIDs
        if grounded != intent {updated = .distantPast}
        intent=grounded
        intentVersion=2
    }
}

struct SuggestedCatalogTitle:Codable,Equatable,Sendable {
    var name:String
    var type:String
    var year:Int?
}

struct AnimeInfo:Codable,Hashable {
    var malID:Int? = nil
    var id:Int
    var aliases:[String]
    var tags:[String]
}

/// The parent has already removed the measured toolbar and window title bar.
enum MatchLayout {
    static func tile(_ index:Int, count:Int, size:CGSize) -> CGRect {
        let gap:CGFloat=8
        guard count>1 else { return CGRect(origin:.zero,size:size) }
        let w=max(0,size.width-gap), h=max(0,size.height-gap)
        if count==3 {
            let hero=(w*0.66).rounded(.down)
            if index==0 {return CGRect(x:0,y:0,width:hero,height:size.height)}
            return CGRect(x:hero+gap,y:index==1 ? 0:h/2+gap,width:w-hero,height:h/2)
        }
        return CGRect(x:index%2==0 ? 0:w/2+gap,y:index<2 ? 0:h/2+gap,
                      width:w/2,height:count==2 ? size.height:h/2)
    }
}

enum SearchRanking {
    static func words(_ text:String)->String {
        text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .split(whereSeparator:{!$0.isLetter && !$0.isNumber}).joined(separator:" ")
    }
    static func score(_ item:MediaItem,_ query:String)->Int {
        let name=words(item.name), term=words(query)
        guard !term.isEmpty else {return 3}
        if name==term {return 0}
        if name.hasPrefix(term) {return 1}
        return name.contains(" "+term) ? 2 : 3
    }
    static func sorted(_ items:[MediaItem],_ query:String)->[MediaItem] {
        var seen=Set<String>()
        var tiers=[[MediaItem](),[],[]]
        for item in items {
            let rank=score(item,query)
            if rank<3,seen.insert(item.id).inserted {tiers[rank].append(item)}
        }
        return tiers.flatMap {$0}
    }
}
