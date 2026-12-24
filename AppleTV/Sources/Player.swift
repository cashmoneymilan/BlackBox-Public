import SwiftUI
import AVKit

struct Screening: Identifiable {
    let id = UUID()
    let item: MediaItem
    let video: String
    let sources: [URL]
    let offset: Double
}

struct PlayerSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    func makeUIViewController(context:Context) -> AVPlayerViewController {
        let view = AVPlayerViewController()
        view.player = player
        return view
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context:Context) {
        if controller.player !== player { controller.player = player }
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
    var body: some View {
        ZStack {
            Color.black
            if failed || finished {
                VStack(spacing:32) {
                    Text(failed ? "This source didn’t play." : screening.item.name).font(.title)
                    if finished, let ep = EpisodePolicy.next(in:screening.item,after:screening.video) {
                        Button("Next episode   " + ep.label) { next(ep) }
                    }
                    if failed {
                        Button("Retry") { source = 0; start() }
                    }
                    Button("Back") { close() }
                }
            } else { PlayerSurface(player:player) }
        }
        .ignoresSafeArea()
        .onAppear { seek = screening.offset; start() }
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
                if player.currentItem?.status == .failed { advance(); continue }
                if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                    stalled += 1
                    if stalled >= 18 { stalled = 0; advance() }
                } else { stalled = 0 }
                ticks += 1
                if ticks % 15 == 0 { save() }
            }
        }
    }
    func start() {
        failed = false
        player.replaceCurrentItem(with:AVPlayerItem(url:screening.sources[source]))
        if seek > 0 { player.seek(to:CMTime(seconds:seek,preferredTimescale:600)) }
        player.play()
    }
    func advance() {
        let current = player.currentTime().seconds
        if current.isFinite && current > 0 { seek = current }
        if source + 1 < screening.sources.count { source += 1; start() }
        else { player.pause(); failed = true }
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
                            players[i].replaceCurrentItem(with:AVPlayerItem(url:matches[i].sources[0]))
                            errors.remove(i)
                            players[i].play()
                        } else { expanded.toggle() }
                    } label:{
                        ZStack(alignment:.bottomLeading) {
                            Color.black
                            MatchSurface(player:players[i])
                            if !expanded || errors.contains(i) {
                                Text(errors.contains(i) ? "Unavailable · Retry" : (selection == i ? "Sound   " : "") + matches[i].item.name)
                                    .font(.system(size:21,weight:.semibold)).foregroundStyle(.white).padding(16).background(.black.opacity(0.75),in:Capsule()).padding(32)
                            }
                        }
                        .frame(width:tile.width,height:tile.height)
                        .overlay { if selection == i && !expanded { Rectangle().strokeBorder(TV.accent,lineWidth:4) } }
                    }
                    .buttonStyle(GridButtonStyle()).focused($focused,equals:i)
                    .opacity(isHidden ? 0 : 1).disabled(isHidden)
                    .position(x:tile.midX,y:tile.midY)
                }
            }
        }
        .ignoresSafeArea()
        .onExitCommand { if expanded { expanded = false } else { close() } }
        .onChange(of:focused) { _,_ in audio() }
        .onPlayPauseCommand {
            guard players.indices.contains(selection) else { return }
            let p = players[selection]
            if errors.contains(selection) {
                p.replaceCurrentItem(with:AVPlayerItem(url:matches[selection].sources[0]))
                errors.remove(selection); p.play()
            } else if p.timeControlStatus == .paused { p.play() } else { p.pause() }
        }
        .onDisappear { for p in players { p.pause(); p.replaceCurrentItem(with:nil) }; players = [] }
        .task {
            players = matches.prefix(4).map { let p = AVPlayer(url:$0.sources[0]); p.isMuted = true; return p }
            focused = 0; audio()
            for p in players { p.play() }
            #if DEBUG
            let initial = players.map(ObjectIdentifier.init)
            var tick = 0
            #endif
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(1)) } catch { return }
                for i in players.indices where players[i].currentItem?.status == .failed { errors.insert(i) }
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
                    }
                }
                if ProcessInfo.processInfo.environment["BB_QA"] != nil {
                    print("QA grid times", players.map { $0.currentTime().seconds }, "sound",players.indices.filter { !players[$0].isMuted })
                }
                #endif
            }
        }
    }
    func audio() {
        players.forEach { $0.isMuted = true }
        if players.indices.contains(selection) { players[selection].isMuted = false }
    }
}
