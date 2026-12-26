import Foundation
import Security
import ImageIO

struct AppFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
enum SecretStore {
    // Info.plist can rename the service so a test copy starts like a fresh Mac without touching saved sources.
    static let service = Bundle.main.object(forInfoDictionaryKey:"BlackBoxKeychainService") as? String ?? "ca.milan.streamline.addon"
    static func read(_ account: String = "manifest") -> String {
        var query: [String:Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: account, kSecReturnData as String: true]
        #if os(macOS)
        // A changed development signature must not block app startup on an OS prompt.
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        #endif
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func save(_ value: String, account: String = "manifest") throws {
        let query: [String:Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: account]
        // Update first so a failed write never deletes a working configuration.
        let data = Data(value.utf8)
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var create = query
            create[kSecValueData as String] = data
            #if os(iOS)
            create[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            #endif
            status = SecItemAdd(create as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw AppFailure(message: "Could not securely save this connection.") }
    }
    static func remove(_ account: String) { SecItemDelete([kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:account] as CFDictionary) }
}
enum AddonAddress {
    static func normalize(_ text: String) throws -> URL {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "stremio://", with: "https://")
        guard let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host != nil,
              url.user == nil, url.password == nil, url.lastPathComponent == "manifest.json",
              url.query == nil, url.fragment == nil else {
            throw AppFailure(message: "Paste the HTTPS or stremio:// manifest link from AIOStreams Save & Install.")
        }
        return url
    }
}
actor MediaAPI {
    private let session: URLSession
    private var metadataCache: [String:MediaItem] = [:]
    private var browseCache: [String:(Date,[MediaItem])] = [:]
    private let catalog = URL(string: "https://v3-cinemeta.strem.io")!
    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 18
        configuration.timeoutIntervalForResource = 25
        session = URLSession(configuration: configuration)
    }
    func decode<T:Decodable>(_ type: T.Type, url: URL, cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy) async throws -> T {
        do {
            let (data,response) = try await session.data(for: URLRequest(url:url,cachePolicy:cachePolicy,timeoutInterval:18))
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw AppFailure(message: "The service could not respond. Try again shortly.")
            }
            guard data.count <= 15_000_000 else { throw AppFailure(message: "The response was too large.") }
            return try JSONDecoder().decode(type, from: data)
        } catch is CancellationError { throw CancellationError() }
        catch let failure as AppFailure { throw failure }
        catch { throw AppFailure(message: "The connection failed or timed out. Check your network and try again.") }
    }
    // `list` is a Cinemeta catalog: "top" (popular) or "year" (genre = a year, e.g. "2026").
    func browse(_ type: String, search: String = "", genre: String = "", list: String = "top") async throws -> [MediaItem] {
        let key = "\(type)|\(search)|\(genre)|\(list)"
        if let cached = browseCache[key], Date().timeIntervalSince(cached.0) < 600 {
            if search.isEmpty { return cached.1 }
            return await MediaArtworkCache.shared.ranked(cached.1)
        }
        // The app's genre names follow TMDB; Cinemeta answers "Science Fiction" with nothing.
        let genre = genre == "Science Fiction" ? "Sci-Fi" : genre
        var url = catalog.appendingPathComponent("catalog").appendingPathComponent(type).appendingPathComponent(list)
        if search.isEmpty && genre.isEmpty { url = url.appendingPathExtension("json") }
        else if search.isEmpty { url = url.appendingPathComponent("genre=\(genre)").appendingPathExtension("json") }
        else { url = url.appendingPathComponent("search=\(search)").appendingPathExtension("json") }
        let result = try await decode(CatalogResponse.self, url: url).metas
        browseCache[key] = (Date(),result)
        if search.isEmpty { return result }
        return await MediaArtworkCache.shared.ranked(result)
    }
    // Search one catalog type, retrying once: the public catalog's search
    // intermittently returns gateway errors that succeed on a second request.
    func searchResult(_ type: String, _ text: String) async -> Result<[MediaItem],Error> {
        for attempt in 0..<2 {
            do { return .success(try await browse(type,search:text)) }
            catch is CancellationError { return .failure(CancellationError()) }
            catch { if attempt == 1 { return .failure(error) } }
        }
        return .success([])
    }
    func metadata(_ item: MediaItem) async throws -> MediaItem {
        let key = item.type + ":" + item.id
        if let cached = metadataCache[key] { return cached }
        let result = try await decode(MetaResponse.self, url: catalog.appendingPathComponent("meta").appendingPathComponent(item.type).appendingPathComponent(item.id).appendingPathExtension("json")).meta
        if metadataCache.count > 300 { metadataCache.removeAll() }
        metadataCache[key] = result; return result
    }
    func streams(manifest: String, type: String, videoID: String) async throws -> [MediaStream] {
        let base = try AddonAddress.normalize(manifest).deletingLastPathComponent()
        return try await decode(StreamResponse.self, url: base.appendingPathComponent("stream").appendingPathComponent(type).appendingPathComponent(videoID).appendingPathExtension("json"),cachePolicy:.reloadIgnoringLocalCacheData).streams
    }
    func validate(manifest: String) async throws {
        _ = try await addon(manifest)
    }
    func addon(_ link: String) async throws -> AddonDescriptor {
        let url = try AddonAddress.normalize(link)
        return AddonDescriptor(transportUrl:url.absoluteString,manifest:try await decode(AddonManifest.self,url:url))
    }
    func catalog(_ choice: CatalogChoice, search: String = "", skip: Int = 0, genre: String = "") async throws -> [MediaItem] {
        let base = try AddonAddress.normalize(choice.addon.transportUrl).deletingLastPathComponent()
        var url = base.appendingPathComponent("catalog").appendingPathComponent(choice.catalog.type).appendingPathComponent(choice.catalog.id)
        var extra: [String] = []
        let allowed = CharacterSet(charactersIn:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        func value(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters:allowed) ?? "" }
        if !search.isEmpty && choice.catalog.supports("search") { extra.append("search=\(value(search))") }
        if skip > 0 && choice.catalog.supports("skip") { extra.append("skip=\(skip)") }
        if !genre.isEmpty && choice.catalog.supports("genre") { extra.append("genre=\(value(genre))") }
        if !extra.isEmpty {
            var components = URLComponents(url:url,resolvingAgainstBaseURL:false)!
            components.percentEncodedPath += "/" + extra.joined(separator:"&")
            url = components.url!
        }
        let result = try await decode(CatalogResponse.self,url:url.appendingPathExtension("json"))
        return result.metas.map { var item = $0; item.type = choice.catalog.type; item.sourceID = choice.addon.id; return item }
    }
    func metadata(_ item: MediaItem, addon: AddonDescriptor) async throws -> MediaItem {
        let base = try AddonAddress.normalize(addon.transportUrl).deletingLastPathComponent()
        var result = try await decode(MetaResponse.self,url:base.appendingPathComponent("meta").appendingPathComponent(item.type).appendingPathComponent(item.id).appendingPathExtension("json")).meta
        result.sourceID = addon.id; result.type = item.type; return result
    }
    func subtitles(addon: AddonDescriptor, type: String, videoID: String) async throws -> [ExternalSubtitle] {
        let base = try AddonAddress.normalize(addon.transportUrl).deletingLastPathComponent()
        return try await decode(SubtitlesResponse.self,url:base.appendingPathComponent("subtitles").appendingPathComponent(type).appendingPathComponent(videoID).appendingPathExtension("json")).subtitles
    }
}

final class ArtworkMemory: @unchecked Sendable {
    static let shared=ArtworkMemory()
    let cache=NSCache<NSURL,NSData>()
    init(){cache.totalCostLimit=40*1024*1024;cache.countLimit=160}
    func data(_ url:URL)->Data? {cache.object(forKey:url as NSURL).map {$0 as Data}}
}

// Only a public title identifier goes to the backup catalog. Never use a
// viewer query, a stream URL, a feed key or fuzzy title matching here.
struct ArtworkRequest: Hashable, Sendable {
    let urls: [URL]
    let publicID: String?

    init(_ candidates: [String?], id: String? = nil) {
        var seen = Set<URL>()
        urls = candidates.compactMap { text in
            guard let text, let url = URL(string: text), Self.allowed(url),
                  seen.insert(url).inserted else { return nil }
            return url
        }
        publicID = id.flatMap { value in
            guard (9...12).contains(value.utf8.count), value.hasPrefix("tt"),
                  value.utf8.dropFirst(2).allSatisfy({ (48...57).contains($0) }) else { return nil }
            return value
        }
    }

    static func allowed(_ url: URL) -> Bool {
        guard url.host != nil, url.user == nil, url.password == nil else { return false }
        #if DEBUG
        if url.host == "127.0.0.1" && url.scheme == "http" { return true }
        #endif
        return url.scheme == "https"
    }

    init(item: MediaItem, wide: Bool = false, first: String? = nil) {
        let id = ["movie","series"].contains(item.type) ? item.id : nil
        let key = Self([], id: id).publicID
        let poster = key.map { "https://images.metahub.space/poster/small/\($0)/img" }
        let background = key.map { "https://images.metahub.space/background/medium/\($0)/img" }
        let preferred = wide ? [item.background, background, item.poster, poster] : [item.poster, poster, item.background, background]
        self.init([first] + preferred, id: key)
    }

    static func backup(_ bytes: Data, matching id: String) -> URL? {
        guard let object = try? JSONSerialization.jsonObject(with: bytes) as? [String:Any],
              let hits = object["d"] as? [[String:Any]],
              let hit = hits.first(where: { $0["id"] as? String == id }),
              let image = hit["i"] as? [String:Any],
              let raw = image["imageUrl"] as? String,
              raw.hasPrefix("https://m.media-amazon.com/images/M/"),
              let url = URL(string: raw.replacingOccurrences(of: "._V1_.jpg", with: "._V1_UX500_.jpg")),
              url.query == nil, url.fragment == nil else { return nil }
        return url
    }
}

actor MediaArtworkCache {
    static let shared = MediaArtworkCache()
    private var requests: [URL:Task<Data?,Never>] = [:]
    private var lookups: [String:Task<URL?,Never>] = [:]
    private var backup: [String:(URL?,Date)] = [:]
    private var failures: [URL:Date] = [:]
    private var preferred: [ArtworkRequest:URL] = [:]
    private var unavailable: [String:Date] = [:]
    private let session: URLSession
    init(configuration: URLSessionConfiguration = .default) {
        if configuration.urlCache != nil {
            configuration.urlCache = URLCache(memoryCapacity:24*1024*1024,diskCapacity:80*1024*1024,diskPath:"BlackBoxArtwork")
        }
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.timeoutIntervalForRequest = 8
        configuration.httpShouldSetCookies = false
        session = URLSession(configuration:configuration)
    }

    func data(for url:URL) async -> Data? {
        guard ArtworkRequest.allowed(url) else { return nil }
        if let data = ArtworkMemory.shared.data(url) { return data }
        if let task = requests[url] { return await task.value }
        if let until = failures[url], until > Date() { return nil }
        let task = Task<Data?,Never> {
            for attempt in 0...1 {
                var request = URLRequest(url:url,timeoutInterval:5)
                if attempt > 0 {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                }
                guard let (data,response) = try? await session.data(for:request),
                      let http = response as? HTTPURLResponse else { continue }
                if [408,500,502,503,504].contains(http.statusCode) { continue }
                guard (200...299).contains(http.statusCode), data.count <= 8_000_000,
                      http.mimeType?.hasPrefix("image/") == true,
                      let source = CGImageSourceCreateWithData(data as CFData,nil),
                      CGImageSourceGetStatus(source) == .statusComplete,
                      CGImageSourceCreateThumbnailAtIndex(source, 0, [
                         kCGImageSourceCreateThumbnailFromImageAlways:true,
                         kCGImageSourceThumbnailMaxPixelSize:32
                      ] as CFDictionary) != nil else {
                    session.configuration.urlCache?.removeCachedResponse(for:request)
                    if [404,410].contains(http.statusCode) { failures[url] = Date().addingTimeInterval(300) }
                    return nil
                }
                return data
            }
            return nil
        }
        requests[url] = task
        let data = await task.value
        requests[url] = nil
        if let data {
            ArtworkMemory.shared.cache.setObject(data as NSData,forKey:url as NSURL,cost:data.count)
            failures[url] = nil
        } else {
            if failures.count >= 512 { failures.removeAll() }
            if failures[url] == nil { failures[url] = Date().addingTimeInterval(4) }
        }
        return data
    }

    private func alternative(_ id: String) async -> URL? {
        if let (url,until) = backup[id], until > Date() { return url }
        if let task = lookups[id] { return await task.value }
        let task = Task<URL?,Never> {
            guard let url = URL(string:"https://v3.sg.media-imdb.com/suggestion/t/\(id).json"),
                  let (data,response) = try? await session.data(for:URLRequest(url:url,timeoutInterval:4)),
                  (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 512_000 else { return nil }
            return ArtworkRequest.backup(data, matching:id)
        }
        lookups[id] = task
        let url = await task.value
        lookups[id] = nil
        if backup.count >= 256 { backup.removeAll() }
        backup[id] = (url, Date().addingTimeInterval(url == nil ? 30 : 3600))
        return url
    }

    func resolve(_ request: ArtworkRequest) async -> URL? {
        if let url = preferred[request], ArtworkMemory.shared.data(url) != nil { return url }
        var chosen: URL?
        for url in request.urls {
            if Task.isCancelled { return nil }
            if await data(for:url) != nil { chosen = url; break }
        }
        if let id = request.publicID, chosen == nil, !Task.isCancelled,
           let url = await alternative(id), !Task.isCancelled, await data(for:url) != nil { chosen = url }
        guard !Task.isCancelled else { return nil }
        if preferred.count >= 512 { preferred.removeAll() }
        preferred[request] = chosen
        if let id = request.publicID {
            if unavailable.count >= 512 { unavailable.removeAll() }
            unavailable[id] = chosen == nil ? Date().addingTimeInterval(60) : nil
        }
        return chosen
    }

    // Rank only when accepting a fresh search. Never shift focus mid-scroll.
    func ranked(_ rows:[MediaItem]) -> [MediaItem] {
        let now = Date()
        var ready = [MediaItem](), missing = [MediaItem]()
        for item in rows {
            if (unavailable[item.id] ?? .distantPast) > now || ArtworkRequest([item.poster,item.background]).urls.isEmpty {
                missing.append(item)
            } else { ready.append(item) }
        }
        return ready + missing
    }

    func warm(_ rows: [MediaItem], wide: Bool = false) async {
        await prefetch(rows.prefix(8).compactMap { ArtworkRequest(item:$0,wide:wide).urls.first })
    }
    func prefetch(_ urls:[URL]) async {
        var seen=Set<URL>();let values=Array(urls.filter {seen.insert($0).inserted}.prefix(24))
        for start in stride(from:0,to:values.count,by:4) {
            guard !Task.isCancelled else {return}
            await withTaskGroup(of:Void.self) {group in
                for url in values[start..<min(start+4,values.count)] {group.addTask {_=await self.data(for:url)}}
            }
        }
    }
}
