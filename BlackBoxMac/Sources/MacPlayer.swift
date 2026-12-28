import Foundation

enum DesktopPlayerLayout {
    static func videoSize(in available:CGSize,source:CGSize,fill:Bool)->CGSize {
        guard source.width>0,source.height>0 else {return available}
        let ratio=fill ? max(available.width/source.width,available.height/source.height) : min(available.width/source.width,available.height/source.height)
        return CGSize(width:source.width*ratio,height:source.height*ratio)
    }
    static func controlsSize(in available:CGSize,source:CGSize,fill:Bool)->CGSize {
        let image=videoSize(in:available,source:source,fill:fill)
        return CGSize(width:min(image.width,available.width),height:min(image.height,available.height))
    }
}
#if !BLACKBOX_GEOMETRY_TEST
import SwiftUI
import AppKit
import VLCKit
import AVKit
import Combine

final class PassiveDesktopVideo:NSView {
    override func hitTest(_ point:NSPoint) -> NSView? {nil}
}
// VLC holds onto its original rendering view. Move that same view between
// hosts rather than replacing its drawable while the decoder is running.
final class DesktopVideoAttachment:ObservableObject {
    let view=PassiveDesktopVideo()
    func mount(in host:PassiveDesktopVideo,controller:PlayerController) {
        if view.superview !== host {
            view.removeFromSuperview();view.frame=host.bounds;view.autoresizingMask=[.width,.height];host.addSubview(view)
        }
        if (controller.player.drawable as? NSView) !== view {controller.player.drawable=view}
    }
}
struct DesktopVideoSurface:NSViewRepresentable {
    @ObservedObject var controller:PlayerController
    let surface:DesktopVideoAttachment
    var attach=true
    func makeNSView(context:Context) -> PassiveDesktopVideo {
        let host=PassiveDesktopVideo();host.wantsLayer=true;host.layer?.backgroundColor=NSColor.black.cgColor
        if attach {surface.mount(in:host,controller:controller)};return host
    }
    func updateNSView(_ host:PassiveDesktopVideo,context:Context) {
        if attach {surface.mount(in:host,controller:controller)}
    }
}

private final class FloatingVideoPanel:NSPanel {
    override var canBecomeKey:Bool {true}
}
private struct MiniPlayerDragSurface:NSViewRepresentable {
    final class DragView:NSView {
        override func mouseDown(with event:NSEvent) {window?.performDrag(with:event)}
    }
    func makeNSView(context:Context)->DragView {DragView()}
    func updateNSView(_ view:DragView,context:Context) {}
}
// Share VLC's rendering view to preserve the decoder, buffer and selected tracks.
// Native AVKit PiP would require an AVPlayerLayer or decoded sample-buffer bridge.
@MainActor private final class MiniPlayerWindow:NSObject,ObservableObject,NSWindowDelegate {
    private var panel:NSPanel?
    private var restore:(()->Void)?
    private var keyMonitor:Any?
    func open(controller:PlayerController,surface:DesktopVideoAttachment,title:String,live:Bool,screen:NSScreen?,restore:@escaping ()->Void) {
        guard panel==nil else {panel?.orderFront(nil);return}
        self.restore=restore
        let panel=FloatingVideoPanel(contentRect:NSRect(x:0,y:0,width:420,height:236),styleMask:[.borderless,.resizable],backing:.buffered,defer:false)
        panel.title=title
        panel.isReleasedWhenClosed=false;panel.hidesOnDeactivate=false;panel.level = .floating
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];panel.isMovableByWindowBackground=true
        panel.minSize=NSSize(width:280,height:158);panel.backgroundColor = .clear;panel.isOpaque=false;panel.hasShadow=true
        panel.contentAspectRatio=controller.videoSize.width>0 ? controller.videoSize : CGSize(width:16,height:9)
        let host=NSHostingView(rootView:MiniPlayerView(controller:controller,surface:surface,live:live,restore:{[weak self] in self?.dismiss(restoring:true)}).preferredColorScheme(.dark))
        // Hover controls must not determine the floating window's intrinsic size.
        host.sizingOptions=[];host.frame=NSRect(x:0,y:0,width:420,height:236);host.autoresizingMask=[.width,.height]
        host.wantsLayer=true;host.layer?.cornerRadius=12;host.layer?.masksToBounds=true
        panel.contentView=host
        if let frame=(screen ?? NSScreen.main)?.visibleFrame {panel.setFrameOrigin(NSPoint(x:frame.maxX-440,y:frame.minY+24))}
        panel.delegate=self;self.panel=panel
        keyMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) {[weak self,weak controller] event in
            guard let self,event.window===self.panel,let controller else {return event}
            switch event.keyCode {
            case 49:controller.toggle();return nil
            case 123:if !live {controller.seek(controller.seconds-10)};return nil
            case 124:if !live {controller.seek(controller.seconds+10)};return nil
            case 53:self.dismiss(restoring:true);return nil
            default:return event
            }
        }
        panel.makeKeyAndOrderFront(nil)
    }
    func dismiss(restoring:Bool=false) {
        let callback=restore;restore=nil
        if let keyMonitor {NSEvent.removeMonitor(keyMonitor)};keyMonitor=nil
        panel?.delegate=nil;panel?.close();panel=nil
        if restoring {callback?()}
    }
    func windowWillClose(_ notification:Notification) {dismiss(restoring:true)}
}
private struct MiniPlayerView:View {
    @ObservedObject var controller:PlayerController
    let surface:DesktopVideoAttachment
    let live:Bool
    let restore:()->Void
    @State private var hovered=false
    var body:some View {
        ZStack {
            Color.black
            GeometryReader {geometry in
                DesktopVideoSurface(controller:controller,surface:surface).frame(width:geometry.size.width,height:geometry.size.height).allowsHitTesting(false)
            }.ignoresSafeArea()
            MiniPlayerDragSurface().accessibilityHidden(true)
            if hovered || !controller.playing {
                VStack {
                    HStack {
                        Button(action:restore) {Image(systemName:"xmark").frame(width:34,height:34).contentShape(Rectangle())}.help("Close mini-player").accessibilityLabel("Close mini-player")
                        Spacer()
                        Button(action:restore) {Image(systemName:"arrow.up.left.and.arrow.down.right").frame(width:34,height:34).contentShape(Rectangle())}.help("Return to player").accessibilityLabel("Return to player")
                    }
                    Spacer()
                }.padding(12).buttonStyle(.plain).foregroundStyle(.white).shadow(color:.black.opacity(0.8),radius:2,y:1)
                    HStack(spacing:24) {
                        if !live {Button {controller.seek(controller.seconds-10)} label: {Image(systemName:"gobackward.10")}.accessibilityLabel("Back 10 seconds")}
                        Button {controller.toggle()} label: {Image(systemName:controller.playing ? "pause.fill" : "play.fill")}.accessibilityLabel(controller.playing ? "Pause" : "Play")
                        if !live {Button {controller.seek(controller.seconds+10)} label: {Image(systemName:"goforward.10")}.accessibilityLabel("Forward 10 seconds")}
                    }.font(.title2).padding(12)
                    .buttonStyle(.plain).foregroundStyle(.white).shadow(color:.black.opacity(0.8),radius:2,y:1)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).ignoresSafeArea().onHover {hovered=$0}.clipped()
    }
}

@MainActor private final class DesktopScrubPreview:NSObject,ObservableObject,VLCMediaThumbnailerDelegate {
    @Published private(set) var image:CGImage?
    private var task:Task<Void,Never>?
    private var active:VLCMediaThumbnailer?
    private var wanted:(PlayerController,Double)?
    private var activeKey:Int?
    private var activeSource:VLCMedia?
    private var cache:[Int:CGImage]=[:]
    private var showing=false
    private var source:VLCMedia?
    override init() {super.init()}
    func cancel() {showing=false;task?.cancel();wanted=nil;image=nil}
    func request(controller:PlayerController,seconds:Double) {
        showing=true;task?.cancel()
        if source !== controller.player.media {source=controller.player.media;cache.removeAll();image=nil}
        let key=Int(max(0,seconds)/5)
        if let cached=cache[key] {image=cached;wanted=nil;return}
        wanted=(controller,seconds)
        task=Task {try? await Task.sleep(for:.milliseconds(180));guard !Task.isCancelled else {return};startPending()}
    }
    private func startPending() {
        guard active==nil,showing,let (controller,seconds)=wanted,let media=controller.player.media,controller.duration>0 else {return}
        wanted=nil;activeKey=Int(max(0,seconds)/5);activeSource=media
        let thumbnailer=VLCMediaThumbnailer(media:media,andDelegate:self)
        thumbnailer.thumbnailWidth=240;thumbnailer.thumbnailHeight=135;thumbnailer.snapshotPosition=Float(min(0.99,max(0,seconds/controller.duration)))
        active=thumbnailer;thumbnailer.fetchThumbnail()
    }
    nonisolated func mediaThumbnailer(_ mediaThumbnailer:VLCMediaThumbnailer,didFinishThumbnail thumbnail:CGImage) {
        Task {@MainActor [weak self] in guard let self,active===mediaThumbnailer else {return};if source===activeSource,let key=activeKey {if cache.count>=24 {cache.removeAll()};cache[key]=thumbnail;if showing,wanted==nil {image=thumbnail}};active=nil;startPending()}
    }
    nonisolated func mediaThumbnailerDidTimeOut(_ mediaThumbnailer:VLCMediaThumbnailer) {Task {@MainActor [weak self] in guard let self,active===mediaThumbnailer else {return};active=nil;startPending()}}
}

struct MacPlayerScreen:View {
    let request:PlaybackRequest
    @EnvironmentObject private var library:MediaLibrary
    @ObservedObject private var playback=DesktopPlayback.shared
    @StateObject private var controller=PlayerController()
    @StateObject private var surface=DesktopVideoAttachment()
    @State private var speed=1.0
    @State private var selectedAudio:Int32?
    @StateObject private var mini=MiniPlayerWindow()
    @State private var visible=true
    @State private var fill=false
    @State private var hideTask:Task<Void,Never>?
    @State private var lastReveal=Date.distantPast
    @State private var scrubbing=false
    @State private var scrubSeconds=0.0
    @State private var pendingScrubValue=false
    @StateObject private var preview=DesktopScrubPreview()
    @State private var keyMonitor:Any?
    @State private var window:NSWindow?
    @State private var fullScreen=false
    @State private var external:[ExternalSubtitle]=[]
    @State private var recovering=false
    @State private var liveAttempts=0
    @State private var retryLive=true
    @State private var episodeTask:Task<Void,Never>?
    @State private var countdown=0
    @State private var nextEpisode:Episode?
    @State private var cancelledNext=false
    @State private var options=MacScreenRoute.screen.hasPrefix("player-")
    @State private var optionPage=MacScreenRoute.screen=="player-speed" ? "Speed" : ""
    @State private var allLanguages=false
    @State private var languageQuery=""
    @State private var episodesOpen=false
    @State private var metadata:MediaItem?
    @State private var season=1
    @State private var loadingEpisodes=true
    @State private var selectingEpisode=false
    @State private var episodeError:String?
    private var controlsShown:Bool {visible || !controller.playing || controller.failed || options || episodesOpen}
    private var showNextEpisode:Bool {
        !request.isLive && !cancelledNext && nextEpisode != nil &&
            EpisodePrompts.showNext(seconds:controller.seconds,duration:controller.duration,
                ending:controller.skipSegment?.kind == .ending,ended:controller.ended)
    }
    private var episodes:[Episode] {(metadata?.videos ?? request.item?.videos ?? []).filter {($0.season ?? 1)==season}.sorted {($0.episode ?? 0)<($1.episode ?? 0)}}
    private var seasons:[Int] {Array(Set((metadata?.videos ?? request.item?.videos ?? []).map {$0.season ?? 1})).sorted()}
    private var hasEpisodes:Bool {!request.isLive && (request.item?.type=="series" || !(request.item?.videos ?? []).isEmpty)}
    var body:some View {
        ZStack(alignment:.bottom) {
            GeometryReader {geometry in
                let image=videoFrame(geometry.size)
                // Until the stream reports its size, lay controls out for 16:9 so they do not jump.
                let canvas=DesktopPlayerLayout.controlsSize(in:geometry.size,source:controller.videoSize.width>0 ? controller.videoSize : CGSize(width:16,height:9),fill:fill)
                // Keep the header clear of the window buttons when the picture reaches the top edge.
                let titleInset=fullScreen ? 0 : max(0,30-(geometry.size.height-canvas.height)/2)
                ZStack {
                    Color.black
                    DesktopVideoSurface(controller:controller,surface:surface,attach:!playback.miniPlayerActive)
                        .frame(width:image.width,height:image.height).clipped().allowsHitTesting(false)
                    Color.clear.contentShape(Rectangle()).onTapGesture {options=false;reveal()}
                    ZStack {
                        if controlsShown {
                            VStack(spacing:0) {header.padding(.top,titleInset);Spacer(minLength:0);footer}
                            if !scrubbing && (controller.status.isEmpty || controller.failed) {transport}
                            if !controller.status.isEmpty && controller.failed {
                                VStack {
                                    Text(controller.status).lineLimit(2)
                                    if controller.failed {
                                        if request.isLive {
                                            Button(retryLive ? "Stop automatic retries" : "Reconnect") {retryLive.toggle();liveAttempts=0;if !retryLive {controller.status="Automatic retries stopped. Reconnect when ready."};reveal()}
                                        } else {Button("Retry") {controller.retry();reveal()}}
                                    }
                                }
                                    .font(.callout).padding(12).background(.black.opacity(0.7),in:RoundedRectangle(cornerRadius:10)).offset(y:70)
                            }
                        }
                        if !controller.status.isEmpty && !controller.failed {ProgressView().tint(.white).accessibilityLabel("Buffering video").allowsHitTesting(false)}
                        if !controller.failed && !episodesOpen && !options && !scrubbing {
                            VStack(alignment:.trailing,spacing:10) {
                                if !controller.ended, let segment=controller.skipSegment {
                                    Button(segment.prompt) {controller.skipCurrentSegment();reveal()}
                                        .buttonStyle(MacPrimaryButton())
                                }
                                if showNextEpisode, let episode=nextEpisode {
                                    episodeActions(episode:episode,countdown:countdown>0 ? countdown : nil,
                                        loading:selectingEpisode,play:{playNext();reveal()},cancel:{
                                            cancelledNext=true;countdown=0
                                        })
                                }
                            }.padding(.trailing,20).padding(.bottom,controlsShown ? 138 : 20)
                                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
                        }
                    }.frame(width:canvas.width,height:canvas.height)
                        .overlay(alignment:.topTrailing) {
                            if options {BBMenuChrome(above:false) {playbackOptions(height:max(120,min(360,canvas.height-200)))}.padding(.top,58).padding(.trailing,16).onDisappear {optionPage=""}}
                        }
                }.frame(maxWidth:.infinity,maxHeight:.infinity).clipped()
                    .onContinuousHover {phase in if case .active = phase {reveal()}}
            }
            if episodesOpen {episodeDrawer.frame(maxWidth:.infinity).padding(.horizontal,20).padding(.bottom,105).transition(.move(edge:.bottom)).zIndex(5)}
        }.background(.black).background(WindowCapture(window:$window))
            .task {
                await startPlayback()
                #if BLACKBOX_SCRUB_QA
                try? await Task.sleep(for:.seconds(2))
                controller.setPlaying(false);scrubSeconds=35;scrubbing=true;preview.request(controller:controller,seconds:35)
                #endif
                if request.isLive {await monitorLive()}
            }
            .onChange(of:controller.ended) {_,ended in
                if !ended {cancelledNext=false}
            }
            .task(id:controller.ended && showNextEpisode && !options && !episodesOpen && !selectingEpisode && episodeError == nil) {
                countdown=0
                guard controller.ended,showNextEpisode,!options,!episodesOpen,!selectingEpisode,
                      episodeError == nil,library.autoplayNext else {return}
                for value in (1...EpisodePrompts.countdown).reversed() {
                    countdown=value
                    do {try await Task.sleep(for:.seconds(1))} catch {return}
                }
                guard !Task.isCancelled,controller.ended,!cancelledNext else {return}
                playNext()
            }
            .onChange(of:options) {_,_ in reveal()}
            .onChange(of:window) {_,value in fullScreen=value?.styleMask.contains(.fullScreen)==true}
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didEnterFullScreenNotification)) {_ in fullScreen=currentWindow?.styleMask.contains(.fullScreen)==true}
            .onReceive(NotificationCenter.default.publisher(for:NSWindow.didExitFullScreenNotification)) {_ in fullScreen=currentWindow?.styleMask.contains(.fullScreen)==true}
            .onDisappear {
                mini.dismiss();hideTask?.cancel();episodeTask?.cancel()
                if playback.request?.id==request.id {playback.miniPlayerActive=false}
                if let keyMonitor {NSEvent.removeMonitor(keyMonitor)}
                preview.cancel();controller.close()
                #if !BLACKBOX_PLAYER_QA
                Task {await library.flushSync()}
                #endif
            }
    }
    private var header:some View {
        HStack(spacing:12) {
            icon("chevron.left","Back to browsing") {closePlayer()}
            VStack(alignment:.leading,spacing:3) {
                Text(request.item?.name ?? request.title).font(.system(size:19,weight:.semibold)).lineLimit(1)
                if request.item != nil && request.item?.name != request.title {Text(request.title).font(.system(size:14)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)}
            }
            Spacer(minLength:4)
            if hasEpisodes {icon("list.bullet.rectangle","Episodes") {options=false;episodesOpen.toggle();reveal()}}
            icon("pip.enter","Mini-player") {openMini()}
            icon("arrow.up.left.and.arrow.down.right","Toggle fullscreen") {currentWindow?.toggleFullScreen(nil)}
            icon("ellipsis","Playback options") {options.toggle();reveal()}

        }.padding(16).background(LinearGradient(colors:[.black.opacity(0.82),.clear],startPoint:.top,endPoint:.bottom))
    }
    private var transport:some View {
        HStack(spacing:28) {
            if !request.isLive {icon("gobackward.10","Back 10 seconds",size:52,framed:false) {controller.seek(controller.seconds-10);reveal()}}
            icon(controller.playing ? "pause.fill" : "play.fill",controller.playing ? "Pause" : "Play",size:66,framed:false) {controller.toggle();reveal()}
            if !request.isLive {icon("goforward.10","Forward 10 seconds",size:52,framed:false) {controller.seek(controller.seconds+10);reveal()}}
        }
    }
    private var footer:some View {
        VStack(spacing:7) {

            if request.isLive {HStack {Circle().fill(.red).frame(width:7,height:7);Text("LIVE").font(.caption.bold());Spacer()}}
            else {
                ZStack(alignment:.bottom) {
                    Slider(value:Binding(get:{scrubbing ? scrubSeconds : controller.seconds},set:{scrubSeconds=$0;pendingScrubValue=true}),in:0...max(1,controller.duration)) {editing in
                        if editing {if !pendingScrubValue {scrubSeconds=controller.seconds};pendingScrubValue=false;scrubbing=true;preview.request(controller:controller,seconds:scrubSeconds)}
                        else {controller.seek(scrubSeconds);scrubbing=false;pendingScrubValue=false;preview.cancel();reveal()}
                    }.accessibilityLabel("Playback position")
                    if scrubbing {ScrubPreviewBubble(image:preview.image,seconds:scrubSeconds).offset(y:-28).allowsHitTesting(false)}
                }.onChange(of:scrubSeconds) {_,value in if scrubbing {preview.request(controller:controller,seconds:value)}}
                HStack {Text(time(scrubbing ? scrubSeconds : controller.seconds));Spacer();Text("−"+time(max(0,controller.duration-(scrubbing ? scrubSeconds : controller.seconds))))}.font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.8))
            }
            HStack {
                Button {controller.player.audio?.volume = (controller.player.audio?.volume ?? 100) > 0 ? 0 : 100;reveal()} label: {Image(systemName:Double(controller.player.audio?.volume ?? 100) > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill").frame(width:28,height:28)}.accessibilityLabel("Mute or unmute")
                Slider(value:Binding(get:{Double(controller.player.audio?.volume ?? 100)},set:{controller.player.audio?.volume = Int32($0);reveal()}),in:0...100).frame(width:110).controlSize(.small).accessibilityLabel("Volume")
                BBMenuButton(help:"Playback speed",width:130,edge:.top,items:{[.header("Speed")]+[0.75,1.0,1.25,1.5,2.0].map {value in .button("\(value.formatted())×",checked:value==speed) {speed=value;controller.setRate(Float(value));reveal()}}}) {open in
                    Text("\(speed.formatted())×").font(.system(size:13,weight:.semibold)).frame(minWidth:38,minHeight:28).background(.white.opacity(open ? 0.16 : 0),in:RoundedRectangle(cornerRadius:7))
                }
                Spacer()
                if let nextEpisode {icon("forward.end.fill","Play \(nextEpisode.label)",size:40) {playNext()}.disabled(selectingEpisode)}
            }.font(.caption)
        }.buttonStyle(.plain).foregroundStyle(.white).tint(.white).padding(16)
            .background(LinearGradient(colors:[.clear,.black.opacity(0.88)],startPoint:.top,endPoint:.bottom))
    }
    private func icon(_ symbol:String,_ label:String,size:CGFloat=34,framed:Bool=true,action:@escaping ()->Void)->some View {
        Button(action:action) {Image(systemName:symbol).font(.system(size:size*0.48,weight:.medium)).frame(width:size,height:size).contentShape(Rectangle()).background {if framed {Circle().fill(.ultraThinMaterial)}}}
            .buttonStyle(.plain).foregroundStyle(.white).help(label).accessibilityLabel(label)
    }
    // The player's "…" menu (Oct 25 redesign): BlackBox's floating card under the button. The first
    // page lists each setting with its current value; choosing one slides to its choices.
    private var audioName:String {
        let id=selectedAudio ?? controller.player.currentAudioTrackIndex
        return controller.audioTracks.first {$0.id==id && $0.id>=0}.map {SubtitlePolicy.language($0.name)} ?? "Default"
    }
    private func playbackOptions(height:CGFloat)->some View {
        ZStack(alignment:.top) {
            if optionPage.isEmpty {
                VStack(alignment:.leading,spacing:2) {
                    Text("PLAYBACK").font(.system(size:10,weight:.semibold)).tracking(0.6).foregroundStyle(BB.faint).padding(.horizontal,10).padding(.top,6).padding(.bottom,4)
                    optionRow("Subtitles",icon:"captions.bubble",value:controller.subtitleSelection) {optionPage="Subtitles"}
                    optionRow("Audio",icon:"speaker.wave.2",value:audioName) {optionPage="Audio"}
                    if request.localURL == nil && !request.streams.isEmpty {
                        optionRow("Source",icon:"server.rack",value:request.streams.indices.contains(controller.attempt) ? (PlaybackEfficiencyPolicy.resolution(request.streams[controller.attempt]).map {$0==2160 ? "4K" : "\($0)p"} ?? "Stream \(controller.attempt+1)") : "Auto") {optionPage="Source"}
                    }
                    if !request.isLive {optionRow("Start Over",icon:"arrow.counterclockwise",value:"") {controller.restart();options=false;reveal()}}
                    optionRow("Speed",icon:"gauge.with.dots.needle.67percent",value:"\(speed.formatted())×") {optionPage="Speed"}
                    Rectangle().fill(BB.hairline).frame(height:0.5).padding(.vertical,5).padding(.horizontal,-6)
                    Toggle(isOn:$fill) {
                        HStack(spacing:10) {
                            Image(systemName:"arrow.up.left.and.arrow.down.right").font(.system(size:13)).foregroundStyle(BB.faint).frame(width:18)
                            VStack(alignment:.leading,spacing:1) {Text("Fill screen").font(.system(size:13,weight:.medium));Text("Crops the edges").font(.system(size:11)).foregroundStyle(BB.faint)}
                        }
                    }.toggleStyle(BBSwitchStyle()).padding(.horizontal,8).frame(height:44)
                }.transition(.move(edge:.leading).combined(with:.opacity))
            } else {
                VStack(alignment:.leading,spacing:4) {
                    Button {withAnimation(.spring(response:0.28,dampingFraction:0.86)) {optionPage=""}} label: {
                        HStack(spacing:8) {
                            Image(systemName:"chevron.left").font(.system(size:11,weight:.bold)).frame(width:24,height:24).background(.white.opacity(0.08),in:Circle())
                            Text(optionPage).font(.system(size:14,weight:.semibold))
                            Spacer()
                        }.padding(.horizontal,6).padding(.vertical,4).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Back to playback options")
                    Rectangle().fill(BB.hairline).frame(height:0.5).padding(.horizontal,-6)
                    ScrollView {
                        VStack(alignment:.leading,spacing:2) {
                            switch optionPage {
                            case "Subtitles":subtitleOptions
                            case "Audio":
                                if controller.audioTracks.filter({$0.id>=0}).isEmpty {Text("This file has one audio track.").font(.system(size:13)).foregroundStyle(BB.faint).padding(10)}
                                ForEach(controller.audioTracks.filter {$0.id>=0}) {track in
                                    BBChoiceRow(title:track.name,selected:(selectedAudio ?? controller.player.currentAudioTrackIndex)==track.id) {selectedAudio=track.id;controller.setAudio(track.id)}
                                }
                            case "Speed":
                                ForEach([0.75,1.0,1.25,1.5,2.0],id:\.self) {value in
                                    BBChoiceRow(title:value==1 ? "Normal" : "\(value.formatted())×",selected:value==speed) {speed=value;controller.setRate(Float(value));reveal()}
                                }
                            default:
                                ForEach(Array(request.streams.enumerated()),id:\.offset) {index,stream in
                                    BBChoiceRow(title:streamTitle(stream),detail:stream.detail.components(separatedBy:.newlines).first,selected:controller.attempt==index) {controller.selectSource(index);options=false;reveal()}
                                }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,4)
                    }.scrollIndicators(.never).frame(maxHeight:height).fixedSize(horizontal:false,vertical:true)
                }.transition(.move(edge:.trailing).combined(with:.opacity))
            }
        }.padding(6).frame(width:300).clipped().environment(\.colorScheme,.dark)
        .animation(.spring(response:0.28,dampingFraction:0.86),value:optionPage)
    }
    private func optionRow(_ title:String,icon:String,value:String,action:@escaping ()->Void)->some View {
        BBOptionRow(title:title,icon:icon,value:value,action:action)
    }
    private func streamTitle(_ stream:MediaStream)->String {
        let quality=PlaybackEfficiencyPolicy.resolution(stream).map {$0==2160 ? "4K" : "\($0)p"}
        return ([quality,(stream.name ?? "Stream").components(separatedBy:.newlines).first].compactMap {$0}).joined(separator:" · ")
    }
    @ViewBuilder private var subtitleOptions:some View {
        BBChoiceRow(title:"Off",selected:controller.subtitleSelection=="Off") {controller.setSubtitle(-1);controller.subtitleSelection="Off"}
        if let suggested=controller.subtitleSuggestion, suggested != "English", subtitleLanguages.contains(suggested) {
            choice(suggested,selected:controller.subtitleSelection==suggested) {selectSubtitle(suggested)}
        }
        if subtitleLanguages.contains("English") {choice("English",selected:controller.subtitleSelection=="English") {selectSubtitle("English")}}
        else if controller.englishSubtitleSource != nil {BBChoiceRow(title:"Find English subtitles",selected:false) {controller.findEnglishSubtitles();options=false}}
        if controller.subtitleSelection != "Off" && controller.subtitleSelection != "English" && controller.subtitleSelection != controller.subtitleSuggestion {
            choice(controller.subtitleSelection,selected:true) {selectSubtitle(controller.subtitleSelection)}
        }
        if subtitleLanguages.contains(where:{$0 != "English" && $0 != controller.subtitleSuggestion}) {
            BBDisclosure(title:"Other languages",expanded:allLanguages) {
                TextField("Find a language",text:$languageQuery).textFieldStyle(.plain).font(.system(size:13)).padding(.horizontal,10).frame(height:30)
                    .background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).padding(.vertical,4).onExitCommand {options=false}
                ForEach(subtitleLanguages.filter {$0 != "English" && $0 != controller.subtitleSuggestion && (languageQuery.isEmpty || $0.localizedCaseInsensitiveContains(languageQuery))},id:\.self) {language in
                    choice(language,selected:controller.subtitleSelection==language) {selectSubtitle(language)}
                }
            }.padding(.horizontal,10).padding(.vertical,6)
        }
        let language=controller.subtitleSelection=="Off" ? "English" : controller.subtitleSelection
        let embedded=controller.subtitleTracks.filter {$0.id>=0 && SubtitlePolicy.language($0.name)==language}
        let files=external.filter {SubtitlePolicy.language($0.lang)==language}
        if embedded.count+files.count>1 {
            BBDisclosure(title:"Alternate \(language) tracks") {
                ForEach(embedded) {track in choice("Embedded · " + track.name,selected:controller.player.currentVideoSubTitleIndex==track.id) {controller.setSubtitle(track.id);controller.subtitleSelection=language}}
                ForEach(Array(files.enumerated()),id:\.element.id) {index,sub in choice("Subtitle file \(index+1)",selected:false) {controller.externalSubtitle(sub);controller.subtitleSelection=language}}
            }.padding(.horizontal,10).padding(.vertical,6)
        }
    }
    private func choice(_ title:String,selected:Bool,action:@escaping ()->Void)->some View {
        BBChoiceRow(title:title,selected:selected,action:action)
    }
    private var episodeDrawer:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("Episodes").font(.title2.bold())
                if seasons.count>1 {BBSeasonTabs(seasons:seasons,selection:$season)} else {Spacer()}
                icon("xmark","Close episodes") {episodesOpen=false;reveal()}
            }
            if let episodeError {Text(episodeError).font(.callout).foregroundStyle(.orange)}
            if loadingEpisodes {ProgressView().frame(maxWidth:.infinity,minHeight:140)}
            else if episodes.isEmpty {Text("No episodes available").foregroundStyle(.secondary)}
            else {ScrollViewReader {proxy in
                ScrollView(.horizontal) {LazyHStack(alignment:.top,spacing:16) {ForEach(episodes) {episode in episodeRow(episode).id(episode.id)}}.padding(.vertical,3)}.scrollIndicators(.hidden)
                    .onAppear {proxy.scrollTo(request.videoID,anchor:.center)}
            }}
        }.padding(20).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:18)).overlay {RoundedRectangle(cornerRadius:18).stroke(.white.opacity(0.12))}
    }
    private func episodeRow(_ episode:Episode)->some View {
        Button {selectEpisode(episode)} label: {
            VStack(alignment:.leading,spacing:7) {
                ZStack(alignment:.bottomTrailing) {
                    AsyncImage(url:URL(string:episode.thumbnail ?? metadata?.background ?? "")) {image in image.resizable().scaledToFill()} placeholder: {ZStack {Theme.surface;Image(systemName:"play.rectangle").foregroundStyle(.secondary)}}.frame(width:210,height:118).clipped().clipShape(RoundedRectangle(cornerRadius:10))
                    if DownloadStore.shared.ready(episode.id) != nil {Image(systemName:"arrow.down.circle.fill").padding(8)}
                }
                Text("EPISODE \(episode.episode ?? 1)").font(.caption2).foregroundStyle(.secondary)
                Text(episode.title ?? episode.label).font(.system(size:14,weight:.semibold)).lineLimit(1)
                Text(episode.id==request.videoID ? "Now playing" : episode.id==nextEpisode?.id ? "Up next" : " ").font(.caption).foregroundStyle(Theme.accent)
            }.frame(width:210,alignment:.leading).padding(8).background(episode.id==request.videoID ? .white.opacity(0.09) : .clear,in:RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(selectingEpisode)
    }
    private func startPlayback() async {
        #if BLACKBOX_PLAYER_QA
        controller.begin(request,resume:0,progress:{_,_ in});controller.player.audio?.isMuted=true
        metadata=request.item;loadingEpisodes=false
        external=["English","French","Japanese","Spanish","Korean","German","Portuguese","Italian","Arabic","Greek","Finnish","Polish","Swedish","Vietnamese"].enumerated().map {ExternalSubtitle(id:"fixture-\($0.offset)",lang:$0.element,url:"https://example.invalid/subtitle")}
        #else
        let owner = library.scope
        controller.begin(request,resume:request.startOver ? 0 : library.resume(request.videoID),scope:owner) {seconds,duration in
            guard library.scope == owner else {return}
            library.progress(videoID:request.videoID,seconds:seconds,duration:duration)
        }
        #endif
        installKeys();reveal()
        if let item=request.item,!request.isLive {
            #if !BLACKBOX_PLAYER_QA
            metadata=(try? await library.metadata(item)) ?? item
            guard !Task.isCancelled else {return}
            loadingEpisodes=false
            #endif
            let data=metadata ?? item
            nextEpisode=EpisodePolicy.next(in:data,after:request.videoID)
            season=data.videos?.first(where:{$0.id==request.videoID})?.season ?? seasons.first ?? 1
            #if !BLACKBOX_PLAYER_QA
            for addon in library.addons where addon.manifest.supports("subtitles",type:item.type,videoID:request.videoID) {
                let subtitles=(try? await library.api.subtitles(addon:addon,type:item.type,videoID:request.videoID)) ?? []
                guard !Task.isCancelled else {return};external += subtitles
            }
            #endif
        } else {loadingEpisodes=false}
    }
    private func openMini() {
        options=false;episodesOpen=false;hideTask?.cancel();playback.miniPlayerActive=true
        let main=currentWindow
        mini.open(controller:controller,surface:surface,title:request.item?.name ?? request.title,live:request.isLive,screen:main?.screen) {
            playback.miniPlayerActive=false;main?.makeKeyAndOrderFront(nil);reveal()
        }
    }
    private func closePlayer() {
        mini.dismiss();playback.miniPlayerActive=false
        if currentWindow?.styleMask.contains(.fullScreen)==true {currentWindow?.toggleFullScreen(nil)}
        playback.request=nil
    }
    private var currentWindow:NSWindow? {window ?? NSApp.keyWindow}
    private var subtitleLanguages:[String] {Array(Set(controller.subtitleTracks.filter {$0.id>=0}.map {SubtitlePolicy.language($0.name)}+external.map {SubtitlePolicy.language($0.lang)})).sorted()}
    private func selectSubtitle(_ language:String) {
        if let track=controller.subtitleTracks.filter({$0.id>=0 && SubtitlePolicy.language($0.name)==language}).min(by:{SubtitlePolicy.priority($0.name)<SubtitlePolicy.priority($1.name)}) {controller.setSubtitle(track.id)}
        else if let subtitle=external.first(where:{SubtitlePolicy.language($0.lang)==language}) {controller.externalSubtitle(subtitle)}
        controller.subtitleSelection=language
    }
    private func videoFrame(_ available:CGSize) -> CGSize {
        DesktopPlayerLayout.videoSize(in:available,source:controller.videoSize,fill:fill)
    }
    // Keep VLC's video track and drawable alive across hiding, occlusion and
    // fullscreen transitions. Disabling the track destroys the displayed frame;
    // restoring it while paused cannot decode a replacement until playback resumes.
    private func reveal() {
        let now=Date();guard !visible || now.timeIntervalSince(lastReveal)>0.5 else {return};lastReveal=now
        visible=true;hideTask?.cancel();hideTask=Task {@MainActor in
            try? await Task.sleep(for:.seconds(3));guard !Task.isCancelled else {return}
            if controller.playing,!options,!episodesOpen,!scrubbing {visible=false}
        }
    }
    private func installKeys() {
        keyMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) {event in
            guard !playback.miniPlayerActive,event.window===currentWindow,!(currentWindow?.firstResponder is NSTextView) else {return event}
            if options {if event.keyCode==53 {options=false;return nil};return event}
            switch event.keyCode {
            case 49:controller.toggle();reveal();return nil
            case 123:if !request.isLive {controller.seek(controller.seconds-10)};reveal();return nil
            case 124:if !request.isLive {controller.seek(controller.seconds+10)};reveal();return nil
            case 3:currentWindow?.toggleFullScreen(nil);return nil
            case 53:
                if options {options=false} else if episodesOpen {episodesOpen=false} else if currentWindow?.styleMask.contains(.fullScreen)==true {currentWindow?.toggleFullScreen(nil)} else {closePlayer()}
                return nil
            default:return event
            }
        }
    }
    private func playNext() {if let nextEpisode {selectEpisode(nextEpisode)}}
    private func selectEpisode(_ episode:Episode) {
        guard episode.id != request.videoID,!selectingEpisode,let item=metadata ?? request.item else {return}
        countdown=0;episodeError=nil;selectingEpisode=true;episodesOpen=false
        episodeTask=Task {@MainActor in
            defer {selectingEpisode=false}
            do {
                #if BLACKBOX_PLAYER_QA
                if let url=request.localURL {playback.play(PlaybackRequest(title:episode.label,videoID:episode.id,streams:[],localURL:url,item:item))};return
                #else
                let local=DownloadStore.shared.ready(episode.id).flatMap {DownloadStore.shared.localURL($0)}
                let streams=local==nil ? StreamPolicy.candidates(try await library.streams(item,videoID:episode.id)) : []
                try Task.checkCancellation()
                guard local != nil || !streams.isEmpty else {throw AppFailure(message:"No playable streams for this episode. Try another episode or source.")}
                library.remember(item,videoID:episode.id,label:episode.label)
                playback.play(PlaybackRequest(title:episode.label,videoID:episode.id,streams:streams,localURL:local,item:item))
                #endif
            } catch is CancellationError {} catch {episodeError=error.localizedDescription}
        }
    }
    private func monitorLive() async {
        var healthySeconds=0
        while !Task.isCancelled {
            if retryLive && (controller.failed || controller.ended) {healthySeconds=0;await recoverLive()}
            else if controller.playing {healthySeconds+=1;if healthySeconds>=30 {liveAttempts=0}}
            else {healthySeconds=0}
            do {try await Task.sleep(for:.seconds(1))} catch {return}
        }
    }
    private func recoverLive() async {
        guard !recovering,retryLive,let item=request.item else {return}
        recovering=true;defer {recovering=false};liveAttempts+=1
        controller.failed=true
        controller.status="Reconnecting live channel…"
        do {try await Task.sleep(for:.seconds(LiveRecoveryPolicy.delay(attempt:liveAttempts)))} catch {return}
        guard !Task.isCancelled,retryLive else {return}
        let items=request.liveItems.isEmpty ? [item] : request.liveItems
        // Rotate the grouped variants on renewal so a dead preferred feed cannot monopolize retries.
        let offset=(liveAttempts-1)%items.count
        let rotated=Array(items.dropFirst(offset))+Array(items.prefix(offset))
        let streams=await library.sportsStreams(rotated)
        guard !Task.isCancelled,retryLive else {return}
        if streams.isEmpty {
            controller.status="Channel unavailable. Retrying shortly…";controller.failed=true
        } else {
            controller.begin(PlaybackRequest(title:request.title,videoID:request.videoID,streams:streams,item:item,liveItems:items),resume:0,progress:{_,_ in})
        }
    }
    private func time(_ value:Double) -> String {let seconds=Int(max(0,value));return String(format:"%d:%02d",seconds/60,seconds%60)}
}

#if BLACKBOX_PLAYER_QA
struct MacPlayerQARoot:View {
    @ObservedObject var playback=DesktopPlayback.shared
    var body:some View {
        ZStack {
            Theme.background
            Text("Browsing while the mini-player plays").font(.title)
            if let request=playback.request {MacPlayerScreen(request:request).id(request.id).opacity(playback.miniPlayerActive ? 0 : 1).allowsHitTesting(!playback.miniPlayerActive).accessibilityHidden(playback.miniPlayerActive).ignoresSafeArea()}
        }.task {
            if let url=Bundle.main.url(forResource:"Demo",withExtension:"mkv") {
                let videos=(1...12).map {Episode(id:"qa:\($0)",title:"Public fixture \($0)",season:$0>6 ? 2 : 1,episode:$0>6 ? $0-6 : $0)}
                let item=MediaItem(id:"qa-series",type:"series",name:"Public playback verification",videos:videos)
                playback.play(PlaybackRequest(title:videos[0].label,videoID:videos[0].id,streams:[],localURL:url,item:item))
            }
        }
    }
}
#endif
final class WindowProbe:NSView {
    var didMove:((NSWindow?)->Void)?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            window.titlebarAppearsTransparent=true
            window.styleMask.insert(.resizable)
            window.collectionBehavior.remove(.fullScreenAuxiliary)
            window.collectionBehavior.insert(.fullScreenPrimary)
        }
        DispatchQueue.main.async {[weak self] in self?.didMove?(self?.window)}
    }
}
struct WindowCapture:NSViewRepresentable {
    @Binding var window:NSWindow?
    func makeNSView(context:Context) -> WindowProbe {let view=WindowProbe();view.didMove={self.window=$0};return view}
    func updateNSView(_ view:WindowProbe,context:Context) {view.didMove={self.window=$0}}
}


/// A row on the player menu's first page: icon, name, its current value and a chevron.
private struct BBOptionRow:View {
    var title:String
    var icon:String
    var value:String
    var action:()->Void
    @State private var hover=false
    var body:some View {
        Button(action:action) {
            HStack(spacing:10) {
                Image(systemName:icon).font(.system(size:13)).foregroundStyle(hover ? .white : BB.faint).frame(width:18)
                Text(title).font(.system(size:13,weight:.medium))
                Spacer(minLength:8)
                Text(value).font(.system(size:12)).foregroundStyle(BB.faint).lineLimit(1)
                Image(systemName:"chevron.right").font(.system(size:10,weight:.bold)).foregroundStyle(.white.opacity(0.3))
            }.foregroundStyle(.white).padding(.horizontal,8).frame(height:36)
            .background(hover ? Color.white.opacity(0.08) : .clear,in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover {hover=$0}
    }
}
#endif
