import Foundation
import Security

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
        if let cached = browseCache[key], Date().timeIntervalSince(cached.0) < 600 { return cached.1 }
        // The app's genre names follow TMDB; Cinemeta answers "Science Fiction" with nothing.
        let genre = genre == "Science Fiction" ? "Sci-Fi" : genre
        var url = catalog.appendingPathComponent("catalog").appendingPathComponent(type).appendingPathComponent(list)
        if search.isEmpty && genre.isEmpty { url = url.appendingPathExtension("json") }
        else if search.isEmpty { url = url.appendingPathComponent("genre=\(genre)").appendingPathExtension("json") }
        else { url = url.appendingPathComponent("search=\(search)").appendingPathExtension("json") }
        let result = try await decode(CatalogResponse.self, url: url).metas
        browseCache[key] = (Date(),result); return result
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
actor MediaArtworkCache {
    static let shared=MediaArtworkCache()
    private var requests:[URL:Task<Data?,Never>]=[:]
    private let session:URLSession
    init() {
        let configuration=URLSessionConfiguration.default
        configuration.urlCache=URLCache(memoryCapacity:24*1024*1024,diskCapacity:80*1024*1024,diskPath:"BlackBoxArtwork")
        configuration.httpMaximumConnectionsPerHost=4
        configuration.timeoutIntervalForRequest=12
        session=URLSession(configuration:configuration)
    }
    func data(for url:URL) async -> Data? {
        guard url.scheme=="https",url.host != nil,url.user==nil,url.password==nil else {return nil}
        if let data=ArtworkMemory.shared.data(url) {return data}
        if let task=requests[url] {return await task.value}
        let task=Task<Data?,Never> {
            guard let (data,response)=try? await session.data(for:URLRequest(url:url,timeoutInterval:12)),
                  let http=response as? HTTPURLResponse,(200...299).contains(http.statusCode),data.count<=8_000_000,
                  http.mimeType?.hasPrefix("image/")==true else {return nil}
            return data
        }
        requests[url]=task;let data=await task.value;requests[url]=nil
        if let data {ArtworkMemory.shared.cache.setObject(data as NSData,forKey:url as NSURL,cost:data.count)}
        return data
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
