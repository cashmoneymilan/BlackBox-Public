import SwiftUI
import AVFoundation

// Live on iPhone (Oct 28, Milan: "catch up the iPhone"): the same streamed.pk listings, stream
// ranking and automatic switching as the Mac (Streamed.swift), laid out for the phone. One match
// at a time; the Mac keeps multiview.

struct LiveView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @ObservedObject private var store=LiveStore.shared
    @ObservedObject private var matchday=Matchday.shared
    @State private var sport="all"
    private func filtered(_ values:[StreamedMatch])->[StreamedMatch] {sport=="all" ? values : values.filter {$0.category==sport}}
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:layout.sectionSpacing(24)) {
                    PageHeading(title:"Live").pageInset(layout,-1)
                    sportChips.padding(.horizontal,-layout.pagePadding)
                    let live=matchday.ordered(filtered(store.live)),later=matchday.ordered(filtered(store.today))
                    if store.loading && store.live.isEmpty && store.today.isEmpty {ProgressView().frame(maxWidth:.infinity).padding(.top,60).accessibilityLabel("Loading live matches")}
                    else if let error=store.error,store.live.isEmpty {StatusCard(title:"Live listings didn’t load",detail:error,symbol:"wifi.exclamationmark") {Task {await store.load(force:true)}}}
                    else {
                        VStack(alignment:.leading,spacing:14) {
                            HStack(alignment:.firstTextBaseline) {
                                Text("Live Now").font(.title2.bold())
                                Text("\(live.count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            }
                            if live.isEmpty {Text("Nothing \(sport=="all" ? "" : (StreamedAPI.sports.first {$0.0==sport}?.1.lowercased() ?? "")+" ")is live right now.").font(.subheadline).foregroundStyle(.secondary)}
                            else if layout.regular {LazyVGrid(columns:[GridItem(.adaptive(minimum:300),spacing:layout.gridGutter,alignment:.top)],spacing:24) {ForEach(live) {match in Button {LiveEmbed.shared.open(match)} label: {LiveMatchCard(match:match)}.buttonStyle(.plain).contextMenu {matchday.actions(match)}}}}
                            else {ForEach(live) {match in Button {LiveEmbed.shared.open(match)} label: {LiveMatchCard(match:match)}.buttonStyle(.plain).contextMenu {matchday.actions(match)}}}
                        }
                        if !later.isEmpty {
                            VStack(alignment:.leading,spacing:14) {
                                Text("Coming Up").font(.title2.bold())
                                VStack(spacing:0) {
                                    ForEach(Array(later.prefix(40).enumerated()),id:\.element.id) {index,match in
                                        if index>0 {Divider().overlay(.white.opacity(0.08)).padding(.leading,16)}
                                        Button {LiveEmbed.shared.open(match)} label: {LiveMatchRow(match:match)}.buttonStyle(.plain).contextMenu {matchday.actions(match)}
                                    }
                                }.background(Theme.surface,in:RoundedRectangle(cornerRadius:18))
                            }
                        }
                    }
                    Text("Listings and streams come from ppv.st. Streams play in BlackBox’s web player.").font(.footnote).foregroundStyle(.white.opacity(0.35))
                }.pageInset(layout).padding(.bottom,24)
            }.fullBleed().accountRail(side).background(.black).toolbar(.hidden,for:.navigationBar)
            .refreshable {await store.load(force:true)}
            .task {await store.keepCurrent()}
        }
    }
    private var sportChips:some View {
        ScrollView(.horizontal) {
            HStack(spacing:8) {
                Menu {
                    if !matchday.names.isEmpty {matchday.manage;Divider()}
                    ForEach(filtered(store.live + store.today)) {event in
                        Menu(event.title) {matchday.actions(event)}
                    }
                } label: {Label(matchday.names.isEmpty ? "Follow" : "Following",systemImage:matchday.names.isEmpty ? "star" : "star.fill")}
                ForEach(StreamedAPI.sports,id:\.0) {value in
                    let on=sport==value.0
                    let count=value.0=="all" ? store.live.count : store.live.filter {$0.category==value.0}.count
                    Button {withAnimation(.easeOut(duration:0.15)) {sport=value.0}} label: {
                        HStack(spacing:6) {
                            Text(value.1).font(.subheadline.weight(on ? .semibold : .medium))
                            if count>0 {Text("\(count)").font(.caption2.weight(.bold)).foregroundStyle(on ? .white : .secondary).padding(.horizontal,6).frame(minWidth:18,minHeight:18).background(on ? Color.red.opacity(0.85) : .white.opacity(0.1),in:Capsule())}
                        }.foregroundStyle(on ? .black : .white.opacity(0.8)).padding(.horizontal,14).frame(height:36)
                        .background(on ? Color.white : .white.opacity(0.08),in:Capsule())
                        .frame(minHeight:44).contentShape(Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.horizontal,layout.pagePadding)
        }.scrollIndicators(.hidden)
    }
}

/// A live match: its poster (or both badges on a dark field), LIVE or the start time, title, sport.
struct LiveMatchCard: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    let match:StreamedMatch
    var width:CGFloat?=nil
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            ZStack(alignment:.topLeading) {
                ZStack {
                    LinearGradient(colors:[Color(red:0.12,green:0.14,blue:0.2),Color(red:0.06,green:0.07,blue:0.1)],startPoint:.topLeading,endPoint:.bottomTrailing)
                    if let poster=StreamedAPI.poster(match.poster) {
                        Artwork(url:poster,title:match.title)
                    } else if match.teams?.home?.badge != nil || match.teams?.away?.badge != nil {
                        LiveBadges(match:match,size:52)
                    } else {
                        Text(match.title).font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.7)
                            .multilineTextAlignment(.center).padding(16)
                    }
                }
                LiveTag(match:match).padding(10)
            }.aspectRatio(16/9,contentMode:.fit).frame(width:layout.matchWidth(width)).clipShape(RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(.white.opacity(0.1),lineWidth:0.5))
            HStack(spacing:8) {
                if match.poster != nil,match.teams?.home?.badge != nil {LiveBadges(match:match,size:18)}
                Text(match.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            }.padding(.top,10)
            Text(match.sportName).font(.caption).foregroundStyle(.secondary).padding(.top,2)
        }.frame(width:layout.matchWidth(width),alignment:.leading).contentShape(Rectangle())
        .accessibilityElement(children:.ignore).accessibilityLabel(match.title+(match.live ? ", live" : ""))
    }
}
private struct LiveTag: View {
    let match:StreamedMatch
    var body: some View {
        HStack(spacing:5) {
            if match.live {Circle().fill(.white).frame(width:6,height:6);Text("LIVE").font(.system(size:10,weight:.heavy)).tracking(0.5)}
            else {Text(match.start,style:.time).font(.caption2.weight(.semibold))}
        }.foregroundStyle(.white).padding(.horizontal,8).frame(height:22).background(match.live ? Color.red : .black.opacity(0.6),in:Capsule())
    }
}
/// Home and away badges side by side.
struct LiveBadges: View {
    let match:StreamedMatch
    var size:CGFloat
    var body: some View {
        HStack(spacing:size*0.35) {
            ForEach([match.teams?.home?.badge,match.teams?.away?.badge].compactMap {$0},id:\.self) {badge in
                AsyncImage(url:StreamedAPI.badge(badge).flatMap(URL.init(string:))) {image in image.resizable().scaledToFit()} placeholder: {Color.clear}.frame(width:size,height:size)
            }
        }.accessibilityHidden(true)
    }
}
private struct LiveMatchRow: View {
    let match:StreamedMatch
    var body: some View {
        HStack(spacing:12) {
            Text(match.start,style:.time).font(.subheadline.weight(.semibold)).monospacedDigit().frame(width:66,alignment:.leading)
            LiveBadges(match:match,size:22).frame(width:56,alignment:.leading)
            VStack(alignment:.leading,spacing:2) {
                Text(match.title).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(match.sportName).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength:0)
        }.foregroundStyle(.white).padding(.horizontal,16).frame(minHeight:56).contentShape(Rectangle())
    }
}

/// Home's live row: what's on now, popular first.
struct HomeLiveShelf: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @ObservedObject private var store=LiveStore.shared
    var body: some View {
        VStack(spacing:0) {
            if !store.live.isEmpty {
                VStack(alignment:.leading,spacing:14) {
                    Text("Live Now").font(.title2.bold()).pageInset(layout)
                    ScrollView(.horizontal) {
                        LazyHStack(alignment:.top,spacing:layout.gridGutter) {ForEach(store.live.prefix(12)) {match in Button {LiveEmbed.shared.open(match)} label: {LiveMatchCard(match:match,width:280)}.buttonStyle(.plain)}}.pageInset(layout)
                    }.scrollIndicators(.hidden)
                }
            }
        }.task {await store.load()}
    }
}

// MARK: Player

/// A live match full screen in landscape, with the same controls as BlackBox's own player: a
/// header with the title, a big play/pause and a LIVE bar, fading after 3 s. The stream site's own
/// controls are hidden inside the page; a dead stream switches to the next one by itself.
struct LivePlayerScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var embed=LiveEmbed.shared
    @ObservedObject private var controls=EmbedControls.shared
    @StateObject private var cast=LiveCast()
    @ObservedObject private var castManager=CastManager.shared
    @State private var visible=true
    @State private var hideTask:Task<Void,Never>?
    private var tile:LiveEmbed.Tile? {embed.tiles.first}
    private var shown:Bool {visible || controls.paused || tile?.current == nil}
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let tile {stage(tile).ignoresSafeArea()}
            // Taps land here, not in the page: the site's own controls are hidden anyway.
            Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture {visible ? hide() : reveal()}
                .allowsHitTesting(tile?.current != nil)
            if shown {
                VStack(spacing:0) {header;Spacer(minLength:0);if tile?.current != nil {footer}}.transition(.opacity)
                if tile?.current != nil {
                    Button {controls.toggle(tile?.id);reveal()} label: {Image(systemName:controls.paused ? "play.fill" : "pause.fill").font(.system(size:34,weight:.medium)).frame(width:72,height:72).contentShape(Circle())}
                        .buttonStyle(.plain).foregroundStyle(.white).accessibilityLabel(controls.paused ? "Play" : "Pause").transition(.opacity)
                }
            }
            if let notice=tile?.notice {
                Text(notice).font(.footnote.weight(.medium)).foregroundStyle(.white).padding(.horizontal,14).frame(height:34)
                    .background(.ultraThinMaterial,in:Capsule()).frame(maxHeight:.infinity,alignment:.bottom).padding(.bottom,shown ? 76 : 24).transition(.opacity)
            }
        }
        .animation(.easeOut(duration:0.2),value:shown)
        .animation(.easeOut(duration:0.2),value:tile?.notice)
        .environment(\.colorScheme,.dark)
        .modifier(PlayerEntrance())
        .statusBarHidden(true).persistentSystemOverlays(.hidden)
        .background {
            GeometryReader { geometry in
                Color.clear.onChange(of:geometry.size) { _, _ in PlayerOrientation.sizeChanged() }
            }
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback,mode:.moviePlayback)
            PlayerOrientation.enterPlayer()
            reveal()
        }
        .onChange(of:scenePhase) { _, phase in if phase == .active {PlayerOrientation.enterPlayer()} }
        .onDisappear {hideTask?.cancel();cast.detach();PlayerOrientation.exitPlayer()}
        .onAppear {cast.tileID=tile?.id;cast.title=tile?.match.title ?? "Live";cast.attach()}
        .onChange(of:tile?.current?.embedUrl) { _, _ in cast.tileID=tile?.id }
        .overlay {
            if let device=cast.device {
                VStack(spacing:10) {
                    Image(systemName:"tv").font(.system(size:44,weight:.light)).foregroundStyle(.white.opacity(0.85))
                    Text("Playing on \(device)").font(.title3.weight(.semibold))
                    Button("Play on iPhone") {CastManager.shared.stop()}.buttonStyle(LivePill()).padding(.top,4)
                }.foregroundStyle(.white).padding(24).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:20))
                .opacity(cast.problem == nil && castManager.loadError == nil ? 1 : 0)
            }
        }
        .alert("Can’t Play on TV",isPresented:Binding(get:{cast.problem != nil || (cast.device != nil && castManager.loadError != nil)},set:{if !$0 {cast.problem=nil}})) {
            Button("OK") {cast.problem=nil;CastManager.shared.stop()}
        } message: {
            Text(cast.problem ?? "The TV couldn’t open this live stream. The site may only allow it to play in its own page. Try another stream, or use Screen Mirroring.")
        }
        .task {await LiveStore.shared.load()}
    }
    private func reveal() {
        visible=true;hideTask?.cancel()
        hideTask=Task {@MainActor in try? await Task.sleep(for:.seconds(3));guard !Task.isCancelled,!controls.paused,ScreenshotRoute.screen != "live-controls" else {return};visible=false}
    }
    private func hide() {hideTask?.cancel();visible=false}
    private func round(_ symbol:String,_ label:String,action:@escaping ()->Void)->some View {
        Button(action:action) {Image(systemName:symbol).font(.system(size:17,weight:.semibold)).frame(width:44,height:44).background(.ultraThinMaterial,in:Circle())}.buttonStyle(.plain).foregroundStyle(.white).accessibilityLabel(label)
    }
    private var header:some View {
        HStack(spacing:12) {
            round("chevron.left","Back to browsing") {embed.close()}
            if let tile {
                VStack(alignment:.leading,spacing:2) {
                    Text(tile.match.title).font(.headline).lineLimit(1)
                    Text(([tile.match.sportName]+[tile.current?.label].compactMap {$0}).joined(separator:" · ")).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
            }
            Spacer(minLength:4)
            if tile?.current != nil {CastButton()}
            if let tile,tile.streams.count>0 {
                Menu {
                    Section("Streams · switches automatically when one is offline, frozen or ended") {
                        ForEach(tile.streams,id:\.embedUrl) {stream in
                            Button {embed.choose(stream,for:tile.id);reveal()} label: {
                                if tile.current==stream {Label(menuTitle(stream,tile),systemImage:"checkmark")} else {Text(menuTitle(stream,tile))}
                            }
                        }
                    }
                } label: {Image(systemName:"ellipsis").font(.system(size:17,weight:.semibold)).frame(width:44,height:44).background(.ultraThinMaterial,in:Circle())}
                .foregroundStyle(.white).accessibilityLabel("Streams")
            }
        }.padding(.horizontal,16).padding(.top,12).padding(.bottom,28)
        .background(LinearGradient(colors:[.black.opacity(0.8),.clear],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
    }
    private func menuTitle(_ stream:StreamedStream,_ tile:LiveEmbed.Tile)->String {
        ([stream.label,stream.viewers.map {"\($0) watching"},tile.failed.contains(stream.embedUrl) ? "didn’t work" : nil].compactMap {$0}).joined(separator:" · ")
    }
    private var footer:some View {
        HStack(spacing:14) {
            HStack(spacing:6) {Circle().fill(.red).frame(width:7,height:7);Text("LIVE").font(.caption.bold())}
            Button {controls.setMuted(!controls.muted,tile?.id);reveal()} label: {Image(systemName:controls.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width:44,height:44).contentShape(Rectangle())}.accessibilityLabel(controls.muted ? "Unmute" : "Mute")
            Spacer()
            if let tile,let current=tile.current,tile.streams.count>1 {Text("Stream \(current.streamNo) of \(tile.streams.count)").font(.caption).foregroundStyle(.white.opacity(0.7))}
        }.buttonStyle(.plain).foregroundStyle(.white).padding(.horizontal,20).padding(.top,28).padding(.bottom,8)
        .background(LinearGradient(colors:[.clear,.black.opacity(0.85)],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
    }
    @ViewBuilder private func stage(_ tile:LiveEmbed.Tile)->some View {
        if let stream=tile.current,let url=URL(string:stream.embedUrl) {
            EmbedWebView(url:url,tileID:tile.id) {reason in embed.failover(tile.id,reason:reason)}.id(stream.embedUrl)
        } else if tile.exhausted {
            message(tile,title:"None of the \(tile.streams.count) streams are working right now",detail:"They were offline, stalled or ended. Streams often come back within a few minutes.") {
                Button("Try Again") {embed.retry(tile.id)}.buttonStyle(LivePill())
                Button("Find New Streams") {Task {await embed.refresh(tile.id)}}.buttonStyle(LivePill())
            }
        } else if tile.loading {ProgressView().controlSize(.large).tint(.white).accessibilityLabel("Finding streams")}
        else {
            message(tile,title:tile.match.title,detail:tile.match.live ? "No streams are up for this match right now." : "Starts \(tile.match.start.formatted(date:.omitted,time:.shortened)). Streams usually appear shortly before kick-off.") {
                Button("Check Again") {Task {await embed.refresh(tile.id)}}.buttonStyle(LivePill())
            }
        }
    }
    private func message<Buttons:View>(_ tile:LiveEmbed.Tile,title:String,detail:String,@ViewBuilder buttons:()->Buttons)->some View {
        VStack(spacing:10) {
            LiveBadges(match:tile.match,size:52)
            Text(title).font(.headline).multilineTextAlignment(.center)
            Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:420)
            HStack(spacing:10) {buttons()}.padding(.top,6)
        }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
private struct LivePill: ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal,18).frame(minHeight:44)
            .background(.white.opacity(configuration.isPressed ? 0.24 : 0.14),in:Capsule())
    }
}
