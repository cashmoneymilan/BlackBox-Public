import Foundation

@main struct PolicyTests {
    static func main() async throws {
        func check(_ condition: @autoclosure () -> Bool, _ name: String) throws {
            guard condition() else { throw AppFailure(message: "FAIL: \(name)") }
            print("PASS: \(name)")
        }
        let json = Data("""
        {"streams":[
          {"name":"Cached 2160p","url":"https://cdn.example.org/4k.mkv","behaviorHints":{"filename":"../../escape.mkv","videoSize":4000000000}},
          {"name":"Duplicate","url":"https://cdn.example.org/4k.mkv"},
          {"name":"1080p","url":"https://cdn.example.org/1080.mp4"},
          {"name":"Torrent","infoHash":"ignored"},
          {"name":"Insecure","url":"http://cdn.example.org/video.mp4"},
          {"name":"Headers required","url":"https://cdn.example.org/private.mkv","behaviorHints":{"proxyHeaders":{"request":{"Authorization":"test"}}}}
        ]}
        """.utf8)
        let streams = try JSONDecoder().decode(StreamResponse.self,from:json).streams
        let usable = StreamPolicy.candidates(streams)
        try check(usable.count == 2,"duplicates and incompatible sources excluded")
        try check(usable.first?.name == "Cached 2160p","provider quality/cache order preserved")
        try check(usable.last?.name == "1080p","fallback remains available")
        let id = UUID()
        try check(StreamPolicy.filename(id:id,hint:"../../escape.mkv",url:URL(string:"https://example.org/path")!) == "\(id.uuidString).mkv","untrusted filenames cannot escape downloads folder")
        try check(StreamPolicy.filename(id:id,hint:"page.html",url:URL(string:"https://example.org/video.mp4")!).hasSuffix(".mp4"),"unsupported filename extension not reused")
        let normalized = try AddonAddress.normalize("  stremio://example.org/private/manifest.json\n")
        try check(normalized.scheme == "https","addon scheme normalized securely")
        for invalid in ["http://example.org/manifest.json","https://user:pass@example.org/manifest.json","https://example.org/configure","file:///manifest.json","https://example.org/manifest.json?key=secret"] {
            do { _ = try AddonAddress.normalize(invalid); throw AppFailure(message:"FAIL: accepted invalid manifest") }
            catch let error as AppFailure where error.message.hasPrefix("FAIL") { throw error }
            catch { print("PASS: rejected invalid manifest") }
        }
        let api = MediaAPI()
        let catalog = try await api.browse("series")
        try check(!catalog.isEmpty,"live Cinemeta catalog decodes")
        let bridgerton = try await api.metadata(MediaItem(id:"tt8740790",type:"series",name:"Bridgerton"))
        try check(bridgerton.videos?.contains(where:{$0.season == 1 && $0.episode == 4}) == true,"Bridgerton season 1 episode 4 resolves")
        let search = try await api.browse("series",search:"Hunter x Hunter")
        try check(!search.isEmpty,"multi-word anime search resolves")
    }
}
