import SwiftUI
#if os(macOS)
import VLCKit
#else
import MobileVLCKit
#endif
import AVFAudio
#if os(iOS)
import AVKit
#endif
import MediaPlayer
#if DEBUG
import Darwin
#endif

// Same episode action on desktop and touch screens, independent of transport visibility.
private struct EpisodeActionLabel: View {
    let episode: Episode
    let countdown: Int?
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            Text(countdown.map { "Up Next in \($0)s" } ?? "Up Next")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
            Text(episode.label).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
    }
}

func episodeActions(episode:Episode, countdown:Int?, loading:Bool, play:@escaping ()->Void,
                    cancel:@escaping ()->Void) -> some View {
    VStack(alignment:.leading,spacing:10) {
        HStack(spacing:12) {
            if let artwork = episode.thumbnail, let url = URL(string:artwork) {
                AsyncImage(url:url) { image in image.resizable().scaledToFill() }
                    placeholder: { Image(systemName:"play.rectangle").foregroundStyle(.secondary) }
                    .frame(width:72,height:44).clipped().clipShape(RoundedRectangle(cornerRadius:10))
            }
            EpisodeActionLabel(episode:episode,countdown:countdown)
        }
        HStack(spacing:12) {
            Button(action:play) { Label(loading ? "Loading…" : "Play now",systemImage:"play.fill") }
                .buttonStyle(.borderedProminent).tint(Theme.accent).disabled(loading)
            Button(countdown == nil ? "Dismiss" : "Cancel",action:cancel)
                .buttonStyle(.bordered).disabled(loading)
        }.controlSize(.large)
    }.padding(12).frame(maxWidth:330,alignment:.leading)
        .background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:18))
        .environment(\.colorScheme,.dark)
}

// Local, bounded record of playback attempts for diagnosing failed episodes.
// Never stores stream URLs, headers or account data: only titles, stream labels
// and outcomes. Application Support/BlackBox/playback-log.txt, last 400 lines.
enum PlaybackLog {
    private static let queue = DispatchQueue(label:"blackbox.playback-log")
    static var url: URL? {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?.appendingPathComponent("BlackBox/playback-log.txt")
    }
    static func record(_ event: String) {
        let line = "\(ISO8601DateFormatter().string(from:Date())) \(event.replacingOccurrences(of:"\n",with:" "))\n"
        queue.async {
            guard let url else { return }
            try? FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            var lines = ((try? String(contentsOf:url,encoding:.utf8)) ?? "").split(separator:"\n",omittingEmptySubsequences:true).map(String.init)
            lines.append(String(line.dropLast())); lines = Array(lines.suffix(400))
            try? (lines.joined(separator:"\n") + "\n").write(to:url,atomically:true,encoding:.utf8)
        }
    }
    static func label(_ stream: MediaStream?) -> String {
        guard let stream else { return "none" }
        let text = [stream.name,stream.title ?? stream.description].compactMap{$0}.joined(separator:" | ")
        let file = stream.behaviorHints?.filename.map { URL(fileURLWithPath:$0).pathExtension } ?? "?"
        return "\(String(text.prefix(120))) [.\(file)]"
    }
}

// Classifies VLC's chosen video decoder. Release builds attach it only while a
// new stream starts on Mac, so verbose VLC logging never runs during playback.
private final class DecoderProbe: NSObject, VLCLogging {
    var level: VLCLogLevel = .debug
    private let lock = NSLock()
    private var decoder = "unknown"
    private var toolboxEvents:[String] = []
    var toolboxDiagnostics:[String] { lock.lock(); defer { lock.unlock() }; return toolboxEvents }
    var selectedDecoder: String { lock.lock(); defer { lock.unlock() }; return decoder }
    func handleMessage(_ message:String, logLevel:VLCLogLevel, context:VLCLogContext?) {
        // Persist only classified decoder events, never raw VLC messages or URLs.
        if context?.module == "videotoolbox" {
            let tags = ["device doesn't support HEVC","decoder failure","profile/level","cannot create","deinterlacing","unsupported","failed","error","creating","using"]
            let tag = tags.first(where:message.localizedCaseInsensitiveContains) ?? "event"
            lock.lock(); toolboxEvents = Array((toolboxEvents + [tag]).suffix(16)); lock.unlock()
        }
        guard message.contains("using video decoder module") else { return }
        let value = ["videotoolbox", "avcodec", "dav1d", "vpx"].first { message.contains("\"" + $0 + "\"") }
        guard let value else { return }; lock.lock(); decoder = value; lock.unlock()
    }
    func reset() { lock.lock(); decoder = "unknown"; toolboxEvents = []; lock.unlock() }
}

final class PlayerController: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer(options:["--codec=videotoolbox,any","--videotoolbox","--videotoolbox-hw-decoder-only","--freetype-font=Helvetica Neue","--freetype-rel-fontsize=26","--freetype-color=16777215","--freetype-outline-color=0","--freetype-outline-thickness=2","--freetype-shadow-opacity=160","--freetype-background-opacity=0"])
    @Published var seconds: Double = 0
    @Published var duration: Double = 0
    @Published var videoSize: CGSize = .zero
    @Published var playing = false
    @Published var status = "Opening stream…"
    @Published var failed = false
    @Published var attempt = 0
    @Published var ended = false
    @Published private(set) var cooling = false
    @Published var subtitleTracks: [Track] = [] { didSet { autoSubtitles() } }
    @Published var subtitleSelection = "Off"
    @Published var audioTracks: [Track] = [] { didSet { audioTracksChanged(); autoSubtitles() } }
    @Published private(set) var skipSegment: SkipSegment?
    private var showSkipButtons=true
    private var markersReady = false, usedFallback = false
    private var skipTask: Task<Void,Never>?
    private var skipGeneration = UUID()
    private var requestedSegments = false
    private var remoteSegments: [SkipSegment] = []
    private var chapterSegments: [SkipSegment] = []
    private var chapterTick = 0
    struct Track: Identifiable { let id: Int32; let name: String }
    private var request: PlaybackRequest?
    private var timer: Timer?
    private var started = Date()
    private var lastAdvance = Date()
    private var previousTime: Double = 0
    private var startedPlayback = false
    private var resumeSeconds: Double = 0
    private var progressCallback: ((Double, Double) -> Void)?
    private var pendingSeek: Double?
    private var tick = 0
    private var seekRequestedAt = Date()
    private var remoteTargets: [(MPRemoteCommand,Any)] = []
    private var interruption: NSObjectProtocol?
    private var interruptedPlayback = false
    private var pausedByUser = false
    private var suspendedInBackground = false
    private var trackPoll = 0
    private var disabledVideoTrack: Int32?
    private var manualSource = false
    private var chosenAttempt: Int?
    private var rememberLanguage = false
    private var audioPreferenceApplied = false
    private var subtitlesChosen = false
    private var findEnglish = false
    private var memory:PlaybackMemory?
    private var sample = PlaybackSample()
    var subtitleSuggestion:String? { memory?.subtitle }
    private var returnSource:Int?
    private var tried=Set<Int>()
    private func learn(_ position:Double, audio:Bool) {
        guard let request, let stream = request.streams[safe:attempt], let memory,
              sample.observe(position,playing:playing,audio:audio) else {return}
        memory.remember(stream,manual:chosenAttempt == attempt || request.streams.count == 1)
        returnSource=nil
    }
    private let decoderProbe = DecoderProbe()
    #if os(macOS)
    private var probing = false
    private var softwareSwitches = 0
    #endif
    #if os(iOS)
    private var backgroundedAt: Date?
    let vlcSurface = PassiveVideoView()
    let nativeSurface = LandscapeNativePlayerController()
    private var foregroundRecovery: Task<Void,Never>?
    private var resumeAfterBackground = false
    let nativePlayer = AVPlayer()
    @Published private(set) var nativePlayback = false
    @Published private(set) var pipActive = false
    /// Name of the TV while Google Cast plays this video there; the phone's own engines are stopped.
    @Published private(set) var castDevice: String?
    @Published var castMessage: String?
    var casting: Bool { castDevice != nil }
    private var nativeRejectedAttempt: Int?
    private var thermalObserver: NSObjectProtocol?
    private var backgroundTask: Task<Void,Never>?
    private var pipTransition = false
    private var nativeSubtitleOptions: [AVMediaSelectionOption] = []
    private var nativeAudioOptions: [AVMediaSelectionOption] = []
    private var nativeSubtitleGroup: AVMediaSelectionGroup?
    private var nativeAudioGroup: AVMediaSelectionGroup?
    private var nativeTrackTask: Task<Void,Never>?
    private var playbackRate: Float = 1
    #endif
    #if DEBUG
    #if os(iOS)
    private var thermalSamples:[[String:Any]] = []
    private var previousCPU:Double = 0
    private var previousSample:TimeInterval = 0
    private func sampleThermals() {
        guard ProcessInfo.processInfo.arguments.contains("--thermal-bridgerton-demo") || ProcessInfo.processInfo.arguments.contains("--thermal-fixture-demo") else { return }
        var usage = rusage(); guard getrusage(RUSAGE_SELF,&usage) == 0 else { return }
        let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec)/1_000_000
        let now = ProcessInfo.processInfo.systemUptime
        defer { previousCPU = cpu; previousSample = now }
        guard previousSample > 0 else { return }
        let videoTrack = (player.media?.tracksInformation as? [[String:Any]])?.first { ($0[VLCMediaTracksInformationType] as? String) == VLCMediaTracksInformationTypeVideo }
        let codec = (videoTrack?[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value ?? 0
        let payload:[String:Any] = ["codec":codec,"codecProfile":(videoTrack?[VLCMediaTracksInformationCodecProfile] as? NSNumber)?.intValue ?? -1,"toolboxEvents":decoderProbe.toolboxDiagnostics,"sourceRisks":request?.streams.map { PlaybackEfficiencyPolicy.risk($0) } ?? [],"cpuPercent":100 * (cpu-previousCPU)/max(0.001,now-previousSample),"thermal":ProcessInfo.processInfo.thermalState.rawValue,"native":nativePlayback,"decoder":nativePlayback ? "native" : decoderProbe.selectedDecoder,"width":videoSize.width,"height":videoSize.height,"seconds":seconds,"playing":playing,"muted":nativePlayback ? nativePlayer.isMuted : player.audio?.isMuted ?? false]
        thermalSamples.append(payload); thermalSamples = Array(thermalSamples.suffix(60))
        writeProof(["samples":thermalSamples],file:"thermal-proof.json")
    }
    #endif
    #if os(macOS)
    private var desktopCPU:Double=0
    private var desktopSample:TimeInterval=0
    private var desktopSamples:[[String:Any]]=[]
    private func sampleDesktopCPU() {
        #if BLACKBOX_PLAYER_QA
        var usage=rusage();guard getrusage(RUSAGE_SELF,&usage)==0 else {return}
        let cpu=Double(usage.ru_utime.tv_sec+usage.ru_stime.tv_sec)+Double(usage.ru_utime.tv_usec+usage.ru_stime.tv_usec)/1_000_000
        let now=ProcessInfo.processInfo.systemUptime
        defer {desktopCPU=cpu;desktopSample=now}
        guard desktopSample>0 else {return}
        desktopSamples.append(["cpuPercent":100*(cpu-desktopCPU)/max(0.001,now-desktopSample),"decoder":decoderProbe.selectedDecoder,"seconds":seconds,"width":videoSize.width,"height":videoSize.height,"playing":playing,"muted":player.audio?.isMuted ?? false])
        desktopSamples=Array(desktopSamples.suffix(60));writeProof(["samples":desktopSamples],file:"desktop-cpu-proof.json")
        #endif
    }
    #endif
    private var controlTestRunning = false
    private var resumeTestWritten = false
    #endif
    override init() { super.init(); player.delegate = self
        #if DEBUG
        #if BLACKBOX_PLAYER_QA
        player.libraryInstance.loggers = [decoderProbe]
        #endif
        if ProcessInfo.processInfo.arguments.contains("--thermal-bridgerton-demo") || ProcessInfo.processInfo.arguments.contains("--thermal-fixture-demo") { player.libraryInstance.loggers = [decoderProbe] }
        #endif
    }
    func begin(_ request: PlaybackRequest, resume: Double, scope:String = "local", progress: @escaping (Double,Double)->Void) {
        showSkipButtons = UserDefaults.standard.object(forKey:"blackbox.showSkipButtons."+scope) as? Bool ?? true
        timer?.invalidate(); attempt = 0; ended = false; suspendedInBackground = false; tick = 0; manualSource = false; chosenAttempt = nil
        #if os(iOS)
        nativeRejectedAttempt = nil; backgroundTask?.cancel(); backgroundedAt = nil
        #else
        softwareSwitches = 0
        #endif
        tried.removeAll()
        returnSource=nil
        memory=nil
        if !request.isLive, request.localURL == nil,
           let id=AudioLanguagePolicy.showID(item:request.item,videoID:request.videoID) {
            memory=PlaybackMemory(scope:scope,series:id)
        }
        var efficientRequest = request
        // Live channels and manually selected sources are never reordered. Mac
        // follows the Prefer Efficient Streams setting; iPhone always ranks for heat.
        if Self.prefersEfficientStreams && !request.isLive && request.localURL == nil && request.streams.count > 1 {
            efficientRequest = PlaybackRequest(title:request.title,videoID:request.videoID,streams:PlaybackEfficiencyPolicy.candidates(request.streams,desktop:Self.desktop),item:request.item)
        }
        if !request.isLive && request.localURL == nil && request.streams.count > 1 {
            efficientRequest = PlaybackRequest(title:request.title,videoID:request.videoID,streams:AudioLanguagePolicy.englishFirst(efficientRequest.streams),item:request.item)
        }
        if let memory, efficientRequest.streams.count > 1 {
            let title = request.item?.videos?.first { $0.id == request.videoID }?.title
            efficientRequest = PlaybackRequest(title:request.title,videoID:request.videoID,
                streams:memory.ordered(efficientRequest.streams,videoID:request.videoID,title:title),item:request.item)
        } else if !request.isLive && efficientRequest.streams.count > 1 {
            efficientRequest = PlaybackRequest(title:request.title,videoID:request.videoID,
                streams:EpisodeMatchPolicy.ordered(efficientRequest.streams,videoID:request.videoID),item:request.item)
        }
        self.request = efficientRequest
        PlaybackLog.record("BEGIN \(request.title) id=\(request.videoID) streams=\(request.streams.count) live=\(request.isLive) local=\(request.localURL != nil) efficient=\(Self.prefersEfficientStreams)")
        #if os(iOS)
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = NotificationCenter.default.addObserver(forName:ProcessInfo.thermalStateDidChangeNotification,object:nil,queue:.main) { [weak self] _ in self?.applyThermalPressure() }
        #endif
        cooling = false; resumeSeconds = resume; progressCallback = progress
        #if os(iOS)
        CastManager.shared.setup(); CastManager.shared.client = self
        castDevice = CastManager.shared.deviceName; castMessage = nil
        #endif
        #if targetEnvironment(simulator)
        player.audio?.isMuted = true
        #endif
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where:{$0.hasSuffix("-demo")}) { player.audio?.isMuted = true }
        #endif
        installRemoteControls()
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        #if os(iOS)
        interruption = NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main) { [weak self] note in
            guard let self, let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
            if value == AVAudioSession.InterruptionType.began.rawValue { interruptedPlayback = playing; setPlaying(false, userInitiated:false) }
            else if interruptedPlayback, let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt, AVAudioSession.InterruptionOptions(rawValue:options).contains(.shouldResume) { setPlaying(true, userInitiated:false); lastAdvance = Date() }
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
        open()
        #if os(iOS)
        applyThermalPressure()
        #endif
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }
    private func open() {
        guard let request, !cooling else { return }
        let url = request.localURL ?? request.streams[safe: attempt]?.playableURL
        guard let url else { status = "No playable stream. Try another source."; failed = true; PlaybackLog.record("NO PLAYABLE LINK for attempt \(attempt+1)/\(request.streams.count) \(PlaybackLog.label(request.streams[safe:attempt]))"); return }
        skipTask?.cancel(); skipGeneration = UUID(); requestedSegments = false
        skipSegment = nil; markersReady = false; usedFallback = false; remoteSegments = []; chapterSegments = []; chapterTick = 0
        player.stop()
        #if os(iOS)
        nativeTrackTask?.cancel(); nativeSubtitleOptions = []; nativeAudioOptions = []
        nativeSubtitleGroup = nil; nativeAudioGroup = nil
        nativePlayer.pause(); nativePlayer.replaceCurrentItem(with:nil)
        #endif
        pendingSeek = nil; ended = false; pausedByUser = false; startedPlayback = false; started = Date(); lastAdvance = Date(); previousTime = 0; trackPoll = 0; disabledVideoTrack = nil
        rememberLanguage = false; audioPreferenceApplied = false
        sample = PlaybackSample(); findEnglish = false
        subtitlesChosen = false; subtitleTracks = []; subtitleSelection = "Off"; audioTracks = []; failed = false
        status = attempt == 0 ? "Opening stream…" : "Trying stream \(attempt + 1)…"
        PlaybackLog.record("OPEN attempt \(attempt+1)/\(request.streams.count)\(manualSource ? " (chosen)" : "") \(request.localURL != nil ? "local file" : PlaybackLog.label(request.streams[safe:attempt]))")
        #if os(iOS)
        if casting { status = ""; let start = resumeSeconds; resumeSeconds = 0; sendToCast(at:start); return }
        nativePlayback = nativeRejectedAttempt != attempt && PlaybackEnginePolicy.prefersNative(url:url,filename:request.streams[safe:attempt]?.behaviorHints?.filename)
        if nativePlayback {
            let headers = request.streams[safe:attempt]?.behaviorHints?.proxyHeaders?.request ?? [:]
            let asset = AVURLAsset(url:url,options:headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey":headers])
            let item = AVPlayerItem(asset:asset)
            nativePlayer.appliesMediaSelectionCriteriaAutomatically = false
            nativePlayer.replaceCurrentItem(with:item)
            #if targetEnvironment(simulator)
            nativePlayer.isMuted = true
            #else
            #if DEBUG
            nativePlayer.isMuted = ProcessInfo.processInfo.arguments.contains(where:{$0.hasSuffix("-demo")})
            #endif
            #endif
            nativePlayer.playImmediately(atRate:playbackRate)
            applyThermalPressure()
            return
        }
        #endif
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=1500")
        media.addOption(":avcodec-hw=any")
        media.addOption(":drop-late-frames")
        media.addOption(":skip-frames")
        media.addOption(":sub-track=-1")
        media.addOption(":no-sub-autodetect-file")
        if request.localURL == nil {
            for (key,value) in request.streams[safe:attempt]?.behaviorHints?.proxyHeaders?.request ?? [:] {
                if key.lowercased() == "user-agent" { media.addOption(":http-user-agent=\(value)") }
                if key.lowercased() == "referer" { media.addOption(":http-referrer=\(value)") }
            }
        }
        #if os(macOS)
        // Watch which decoder VLC picks for automatically chosen streams only.
        decoderProbe.reset()
        probing = Self.prefersEfficientStreams && !manualSource && !request.isLive && request.localURL == nil && softwareSwitches < 2 && attempt + 1 < request.streams.count
        if probing { player.libraryInstance.loggers = [decoderProbe] }
        #endif
        player.media = media
        player.play()
        #if os(iOS)
        applyThermalPressure()
        #endif
    }
    static var desktop: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }
    static var prefersEfficientStreams: Bool {
        #if os(macOS)
        UserDefaults.standard.object(forKey:"blackbox.preferEfficientStreams") as? Bool ?? true
        #else
        true
        #endif
    }
    #if os(macOS)
    // Software decoding (avcodec/dav1d) costs several CPU cores on large files.
    // Within the first seconds, move to the next automatically ranked stream,
    // keeping the position; manual choices and the last remaining stream are kept.
    private func checkDecoder() {
        guard probing, let request else { return }
        let decoder = decoderProbe.selectedDecoder
        if decoder == "unknown" && Date().timeIntervalSince(started) < 25 { return }
        probing = false; player.libraryInstance.loggers = []
        PlaybackLog.record("DECODER \(decoder)")
        guard decoder == "avcodec" || decoder == "dav1d", attempt + 1 < request.streams.count else { return }
        PlaybackLog.record("SWITCH: software decoding, trying the next stream")
        softwareSwitches += 1
        if seconds > 0 { resumeSeconds = seconds }
        attempt += 1; open()
    }
    #endif
    // Disabling VLC's video track tears down its video output, stopping decode and
    // rendering while audio continues; re-enabling builds a fresh output on the
    // current drawable. Used while the picture cannot be seen.
    func setVideoOutput(_ enabled:Bool) {
        #if os(iOS)
        guard !nativePlayback else { return }
        #endif
        if enabled {
            guard let track = disabledVideoTrack else { return }
            disabledVideoTrack = nil; player.currentVideoTrackIndex = track
        } else {
            guard disabledVideoTrack == nil, startedPlayback else { return }
            let track = player.currentVideoTrackIndex
            guard track >= 0 else { return }
            disabledVideoTrack = track; player.currentVideoTrackIndex = -1
        }
    }
    private func refresh() {
        #if os(iOS)
        if casting { refreshCast(); return }
        #endif
        guard !failed, !suspendedInBackground, !cooling else { return }
        #if DEBUG && os(iOS)
        if tick % 5 == 0 { sampleThermals() }
        #endif
        #if os(iOS)
        if nativePlayback { refreshNative(); return }
        #endif
        if videoSize != player.videoSize { videoSize = player.videoSize }
        let observedTime = max(0, Double(player.time.intValue) / 1000)
        if let target = pendingSeek, player.isPlaying && abs(observedTime - target) < 2 { pendingSeek = nil }
        if pendingSeek != nil && player.isPlaying && Date().timeIntervalSince(seekRequestedAt) > 5 { pendingSeek = nil }
        let newDuration = max(0, Double(player.media?.length.intValue ?? 0) / 1000)
        if duration != newDuration { duration = newDuration }
        let newTime = ended ? duration : (pendingSeek ?? observedTime)
        if seconds != newTime { seconds = newTime }
        let newPlaying = player.isPlaying && !pausedByUser
        if playing != newPlaying { playing = newPlaying }
        // VLC may hold the final picture as .paused without ever reporting .ended.
        let heldFinalFrame = EpisodePrompts.atEnd(seconds:player.state == .stopped ? max(previousTime,observedTime) : observedTime,duration:duration,
            pausedByUser:pausedByUser, seeking:pendingSeek != nil)
        if !ended && startedPlayback && !playing && (player.state == .ended || heldFinalFrame) {
            ended = true; seconds = duration; progressCallback?(seconds,duration)
        }
        if player.state == .error { fallback("VLC error"); return }
        if !startedPlayback && (player.state == .playing || (player.isPlaying && seconds > 0)) {
            startedPlayback = true
            player.currentVideoSubTitleIndex = -1
            noteChosenSource()
            PlaybackLog.record("STARTED vlc after \(Int(Date().timeIntervalSince(started)))s \(Int(player.videoSize.width))x\(Int(player.videoSize.height))")

            status = ""
            subtitleTracks = tracks(names: player.videoSubTitlesNames, indexes: player.videoSubTitlesIndexes)
            audioTracks = tracks(names: player.audioTrackNames, indexes: player.audioTrackIndexes)
        }
        if startedPlayback { refreshSegments(); learn(observedTime,audio:player.currentAudioTrackIndex >= 0) }
        #if os(macOS)
        if probing { checkDecoder() }
        #endif
        if startedPlayback && resumeSeconds > 0 && duration > 0 { seek(min(resumeSeconds,duration-1)); resumeSeconds = 0 }
        if !startedPlayback && Date().timeIntervalSince(started) > 20 { fallback("no picture after 20 s"); return }
        if seconds != previousTime { lastAdvance = Date(); previousTime = seconds }
        if startedPlayback && !ended && !pausedByUser && player.state != .paused && player.state != .ended && Date().timeIntervalSince(lastAdvance) > 30 { fallback("stalled 30 s"); return }
        if startedPlayback && trackPoll < 3 && tick % 5 == 0 {
            trackPoll += 1
            if subtitleTracks.isEmpty {
                let values = tracks(names:player.videoSubTitlesNames,indexes:player.videoSubTitlesIndexes)
                if !values.isEmpty { subtitleTracks = values }
            }
            if audioTracks.isEmpty {
                let values = tracks(names:player.audioTrackNames,indexes:player.audioTrackIndexes)
                if !values.isEmpty { audioTracks = values }
            }
        }
        if startedPlayback {
            let newStatus = playing && player.state != .ended && Date().timeIntervalSince(lastAdvance) > 2 ? "Buffering…" : ""
            if status != newStatus { status = newStatus }
        }
        tick += 1
        if tick % 2 == 0 { updateNowPlaying() }
        if tick % 10 == 0 { progressCallback?(seconds, duration) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--resume-demo"), !resumeTestWritten, observedTime >= 35 && observedTime < 41 && pendingSeek == nil {
            resumeTestWritten = true
            writeProof(["actualSeconds":observedTime,"expectedResume":35,"elapsedSinceOpen":Date().timeIntervalSince(started)],file:"resume-runtime-proof.json")
        }
        #if os(macOS)
        sampleDesktopCPU()
        #endif
        if startedPlayback && seconds > 2 && tick % 5 == 0 {
            writeProof(["started":true,"seconds":seconds,"duration":duration,"attempt":attempt + 1,"subtitles":player.currentVideoSubTitleIndex,"videoID":request?.videoID ?? "","drawableAttached":player.drawable != nil,"width":player.videoSize.width,"height":player.videoSize.height,"state":player.state.rawValue,"playing":playing,"muted":player.audio?.isMuted ?? false])
            if ProcessInfo.processInfo.arguments.contains("--controls-demo") && !controlTestRunning {
                controlTestRunning = true
                Task { @MainActor in
                    player.pause()
                    try? await Task.sleep(for:.seconds(1))
                    let before = Double(player.time.intValue) / 1000
                    seek(before + 10)
                    player.play()
                    try? await Task.sleep(for:.milliseconds(700))
                    player.pause()
                    try? await Task.sleep(for:.milliseconds(500))
                    let after = Double(player.time.intValue) / 1000
                    seek(after - 10)
                    player.play()
                    try? await Task.sleep(for:.milliseconds(700))
                    player.pause()
                    try? await Task.sleep(for:.milliseconds(500))
                    let back = Double(player.time.intValue) / 1000
                    writeProof(["skipForwardDelta":after-before,"skipBackDelta":after-back,"subtitles":player.currentVideoSubTitleIndex,"seekable":player.isSeekable],file:"controls-proof.json")
                }
            }
        }
        #endif
    }
    #if DEBUG
    private func writeProof(_ payload:[String:Any],file:String = "playback-proof.json") {
        guard let data = try? JSONSerialization.data(withJSONObject:payload,options:.sortedKeys) else { return }
        let url = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent(file)
        try? data.write(to:url,options:.atomic)
    }
    #endif
    private func fallback(_ reason:String) {
        guard let request else { return }
        #if os(iOS)
        if casting { return }
        #endif
        PlaybackLog.record("FAIL attempt \(attempt+1)/\(request.streams.count): \(reason) at \(Int(seconds))s")
        if startedPlayback && seconds > 0 && !request.isLive && pendingSeek == nil { resumeSeconds = seconds }
        tried.insert(attempt)
        if request.localURL == nil, let prior = returnSource, prior != attempt, !tried.contains(prior) {
            returnSource=nil; chosenAttempt=nil; manualSource=false
            attempt=prior; open()
        } else if request.localURL == nil, let fallback = request.streams.indices.first(where:{ !tried.contains($0) }) {
            chosenAttempt=nil; manualSource=false; attempt=fallback; open()
        } else {
            player.stop()
            #if os(iOS)
            nativePlayer.pause()
            #endif
            playing = false; updateNowPlaying(); status = "These streams could not play. Choose another source."; failed = true
            PlaybackLog.record("GAVE UP: no stream left to try")
        }
    }
    private func tracks(names: [Any]?, indexes: [Any]?) -> [Track] {
        zip(names ?? [], indexes ?? []).compactMap { name, index in
            guard let number = index as? NSNumber else { return nil }
            return Track(id: number.int32Value, name: String(describing: name))
        }
    }
    func seek(_ value: Double) {
        let bounded = max(0, min(duration > 0 ? duration : value, value))
        #if os(iOS)
        if casting { ended = false; seconds = bounded; CastManager.shared.seek(bounded); return }
        #endif
        guard isSeekable else { return }
        #if os(iOS)
        if nativePlayback {
            ended = false; seconds = bounded; pendingSeek = bounded; seekRequestedAt = Date(); lastAdvance = Date()
            nativePlayer.seek(to:CMTime(seconds:bounded,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero)
            return
        }
        #endif
        // VLC can report buffering after a paused seek; retain the user’s pause intent.
        if player.state == .paused { pausedByUser = true }
        pendingSeek = bounded; seekRequestedAt = Date(); seconds = bounded
        if duration > 0 { player.position = Float(bounded / duration) }
        else { player.time = VLCTime(int: Int32(min(bounded * 1000, Double(Int32.max)))) }
        ended = false; lastAdvance = Date()
    }
    var isSeekable: Bool {
        #if os(iOS)
        if nativePlayback { return (nativePlayer.currentItem?.seekableTimeRanges.isEmpty == false || duration > 0) }
        #endif
        return player.isSeekable
    }
    func setPlaying(_ value:Bool, userInitiated:Bool = true) {
        #if os(iOS)
        if value && cooling {
            guard userInitiated else { return }
            guard ProcessInfo.processInfo.thermalState == .nominal || ProcessInfo.processInfo.thermalState == .fair else { return }
            cooling = false; status = ""
        }
        #endif
        if value && ended && request?.isLive == false { resumeSeconds = 0; open(); return }
        if userInitiated { pausedByUser = !value }
        lastAdvance = Date()
        #if os(iOS)
        if casting {
            if value { CastManager.shared.play() } else { CastManager.shared.pause() }
            playing = value; updateNowPlaying(); return
        }
        if nativePlayback {
            if value { nativePlayer.playImmediately(atRate:playbackRate) } else { nativePlayer.pause() }
            playing = value; updateNowPlaying(); return
        }
        #endif
        if value { player.play() } else { player.pause() }
        playing = value; updateNowPlaying()
    }
    func restart() {
        guard request?.isLive==false else {return}
        if ended {resumeSeconds=0;open();return}
        seek(0);setPlaying(true)
    }
    func toggle() {
        if !playing && ended { resumeSeconds = 0; open(); return }
        setPlaying(!playing)
    }
    func setSubtitle(_ id:Int32) {
        findEnglish=false
        subtitlesChosen=true
        if let track=subtitleTracks.first(where:{$0.id == id}), id>=0 {
            memory?.prefer(SubtitlePolicy.language(track.name),subtitle:true)
        }
        applySubtitle(id)
    }
    private func applySubtitle(_ id:Int32) {
        #if os(iOS)
        if nativePlayback, let item = nativePlayer.currentItem, let group = nativeSubtitleGroup {
            item.select(id >= 0 && Int(id) < nativeSubtitleOptions.count ? nativeSubtitleOptions[Int(id)] : nil,in:group)
            return
        }
        #endif
        player.currentVideoSubTitleIndex = id
    }
    // remember: a track Milan picks becomes this show's dub/original choice.
    func setAudio(_ id:Int32,remember:Bool = true) {
        if remember, let name = audioTracks.first(where:{$0.id == id})?.name, let language = AudioLanguagePolicy.trackLanguage(name) {
            saveLanguage(language,reason:"audio track")
            rememberLanguage = false; audioPreferenceApplied = true
        }
        #if os(iOS)
        if nativePlayback, let item = nativePlayer.currentItem, let group = nativeAudioGroup, Int(id) >= 0, Int(id) < nativeAudioOptions.count {
            item.select(nativeAudioOptions[Int(id)],in:group); autoSubtitles(audioName:nativeAudioOptions[Int(id)].displayName); return
        }
        #endif
        player.currentAudioTrackIndex = id
        autoSubtitles(audioName:audioTracks.first(where:{$0.id == id})?.name)
    }
    private var showID: String? { request.flatMap { AudioLanguagePolicy.showID(item:$0.item,videoID:$0.videoID) } }
    private func saveLanguage(_ language:String,reason:String) {
        memory?.prefer(language)
    }
    // A source Milan picked (or the only one offered) teaches the show's
    // language: directly when it names one language, otherwise from the
    // audio track that plays once tracks are known.
    private func noteChosenSource() {
        guard let request, request.localURL == nil, !request.isLive,
              (manualSource && chosenAttempt == attempt) || request.streams.count == 1,
              let stream = request.streams[safe:attempt] else { return }
        if let language = AudioLanguagePolicy.sourceLanguage(stream) { saveLanguage(language,reason:"chosen source") }
        else if !AudioLanguagePolicy.languages(stream).isEmpty { rememberLanguage = true }
        audioPreferenceApplied = true
    }
    private var currentAudioName: String? {
        #if os(iOS)
        if nativePlayback {
            guard let item = nativePlayer.currentItem, let group = nativeAudioGroup else { return nil }
            return item.currentMediaSelection.selectedMediaOption(in:group)?.displayName
        }
        #endif
        let current = player.currentAudioTrackIndex
        return audioTracks.first(where:{$0.id == current})?.name
    }
    private func audioTracksChanged() {
        let tracks = audioTracks.filter { $0.id >= 0 }
        guard startedPlayback, !tracks.isEmpty else { return }
        if rememberLanguage {
            rememberLanguage = false
            if let language = currentAudioName.flatMap(AudioLanguagePolicy.trackLanguage) { saveLanguage(language,reason:"chosen source track") }
            return
        }
        guard !audioPreferenceApplied, let language = memory?.language else { return }
        audioPreferenceApplied = true
        guard let index = AudioLanguagePolicy.trackIndex(tracks.map(\.name),language:language) else { return }
        let track = tracks[index]
        guard currentAudioName != track.name else { return }
        PlaybackLog.record("LANGUAGE audio track \(track.name)")
        setAudio(track.id,remember:false)
    }
    // Only an explicit Find English action may turn captions on after a source change.
    private func autoSubtitles(audioName:String? = nil) {
        guard findEnglish, startedPlayback, !subtitlesChosen, subtitleSelection == "Off",
              let track = subtitleTracks.filter({ $0.id >= 0 && SubtitlePolicy.language($0.name) == "English" }).min(by:{ SubtitlePolicy.priority($0.name) < SubtitlePolicy.priority($1.name) }) else { return }
        setSubtitle(track.id); subtitleSelection = "English"
    }
    // The playing file has no English subtitles: move to the next source that names English,
    // at the same position. Not a manual choice, so the show's remembered audio still applies.
    var englishSubtitleSource: Int? {
        guard let request, request.localURL == nil, !request.isLive else { return nil }
        let others = request.streams.indices.filter { $0 != attempt && AudioLanguagePolicy.languages(request.streams[$0]).contains("English") }
        return others.first { AudioLanguagePolicy.languages(request.streams[$0]).contains("Japanese") } ?? others.first
    }
    func findEnglishSubtitles() {
        guard let index = englishSubtitleSource else { return }
        PlaybackLog.record("SUBTITLES none in English; switching to source \(index+1)")
        selectSource(index); manualSource = false; chosenAttempt = nil; findEnglish=true
    }
    func setRate(_ rate:Float) {
        #if os(iOS)
        playbackRate = rate
        if casting { CastManager.shared.setRate(rate); return }
        if nativePlayback { if playing { nativePlayer.rate = rate }; updateNowPlaying(); return }
        #endif
        player.rate = rate
    }
    var sources:[MediaStream] { request?.streams ?? [] }
    // A retry is not a new choice, so it never teaches the show's language.
    func retry() { if request?.localURL != nil { resumeSeconds = seconds; open() } else { let chosen = chosenAttempt; selectSource(attempt); chosenAttempt = chosen } }
    func selectSource(_ index: Int) {
        guard let request, request.streams.indices.contains(index) else { return }
        tried.removeAll()
        returnSource = startedPlayback && !failed && index != attempt ? attempt : nil
        if seconds.isFinite && seconds > 0 { resumeSeconds = seconds }
        attempt = index; ended = false; manualSource = true; chosenAttempt = index; open()
    }
    func externalSubtitle(_ subtitle: ExternalSubtitle) {
        guard let url = URL(string:subtitle.url), url.scheme == "https", url.user == nil, url.password == nil else { return }
        #if os(iOS)
        if nativePlayback {
            // VLC handles external subtitle files that AVPlayer cannot attach.
            // Preserve position and pause intent while changing only the engine.
            let wasPaused = pausedByUser
            resumeSeconds = seconds; nativeRejectedAttempt = attempt; open()
            pausedByUser = wasPaused
        }
        #endif
        subtitlesChosen=true
        memory?.prefer(SubtitlePolicy.language(subtitle.lang),subtitle:true)
        _ = player.addPlaybackSlave(url,type:.subtitle,enforce:true)
        subtitleTracks = []; trackPoll = 0
    }
    private func installRemoteControls() {
        for (command,target) in remoteTargets { command.removeTarget(target) }; remoteTargets = []
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = [10]; center.skipBackwardCommand.preferredIntervals = [10]
        remoteTargets.append((center.playCommand,center.playCommand.addTarget { [weak self] _ in self?.setPlaying(true); return .success }))
        remoteTargets.append((center.pauseCommand,center.pauseCommand.addTarget { [weak self] _ in self?.setPlaying(false); return .success }))
        remoteTargets.append((center.skipForwardCommand,center.skipForwardCommand.addTarget { [weak self] _ in guard let self else { return .commandFailed }; seek(transportTime+10); return .success }))
        remoteTargets.append((center.skipBackwardCommand,center.skipBackwardCommand.addTarget { [weak self] _ in guard let self else { return .commandFailed }; seek(transportTime-10); return .success }))
        remoteTargets.append((center.changePlaybackPositionCommand,center.changePlaybackPositionCommand.addTarget { [weak self] event in guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }; self?.seek(event.positionTime); return .success }))
    }
    private func updateNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle:request?.title ?? "Streamline",MPMediaItemPropertyPlaybackDuration:duration,MPNowPlayingInfoPropertyElapsedPlaybackTime:seconds,MPNowPlayingInfoPropertyPlaybackRate:playing ? currentRate : 0]
    }
    private var transportTime:Double {
        #if os(iOS)
        if nativePlayback {
            let time = nativePlayer.currentTime().seconds
            if time.isFinite { return max(0,time) }
        }
        #endif
        return seconds
    }
    private var currentRate:Float {
        #if os(iOS)
        if nativePlayback { return playbackRate }
        #endif
        return player.rate
    }
    private func refreshSegments() {
        guard let request, !request.isLive, duration > 10 else { if skipSegment != nil { skipSegment = nil }; return }
        chapterTick += 1
        if (chapterTick == 1 || chapterTick == 10) && usesVLC {
            let descriptions = player.chapterDescriptions(ofTitle: player.currentTitleIndex) as? [[String:Any]] ?? []
            chapterSegments = SkipPolicy.valid(descriptions.compactMap { chapter in
                guard let name = chapter[VLCChapterDescriptionName] as? String,
                      let kind = SkipPolicy.chapterKind(name),
                      let start = chapter[VLCChapterDescriptionTimeOffset] as? NSNumber,
                      let length = chapter[VLCChapterDescriptionDuration] as? NSNumber else { return nil }
                return SkipSegment(kind:kind,start:start.doubleValue/1000,end:(start.doubleValue+length.doubleValue)/1000,source:"Chapter")
            },duration:duration)
        }
        if !requestedSegments {
            requestedSegments = true
            let generation = skipGeneration, runtime = duration
            var fixture = false
            #if DEBUG
            #if BLACKBOX_PLAYER_QA
            let skipFixture=true
            #else
            let skipFixture=ProcessInfo.processInfo.arguments.contains("--skip-demo") || ProcessInfo.processInfo.arguments.contains("--skip-auto-demo")
            #endif
            if skipFixture {
                fixture = true; markersReady = true
                remoteSegments = SkipPolicy.valid([
                    SkipSegment(kind:.intro,start:0,end:20,source:"Fixture"),
                    SkipSegment(kind:.recap,start:21,end:40,source:"Fixture"),
                    SkipSegment(kind:.ending,start:55,end:65,source:"Fixture")
                ],duration:runtime)
            }
            #endif
            if !fixture {
            skipTask = Task { @MainActor [weak self] in
                let values = await SkipSegmentService.shared.segments(for:request,duration:runtime)
                guard !Task.isCancelled, let self, self.skipGeneration == generation else { return }
                self.remoteSegments = values; self.markersReady = true
            }
            }
        }
        let chapterKinds = Set(chapterSegments.map(\.kind))
        let segments = SkipPolicy.valid(chapterSegments + remoteSegments.filter { !chapterKinds.contains($0.kind) },duration:duration)
        let active = showSkipButtons && isSeekable && !ended && status.isEmpty && pendingSeek == nil
            ? EpisodePrompts.skip(segments,seconds:seconds,duration:duration,
                episodic:["series","anime"].contains(request.item?.type ?? ""),
                ready:markersReady,usedFallback:usedFallback) : nil
        if skipSegment != active { skipSegment = active }
    }
    func skipCurrentSegment() {
        guard var value = skipSegment, isSeekable, !ended else { return }
        if value.source == "Fallback" {
            usedFallback = true
            value.end = seconds + 85
        }
        performSkip(value)
    }
    private func performSkip(_ value:SkipSegment) {
        // Seeking to the known endpoint preserves any following scene; no next-episode call.
        seek(value.end); skipSegment = nil
        #if DEBUG
        if value.source == "Fixture" { writeProof(["kind":value.kind.rawValue,"target":value.end,"duration":duration,"paused":pausedByUser],file:"skip-\(value.kind.rawValue)-proof.json") }
        #endif
    }
    private var usesVLC:Bool {
        #if os(iOS)
        return !nativePlayback
        #else
        return true
        #endif
    }
    #if os(iOS)
    private func applyThermalPressure() {
        switch ProcessInfo.processInfo.thermalState {
        case .critical:
            guard !cooling else { return }
            setPlaying(false,userInitiated:false); cooling = true
            status = "Playback paused while your iPhone cools down."
        case .serious:
            nativePlayer.currentItem?.preferredMaximumResolution = CGSize(width:1280,height:720)
            nativePlayer.currentItem?.preferredPeakBitRate = 4_000_000
        case .fair:
            nativePlayer.currentItem?.preferredMaximumResolution = CGSize(width:1920,height:1080)
            nativePlayer.currentItem?.preferredPeakBitRate = 8_000_000
        default:
            nativePlayer.currentItem?.preferredMaximumResolution = .zero
            nativePlayer.currentItem?.preferredPeakBitRate = 0
        }
        // Never restart playback automatically after a heat-related pause.
        if cooling && (ProcessInfo.processInfo.thermalState == .nominal || ProcessInfo.processInfo.thermalState == .fair) {
            status = "Your iPhone has cooled down. Tap Resume to continue."
        }
    }
    #endif
    func close(detach: Bool = true) {
        if request != nil { PlaybackLog.record("CLOSE at \(Int(seconds))s of \(Int(duration))s") }
        #if os(iOS)
        if CastManager.shared.client === self {
            CastManager.shared.client = nil
            if casting { CastManager.shared.stop() }
        }
        castDevice = nil; castMessage = nil
        backgroundTask?.cancel(); backgroundTask = nil; foregroundRecovery?.cancel(); foregroundRecovery = nil; nativeTrackTask?.cancel(); nativeTrackTask = nil
        nativeSurface.player = nil; nativeSurface.delegate = nil; resumeAfterBackground = false
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver); self.thermalObserver = nil }
        nativePlayer.pause(); nativePlayer.replaceCurrentItem(with:nil)
        pipActive = false
        #endif
        #if os(macOS)
        if probing { probing = false; player.libraryInstance.loggers = [] }
        #endif
        skipTask?.cancel(); skipGeneration = UUID(); skipSegment = nil
        progressCallback?(seconds, duration)
        progressCallback = nil; request = nil; skipTask = nil
        timer?.invalidate(); timer = nil; player.stop(); if detach { player.drawable = nil }
        for (command,target) in remoteTargets { command.removeTarget(target) }; remoteTargets = []
        if let interruption { NotificationCenter.default.removeObserver(interruption); self.interruption = nil }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
#if os(iOS)
extension PlayerController: CastClient {
    func castSessionStarted(device:String) {
        castDevice = device; castMessage = nil
        guard request != nil else { return }
        // Hand over at the phone's position; the phone's own engines stop until the cast ends.
        let position = startedPlayback ? transportTime : max(resumeSeconds,seconds)
        resumeSeconds = 0; status = ""; failed = false
        sendToCast(at:position)
    }
    func castSessionEnded(position:Double) {
        castDevice = nil; castMessage = nil
        guard request != nil else { return }
        // Back on the phone at the TV's last position.
        resumeSeconds = ended ? 0 : max(position,0)
        failed = false; open()
    }
    /// Loads the current source on the TV, or explains why it can't be cast.
    func sendToCast(at position:Double) {
        guard let request else { return }
        player.stop(); nativePlayer.pause(); nativePlayer.replaceCurrentItem(with:nil)
        nativePlayback = false; startedPlayback = false; pendingSeek = nil; ended = false
        seconds = position; playing = false; pausedByUser = false; lastAdvance = Date()
        let subtitle = request.item.map { request.title.replacingOccurrences(of:"\($0.name) · ",with:"") }
        let title = request.item?.name ?? request.title
        switch CastPolicy.source(localURL:request.localURL,stream:request.localURL == nil ? request.streams[safe:attempt] : nil) {
        case .unsupported(let message):
            castMessage = message
            PlaybackLog.record("CAST refused: source needs BlackBox headers or is not a direct link")
        case .remote(let url,let type):
            CastManager.shared.load(url,contentType:type,title:title,subtitle:subtitle,start:position,live:request.isLive)
        case .localFile(let file,let type):
            LocalMediaServer.shared.publish(file,contentType:type) { [weak self] url in
                guard let self, self.casting else { return }
                guard let url else { self.castMessage = "Connect your iPhone to the same Wi-Fi as the TV to play downloads there."; return }
                CastKeepAlive.shared.start()
                CastManager.shared.load(url,contentType:type,title:title,subtitle:subtitle,start:position,live:false)
            }
        }
    }
    #if DEBUG
    /// Screenshot/test route: shows the casting state and serves the demo file as the TV would request it.
    func debugCastPreview(_ device:String) {
        castDevice = device; player.stop(); playing = false; status = ""
        if let file = request?.localURL {
            LocalMediaServer.shared.publish(file,contentType:CastPolicy.contentType(path:file.lastPathComponent)) { [weak self] url in
                self?.writeProof(["url":url?.absoluteString ?? ""],file:"cast-server-proof.json")
            }
        }
    }
    #endif
    private func refreshCast() {
        guard let state = CastManager.shared.status else { return }
        if state.failed && castMessage == nil { castMessage = (CastManager.shared.loadError ?? "The TV couldn’t play this video.") + " Pick another stream, or play it on iPhone." }
        if !state.failed && state.playing { castMessage = nil; startedPlayback = true }
        if duration != state.duration && state.duration > 0 { duration = state.duration }
        if !ended && abs(seconds - state.position) > 0.5 { seconds = state.position }
        let newPlaying = state.playing || (state.buffering && !pausedByUser)
        if playing != newPlaying { playing = newPlaying }
        if state.finished && startedPlayback && !ended { ended = true; seconds = duration; playing = false; progressCallback?(seconds,duration) }
        tick += 1
        if tick % 2 == 0 { updateNowPlaying() }
        if tick % 10 == 0 { progressCallback?(seconds,duration) }
    }
}
extension PlayerController: AVPlayerViewControllerDelegate {
    func playerViewControllerWillStartPictureInPicture(_ playerViewController:AVPlayerViewController) { pipTransition = true }
    func playerViewController(_ playerViewController:AVPlayerViewController,failedToStartPictureInPictureWithError error:Error) {
        pipTransition = false; pipActive = false
        if UIApplication.shared.applicationState == .background { pauseHiddenPlayback() }
    }
    func playerViewControllerDidStartPictureInPicture(_ playerViewController:AVPlayerViewController) {
        pipTransition = false; pipActive = true; suspendedInBackground = false
        #if DEBUG
        writeProof(["active":true,"native":nativePlayback],file:"pip-runtime-proof.json")
        #endif
    }
    func playerViewControllerDidStopPictureInPicture(_ playerViewController:AVPlayerViewController) {
        pipTransition = false; pipActive = false
        if UIApplication.shared.applicationState == .background { pauseHiddenPlayback() }
    }
    func playerViewController(_ playerViewController:AVPlayerViewController,restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:@escaping (Bool)->Void) { completionHandler(true) }
    func appPhaseChanged(_ phase:ScenePhase) {
        backgroundTask?.cancel()
        foregroundRecovery?.cancel()
        // The TV plays on its own; nothing on the phone needs pausing or recovering.
        if casting { return }
        if phase == .inactive {
            resumeAfterBackground = !pausedByUser && !ended && (playing || startedPlayback)
        }
        if phase == .active {
            let shouldResume = (suspendedInBackground || resumeAfterBackground) && !pausedByUser && !ended
            // Only playback that was actually paused while away can have gone stale;
            // continuous PiP playback is left alone.
            let awayLong = suspendedInBackground && (backgroundedAt.map { Date().timeIntervalSince($0) > 60 } ?? false)
            resumeAfterBackground = false; pipTransition = false; backgroundedAt = nil
            suspendedInBackground = false; lastAdvance = Date(); started = Date()
            if !nativePlayback {
                // Reattach before rebuilding the video output, so the new output
                // renders into the visible surface rather than a stale one.
                if (player.drawable as? UIView) !== vlcSurface { player.drawable = vlcSurface }
                setVideoOutput(true)
            }
            if shouldResume {
                try? AVAudioSession.sharedInstance().setActive(true)
                let position = seconds
                // A network stream paused for over a minute usually has a dead
                // connection: reopen the same stream at the same position.
                PlaybackLog.record("RETURN after background; resuming\(awayLong ? " by reopening (away over 60 s)" : "")")
                if awayLong && request?.localURL == nil && startedPlayback {
                    resumeSeconds = position; open()
                } else {
                    setPlaying(true,userInitiated:false)
                }
                foregroundRecovery = Task { @MainActor [weak self] in
                    try? await Task.sleep(for:.seconds(3))
                    guard !Task.isCancelled, let self, !pausedByUser, !ended, startedPlayback, UIApplication.shared.applicationState == .active else { return }
                    refresh()
                    let frozen = seconds <= position + 0.2 && duration > position + 3
                    // Time advancing with no video output is the black-screen case.
                    let blank = !nativePlayback && !player.hasVideoOut
                    if frozen || blank { PlaybackLog.record("RECOVER: \(blank ? "no picture" : "frozen") after return, reopening"); resumeSeconds = max(position,seconds); open() }
                }
            }
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in self?.refresh() }
        } else if phase == .background {
            progressCallback?(seconds,duration)
            backgroundedAt = Date(); PlaybackLog.record("BACKGROUND at \(Int(seconds))s engine=\(nativePlayback ? "native" : "vlc")")
            if !nativePlayback {
                // VLC sources have no PiP path, and iOS withdraws GPU access in the
                // background. Tear down the video output immediately, then pause.
                setVideoOutput(false)
                timer?.invalidate(); timer = nil
                pauseHiddenPlayback()
                return
            }
            // Give the OS its auto-PiP transition. If it cannot start, stop
            // decoding an invisible video and resume only when foregrounded.
            backgroundTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for:.seconds(1.5))
                guard !Task.isCancelled, let self, UIApplication.shared.applicationState != .active else { return }
                if pipTransition && !pipActive {
                    try? await Task.sleep(for:.seconds(2))
                    guard !Task.isCancelled, UIApplication.shared.applicationState != .active else {return}
                }
                timer?.invalidate(); timer = nil
                if !pipActive { pipTransition = false; pauseHiddenPlayback() }
                else { timer = Timer.scheduledTimer(withTimeInterval:5,repeats:true) { [weak self] _ in self?.refresh() } }
            }
        }
    }
    private func pauseHiddenPlayback() {
        guard !suspendedInBackground else { return }
        suspendedInBackground = true
        if nativePlayback {
            let time = nativePlayer.currentTime().seconds
            if time.isFinite { seconds = max(0,time) }
        }
        progressCallback?(seconds,duration)
        if nativePlayback { nativePlayer.pause() } else { player.pause() }
        // Do not mark this as the user's pause; foregrounding resumes naturally.
        if playing { playing = false }; updateNowPlaying()
        #if DEBUG
        writeProof(["suspended":true,"userPaused":pausedByUser,"seconds":seconds,"native":nativePlayback,"nativeRate":nativePlayer.rate],file:"background-playback-proof.json")
        #endif
    }
    private func refreshNative() {
        guard let item = nativePlayer.currentItem else { return }
        if item.status == .failed {
            // Retain support for codecs AVPlayer cannot decode, without
            // changing the selected stream or losing the watched position.
            resumeSeconds = max(resumeSeconds,seconds); nativeRejectedAttempt = attempt
            PlaybackLog.record("Apple player rejected the file, retrying with VLC")
            open(); return
        }
        let observed = nativePlayer.currentTime().seconds
        let now = observed.isFinite ? max(0,observed) : 0
        let length = item.duration.seconds
        let newDuration = length.isFinite ? max(0,length) : 0
        if duration != newDuration { duration = newDuration }
        if videoSize != item.presentationSize { videoSize = item.presentationSize }
        if let target = pendingSeek, abs(now-target) < 2 || Date().timeIntervalSince(seekRequestedAt)>5 { pendingSeek = nil }
        let newTime = ended ? duration : (pendingSeek ?? now)
        if seconds != newTime { seconds = newTime }
        let newPlaying = nativePlayer.timeControlStatus == .playing && !pausedByUser
        if playing != newPlaying { playing = newPlaying }
        if !startedPlayback && item.status == .readyToPlay {
            startedPlayback = true
            noteChosenSource()
            PlaybackLog.record("STARTED native after \(Int(Date().timeIntervalSince(started)))s")
            nativeTrackTask = Task { @MainActor [weak self] in
                async let subtitles = try? item.asset.loadMediaSelectionGroup(for:.legible)
                async let audio = try? item.asset.loadMediaSelectionGroup(for:.audible)
                let (subtitleGroup,audioGroup) = await (subtitles,audio)
                guard !Task.isCancelled, let self, nativePlayback, nativePlayer.currentItem === item else { return }
                nativeSubtitleGroup = subtitleGroup; nativeAudioGroup = audioGroup
                if let group = subtitleGroup {
                    nativeSubtitleOptions = group.options
                    item.select(nil,in:group)
                    subtitleTracks = group.options.enumerated().map { Track(id:Int32($0.offset),name:$0.element.displayName) }
                }
                if let group = audioGroup {
                    nativeAudioOptions = group.options
                    audioTracks = group.options.enumerated().map { Track(id:Int32($0.offset),name:$0.element.displayName) }
                }
            }
            status = ""
        }
        if startedPlayback && resumeSeconds > 0 && duration > 0 { seek(min(resumeSeconds,duration-1)); resumeSeconds = 0 }
        learn(now,audio:currentAudioName != nil || item.tracks.contains { $0.isEnabled && $0.assetTrack?.mediaType == .audio })
        if now != previousTime { lastAdvance = Date(); previousTime = now }
        if !ended && startedPlayback && !pausedByUser && duration > 0 && now >= duration-0.15 && nativePlayer.timeControlStatus == .paused {
            ended = true; seconds = duration; progressCallback?(seconds,duration)
        }
        if !startedPlayback && Date().timeIntervalSince(started)>20 { fallback("no picture after 20 s (native)"); return }
        if startedPlayback && !ended && !pausedByUser && Date().timeIntervalSince(lastAdvance)>30 { fallback("stalled 30 s (native)"); return }
        if startedPlayback {
            let newStatus = nativePlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate && !pausedByUser && Date().timeIntervalSince(lastAdvance)>2 ? "Buffering…" : ""
            if status != newStatus { status = newStatus }
            refreshSegments()
        }
        tick += 1
        if tick % 2 == 0 { updateNowPlaying() }
        if tick % 10 == 0 || UIApplication.shared.applicationState == .background { progressCallback?(seconds,duration) }
        #if DEBUG
        if startedPlayback && seconds > 2 && tick % 5 == 0 {
            writeProof(["started":true,"seconds":seconds,"duration":duration,"native":true,"muted":nativePlayer.isMuted,"playing":playing,"width":videoSize.width,"height":videoSize.height,"pipSupported":AVPictureInPictureController.isPictureInPictureSupported()])
        }
        #endif
    }
}
#endif

#if os(iOS)
// VLC's internal rendering subviews must never capture touches from the controls.
final class PassiveVideoView: UIView {
    override func hitTest(_ point:CGPoint,with event:UIEvent?) -> UIView? { nil }
}
struct VideoSurface: UIViewRepresentable {
    let controller: PlayerController
    func makeCoordinator() -> PlayerController { controller }
    static func dismantleUIView(_ view:PassiveVideoView,coordinator:PlayerController) {
        // The controller owns this drawable across background/PiP transitions.
        // Explicit close detaches it after playback ends.
    }
    func makeUIView(context: Context) -> PassiveVideoView {
        let view = controller.vlcSurface; view.backgroundColor = .black; view.isUserInteractionEnabled = false; view.clipsToBounds = true
        controller.player.scaleFactor = 0; controller.player.drawable = view; return view
    }
    func updateUIView(_ view: PassiveVideoView, context: Context) {
        if (controller.player.drawable as? UIView) !== view { controller.player.drawable = view }
    }
}
final class LandscapeNativePlayerController: AVPlayerViewController {
    override var supportedInterfaceOrientations:UIInterfaceOrientationMask { BackgroundDelegate.orientationMask }
}
struct NativeVideoSurface: UIViewControllerRepresentable {
    let controller:PlayerController
    func makeUIViewController(context:Context) -> AVPlayerViewController {
        let view = controller.nativeSurface
        view.player = controller.nativePlayer
        view.showsPlaybackControls = false
        view.allowsPictureInPicturePlayback = true
        view.canStartPictureInPictureAutomaticallyFromInline = true
        view.videoGravity = .resizeAspect
        view.delegate = controller
        view.view.isUserInteractionEnabled = false
        return view
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiViewController:AVPlayerViewController,context:Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height else { return nil }
        return CGSize(width:width,height:height)
    }
    func updateUIViewController(_ view:AVPlayerViewController,context:Context) {
        if view.player !== controller.nativePlayer { view.player = controller.nativePlayer }
    }
    static func dismantleUIViewController(_ view:AVPlayerViewController,coordinator:()) { /* Playback ownership stays with PlayerController during PiP. */ }
}
/// Let the presenting scene finish changing size before revealing the controls.
/// A denied rotation must never strand the user behind the transition.
struct PlayerEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var ready = false
    func body(content: Content) -> some View {
        content.overlay {
            if !ready {
                GeometryReader { proxy in
                    Color.black.ignoresSafeArea()
                        .task(id: proxy.size) {
                            let size = proxy.size
                            if UIDevice.current.userInterfaceIdiom == .phone,
                               !PlayerOrientationPolicy.isLarge(size), size.width < size.height {
                                try? await Task.sleep(for:.milliseconds(800))
                            }
                            guard !Task.isCancelled else {return}
                            withAnimation(reduced ? nil : .easeOut(duration:0.15)) {ready=true}
                        }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
@MainActor enum PlayerOrientation {
    private static var playerIsLarge:Bool?
    private static var activeScene:UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).first(where:{$0.activationState == .foregroundActive})
    }
    static var isLargeScreen:Bool { PlayerOrientationPolicy.isLarge(activeScene?.coordinateSpace.bounds.size ?? .zero) }
    static func enterPlayer() {
        let large = isLargeScreen
        playerIsLarge = large
        let forceLandscape = !large && UIDevice.current.userInterfaceIdiom == .phone
        apply(forceLandscape ? .landscape : .allButUpsideDown,requestGeometry:forceLandscape)
    }
    static func sizeChanged() {
        // Scene bounds exclude safe-area changes and keep rotation from looking like a fold.
        guard let previous = playerIsLarge, activeScene != nil, previous != isLargeScreen else { return }
        enterPlayer()
    }
    static func exitPlayer() {
        playerIsLarge = nil
        apply(nil,requestGeometry:!isLargeScreen && UIDevice.current.userInterfaceIdiom == .phone)
    }
    private static func apply(_ playerMask:UIInterfaceOrientationMask?,requestGeometry:Bool) {
        BackgroundDelegate.playerMask = playerMask
        let mask = BackgroundDelegate.orientationMask
        guard let scene = activeScene else { return }
        let root = scene.keyWindow?.rootViewController
        root?.setNeedsUpdateOfSupportedInterfaceOrientations()
        var top = root
        while let next = top?.presentedViewController { top = next }
        top?.setNeedsUpdateOfSupportedInterfaceOrientations()
        if requestGeometry { scene.requestGeometryUpdate(.iOS(interfaceOrientations:mask)) { _ in } }
    }
}
/// Shown over the video while it plays on a TV, with Apple's AirPlay-style wording.
private struct CastingBanner: View {
    let device: String
    let message: String?
    let landscape: Bool
    var body: some View {
        ZStack {
            VStack(spacing:landscape ? 6 : 12) {
                Image(systemName:"tv").font(.system(size:landscape ? 30 : 54,weight:.light)).foregroundStyle(.white.opacity(0.85))
                Text("Playing on \(device)").font(landscape ? .headline : .title3.weight(.semibold)).multilineTextAlignment(.center)
                Text(message ?? "Use the controls below or your TV remote.").font(.subheadline)
                    .foregroundStyle(.white.opacity(message == nil ? 0.6 : 0.8)).multilineTextAlignment(.center).frame(maxWidth:message == nil ? .infinity : 420).lineLimit(3)
            }
            .padding(.horizontal,24)
            // Above the centered transport row, clear of the top bar.
            .offset(y:landscape ? -100 : -170)
            Button("Play on iPhone") { CastManager.shared.stop() }
                .font(.subheadline.weight(.semibold)).padding(.horizontal,18).frame(minHeight:44)
                .background(.white.opacity(0.16),in:Capsule()).buttonStyle(.plain)
                .offset(y:landscape ? 82 : 110)
        }
        .accessibilityElement(children:.contain)
    }
}
struct PlayerScreen: View {
    let request: PlaybackRequest
    @EnvironmentObject var library: MediaLibrary
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = PlayerController()
    @State private var controls = true
    @State private var scrubbing = false
    @State private var scrubSeconds = 0.0
    @State private var pendingScrubValue = false
    @StateObject private var scrubPreview = ScrubPreviewLoader()
    @State private var holdSeek:Task<Void,Never>?
    @State private var hideTask: Task<Void,Never>?
    @State private var activeRequest: PlaybackRequest?
    @State private var nextTask: Task<Void,Never>?
    @State private var nextLoading = false
    @State private var nextError: String?
    @State private var nextCountdown: Int?
    @State private var dismissedNext = false
    @State private var sourceRefreshTask: Task<Void,Never>?
    @State private var sourceRefreshCount = 0
    @State private var retryLive = true
    @State private var externalSubtitles: [ExternalSubtitle] = []
    @State private var fillScreen = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var touchLocked = false
    private var showControls:Bool { !touchLocked && (controls || !controller.playing || controller.failed || controller.casting) }

    var current: PlaybackRequest { activeRequest ?? request }
    var nextEpisode: Episode? { current.item.flatMap { ["series","anime"].contains($0.type) ? EpisodePolicy.next(in:$0,after:current.videoID) : nil } }
    var body: some View {
        GeometryReader { safeGeometry in
          GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            let surfaceSize = videoSurfaceSize(in:geometry.size)
            ZStack {
                Color.black
                Group {
                    if controller.nativePlayback { NativeVideoSurface(controller:controller) }
                    else { VideoSurface(controller:controller) }
                }
                    .frame(width:surfaceSize.width,height:surfaceSize.height)
                    .frame(width:geometry.size.width,height:geometry.size.height).clipped()
                    .allowsHitTesting(false).accessibilityHidden(true)
                if let device = controller.castDevice {
                    CastingBanner(device:device,message:controller.castMessage,landscape:landscape)
                        .frame(width:geometry.size.width,height:geometry.size.height).zIndex(4)
                }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { if !touchLocked { revealControls() } }
                    .accessibilityHidden(touchLocked)
                    .accessibilityLabel("Show playback controls").accessibilityAddTraits(.isButton)
                    .zIndex(1)
                if showControls {
                    LinearGradient(colors:[.black.opacity(0.65),.clear,.clear,.black.opacity(0.75)],startPoint:.top,endPoint:.bottom)
                        .allowsHitTesting(false).zIndex(2)
                    controlsOverlay()
                        .padding(.leading,max(safeGeometry.safeAreaInsets.leading,landscape ? 30 : 20))
                        .padding(.trailing,max(safeGeometry.safeAreaInsets.trailing,landscape ? 30 : 20))
                        .padding(.top,safeGeometry.safeAreaInsets.top + 12)
                        .padding(.bottom,safeGeometry.safeAreaInsets.bottom + 12)
                        .zIndex(3)
                    if controller.status.isEmpty {
                        transportControls(landscape:landscape)
                            // Center on the full video canvas, independently of edge chrome
                            // and asymmetric landscape safe areas around the Dynamic Island.
                            .position(x:geometry.size.width / 2,y:geometry.size.height / 2)
                            .zIndex(3)
                    }
                }
                if !touchLocked && !controller.failed && !current.isLive {
                    VStack(alignment:.trailing,spacing:10) {
                        if !controller.ended, let segment = controller.skipSegment {
                            Button { controller.skipCurrentSegment(); scheduleHide() } label: {
                                Text(segment.prompt).font(.subheadline.weight(.semibold)).padding(.horizontal,20).frame(height:44)
                                    .background(.ultraThinMaterial,in:Capsule())
                            }.buttonStyle(.plain)
                        }
                        if !dismissedNext, let episode = nextEpisode,
                           EpisodePrompts.showNext(seconds:controller.seconds,duration:controller.duration,
                               ending:controller.skipSegment?.kind == .ending,ended:controller.ended) {
                            episodeActions(episode:episode,countdown:nextCountdown,loading:nextLoading,play:{
                                nextTask?.cancel(); nextTask = Task { await playNext() }
                            },cancel:{
                                nextTask?.cancel(); nextCountdown = nil; dismissedNext = true
                            })
                        }
                    }
                    .padding(.trailing,max(safeGeometry.safeAreaInsets.trailing,landscape ? 30 : 20))
                    .padding(.bottom,safeGeometry.safeAreaInsets.bottom + (showControls ? 112 : 28))
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing).zIndex(4)
                }
                if touchLocked {
                    VStack { HStack {
                        controlButton("lock.open",label:"Unlock playback controls") { touchLocked = false; controls = true; scheduleHide() }
                        Spacer()
                    }; Spacer() }
                    .padding(.leading,max(safeGeometry.safeAreaInsets.leading,landscape ? 30 : 20))
                    .padding(.top,safeGeometry.safeAreaInsets.top + 12)
                    .zIndex(6)
                }
                if !controller.status.isEmpty {
                    if !controller.failed && !controller.cooling {
                        ProgressView().tint(.white).accessibilityLabel("Buffering video").allowsHitTesting(false).zIndex(4)
                    } else {
                    VStack(spacing:12) {
                        Text(controller.status).font(.callout).multilineTextAlignment(.center)
                        if controller.cooling { Button("Resume") { controller.setPlaying(true) }.buttonStyle(.borderedProminent).disabled(ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical) }
                        if controller.failed {
                            Button("Try again") { sourceRefreshTask?.cancel(); sourceRefreshTask = Task { if current.item != nil { await refreshSources() } else { controller.retry() } } }.buttonStyle(.borderedProminent)
                            if current.isLive && retryLive { Button("Stop automatic retries") { retryLive = false; sourceRefreshTask?.cancel() } }
                        }
                    }.padding(20).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:18)).frame(maxWidth:330).allowsHitTesting(!touchLocked).accessibilityHidden(touchLocked).zIndex(4)
                    }
                }
            }
            .frame(width:geometry.size.width,height:geometry.size.height)
            .onChange(of:geometry.size) { _, _ in PlayerOrientation.sizeChanged() }
          }.ignoresSafeArea()
        }
        .modifier(PlayerEntrance())
        .statusBarHidden(true).persistentSystemOverlays(.hidden)
        .foregroundStyle(.white).tint(.white)
        .onAppear {
            PlayerOrientation.enterPlayer()
        }
        .onChange(of:scenePhase) { _, phase in
            if phase != .active && nextCountdown != nil { nextTask?.cancel(); nextCountdown = nil }
            controller.appPhaseChanged(phase)
            if phase == .active { PlayerOrientation.enterPlayer() }
        }
        .task {
            start(current); scheduleHide()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--cast-preview-demo") {
                try? await Task.sleep(for:.seconds(2)); controller.debugCastPreview("Living Room TV")
            }
            #endif
            await loadSubtitles()
        }
        .onChange(of: controller.playing) { _, playing in if playing { scheduleHide() } else { controls = true } }
        .onChange(of:touchLocked) { _, locked in
            if locked && nextCountdown != nil { nextTask?.cancel(); nextCountdown = nil }
        }
        .onChange(of:controller.ended) { _, ended in
            if ended && current.isLive && retryLive { sourceRefreshTask?.cancel(); sourceRefreshTask = Task { await refreshSources() } }
            if !ended {
                if nextCountdown != nil { nextTask?.cancel(); nextCountdown = nil }
                dismissedNext = false
            } else if scenePhase == .active && !current.isLive && !touchLocked && !dismissedNext && !nextLoading && library.autoplayNext && nextEpisode != nil {
                controls = true
                nextTask = Task {
                    for value in (1...EpisodePrompts.countdown).reversed() { nextCountdown = value; try? await Task.sleep(for:.seconds(1)); guard !Task.isCancelled else { return } }
                    nextCountdown = nil; if controller.ended && !touchLocked && !dismissedNext { await playNext() }
                }
            }
        }
        .onChange(of:controller.failed) { _, failed in
            if failed && current.localURL == nil && current.item != nil && (current.isLive && retryLive || sourceRefreshCount == 0) {
                sourceRefreshTask?.cancel()
                sourceRefreshTask = Task {
                    let delay = current.isLive ? min(60,pow(2,Double(min(sourceRefreshCount,4)))*5) : 1
                    try? await Task.sleep(for:.seconds(delay)); guard !Task.isCancelled else { return }; await refreshSources()
                }
            }
        }
        .onDisappear { holdSeek?.cancel();holdSeek=nil;scrubPreview.cancel();hideTask?.cancel(); nextTask?.cancel(); sourceRefreshTask?.cancel(); if scenePhase == .active && !controller.pipActive { controller.close() }; PlayerOrientation.exitPlayer(); Task { await library.flushSync() } }
    }
    private func controlsOverlay() -> some View {
        VStack(spacing:0) {
            HStack(spacing:14) {
                controlButton("xmark",label:"Close player") {
                    // Rotate as the player closes, not after the dismissal animation.
                    controller.close(); PlayerOrientation.exitPlayer(); dismiss()
                }
                VStack(alignment:.leading,spacing:3) {
                    Text(current.item?.name ?? current.title).font(.headline).lineLimit(1)
                    if current.item != nil { Text(current.title.replacingOccurrences(of:"\(current.item!.name) · ",with:"" )).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
                }.allowsHitTesting(false)
                Spacer(minLength:8)
                CastButton()
                controlButton("lock",label:"Lock playback controls") { touchLocked = true; controls = false; hideTask?.cancel() }
                controlButton(fillScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",label:fillScreen ? "Fit video" : "Fill screen") { fillScreen.toggle(); scheduleHide() }
                Menu {
                    Menu("Subtitles") {
                        Button { controller.setSubtitle(-1); controller.subtitleSelection = "Off" } label: { Label("Off",systemImage:controller.subtitleSelection == "Off" ? "checkmark" : "captions.bubble") }
                        if let suggested = controller.subtitleSuggestion, suggested != "English", subtitleLanguages.contains(suggested) { subtitleButton(suggested) }
                        if subtitleLanguages.contains("English") { subtitleButton("English") }
                        else if controller.englishSubtitleSource != nil { Button { controller.findEnglishSubtitles() } label: { Label("Find English subtitles",systemImage:"magnifyingglass") } }
                        if !subtitleLanguages.filter({$0 != "English" && $0 != controller.subtitleSuggestion}).isEmpty {
                            Menu("Other languages") { ForEach(subtitleLanguages.filter {$0 != "English" && $0 != controller.subtitleSuggestion},id:\.self) { language in subtitleButton(language) } }
                        }
                        if controller.subtitleTracks.filter({$0.id >= 0}).count + externalSubtitles.count > 1 {
                            Menu("Alternate versions") {
                                ForEach(controller.subtitleTracks.filter {$0.id >= 0}) { track in Button(track.name) { controller.setSubtitle(track.id); controller.subtitleSelection = SubtitlePolicy.language(track.name) } }
                                ForEach(externalSubtitles) { subtitle in Button("\(SubtitlePolicy.language(subtitle.lang)) · \(subtitle.id)") { controller.externalSubtitle(subtitle); controller.subtitleSelection = SubtitlePolicy.language(subtitle.lang) } }
                            }
                        }
                    }
                    Menu("Audio") { ForEach(controller.audioTracks) { track in Button(track.name) { controller.setAudio(track.id) } } }
                    if !current.isLive {
                        Button("Start Over",systemImage:"arrow.counterclockwise") {controller.restart()}
                        if let item=current.item, ["series","anime"].contains(item.type) {
                            Menu("Episodes") {
                                ForEach(EpisodePolicy.available(in:item)) { episode in
                                    Button(episode.label) {
                                        nextTask?.cancel();nextTask=Task {await playEpisode(episode)}
                                    }.disabled(nextLoading || episode.id==current.videoID)
                                }
                            }
                        }
                    }
                    Menu("Playback speed") { ForEach([0.75,1,1.25,1.5,2],id:\.self) { speed in Button("\(speed.formatted())×") { controller.setRate(Float(speed)) } } }
                    if current.localURL == nil { Menu("Stream") { ForEach(Array(controller.sources.enumerated()),id:\.offset) { index,stream in Button { controller.selectSource(index) } label: {
                        let title = "\(index+1). \(stream.name ?? "Stream")"
                        if PlaybackEfficiencyPolicy.isNative(stream) { Label(title,systemImage:"pip") } else { Text(title) }
                    } } } }
                } label: { Image(systemName:"ellipsis").font(.title3.weight(.semibold)).frame(width:44,height:44).background(.ultraThinMaterial,in:Circle()) }
                .accessibilityLabel("Playback options")
            }
            Spacer(minLength:8)
            if let nextError { Text(nextError).font(.caption).padding(.bottom,8) }
            HStack {
                if current.isLive { Label("LIVE",systemImage:"dot.radiowaves.left.and.right").font(.caption.bold()) }
                Spacer()
                if let episode = nextEpisode {
                    Button { nextTask?.cancel(); nextTask = Task { await playNext() } } label: { Group { if nextLoading { ProgressView() } else { Image(systemName:"forward.end.fill").font(.title3.weight(.semibold)) } }.frame(width:44,height:44).background(.ultraThinMaterial,in:Circle()) }.disabled(nextLoading).accessibilityLabel("Play \(episode.label)")
                }
            }.padding(.bottom,4)
            if controller.duration > 0 {
                Slider(value:Binding(get:{scrubbing ? scrubSeconds : min(controller.seconds,controller.duration)},set:{scrubSeconds=$0;if !scrubbing {pendingScrubValue=true}}),in:0...max(1,controller.duration),onEditingChanged:{editing in if editing && !pendingScrubValue {scrubSeconds=controller.seconds};pendingScrubValue=false;scrubbing=editing;if editing {hideTask?.cancel()} else {scrubPreview.cancel();controller.seek(scrubSeconds);scheduleHide()} }).accessibilityLabel("Playback position")
                .overlay(alignment:.bottom) {if scrubbing {ScrubPreviewBubble(image:scrubPreview.image,seconds:scrubSeconds).offset(y:-42).allowsHitTesting(false)}}
                .onChange(of:scrubSeconds) {_,value in if scrubbing {scrubPreview.asset(controller.nativePlayback ? controller.nativePlayer.currentItem?.asset : nil,seconds:value)}}
                .onChange(of:scrubbing) {_,value in if value {scrubPreview.asset(controller.nativePlayback ? controller.nativePlayer.currentItem?.asset : nil,seconds:scrubSeconds)}}
                HStack { Text(clock(controller.seconds)); Spacer(); Text("−" + clock(max(0,controller.duration-controller.seconds))) }.font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.75))
            }
        }
    }
    private func transportControls(landscape:Bool) -> some View {
        HStack(spacing:landscape ? 52 : 34) {
            seekButton(-10)
            controlButton(controller.playing ? "pause.fill" : "play.fill",label:controller.playing ? "Pause" : "Play",size:76,iconSize:34,framed:false) { controller.toggle(); controls = true; scheduleHide() }
            seekButton(10)
        }.fixedSize()
    }
    private var subtitleLanguages:[String] {
        Array(Set(controller.subtitleTracks.filter {$0.id >= 0}.map { SubtitlePolicy.language($0.name) } + externalSubtitles.map { SubtitlePolicy.language($0.lang) })).sorted()
    }
    private func subtitleButton(_ language:String) -> some View {
        Button {
            let tracks = controller.subtitleTracks.filter { $0.id >= 0 && SubtitlePolicy.language($0.name) == language }.sorted { SubtitlePolicy.priority($0.name) < SubtitlePolicy.priority($1.name) }
            if let track = tracks.first { controller.setSubtitle(track.id) }
            else if let subtitle = externalSubtitles.first(where:{SubtitlePolicy.language($0.lang) == language}) { controller.externalSubtitle(subtitle) }
            controller.subtitleSelection = language
        } label: { Label(language,systemImage:controller.subtitleSelection == language ? "checkmark" : "captions.bubble") }
    }
    private func seekButton(_ step:Double) -> some View {
        let label = step < 0 ? "Back 10 seconds" : "Forward 10 seconds"
        let seek = { controller.seek(max(0,min(controller.duration,controller.seconds+step)));scheduleHide() }
        return Image(systemName:step < 0 ? "gobackward.10" : "goforward.10")
            .font(.system(size:30,weight:.semibold)).frame(width:64,height:64)
            .shadow(color:.black.opacity(0.85),radius:3,y:1).contentShape(Circle())
            .gesture(DragGesture(minimumDistance:0).onChanged { _ in
                guard holdSeek==nil else {return}
                seek()
                holdSeek=Task { @MainActor in
                    try? await Task.sleep(for:.milliseconds(450))
                    while !Task.isCancelled {
                        seek()
                        try? await Task.sleep(for:.milliseconds(250))
                    }
                }
            }.onEnded { _ in holdSeek?.cancel();holdSeek=nil })
            .onDisappear {holdSeek?.cancel();holdSeek=nil}
            .accessibilityLabel(label).accessibilityAddTraits(.isButton).accessibilityAction {seek()}
    }
    private func controlButton(_ icon:String,label:String,size:CGFloat = 44,iconSize:CGFloat = 18,framed:Bool = true,action:@escaping ()->Void) -> some View {
        Button(action:action) { Image(systemName:icon).font(.system(size:iconSize,weight:.semibold)).frame(width:size,height:size)
            .background { if framed { Circle().fill(.ultraThinMaterial) } }
            .shadow(color:.black.opacity(framed ? 0 : 0.85),radius:3,y:1).contentShape(Circle()) }.buttonStyle(.plain).accessibilityLabel(label)
    }
    private func revealControls() {
        guard !touchLocked else { return }
        if reduceMotion { controls.toggle() } else { withAnimation(.easeOut(duration:0.18)) { controls.toggle() } }
        scheduleHide()
    }
    private func videoSurfaceSize(in size:CGSize) -> CGSize {
        guard fillScreen, controller.videoSize.width > 0, controller.videoSize.height > 0 else { return size }
        let scale = max(size.width/controller.videoSize.width,size.height/controller.videoSize.height)
        return CGSize(width:controller.videoSize.width*scale,height:controller.videoSize.height*scale)
    }
    private func refreshSources() async {
        guard let item = current.item, current.localURL == nil else { return }
        let id = current.videoID; sourceRefreshCount += 1
        controller.status = "Refreshing sources…"
        do {
            let streams: [MediaStream]
            if current.isLive {
                let items=current.liveItems.isEmpty ? [item] : current.liveItems
                let offset=(sourceRefreshCount-1)%items.count
                streams=await library.sportsStreams(Array(items.dropFirst(offset))+Array(items.prefix(offset)))
            } else {streams=StreamPolicy.candidates(try await library.streams(item,videoID:id))}
            guard !Task.isCancelled, current.videoID == id else { return }
            guard !streams.isEmpty else { throw AppFailure(message:"The source is unavailable. Retry shortly or choose another title.") }
            controller.close(detach:false)
            let value = PlaybackRequest(title:current.title,videoID:id,streams:streams,item:item,liveItems:current.liveItems)
            activeRequest = value; start(value)
        } catch {
            controller.status = error.localizedDescription; controller.failed = true
            if current.isLive && retryLive && !Task.isCancelled {
                sourceRefreshTask = Task {
                    try? await Task.sleep(for:.seconds(min(60,pow(2,Double(min(sourceRefreshCount,4)))*5)))
                    guard !Task.isCancelled else { return }; await refreshSources()
                }
            }
        }
    }
    private func start(_ value: PlaybackRequest) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--thermal-bridgerton-demo") {
            controller.begin(value,resume:library.resume(value.videoID),progress:{_,_ in}); return
        }
        #endif
        let owner = library.scope
        controller.begin(value,resume:value.isLive || value.startOver ? 0 : library.resume(value.videoID),scope:owner) { [library] seconds,duration in
            guard library.scope == owner else {return}
            library.progress(videoID:value.videoID,seconds:seconds,duration:duration)
        }
    }
    private func loadSubtitles() async {
        externalSubtitles = []
        guard let item = current.item, current.localURL == nil else { return }
        let requestedVideo = current.videoID
        var result: [ExternalSubtitle] = []
        await withTaskGroup(of:[ExternalSubtitle].self) { group in
            for addon in library.addons where addon.manifest.supports("subtitles",type:item.type,videoID:current.videoID) {
                let id = current.videoID
                group.addTask { (try? await library.api.subtitles(addon:addon,type:item.type,videoID:id)) ?? [] }
            }
            for await value in group { result.append(contentsOf:value) }
        }
        guard !Task.isCancelled, current.videoID == requestedVideo else { return }
        var seen = Set<String>(); externalSubtitles = result.sorted { $0.id < $1.id }.filter { seen.insert($0.id).inserted && URL(string:$0.url)?.scheme == "https" }
    }
    private func playNext() async {
        if let episode=nextEpisode {await playEpisode(episode)}
    }
    private func playEpisode(_ episode:Episode) async {
        guard let item=current.item,!nextLoading else {return}
        nextLoading = true; nextError = nil; nextCountdown = nil
        do {
            let local=DownloadStore.shared.ready(episode.id).flatMap {DownloadStore.shared.localURL($0)}
            let streams = local == nil ? StreamPolicy.candidates(try await library.streams(item,videoID:episode.id)) : []
            guard !Task.isCancelled else { nextLoading = false; return }
            guard local != nil || !streams.isEmpty else { throw AppFailure(message:"No playable source for this episode. Try again shortly.") }
            controller.close(detach:false)
            library.remember(item,videoID:episode.id,label:episode.label)
            let value = PlaybackRequest(title:"\(item.name) · \(episode.label)",videoID:episode.id,streams:streams,localURL:local,item:item)
            dismissedNext = false; activeRequest = value; start(value); controls = true; scheduleHide(); await loadSubtitles()
        } catch { nextError = error.localizedDescription }
        nextLoading = false
    }
    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled && controller.playing { controls = false } }
    }
    private func clock(_ seconds: Double) -> String { let s = Int(seconds); return s >= 3600 ? String(format:"%d:%02d:%02d",s/3600,s/60%60,s%60) : String(format:"%d:%02d",s/60,s%60) }
}

#endif
