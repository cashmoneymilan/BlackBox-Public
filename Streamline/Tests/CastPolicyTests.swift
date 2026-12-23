import Foundation

@main struct CastPolicyTests {
    static var count = 0
    static func check(_ value: @autoclosure () -> Bool, _ label: String) { count += 1; guard value() else { fatalError("FAIL: \(label)") } }
    static func main() {
        let mp4 = MediaStream(name:"Direct",url:"https://cdn.example.org/movie.mp4")
        check(CastPolicy.source(localURL:nil,stream:mp4) == .remote(URL(string:"https://cdn.example.org/movie.mp4")!,contentType:"video/mp4"),"direct https mp4 casts")
        let hls = MediaStream(url:"https://cdn.example.org/live/index.m3u8")
        check(CastPolicy.source(localURL:nil,stream:hls) == .remote(URL(string:"https://cdn.example.org/live/index.m3u8")!,contentType:"application/x-mpegURL"),"hls casts as HLS")
        let signed = MediaStream(url:"https://debrid.example.org/dl/abc123",behaviorHints:StreamHints(filename:"Show.S01E02.1080p.mkv"))
        check(CastPolicy.source(localURL:nil,stream:signed) == .remote(URL(string:"https://debrid.example.org/dl/abc123")!,contentType:"video/x-matroska"),"filename hint wins for extensionless links")
        let headers = MediaStream(url:"https://cdn.example.org/a.m3u8",behaviorHints:StreamHints(proxyHeaders:ProxyHeaders(request:["Referer":"https://example.org/"])))
        if case .unsupported = CastPolicy.source(localURL:nil,stream:headers) {} else { check(false,"header streams refused") }
        check(true,"header streams refused")
        if case .unsupported = CastPolicy.source(localURL:nil,stream:MediaStream(url:"http://cdn.example.org/a.mp4")) {} else { check(false,"plain http refused") }
        if case .unsupported = CastPolicy.source(localURL:nil,stream:nil) {} else { check(false,"missing stream refused") }
        let file = URL(fileURLWithPath:"/var/mobile/Downloads/Episode.mkv")
        check(CastPolicy.source(localURL:file,stream:nil) == .localFile(file,contentType:"video/x-matroska"),"downloads served locally")
        if case .unsupported = CastPolicy.source(localURL:URL(string:"https://example.org/x.mp4"),stream:nil) {} else { check(false,"non-file local refused") }
        check(CastPolicy.liveMedia(["blob:https://embed.example/1234","https://cdn.example/seg.ts","https://cdn.example/playlist.m3u8"]) == URL(string:"https://cdn.example/playlist.m3u8"),"live prefers playlist")
        check(CastPolicy.liveMedia(["blob:https://embed.example/1234",""]) == nil,"blob-only live is not castable")
        check(CastPolicy.liveMedia(["http://cdn.example/a.m3u8"]) == nil,"insecure live refused")
        print("PASS cast policy (\(count) checks)")
    }
}
