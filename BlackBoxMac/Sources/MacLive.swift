import SwiftUI
import WebKit
import Vision


// MARK: Page

struct MacLive:View {
    @ObservedObject private var store=LiveStore.shared
    @ObservedObject private var matchday=Matchday.shared
    @State private var sport="all"
    private func filtered(_ values:[StreamedMatch])->[StreamedMatch] {sport=="all" ? values : values.filter {$0.category==sport}}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:28) {
                MacPageTitle(title:"Live",trailing:AnyView(HStack {
                    if !matchday.restore(store.live).events.isEmpty {
                        Button {playGrid(restore:true)} label: {Label("Restore Grid",systemImage:"arrow.counterclockwise")}.buttonStyle(BBSoftButton())
                    }
                    if filtered(store.live).contains(where:matchday.follows) {
                        Button {playGrid(restore:false)} label: {Label("Watch Favourites",systemImage:"star.fill")}.buttonStyle(BBSoftButton())
                    }
                    Button {Task {await store.load(force:true)}} label: {Label("Refresh",systemImage:"arrow.clockwise")}.buttonStyle(BBSoftButton())
                }.disabled(store.loading)))
                if let message=gridNotice {Text(message).foregroundStyle(BB.faint)}
                sportChips
                let live=matchday.ordered(filtered(store.live)),later=matchday.ordered(filtered(store.today))
                if store.loading && store.live.isEmpty && store.today.isEmpty {ProgressView().frame(maxWidth:.infinity).padding(.top,60)}
                else if let error=store.error,store.live.isEmpty {BBEmpty(icon:"wifi.exclamationmark",title:"Live listings didn’t load",text:error)}
                else {
                    VStack(alignment:.leading,spacing:14) {
                        MacSectionHeader(title:"Live Now",trailing:AnyView(Text("\(live.count)").font(.system(size:12,weight:.medium)).foregroundStyle(BB.faint)))
                        if live.isEmpty {Text("Nothing \(sport=="all" ? "" : StreamedAPI.sports.first {$0.0==sport}!.1.lowercased()+" ")is live right now.").font(.system(size:13)).foregroundStyle(BB.faint)}
                        else {
                            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:18,alignment:.top),count:3),alignment:.leading,spacing:22) {
                                ForEach(live) {match in Button {LiveEmbed.shared.open(match)} label: {MacMatchCard(match:match)}.buttonStyle(.plain).contextMenu {matchday.actions(match)}}
                            }
                        }
                    }
                    if !later.isEmpty {
                        VStack(alignment:.leading,spacing:14) {
                            MacSectionHeader(title:"Coming Up")
                            VStack(spacing:0) {
                                ForEach(Array(later.prefix(40).enumerated()),id:\.element.id) {index,match in
                                    if index>0 {Rectangle().fill(BB.hairline).frame(height:0.5).padding(.leading,16)}
                                    Button {LiveEmbed.shared.open(match)} label: {MacMatchRow(match:match)}.buttonStyle(.plain).contextMenu {matchday.actions(match)}
                                }
                            }.background(Theme.surface,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.06),lineWidth:0.5))
                        }
                    }
                }
                Text("Listings and streams come from ppv.st. Streams open in BlackBox’s web player.").font(.system(size:12)).foregroundStyle(.white.opacity(0.3))
            }.padding(.horizontal,28).padding(.bottom,40).frame(maxWidth:.infinity,alignment:.leading)
        }.background(Theme.background).task {await store.keepCurrent()}
    }
    @State private var gridNotice:String?
    private func playGrid(restore:Bool) {
        let scope=matchday.scope
        Task {
            await store.load(force:true)
            guard matchday.scope==scope,LiveEmbed.shared.tiles.isEmpty else {return}
            if let error=store.error {gridNotice=error;return}
            let choices = restore ? store.live : filtered(store.live).filter(matchday.follows)
            LiveEmbed.shared.openGrid(choices,restore:restore)
            gridNotice = LiveEmbed.shared.tiles.isEmpty ? "Those matches have ended or are no longer available." : nil
        }
    }
    private var sportChips:some View {
        ScrollView(.horizontal) {
            HStack(spacing:6) {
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
                            Text(value.1).font(.system(size:13,weight:on ? .semibold : .medium))
                            if count>0 {Text("\(count)").font(.system(size:11,weight:.semibold)).foregroundStyle(on ? .white : BB.faint).padding(.horizontal,5).frame(height:16).background(on ? Color.red.opacity(0.8) : .white.opacity(0.08),in:Capsule())}
                        }.foregroundStyle(on ? .white : .white.opacity(0.65)).padding(.horizontal,12).frame(height:30)
                        .background(on ? .white.opacity(0.14) : .white.opacity(0.05),in:Capsule()).overlay(Capsule().strokeBorder(.white.opacity(on ? 0.16 : 0.06),lineWidth:0.5))
                        .contentShape(Capsule())
                    }.buttonStyle(.plain)
                }
            }
        }.scrollIndicators(.hidden)
    }
}

/// A live match: its poster (or both badges on a dark field), LIVE, the teams and the sport.
struct MacMatchCard:View {
    let match:StreamedMatch
    var width:CGFloat?=nil
    @State private var hover=false
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            ZStack(alignment:.topLeading) {
                ZStack {
                    LinearGradient(colors:[Color(red:0.12,green:0.14,blue:0.2),Color(red:0.06,green:0.07,blue:0.1)],startPoint:.topLeading,endPoint:.bottomTrailing)
                    if let poster=StreamedAPI.poster(match.poster) {
                        Artwork(url:poster,title:match.title)
                    } else if match.teams?.home?.badge != nil || match.teams?.away?.badge != nil {
                        MacBadges(match:match,size:56)
                    } else {
                        Text(match.title).font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.7)
                            .multilineTextAlignment(.center).padding(16)
                    }
                }
                HStack(spacing:5) {
                    if match.live {Circle().fill(.white).frame(width:6,height:6);Text("LIVE").font(.system(size:10,weight:.heavy)).tracking(0.5)}
                    else {Text(match.start,style:.time).font(.system(size:11,weight:.semibold))}
                }.foregroundStyle(.white).padding(.horizontal,8).frame(height:22).background(match.live ? Color.red : .black.opacity(0.6),in:Capsule()).padding(10)
            }.aspectRatio(16/9,contentMode:.fit).frame(width:width).clipShape(RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(hover ? 0.25 : 0.06),lineWidth:hover ? 1 : 0.5))
            .scaleEffect(hover ? 1.015 : 1).animation(.easeOut(duration:0.15),value:hover)
            HStack(spacing:8) {
                if match.poster != nil,match.teams?.home?.badge != nil {MacBadges(match:match,size:18)}
                Text(match.title).font(.system(size:14,weight:.semibold)).lineLimit(1)
            }.padding(.top,10)
            Text(match.sportName).font(.system(size:12)).foregroundStyle(BB.faint).padding(.top,2)
        }.frame(width:width).contentShape(Rectangle()).onHover {hover=$0}.accessibilityElement(children:.ignore).accessibilityLabel(match.title+(match.live ? ", live" : ""))
    }
}
/// Home and away badges side by side.
struct MacBadges:View {
    let match:StreamedMatch
    var size:CGFloat
    var body:some View {
        HStack(spacing:size*0.35) {
            ForEach([match.teams?.home?.badge,match.teams?.away?.badge].compactMap {$0},id:\.self) {badge in
                MacImage(urls:[StreamedAPI.badge(badge)!],fit:true).frame(width:size,height:size)
            }
        }
    }
}
private struct MacMatchRow:View {
    let match:StreamedMatch
    @State private var hover=false
    var body:some View {
        HStack(spacing:14) {
            Text(match.start,style:.time).font(.system(size:13,weight:.semibold)).monospacedDigit().frame(width:72,alignment:.leading)
            MacBadges(match:match,size:22).frame(width:60,alignment:.leading)
            VStack(alignment:.leading,spacing:2) {
                Text(match.title).font(.system(size:13,weight:.medium)).lineLimit(1)
                Text(match.sportName).font(.system(size:11)).foregroundStyle(BB.faint)
            }
            Spacer(minLength:8)
            Text(match.start,style:.relative).font(.system(size:12)).foregroundStyle(BB.faint)
        }.foregroundStyle(.white).padding(.horizontal,16).frame(height:52).background(hover ? BB.hover : .clear).contentShape(Rectangle()).onHover {hover=$0}
    }
}

/// Home's live row: what's on now, popular first.
struct MacHomeLive:View {
    @ObservedObject private var store=LiveStore.shared
    var body:some View {
        VStack(spacing:0) {
            if !store.live.isEmpty {
                VStack(alignment:.leading,spacing:14) {
                    MacSectionHeader(title:"Live Now",trailing:AnyView(Button("See All") {DesktopNavigation.shared.go(.live)}.buttonStyle(.plain).font(.system(size:13,weight:.medium)).foregroundStyle(Theme.accentSoft)))
                    ScrollView(.horizontal) {
                        LazyHStack(alignment:.top,spacing:16) {ForEach(store.live.prefix(12)) {match in Button {LiveEmbed.shared.open(match)} label: {MacMatchCard(match:match,width:300)}.buttonStyle(.plain)}}
                    }.scrollIndicators(.hidden).modifier(MacShelfViewport())
                }
            }
        }.task {await store.load()}
    }
}

// MARK: Player

/// Live matches over the whole window, with the same controls as BlackBox's own player
/// (Oct 25, Milan: "the stream player doesn't match the non-stream player"): gradient header with
/// the title and round frosted icons, a big play/pause, a LIVE + volume bar, all fading after 3 s.
/// The stream site's own controls are hidden inside the page (EmbedWebView). In multiview the
/// header stays and each match keeps its own slim bar; the bottom bar controls the match with sound.
struct MacEmbedPlayer:View {
    @ObservedObject var embed=LiveEmbed.shared
    @ObservedObject private var store=LiveStore.shared
    @ObservedObject private var controls=EmbedControls.shared
    @State private var visible=true
    @State private var hideTask:Task<Void,Never>?
    @State private var options=false
    @State private var lastReveal=Date.distantPast
    @State private var monitor:Any?
    @State private var expanded:UUID?
    private var multi:Bool {embed.tiles.count>1}
    private var soundTile:LiveEmbed.Tile? {embed.tiles.first {$0.id==embed.audio} ?? embed.tiles.first}
    private var shown:Bool {visible || controls.paused || options || multi}
    var body:some View {
        GeometryReader {geometry in
            let fullScreen=NSApp.keyWindow?.styleMask.contains(.fullScreen) ?? false
            ZStack {
                Color.black
                VStack(spacing:0) {
                    if multi {header.padding(.top,fullScreen ? 0 : 22)}
                    GeometryReader { stage in
                        layout(in:stage.size)
                    }.padding(multi ? 8 : 0)
                }
                ZStack {
                    if shown || !visible && controls.paused {
                        VStack(spacing:0) {
                            if !multi {header.padding(.top,fullScreen ? 0 : 22)}
                            Spacer(minLength:0)
                            if visible || controls.paused {footer}
                        }
                        if !multi && soundTile?.current != nil {transport}
                    }
                }.opacity(shown ? 1 : 0).animation(.easeOut(duration:0.2),value:shown)
            }
            .overlay(alignment:.topTrailing) {
                if options,let tile=soundTile {BBMenuChrome(above:false) {streamOptions(tile)}.padding(.top,fullScreen ? 52 : 74).padding(.trailing,16)}
            }
        }
        .background(Color.black.ignoresSafeArea()).environment(\.colorScheme,.dark)
        .onChange(of: embed.tiles.map(\.id)) { _,ids in if ids.count < 2 || !ids.contains(where: {$0 == expanded}) {expanded=nil} }
        .task {if !ProcessInfo.processInfo.arguments.contains("--sports-layout-demo") {await store.load()}}
        .onAppear {
            reveal()
            monitor=NSEvent.addLocalMonitorForEvents(matching:[.mouseMoved,.leftMouseDown,.keyDown]) {event in
                if event.type == .keyDown {
                    if multi, event.modifierFlags.intersection([.command,.control,.option]).isEmpty,
                       let key=event.charactersIgnoringModifiers,let n=Int(key),n>0,n<=embed.tiles.count {
                        let id=embed.tiles[n-1].id
                        if expanded != nil { expanded=id }
                        embed.audio=id; reveal(); return nil
                    }
                    switch event.keyCode {
                    case 49:controls.toggle(soundTile?.id);reveal();return nil
                    case 53:if options {options=false} else if expanded != nil {expanded=nil} else {embed.close()};return nil
                    default:return event
                    }
                }
                reveal();return event
            }
        }
        .onDisappear {if let monitor {NSEvent.removeMonitor(monitor)};monitor=nil;hideTask?.cancel()}
    }
    private func reveal() {
        let now=Date();guard !visible || now.timeIntervalSince(lastReveal)>0.5 else {return};lastReveal=now
        visible=true;hideTask?.cancel();hideTask=Task {@MainActor in
            try? await Task.sleep(for:.seconds(3));guard !Task.isCancelled else {return}
            if !options && !controls.paused && !MacScreenRoute.screen.hasPrefix("live-controls") {visible=false}
        }
    }
    private func icon(_ symbol:String,_ label:String,size:CGFloat=34,framed:Bool=true,action:@escaping ()->Void)->some View {
        Button(action:action) {iconFace(symbol,size:size,framed:framed)}.buttonStyle(.plain).foregroundStyle(.white).help(label).accessibilityLabel(label)
    }
    private func iconFace(_ symbol:String,size:CGFloat=34,framed:Bool=true)->some View {
        Image(systemName:symbol).font(.system(size:size*0.48,weight:.medium)).foregroundStyle(.white).frame(width:size,height:size).contentShape(Rectangle()).background {if framed {Circle().fill(.ultraThinMaterial)}}
    }
    private var header:some View {
        HStack(spacing:12) {
            icon("chevron.left","Back to browsing") {embed.close()}
            VStack(alignment:.leading,spacing:3) {
                if multi {
                    Text("Multiview").font(.system(size:19,weight:.semibold))
                    Text("\(embed.tiles.count) matches"+(soundTile.map {" · sound: "+$0.match.title} ?? "")).font(.system(size:14)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                } else if let tile=embed.tiles.first {
                    Text(tile.match.title).font(.system(size:19,weight:.semibold)).lineLimit(1)
                    Text(([tile.match.sportName]+[tile.current?.label].compactMap {$0}).joined(separator:" · ")).font(.system(size:14)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
            }
            Spacer(minLength:4)
            let candidates=store.live.filter {match in !embed.tiles.contains {$0.match.id==match.id}}
            BBMenuButton(help:"Watch another match alongside",width:300,items:{
                [.header(embed.tiles.count>=LiveEmbed.limit ? "Four is the most at once" : "Add a live match")]
                + candidates.prefix(20).map {match in .button(match.title,detail:match.sportName,enabled:embed.tiles.count<LiveEmbed.limit) {embed.add(match)}}
            }) {_ in iconFace("rectangle.split.2x1")}.disabled(candidates.isEmpty)
            icon("arrow.up.left.and.arrow.down.right","Toggle fullscreen") {NSApp.keyWindow?.toggleFullScreen(nil)}
            if !multi {icon("ellipsis","Streams") {options.toggle();reveal()}}
        }.padding(16).background(LinearGradient(colors:[.black.opacity(0.82),.clear],startPoint:.top,endPoint:.bottom))
    }
    private var transport:some View {
        icon(controls.paused ? "play.fill" : "pause.fill",controls.paused ? "Play" : "Pause",size:66,framed:false) {controls.toggle(soundTile?.id);reveal()}
    }
    private var footer:some View {
        VStack(spacing:7) {
            HStack {Circle().fill(.red).frame(width:7,height:7);Text("LIVE").font(.caption.bold());Spacer()}
            HStack {
                Button {embed.silenced = !controls.muted;controls.setMuted(embed.silenced,soundTile?.id);reveal()} label: {Image(systemName:controls.muted || controls.volume==0 ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width:28,height:28)}.accessibilityLabel("Mute or unmute")
                Slider(value:Binding(get:{controls.muted ? 0 : controls.volume},set:{embed.silenced = $0 == 0;controls.setVolume($0,soundTile?.id);reveal()}),in:0...1).frame(width:110).controlSize(.small).accessibilityLabel("Volume")
                Spacer()
                if let tile=soundTile,let current=tile.current,tile.streams.count>1 {Text("Stream \(current.streamNo) of \(tile.streams.count)").foregroundStyle(.white.opacity(0.7))}
            }.font(.caption)
        }.buttonStyle(.plain).foregroundStyle(.white).tint(.white).padding(16)
        .background(LinearGradient(colors:[.clear,.black.opacity(0.88)],startPoint:.top,endPoint:.bottom))
    }
    /// The "…" card, laid out like the player's Playback menu: every stream with its language and
    /// quality, the current one checked.
    private func streamOptions(_ tile:LiveEmbed.Tile)->some View {
        VStack(alignment:.leading,spacing:2) {
            Text("STREAMS").font(.system(size:10,weight:.semibold)).tracking(0.6).foregroundStyle(BB.faint).padding(.horizontal,10).padding(.top,6).padding(.bottom,4)
            if tile.streams.isEmpty {Text("No streams yet.").font(.system(size:13)).foregroundStyle(BB.faint).padding(10)}
            ForEach(tile.streams,id:\.embedUrl) {stream in
                BBChoiceRow(title:"Stream \(stream.streamNo)"+(stream.hd == true ? " · HD" : ""),detail:([stream.language,stream.viewers.map {"\($0) watching"},tile.failed.contains(stream.embedUrl) ? "Didn’t work" : nil].compactMap {$0}).joined(separator:" · "),selected:tile.current==stream) {embed.choose(stream,for:tile.id);options=false;reveal()}
            }
            Rectangle().fill(BB.hairline).frame(height:0.5).padding(.vertical,5).padding(.horizontal,-6)
            HStack(spacing:10) {
                Image(systemName:"arrow.triangle.2.circlepath").font(.system(size:13)).foregroundStyle(BB.faint).frame(width:18)
                VStack(alignment:.leading,spacing:1) {Text("Switches automatically").font(.system(size:13,weight:.medium));Text("When a stream is offline, frozen or ended").font(.system(size:11)).foregroundStyle(BB.faint)}
            }.padding(.horizontal,8).frame(height:44)
        }.padding(6).frame(width:300)
    }
    // Preserve each WebKit surface when a game is added, removed, or expanded.
    private func layout(in size:CGSize)->some View {
        let tiles=embed.tiles
        return ZStack(alignment:.topLeading) {
            ForEach(tiles) { tile in
                let i=tiles.firstIndex(where:{$0.id==tile.id}) ?? 0
                let big=expanded==tile.id
                let rect=MatchLayout.tile(i, count:big ? 1 : tiles.count, size:size)
                let hidden=expanded != nil && !big
                MacLiveTile(tile:tile,multi:multi,hasSound:embed.audio==tile.id,expanded:big) {
                    embed.audio=tile.id
                    expanded=big ? nil : tile.id
                }
                .frame(width:rect.width,height:rect.height).offset(x:rect.minX,y:rect.minY)
                .opacity(hidden ? 0:1).allowsHitTesting(!hidden).accessibilityHidden(hidden)
            }
        }.frame(width:size.width,height:size.height,alignment:.topLeading)
    }
}


/// One match in the player. In multiview it gets a slim bar: teams, stream, sound, make big, close.
private struct MacLiveTile:View {
    let tile:LiveEmbed.Tile
    let multi:Bool
    let hasSound:Bool
    let expanded:Bool
    let toggleSize:()->Void
    @ObservedObject private var embed=LiveEmbed.shared
    @State private var hover=false
    var body:some View {
        ZStack(alignment:.top) {
            Color.black
            if let stream=tile.current,let url=URL(string:stream.embedUrl) {
                EmbedWebView(url:url,muted:embed.silenced || (multi && !hasSound),tileID:tile.id) {reason in embed.failover(tile.id,reason:reason)}.id(stream.embedUrl)
            } else if tile.exhausted {
                VStack(spacing:10) {
                    MacBadges(match:tile.match,size:multi ? 36 : 56)
                    Text("None of the \(tile.streams.count) streams are working right now").font(.system(size:multi ? 14 : 17,weight:.semibold)).multilineTextAlignment(.center)
                    Text("They were offline, stalled or ended. Streams often come back within a few minutes.").font(.system(size:12)).foregroundStyle(BB.faint).multilineTextAlignment(.center)
                    HStack(spacing:8) {Button("Try Again") {embed.retry(tile.id)}.buttonStyle(BBSoftButton());Button("Find New Streams") {Task {await embed.refresh(tile.id)}}.buttonStyle(BBSoftButton())}.padding(.top,4)
                }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            else if tile.loading {ProgressView().controlSize(.large).frame(maxWidth:.infinity,maxHeight:.infinity)}
            else {
                VStack(spacing:10) {
                    MacBadges(match:tile.match,size:multi ? 40 : 64)
                    Text(tile.match.title).font(.system(size:multi ? 15 : 20,weight:.bold)).multilineTextAlignment(.center)
                    Text(tile.match.live ? "No streams are up for this match right now." : "Starts \(tile.match.start.formatted(date:.omitted,time:.shortened)). Streams usually appear shortly before kick-off.").font(.system(size:12)).foregroundStyle(BB.faint).multilineTextAlignment(.center)
                    Button("Check Again") {Task {await embed.refresh(tile.id)}}.buttonStyle(BBSoftButton()).padding(.top,4)
                }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            if multi {bar.opacity(hover || tile.current == nil ? 1 : 0).allowsHitTesting(hover || tile.current == nil)}
            if let notice=tile.notice {
                Text(notice).font(.system(size:12,weight:.medium)).foregroundStyle(.white).padding(.horizontal,12).frame(height:30)
                    .background(BB.menuFill.opacity(0.95),in:Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.12),lineWidth:0.5))
                    .frame(maxHeight:.infinity,alignment:.bottom).padding(.bottom,18).transition(.opacity)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius:multi ? 12 : 0,style:.continuous))
        .overlay {if multi {RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(hasSound ? Theme.accent : .white.opacity(0.08),lineWidth:hasSound ? 2 : 0.5)}}
        .onHover {hover=$0}
        .animation(.easeOut(duration:0.15),value:hover)
    }
    private var bar:some View {
        HStack(spacing:8) {
            MacBadges(match:tile.match,size:16)
            Text(tile.match.title).font(.system(size:12,weight:.semibold)).lineLimit(1)
            Spacer(minLength:6)
            if tile.streams.count>1,let current=tile.current {
                BBMenuButton(help:"Choose a stream",width:240,items:{tile.streams.map {stream in .button(stream.label,detail:stream.viewers.map {"\($0)"},checked:stream==current) {embed.choose(stream,for:tile.id)}}}) {_ in
                    Text("Stream \(current.streamNo)").font(.system(size:11,weight:.semibold)).padding(.horizontal,8).frame(height:24).background(.white.opacity(0.14),in:Capsule())
                }
            }
            barButton(hasSound ? "speaker.wave.2.fill" : "speaker.slash",hasSound ? "Has the sound" : "Play this one's sound",tint:hasSound ? Theme.accentSoft : .white) {embed.audio=tile.id}
            barButton(expanded ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right",expanded ? "Return to grid":"Expand match",toggleSize)
            barButton("xmark","Close this match") {embed.remove(tile.id)}
        }.foregroundStyle(.white).padding(.horizontal,10).frame(height:38)
        .background(LinearGradient(colors:[.black.opacity(0.85),.black.opacity(0)],startPoint:.top,endPoint:.bottom))
    }
    private func barButton(_ icon:String,_ help:String,tint:Color = .white,_ action:@escaping ()->Void)->some View {
        Button(action:action) {Image(systemName:icon).font(.system(size:11,weight:.semibold)).foregroundStyle(tint).frame(width:26,height:24).background(.white.opacity(0.12),in:Capsule())}
            .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}
