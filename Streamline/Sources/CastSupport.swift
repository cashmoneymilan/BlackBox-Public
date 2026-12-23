import SwiftUI
import AVFoundation
import Network
import GoogleCast

// Google Cast with the free Default Media Receiver (CC1AD845): the TV fetches the
// video itself. Downloads are served from the phone by LocalMediaServer.

/// The screen that currently owns playback (VOD player or live player).
protocol CastClient: AnyObject {
    func castSessionStarted(device:String)
    func castSessionEnded(position:Double)
}

final class CastManager: NSObject, ObservableObject, GCKSessionManagerListener, GCKRemoteMediaClientListener, GCKRequestDelegate {
    static let shared = CastManager()
    @Published private(set) var deviceName: String?
    @Published private(set) var loadError: String?
    weak var client: CastClient?
    /// Last position reported by the TV, kept so stopping can resume on the phone.
    private(set) var lastPosition: Double = 0
    private var configured = false
    private var loadRequest: GCKRequest?

    func setup() {
        guard !configured else { return }
        configured = true
        let options = GCKCastOptions(discoveryCriteria:GCKDiscoveryCriteria(applicationID:kGCKDefaultMediaReceiverApplicationID))
        options.physicalVolumeButtonsWillControlDeviceVolume = true
        // Locking the phone must not end or pause the TV session.
        options.suspendSessionsWhenBackgrounded = false
        GCKCastContext.setSharedInstanceWith(options)
        GCKCastContext.sharedInstance().sessionManager.add(self)
    }
    private var session: GCKCastSession? { configured ? GCKCastContext.sharedInstance().sessionManager.currentCastSession : nil }
    private var media: GCKRemoteMediaClient? { session?.remoteMediaClient }

    func load(_ url:URL,contentType:String,title:String,subtitle:String?,start:Double,live:Bool) {
        guard let media else { return }
        loadError = nil
        let metadata = GCKMediaMetadata(metadataType:.movie)
        metadata.setString(title,forKey:kGCKMetadataKeyTitle)
        if let subtitle { metadata.setString(subtitle,forKey:kGCKMetadataKeySubtitle) }
        let builder = GCKMediaInformationBuilder(contentURL:url)
        builder.contentType = contentType
        builder.streamType = live ? .live : .buffered
        builder.metadata = metadata
        let request = GCKMediaLoadRequestDataBuilder()
        request.mediaInformation = builder.build()
        request.autoplay = true
        request.startTime = live ? 0 : max(0,start)
        lastPosition = max(0,start)
        loadRequest = media.loadMedia(with:request.build())
        loadRequest?.delegate = self
        PlaybackLog.record("CAST load \(live ? "live" : "file") \(contentType) at \(Int(start))s")
    }
    func play() { media?.play() }
    func pause() { media?.pause() }
    func seek(_ seconds:Double) {
        let options = GCKMediaSeekOptions(); options.interval = max(0,seconds); options.resumeState = .unchanged
        lastPosition = max(0,seconds)
        media?.seek(with:options)
    }
    func setRate(_ rate:Float) { media?.setPlaybackRate(rate) }
    struct Status { var position:Double; var duration:Double; var playing:Bool; var buffering:Bool; var finished:Bool; var failed:Bool }
    var status: Status? {
        guard let media, let state = media.mediaStatus else { return nil }
        let position = media.approximateStreamPosition()
        if position.isFinite && position > 0 { lastPosition = position }
        let length = state.mediaInformation?.streamDuration ?? 0
        let idle = state.playerState == .idle
        return Status(position:lastPosition,duration:length.isFinite && length > 0 ? length : 0,playing:state.playerState == .playing,
                      buffering:state.playerState == .buffering || state.playerState == .loading,
                      finished:idle && state.idleReason == .finished,failed:(idle && state.idleReason == .error) || loadError != nil)
    }
    /// Stop the TV and hand playback back to the phone.
    func stop() { if configured { GCKCastContext.sharedInstance().sessionManager.endSessionAndStopCasting(true) } }

    // MARK: Session events
    private func started(_ session:GCKCastSession) {
        let name = session.device.friendlyName ?? "TV"
        deviceName = name; loadError = nil; lastPosition = 0
        session.remoteMediaClient?.add(self)
        PlaybackLog.record("CAST connected")
        client?.castSessionStarted(device:name)
    }
    func sessionManager(_ sessionManager:GCKSessionManager,didStart session:GCKCastSession) { started(session) }
    func sessionManager(_ sessionManager:GCKSessionManager,didResumeCastSession session:GCKCastSession) { started(session) }
    func sessionManager(_ sessionManager:GCKSessionManager,willEnd session:GCKCastSession) { _ = status }
    func sessionManager(_ sessionManager:GCKSessionManager,didEnd session:GCKCastSession,withError error:Error?) {
        guard deviceName != nil else { return }
        deviceName = nil; loadError = nil
        PlaybackLog.record("CAST ended at \(Int(lastPosition))s\(error == nil ? "" : " (connection lost)")")
        client?.castSessionEnded(position:lastPosition)
        LocalMediaServer.shared.stop(); CastKeepAlive.shared.stop()
    }
    func sessionManager(_ sessionManager:GCKSessionManager,didFailToStart session:GCKCastSession,withError error:Error) {
        PlaybackLog.record("CAST could not connect")
    }
    func remoteMediaClient(_ client:GCKRemoteMediaClient,didUpdate mediaStatus:GCKMediaStatus?) { _ = status }
    func request(_ request:GCKRequest,didFailWithError error:GCKError) {
        guard request === loadRequest else { return }
        loadError = "The TV couldn’t play this video."
        PlaybackLog.record("CAST load failed (code \(error.code))")
    }
}

/// The Google Cast button, tinted to sit in the player's frosted control circles.
struct CastButton: View {
    var body: some View {
        CastButtonView().frame(width:24,height:24).frame(width:44,height:44)
            .background(Circle().fill(.ultraThinMaterial))
            .accessibilityElement(children:.contain)
    }
}
private struct CastButtonView: UIViewRepresentable {
    func makeUIView(context:Context) -> GCKUICastButton {
        CastManager.shared.setup()
        let button = GCKUICastButton(frame:CGRect(x:0,y:0,width:24,height:24))
        button.tintColor = .white
        button.accessibilityLabel = "Play on TV"
        return button
    }
    func updateUIView(_ view:GCKUICastButton,context:Context) {}
}

/// Keeps the app running while the TV streams a download from this phone; without it
/// iOS suspends BlackBox when the phone locks and the TV runs out of video.
final class CastKeepAlive {
    static let shared = CastKeepAlive()
    private var engine: AVAudioEngine?
    func start() {
        guard engine == nil else { return }
        let engine = AVAudioEngine(), node = AVAudioPlayerNode()
        let format = engine.outputNode.inputFormat(forBus:0)
        guard format.sampleRate > 0, let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(format.sampleRate)) else { return }
        buffer.frameLength = buffer.frameCapacity // zero-filled: silence
        engine.attach(node); engine.connect(node,to:engine.mainMixerNode,format:format)
        try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.moviePlayback,options:[.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        do { try engine.start() } catch { return }
        node.scheduleBuffer(buffer,at:nil,options:.loops); node.play()
        self.engine = engine
    }
    func stop() {
        guard let engine else { return }
        engine.stop(); self.engine = nil
        try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.moviePlayback)
    }
}

/// Serves one downloaded file to the TV over Wi-Fi, with byte ranges for seeking.
/// The path holds a random token, so only the file being cast is reachable.
final class LocalMediaServer {
    static let shared = LocalMediaServer()
    private var listener: NWListener?
    private var file: URL?
    private var token = ""
    private var contentType = "video/mp4"
    private let queue = DispatchQueue(label:"blackbox.cast.server")

    /// Returns the URL the TV should open, or nil when the phone has no Wi-Fi address.
    func publish(_ file:URL,contentType:String,completion:@escaping (URL?)->Void) {
        stop()
        guard let address = Self.wifiAddress(), let listener = try? NWListener(using:.tcp,on:.any) else { completion(nil); return }
        self.file = file; self.contentType = contentType; token = UUID().uuidString
        let name = file.pathExtension.isEmpty ? "video" : "video.\(file.pathExtension)"
        self.listener = listener
        var reported = false
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, !reported else { return }
            switch state {
            case .ready:
                reported = true
                let port = listener.port?.rawValue ?? 0
                let url = URL(string:"http://\(address):\(port)/\(self.token)/\(name)")
                DispatchQueue.main.async { completion(url) }
            case .failed, .cancelled:
                reported = true; DispatchQueue.main.async { completion(nil) }
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        listener.start(queue:queue)
    }
    func stop() { listener?.cancel(); listener = nil; file = nil }

    private func serve(_ connection:NWConnection) {
        connection.start(queue:queue)
        connection.receive(minimumIncompleteLength:1,maximumLength:16384) { [weak self] data,_,_,_ in
            guard let self, let data, let text = String(data:data,encoding:.utf8) else { connection.cancel(); return }
            self.respond(to:text,on:connection)
        }
    }
    private func respond(to request:String,on connection:NWConnection) {
        let lines = request.components(separatedBy:"\r\n")
        let parts = (lines.first ?? "").split(separator:" ")
        guard parts.count >= 2, let file, ["GET","HEAD"].contains(String(parts[0])),
              String(parts[1]).hasPrefix("/\(token)/"),
              let size = (try? FileManager.default.attributesOfItem(atPath:file.path)[.size] as? NSNumber)?.int64Value,
              let handle = try? FileHandle(forReadingFrom:file) else {
            send(head:"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",on:connection,close:true); return
        }
        var start: Int64 = 0, end: Int64 = size - 1, partial = false
        if let range = lines.first(where:{ $0.lowercased().hasPrefix("range:") }),
           let spec = range.split(separator:"=").last {
            let bounds = spec.split(separator:"-",omittingEmptySubsequences:false).map { $0.trimmingCharacters(in:.whitespaces) }
            if bounds.count == 2 {
                if let a = Int64(bounds[0]) { start = a; if let b = Int64(bounds[1]) { end = min(b,size-1) } }
                else if let suffix = Int64(bounds[1]) { start = max(0,size-suffix) }
                partial = true
            }
        }
        guard start <= end, start < size else {
            try? handle.close()
            send(head:"HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(size)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",on:connection,close:true); return
        }
        let length = end - start + 1
        var head = partial ? "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes \(start)-\(end)/\(size)\r\n" : "HTTP/1.1 200 OK\r\n"
        head += "Content-Type: \(contentType)\r\nContent-Length: \(length)\r\nAccept-Ranges: bytes\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
        if parts[0] == "HEAD" { try? handle.close(); send(head:head,on:connection,close:true); return }
        try? handle.seek(toOffset:UInt64(start))
        connection.send(content:head.data(using:.utf8),completion:.contentProcessed { [weak self] error in
            guard error == nil else { try? handle.close(); connection.cancel(); return }
            self?.pump(handle,remaining:length,on:connection)
        })
    }
    private func pump(_ handle:FileHandle,remaining:Int64,on connection:NWConnection) {
        guard remaining > 0, let chunk = try? handle.read(upToCount:Int(min(remaining,512*1024))), !chunk.isEmpty else {
            try? handle.close(); connection.send(content:nil,isComplete:true,completion:.contentProcessed { _ in connection.cancel() }); return
        }
        connection.send(content:chunk,completion:.contentProcessed { [weak self] error in
            guard error == nil else { try? handle.close(); connection.cancel(); return }
            self?.pump(handle,remaining:remaining-Int64(chunk.count),on:connection)
        })
    }
    private func send(head:String,on connection:NWConnection,close:Bool) {
        connection.send(content:head.data(using:.utf8),isComplete:close,completion:.contentProcessed { _ in if close { connection.cancel() } })
    }
    /// IPv4 address of the Wi-Fi interface (en0), which the TV can reach.
    static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for pointer in sequence(first:first,next:{ $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET), String(cString:entry.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating:0,count:Int(NI_MAXHOST))
            if getnameinfo(address,socklen_t(address.pointee.sa_len),&host,socklen_t(host.count),nil,0,NI_NUMERICHOST) == 0 { return String(cString:host) }
        }
        return nil
    }
}

/// Live sports pages: hand the TV the page's own stream when it is a real network URL.
@MainActor final class LiveCast: ObservableObject, CastClient {
    @Published var device: String?
    @Published var problem: String?
    var tileID: UUID?
    var title = "Live"
    func attach() { CastManager.shared.setup(); CastManager.shared.client = self; device = CastManager.shared.deviceName; if device != nil { castCurrent() } }
    func detach() { if CastManager.shared.client === self { CastManager.shared.client = nil } }
    nonisolated func castSessionStarted(device:String) { MainActor.assumeIsolated { self.device = device; castCurrent() } }
    nonisolated func castSessionEnded(position:Double) {
        MainActor.assumeIsolated {
            device = nil
            if EmbedControls.shared.paused { EmbedControls.shared.toggle(tileID) }
        }
    }
    private func castCurrent() {
        EmbedControls.shared.mediaCandidates(tileID) { [weak self] candidates in
            guard let self, self.device != nil else { return }
            guard let url = CastPolicy.liveMedia(candidates) else {
                PlaybackLog.record("CAST live: no network stream on page (\(candidates.isEmpty ? "no video" : "page-local video"))")
                self.problem = "This stream only plays inside the website, so it can’t be sent to a TV. Try another stream from the menu, or use Screen Mirroring."
                return
            }
            if !EmbedControls.shared.paused { EmbedControls.shared.toggle(self.tileID) }
            CastManager.shared.load(url,contentType:CastPolicy.contentType(path:url.path),title:self.title,subtitle:"Live",start:0,live:true)
        }
    }
}
