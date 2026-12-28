import SwiftUI
import AVKit

struct Screening: Identifiable {
    let id = UUID()
    let item: MediaItem
    let video: String
    let sources: [URL]
    let offset: Double
    var offers: [MediaStream] = []
}

struct PlayerSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    let screening: Screening
    let source: Int
    let switchSource: (Int) -> Void
    let next: (Episode) -> Void
    let nearEnd: Bool

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let view = AVPlayerViewController()
        view.player = player
        view.showsPlaybackControls = true
        view.playbackControlsIncludeInfoViews = true
        view.playbackControlsIncludeTransportBar = true
        view.transportBarIncludesTitleView = true
        return view
    }

    final class Coordinator {
        var selectedSource = -1
        var showingNext = false
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func updateUIViewController(_ view: AVPlayerViewController, context: Context) {
        if view.player !== player { view.player = player }
        let state = context.coordinator
        let upcoming = EpisodePolicy.next(in: screening.item, after: screening.video)
        if state.selectedSource != source {
            state.selectedSource = source
            var controls: [UIMenuElement] = []
            if !screening.item.live {
                let back = UIAction(title: "Back 10 Seconds", image: UIImage(systemName: "gobackward.10")) { _ in skip(-10) }
                let forward = UIAction(title: "Forward 10 Seconds", image: UIImage(systemName: "goforward.10")) { _ in skip(10) }
                let restart = UIAction(title: "Start Over", image: UIImage(systemName: "backward.end.fill")) { _ in
                    player.seek(to: .zero)
                }
                controls += [back, forward, restart]
                if let upcoming {
                    controls.append(UIAction(title: "Next Episode", image: UIImage(systemName: "forward.end.fill")) { _ in next(upcoming) })
                }
            }
            if screening.sources.count > 1 {
                let choices = screening.sources.enumerated().map { index, url in
                    let format = url.pathExtension.lowercased()
                    let label = ["mp4", "m3u8", "mkv", "mov", "m4v"].contains(format)
                        ? " · " + (format == "m3u8" ? "HLS" : format.uppercased()) : ""
                    return UIAction(title: "Source \(index + 1)" + label, state: index == source ? .on : .off) { _ in
                        if index != source { switchSource(index) }
                    }
                }
                controls.append(UIMenu(title: "Sources", image: UIImage(systemName: "server.rack"),
                                       options: .singleSelection, children: choices))
            }
            controls.append(UIAction(title: "Fit or Fill", image: UIImage(systemName: "aspectratio")) { [weak view] _ in
                view?.videoGravity = view?.videoGravity == .resizeAspect ? .resizeAspectFill : .resizeAspect
            })
            view.transportBarCustomMenuItems = controls
        }
        if nearEnd != state.showingNext {
            state.showingNext = nearEnd
            if nearEnd, let upcoming {
                view.contextualActions = [UIAction(title: "Next Episode", image: UIImage(systemName: "forward.end.fill")) { _ in next(upcoming) }]
            } else { view.contextualActions = [] }
        }
    }

    private func skip(_ delta: Double) {
        let current = player.currentTime().seconds
        guard current.isFinite, let duration = player.currentItem?.duration.seconds, duration.isFinite else { return }
        player.seek(to: CMTime(seconds: min(duration, max(0, current + delta)), preferredTimescale: 600))
    }

    static func dismantleUIViewController(_ view: AVPlayerViewController, coordinator: Coordinator) {
        view.contextualActions = []
        view.transportBarCustomMenuItems = []
        view.player = nil
    }
}

struct ScreeningView: View {
    @Environment(\.dismiss) private var close
    @ObservedObject var library: TVLibrary
    let screening: Screening
    let next: (Episode) -> Void
    @State private var player = AVPlayer()
    @State private var source = 0
    @State private var failed = false
    @State private var finished = false
    @State private var seek: Double = 0
    @State private var nearEnd = false
    @State private var sample = PlaybackSample()
    @State private var rejected = Set<Int>()
    @State private var priorSource:Int?
    @State private var manual=false
    @State private var audioGroup:AVMediaSelectionGroup?
    @State private var audioTag:String?
    private var memory:PlaybackMemory {PlaybackMemory(scope:library.profile,series:screening.item.id)}
    @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack {
            Color.black
            if failed || finished {
                VStack(spacing:32) {
                    Label(failed ? "Playback Interrupted" : screening.item.name,
                          systemImage: failed ? "exclamationmark.circle" : "checkmark.circle").font(.title.bold())
                    if failed { Text("None of the available sources could play this title.").foregroundStyle(.secondary) }
                    if finished, let ep = EpisodePolicy.next(in:screening.item,after:screening.video) {
                        Button("Next episode   " + ep.label) { next(ep) }
                    }
                    if failed {
                        Button("Retry") { rejected=[]; priorSource=nil; manual=false; source = 0; start() }
                    }
                    Button("Back") { close() }
                }.tvActions()
            } else {
                PlayerSurface(player: player, screening: screening, source: source, switchSource: { index in
                    let now = player.currentTime().seconds
                    let paused = player.timeControlStatus == .paused
                    seek = !screening.item.live && now.isFinite ? max(0, now) : 0
                    rejected=[]
                    priorSource=source
                    source=index
                    manual=true
                    start(paused: paused)
                }, next: { episode in save(); player.pause(); next(episode) }, nearEnd: nearEnd)
            }
        }
        .ignoresSafeArea()
        .onAppear { seek = screening.offset; start() }
        .onChange(of: phase) { _, value in
            if value == .background { save(); player.pause() }
        }
        .onDisappear { if !finished { save() }; player.pause(); player.replaceCurrentItem(with:nil) }
        .onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemDidPlayToEndTime)) { n in
            guard let item = n.object as? AVPlayerItem, item === player.currentItem else { return }
            if screening.item.live { advance(); return }
            library.progress(screening.item,id:screening.video,seconds:item.duration.seconds,duration:item.duration.seconds)
            finished = true
        }
        .onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemFailedToPlayToEndTime)) { n in
            if let item = n.object as? AVPlayerItem, item === player.currentItem { advance() }
        }
        .task {
            var ticks = 0
            var stalled = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(1)) } catch { break }
                guard !failed, !finished else { continue }
                if player.currentItem?.status == .failed { advance(); stalled=0; continue }
                if !screening.item.live, let item=player.currentItem {
                    let option=audioGroup.flatMap {item.currentMediaSelection.selectedMediaOption(in:$0)}
                    if let tag=option?.extendedLanguageTag, tag != audioTag {
                        memory.prefer(tag)
                        audioTag=tag
                    }
                    let audio = option != nil || item.tracks.contains { $0.isEnabled && $0.assetTrack?.mediaType == .audio }
                    if sample.observe(item.currentTime().seconds,playing:player.timeControlStatus == .playing,audio:audio),
                       let offer=screening.offers[safe:source] {
                        memory.remember(offer,manual:manual)
                        priorSource=nil
                    }
                }
                if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                    stalled += 1
                    if stalled >= 18 { stalled = 0; advance() }
                } else { stalled = 0 }
                if !screening.item.live, let item = player.currentItem {
                    let remaining = item.duration.seconds - item.currentTime().seconds
                    nearEnd = item.duration.seconds > 60 && remaining.isFinite && remaining > 0 && remaining <= 30
                }
                ticks += 1
                if ticks % 15 == 0 { save() }
            }
        }
    }
    func start(paused: Bool = false) {
        nearEnd = false
        failed = false
        let item = AVPlayerItem(url: screening.sources[source])
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = screening.item.name as NSString
        title.extendedLanguageTag = "und"
        item.externalMetadata = [title]
        if let episode = screening.item.videos?.first(where: { $0.id == screening.video }) {
            let subtitle = AVMutableMetadataItem()
            subtitle.identifier = .iTunesMetadataTrackSubTitle
            subtitle.value = episode.label as NSString
            subtitle.extendedLanguageTag = "und"
            item.externalMetadata.append(subtitle)
        }
        audioGroup=nil
        audioTag=nil
        sample=PlaybackSample()
        player.appliesMediaSelectionCriteriaAutomatically=false
        player.replaceCurrentItem(with: item)
        Task { @MainActor in
            if let captions=try? await item.asset.loadMediaSelectionGroup(for:.legible), player.currentItem === item {
                item.select(nil,in:captions)
            }
            guard let group=try? await item.asset.loadMediaSelectionGroup(for:.audible),player.currentItem === item else {return}
            if !screening.item.live, let tag=memory.language,let preferred=group.options.first(where:{$0.extendedLanguageTag == tag}) {
                item.select(preferred,in:group)
                audioTag=tag
            } else {
                audioTag=item.currentMediaSelection.selectedMediaOption(in:group)?.extendedLanguageTag
            }
            audioGroup=group
        }
        if seek > 0 { player.seek(to:CMTime(seconds:seek,preferredTimescale:600)) }
        if !paused { player.play() }
    }
    func advance() {
        let current = player.currentTime().seconds
        if current.isFinite && current > 0 { seek = current }
        rejected.insert(source)
        manual=false
        let fallback=priorSource.flatMap {rejected.contains($0) ? nil : $0} ?? screening.sources.indices.first(where:{!rejected.contains($0)})
        priorSource=nil
        if let fallback {source=fallback; start()}
        else { player.pause(); failed=true }
    }
    func save() {
        guard let item = player.currentItem, item.status == .readyToPlay else { return }
        library.progress(screening.item,id:screening.video,seconds:item.currentTime().seconds,duration:item.duration.seconds)
    }
}

final class LayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var surface: AVPlayerLayer { layer as! AVPlayerLayer }
}
struct MatchSurface: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context:Context) -> LayerView {
        let view = LayerView()
        view.surface.player = player
        return view
    }
    func updateUIView(_ view:LayerView,context:Context) { view.surface.player = player }
    static func dismantleUIView(_ view:LayerView, coordinator:()) { view.surface.player = nil }
}
// Keep every video inside its tile even while tvOS moves focus.
struct GridButtonStyle: ButtonStyle {
    func makeBody(configuration:Configuration) -> some View { configuration.label }
}

struct MatchGrid: View {
    @Environment(\.dismiss) private var close
    let matches: [Screening]
    let preferred:String?
    let remember:(String)->Void
    @State private var offers=[Int:Int]()
    @State private var stalled=[Int:Int]()
    @State private var lastSound:String?
    @Environment(\.scenePhase) private var phase
    @State private var suspended=Set<Int>()
    @State private var gridActive=false
    @State private var players = [AVPlayer]()
    @State private var expanded = false
    @State private var errors = Set<Int>()
    @FocusState private var focused: Int?
    var selection: Int { focused ?? 0 }
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment:.topLeading) {
                Color.black
                ForEach(players.indices,id:\.self) { i in
                    let isHidden = expanded && i != selection
                    let tile = MatchLayout.tile(i,count:expanded ? 1 : players.count,size:geo.size)
                    Button {
                        if errors.contains(i) {
                            replace(i,with:0)
                        } else { expanded.toggle() }
                    } label:{
                        ZStack(alignment:.bottomLeading) {
                            Color.black
                            MatchSurface(player:players[i])
                            if !expanded || errors.contains(i) {
                                Label(errors.contains(i) ? "Unavailable · Retry" : matches[i].item.name,
                                      systemImage: errors.contains(i) ? "arrow.clockwise" : (selection == i ? "speaker.wave.2.fill" : "speaker.slash"))
                                    .lineLimit(1).font(.caption.bold()).foregroundStyle(.white).padding(16)
                                    .background(.regularMaterial, in: Capsule()).padding(32)
                            }
                        }
                        .frame(width:tile.width,height:tile.height)
                        .overlay { if selection == i && !expanded { RoundedRectangle(cornerRadius: 16).strokeBorder(.white,lineWidth:4) } }
                    }
                    .buttonStyle(GridButtonStyle()).focused($focused,equals:i)
                    .opacity(isHidden ? 0 : 1).disabled(isHidden)
                    .position(x:tile.midX,y:tile.midY)
                }
            }
        }
        .ignoresSafeArea()
        .onExitCommand { if expanded { expanded = false } else { close() } }
        .onChange(of:focused) { _,index in if index != nil {audio()} }
        .onChange(of:phase,initial:true) { _,value in
            // The long-running task captures its first environment value. Track changes
            // in State so startup while inactive cannot disable recovery for this grid.
            gridActive = value == .active
            if value == .background {
                suspended=Set(players.indices.filter {players[$0].timeControlStatus != .paused})
                for i in suspended {players[i].pause()}
            } else if value == .active {
                for i in suspended where players.indices.contains(i) && !errors.contains(i) {players[i].play()}
                suspended=[]
                audio()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemFailedToPlayToEndTime)) {note in
            if let item=note.object as? AVPlayerItem,let index=players.firstIndex(where:{$0.currentItem===item}) {advanceTile(index)}
        }
        .onReceive(NotificationCenter.default.publisher(for:.AVPlayerItemDidPlayToEndTime)) {note in
            if let item=note.object as? AVPlayerItem,let index=players.firstIndex(where:{$0.currentItem===item}) {advanceTile(index)}
        }
        .onPlayPauseCommand {
            guard players.indices.contains(selection) else { return }
            let p = players[selection]
            if errors.contains(selection) {
                replace(selection,with:0)
            } else if p.timeControlStatus == .paused { p.play() } else { p.pause() }
        }
        .onDisappear { for p in players { p.pause(); p.replaceCurrentItem(with:nil) }; players = [] }
        .task {
            players = matches.prefix(4).map { let p = AVPlayer(url:$0.sources[0]); p.isMuted = true; return p }
            focused = matches.firstIndex {$0.item.id==preferred} ?? 0
            audio()
            for p in players { p.play() }
            #if DEBUG
            let initial = players.map(ObjectIdentifier.init)
            var tick = 0
            #endif
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(1)) } catch { return }
                #if DEBUG
                if ProcessInfo.processInfo.environment["BB_SWITCH"] == "1" {
                    print("QA grid",players.count,gridActive)
                    fflush(stdout)
                }
                #endif
                guard gridActive else { continue }
                for i in players.indices where !errors.contains(i) {
                    let p=players[i]
                    stalled[i] = p.timeControlStatus == .waitingToPlayAtSpecifiedRate ? (stalled[i] ?? 0)+1 : 0
                    if p.currentItem?.status == .failed || (stalled[i] ?? 0)>=18 { advanceTile(i) }
                }
                #if DEBUG
                if ProcessInfo.processInfo.environment["BB_SWITCH"] == "1", players.count == 4 {
                    tick += 1
                    if tick == 1 { focused = 2 }
                    if tick == 2 { expanded = true }
                    if tick == 3 { expanded = false }
                    if tick == 4 {
                        precondition(players.map(ObjectIdentifier.init) == initial)
                        precondition(players.indices.filter { !players[$0].isMuted } == [2])
                        precondition(players.allSatisfy { $0.currentTime().seconds > 1 })
                        print("QA focus, expand and restore passed")
                        fflush(stdout)
                    }
                }
                if ProcessInfo.processInfo.environment["BB_QA"] != nil {
                    print("QA grid times", players.map { $0.currentTime().seconds }, "sound",players.indices.filter { !players[$0].isMuted })
                }
                #endif
            }
        }
    }
    func replace(_ i:Int,with offer:Int) {
        guard players.indices.contains(i), let url=matches[i].sources[safe:offer] else {return}
        errors.remove(i)
        offers[i]=offer
        stalled[i]=0
        players[i].replaceCurrentItem(with:AVPlayerItem(url:url))
        players[i].play()
    }
    func advanceTile(_ i:Int) {
        guard players.indices.contains(i), !errors.contains(i) else {return}
        let next=(offers[i] ?? 0)+1
        if next<matches[i].sources.count {replace(i,with:next)}
        else {players[i].pause();errors.insert(i)}
    }
    func audio() {
        players.forEach { $0.isMuted = true }
        guard players.indices.contains(selection) else {return}
        players[selection].isMuted = false
        let id=matches[selection].item.id
        if lastSound != id {lastSound=id;remember(id)}
    }
}
