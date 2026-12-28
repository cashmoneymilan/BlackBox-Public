import SwiftUI
import WebKit
import Vision
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// Live (Oct 25, Milan: the channel directory "never worked for me" and didn't look good). Real
// fixtures with their streams played in a built-in web player (they're embed pages, not files).
// Oct 28: streamed.pk closed ("We are no longer operating Streamed"); listings now come from
// ppv.st's public feed, the replacement streamed.pk itself recommended as most reliable.
struct StreamedMatch:Identifiable,Hashable {
    struct Team:Hashable {var name:String;var badge:String?}
    struct Teams:Hashable {var home:Team?;var away:Team?}
    var id:String
    var title:String
    var category:String
    /// Start in milliseconds since 1970; 0 for round-the-clock channels.
    var date:Double
    var end:Double=0
    var poster:String?
    var popular:Bool?
    var teams:Teams?=nil
    /// The competition or channel label, e.g. "Serie A" or "24/7 channel".
    var tag:String?=nil
    var alwaysLive=false
    /// Every player page for this event, the main one first.
    var embeds:[StreamedStream]=[]
    var start:Date {Date(timeIntervalSince1970:date/1000)}
    var live:Bool {alwaysLive || (date>0 && start<=Date() && Date().timeIntervalSince1970*1000<(end>0 ? end : date+3*3600*1000))}
    // Match on a whole club name so that e.g. two teams from the same city stay distinct.
    var followOptions:[String] {
        let names = [teams?.home?.name, teams?.away?.name].compactMap {$0}
        if !names.isEmpty {return names}
        if !alwaysLive {
            for separator in [" vs. "," vs "," v "," @ "," at "," – "," - "] {
                if let boundary = title.range(of:separator, options:.caseInsensitive) {
                    let sides = [title[..<boundary.lowerBound], title[boundary.upperBound...]].map {$0.trimmingCharacters(in:.whitespacesAndNewlines)}
                    if sides.allSatisfy({!$0.isEmpty}) {return sides}
                }
            }
        }
        return [title]
    }
    var fixtureKey:String {alwaysLive ? "station|\(id)|\(title.lowercased())" : "match|\(id)|\(date)"}
    var sportName:String {[StreamedAPI.sports.first {$0.0==category}?.1 ?? category.capitalized,tag].compactMap {$0}.filter {!$0.isEmpty && $0 != "Other"}.joined(separator:" · ")}
}
struct StreamedStream:Codable,Hashable {
    var id:String
    var streamNo:Int
    var language:String?
    var hd:Bool?
    var embedUrl:String
    var source:String
    var viewers:Int?
    var label:String {(["Stream \(streamNo)",source.isEmpty ? nil : source].compactMap {$0}).joined(separator:" · ")}
}
enum StreamedAPI {
    static let base=URL(string:"https://api.ppv.st")!
    static let site="https://ppv.st/"
    static let sports:[(String,String)]=[("all","All"),("football","Football"),("basketball","Basketball"),("american-football","NFL"),("hockey","Hockey"),("fight","Fights"),("motor-sports","Motor"),("tennis","Tennis"),("baseball","Baseball"),("cricket","Cricket"),("other","Other")]
    private static let session:URLSession={let c=URLSessionConfiguration.default;c.timeoutIntervalForRequest=15;c.requestCachePolicy = .reloadIgnoringLocalCacheData;return URLSession(configuration:c)}()
    private struct Feed:Decodable {
        struct Category:Decodable {var category:String;var streams:[Event]}
        struct Event:Decodable {
            struct Sub:Decodable {var id:Int;var source_tag:String?;var locale:String?;var iframe:String?}
            var id:Int;var name:String;var tag:String?;var source_tag:String?;var poster:String?
            var starts_at:Double;var ends_at:Double;var always_live:Int?;var locale:String?
            var category_name:String?;var iframe:String?;var substreams:[Sub]?;var viewers:String?
        }
        var streams:[Category]
    }
    /// ppv.st's category names onto BlackBox's sport chips.
    static func sport(_ name:String)->String {
        let n=name.lowercased()
        if n=="football" || n.contains("soccer") {return "football"}
        if n.contains("american football") {return "american-football"}
        if n.contains("basketball") {return "basketball"}
        if n.contains("hockey") {return "hockey"}
        if n.contains("baseball") {return "baseball"}
        if n.contains("cricket") {return "cricket"}
        if n.contains("tennis") {return "tennis"}
        if n.contains("motor") || n.contains("racing") || n.contains("f1") {return "motor-sports"}
        if ["fight","wrestling","boxing","mma","ufc","combat"].contains(where:{n.contains($0)}) {return "fight"}
        return "other"
    }
    /// Every listed event: what's on now, what's coming, and round-the-clock channels.
    static func events() async throws -> [StreamedMatch] {
        let (data,response)=try await session.data(from:base.appendingPathComponent("api/streams"))
        guard (response as? HTTPURLResponse)?.statusCode==200,let feed=try? JSONDecoder().decode(Feed.self,from:data) else {throw AppFailure(message:"Live listings didn’t load. Try again in a moment.")}
        return feed.streams.flatMap {category in category.streams.compactMap {event->StreamedMatch? in
            let always=event.always_live==1
            let viewers=Int(event.viewers ?? "") ?? 0
            var embeds:[StreamedStream]=[]
            if let main=event.iframe,!main.isEmpty {embeds.append(StreamedStream(id:String(event.id),streamNo:1,language:event.locale,embedUrl:main,source:event.source_tag ?? "",viewers:viewers))}
            for sub in event.substreams ?? [] {if let url=sub.iframe,!url.isEmpty {embeds.append(StreamedStream(id:String(sub.id),streamNo:embeds.count+1,language:sub.locale,embedUrl:url,source:sub.source_tag ?? ""))}}
            guard !embeds.isEmpty else {return nil}
            return StreamedMatch(id:String(event.id),title:event.name,category:sport(event.category_name ?? category.category),date:always ? 0 : event.starts_at*1000,end:always ? 0 : event.ends_at*1000,poster:event.poster,popular:!always && viewers>0,tag:event.tag,alwaysLive:always,embeds:embeds)
        }}
    }
    /// The event's player pages, main one first.
    static func streams(_ match:StreamedMatch) async -> [StreamedStream] {match.embeds}
    static func badge(_ id:String?)->String? {id}
    static func poster(_ path:String?)->String? {path.map {$0.hasPrefix("http") ? $0 : base.absoluteString+$0}}
}

/// The only saved fields are display names and event identities. Never replay an expired embed URL.
@MainActor final class Matchday:ObservableObject {
    static let shared = Matchday()
    private struct Saved:Codable {
        var names = [String]()
        var fixtures = [String]()
        var sound:String?
        var muted = false
    }
    @Published private var saved = Saved()
    private let defaults:UserDefaults
    private(set) var scope:String
    private var key:String {"matchday.v1." + scope}
    init(defaults:UserDefaults = .standard, scope:String = "local") {
        self.defaults = defaults
        self.scope = scope
        activate(scope)
    }
    func activate(_ scope:String) {
        self.scope = scope
        saved = defaults.data(forKey:key).flatMap {try? JSONDecoder().decode(Saved.self,from:$0)} ?? Saved()
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(saved) {defaults.set(data,forKey:key)}
    }
    var names:[String] {saved.names}
    func follows(_ name:String)->Bool {names.contains {$0.localizedCaseInsensitiveCompare(name) == .orderedSame}}
    func follows(_ match:StreamedMatch)->Bool {match.followOptions.contains(where:follows)}
    func toggle(_ name:String) {
        if follows(name) {saved.names.removeAll {$0.localizedCaseInsensitiveCompare(name) == .orderedSame}}
        else {saved.names.append(name)}
        persist()
    }
    func ordered(_ events:[StreamedMatch])->[StreamedMatch] {
        guard !names.isEmpty else {return events}
        return events.filter(follows) + events.filter {!follows($0)}
    }
    func save(_ events:[StreamedMatch],sound:String?,muted:Bool) {
        guard events.count > 1 else {return}
        let keys = events.map(\.fixtureKey)
        if saved.fixtures == keys && saved.sound == sound && saved.muted == muted {return}
        saved.fixtures = keys
        saved.sound = sound
        saved.muted = muted
        persist()
    }
    func restore(_ events:[StreamedMatch])->(events:[StreamedMatch],sound:String?,muted:Bool) {
        let available = saved.fixtures.compactMap {key in events.first {$0.fixtureKey == key && $0.live && !$0.embeds.isEmpty}}
        let sound = available.first {$0.fixtureKey == saved.sound} ?? available.first
        return (available,sound?.fixtureKey,saved.muted)
    }
    @ViewBuilder func actions(_ match:StreamedMatch)->some View {
        ForEach(match.followOptions,id:\.self) { name in
            Button {self.toggle(name)} label: {Label((self.follows(name) ? "Unfollow " : "Follow ") + name,systemImage:self.follows(name) ? "star.slash" : "star")}
        }
    }
    @ViewBuilder var manage:some View {
        ForEach(names,id:\.self) {name in Button("Unfollow " + name) {self.toggle(name)}}
    }
}

@MainActor final class LiveStore:ObservableObject {
    static let shared=LiveStore()
    @Published var live:[StreamedMatch]=[]
    @Published var today:[StreamedMatch]=[]
    @Published var loading=false
    @Published var error:String?
    private var loaded=Date.distantPast
    func keepCurrent() async {
        while !Task.isCancelled {
            await load()
            do {try await Task.sleep(for:.seconds(95))} catch {return}
        }
    }
    func load(force:Bool=false) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--sports-layout-demo") {
            live=["NFL Network", "NHL Network", "Tennis Channel"].enumerated().map { i, name in
                StreamedMatch(id:name,title:name,category:["american-football","hockey","tennis"][i],date:0,alwaysLive:true,embeds:[])
            }
            return
        }
        #endif
        guard force || Date().timeIntervalSince(loaded)>90,!loading else {return}
        loading=true;defer {loading=false}
        do {
            let all=try await StreamedAPI.events()
            // Matches on now (most watched first), then the round-the-clock channels.
            live=all.filter(\.live).sorted {($0.alwaysLive ? 1 : 0,$0.popular == true ? 0 : 1,$0.start)<($1.alwaysLive ? 1 : 0,$1.popular == true ? 0 : 1,$1.start)}
            // "Later Today": the next 24 hours.
            let horizon=Date().addingTimeInterval(24*3600)
            today=all.filter {!$0.live && !$0.alwaysLive && $0.start>Date() && $0.start<horizon}.sorted {$0.start<$1.start}
            error=nil;loaded=Date()
        } catch {self.error=error.localizedDescription}
    }
}

/// The matches being watched, shown over the whole window. Up to four at once (Oct 25, Milan:
/// split screen for sports); one of them has the sound.
@MainActor final class LiveEmbed:ObservableObject {
    struct Tile:Identifiable {
        let id=UUID()
        var match:StreamedMatch
        var streams:[StreamedStream]=[]
        var current:StreamedStream?
        var loading=true
        /// Streams found dead in this session (automatic switching skips them).
        var failed=Set<String>()
        /// A short line over the tile after an automatic switch.
        var notice:String?
        var exhausted:Bool {!streams.isEmpty && streams.allSatisfy {failed.contains($0.embedUrl)}}
    }
    static let shared=LiveEmbed()
    static let limit=4
    @Published var tiles:[Tile]=[]
    @Published var audio:UUID? {didSet {remember()}}
    @Published var silenced=false {didSet {remember()}}
    private let matchday:Matchday
    init(matchday:Matchday?=nil) {self.matchday=matchday ?? .shared}
    private func remember() {
        guard tiles.count>1 else {return}
        matchday.save(tiles.map(\.match),sound:tiles.first {$0.id==audio}?.match.fixtureKey,muted:silenced)
    }
    func openGrid(_ events:[StreamedMatch],restore:Bool) {
        let saved = matchday.restore(events)
        let choices = restore ? saved.events : events.filter {$0.live && !$0.embeds.isEmpty}
        var seen=Set<String>()
        let fresh = choices.filter {seen.insert($0.id).inserted}.prefix(Self.limit).map {Tile(match:$0)}
        guard !fresh.isEmpty else {return}
        close()
        silenced=restore && saved.muted
        tiles=fresh
        audio=(restore ? tiles.first {$0.match.fixtureKey==saved.sound} : nil)?.id ?? tiles.first?.id
        for tile in tiles {load(tile.id)}
    }
    func refresh(_ id:UUID) async {
        guard let key=tiles.first(where:{$0.id==id})?.match.fixtureKey else {return}
        await LiveStore.shared.load(force:true)
        guard let i=tiles.firstIndex(where:{$0.id==id}) else {return}
        guard LiveStore.shared.error==nil, let updated=LiveStore.shared.live.first(where:{$0.fixtureKey==key}) else {
            tiles[i].notice="No new streams available. Try again later."
            return
        }
        tiles[i].match=updated
        tiles[i].notice=nil
        tiles[i].failed=[]
        load(id)
    }
    var match:StreamedMatch? {tiles.first?.match}
    func open(_ match:StreamedMatch) {close();add(match)}
    func add(_ match:StreamedMatch) {
        guard tiles.count<Self.limit,!tiles.contains(where:{$0.match.id==match.id}) else {return}
        let tile=Tile(match:match)
        tiles.append(tile)
        if audio==nil || tiles.count==1 {audio=tile.id}
        remember()
        load(tile.id)
    }
    func load(_ id:UUID) {
        guard let match=tiles.first(where:{$0.id==id})?.match else {return}
        if let i=tiles.firstIndex(where:{$0.id==id}) {tiles[i].loading=true}
        Task {
            let found=await StreamedAPI.streams(match)
            guard let i=tiles.firstIndex(where:{$0.id==id}) else {return}
            tiles[i].streams=found;tiles[i].current=found.first;tiles[i].loading=false
        }
    }
    func choose(_ stream:StreamedStream,for id:UUID) {if let i=tiles.firstIndex(where:{$0.id==id}) {tiles[i].failed.remove(stream.embedUrl);tiles[i].current=stream;tiles[i].notice=nil}}
    /// The tile's stream is dead (Oct 25, Milan: make switching automatic): try the next one it
    /// hasn't tried, or stop on "none are working" when every stream has failed.
    func failover(_ id:UUID,reason:String) {
        guard let i=tiles.firstIndex(where:{$0.id==id}),let current=tiles[i].current else {return}
        tiles[i].failed.insert(current.embedUrl)
        let from="Stream \(current.streamNo)"
        if let next=tiles[i].streams.first(where:{!tiles[i].failed.contains($0.embedUrl)}) {
            tiles[i].current=next
            tiles[i].notice="\(from) \(reason). Switched to stream \(next.streamNo)."
            let noticeID=next.embedUrl
            Task {try? await Task.sleep(for:.seconds(5));if let j=tiles.firstIndex(where:{$0.id==id}),tiles[j].current?.embedUrl==noticeID {tiles[j].notice=nil}}
        } else {
            tiles[i].current=nil;tiles[i].notice=nil
        }
    }
    /// After every stream failed: start over from the best one.
    func retry(_ id:UUID) {if let i=tiles.firstIndex(where:{$0.id==id}) {tiles[i].failed=[];tiles[i].current=tiles[i].streams.first}}
    func remove(_ id:UUID) {
        tiles.removeAll {$0.id==id}
        if audio==id {audio=tiles.first?.id} else {remember()}
    }
    /// Makes this tile the big one (first) in the layout.
    func promote(_ id:UUID) {if let i=tiles.firstIndex(where:{$0.id==id}),i>0 {let tile=tiles.remove(at:i);tiles.insert(tile,at:0)};audio=id}
    func close() {tiles=[];audio=nil;silenced=false}
}

/// Play, pause and volume for the embedded streams, through their <video> elements.
@MainActor final class EmbedControls:ObservableObject {
    static let shared=EmbedControls()
    @Published var paused=false
    @Published var muted=false
    @Published var volume=1.0
    private var views:[UUID:WeakWeb]=[:]
    private struct WeakWeb {weak var view:WKWebView?}
    private var timer:Timer?
    func register(_ view:WKWebView,for id:UUID?) {
        guard let id else {return}
        views[id]=WeakWeb(view:view)
        if timer==nil {timer=Timer.scheduledTimer(withTimeInterval:1,repeats:true) {_ in MainActor.assumeIsolated {EmbedControls.shared.poll()}}}
    }
    private func view(_ id:UUID?)->WKWebView? {id.flatMap {views[$0]?.view}}
    private func poll() {
        guard let id=LiveEmbed.shared.audio ?? LiveEmbed.shared.tiles.first?.id,let view=view(id) else {
            if LiveEmbed.shared.tiles.isEmpty {timer?.invalidate();timer=nil;views=[:]}
            return
        }
        view.evaluateJavaScript("(function(){var v=document.querySelector('video');return v?[v.paused?1:0,v.muted?1:0,v.volume].join(','):''})()") {[weak self] result,_ in
            let parts=((result as? String) ?? "").split(separator:",")
            guard let self,parts.count==3 else {return}
            let paused=parts[0]=="1",muted=parts[1]=="1",volume=Double(parts[2]) ?? 1
            if self.paused != paused {self.paused=paused}
            if self.muted != muted {self.muted=muted}
            if abs(self.volume-volume)>0.01 {self.volume=volume}
        }
    }
    func toggle(_ id:UUID?) {
        view(id)?.evaluateJavaScript("var v=document.querySelector('video');if(v){if(v.paused){v.play()}else{v.pause()}}") {_,_ in}
        paused.toggle()
    }
    /// Media URLs the page is playing: the video's own source, then any playlists or files it fetched.
    func mediaCandidates(_ id:UUID?,completion:@escaping ([String])->Void) {
        guard let view=view(id) else {completion([]);return}
        let script="(function(){var v=document.querySelector('video');var out=[];if(v){out.push(v.currentSrc||'',v.src||'');v.querySelectorAll('source').forEach(function(s){out.push(s.src)})}try{performance.getEntriesByType('resource').forEach(function(e){if(/\\.(m3u8|mp4|m4v|mpd)(\\?|$)/i.test(e.name))out.push(e.name)})}catch(e){}return JSON.stringify(out)})()"
        view.evaluateJavaScript(script) {result,_ in
            let values=(result as? String).flatMap {try? JSONDecoder().decode([String].self,from:Data($0.utf8))} ?? []
            completion(values.filter {!$0.isEmpty})
        }
    }
    func setMuted(_ value:Bool,_ id:UUID?) {view(id)?.evaluateJavaScript("var v=document.querySelector('video');if(v){v.muted=\(value)}") {_,_ in};muted=value}
    func setVolume(_ value:Double,_ id:UUID?) {view(id)?.evaluateJavaScript("var v=document.querySelector('video');if(v){v.muted=\(value==0);v.volume=\(value)}") {_,_ in};volume=value;muted=value==0}
}

/// The embed page. New windows (ad pop-ups) are refused, and the main frame can't be navigated
/// away from the stream's own site.
struct EmbedWebView {
    let url:URL
    /// Multiview: every tile but the one with the sound is muted.
    var muted=false
    /// Lets the player's own play/pause and volume reach this page's video.
    var tileID:UUID?=nil
    /// Called once when the stream is judged dead, with a short reason ("is offline").
    var onDead:((String)->Void)?=nil
    /// Debug screenshot runs start muted (simulator and test playback stay silent).
    nonisolated(unsafe) static var testMuted=false
    func makeCoordinator()->Coordinator {Coordinator(host:url.host ?? "",muted:muted || Self.testMuted,onDead:onDead)}
    @MainActor func makeWebView(_ coordinator:Coordinator)->WKWebView {
        let config=WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback=[]
        config.preferences.javaScriptCanOpenWindowsAutomatically=false
        #if os(iOS)
        // Without this the iPhone hands the video to its own full-screen player.
        config.allowsInlineMediaPlayback=true
        #endif
        // BlackBox draws the controls; hide the site's player chrome, posters and overlays.
        // The video is pinned to the whole view and fitted inside it: sites size their player box for a phone-shaped
        // screen, which cropped the picture on the unfolded Duo (Nov 2).
        let css="video{position:fixed!important;left:0!important;top:0!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;transform:none!important;margin:0!important;z-index:2147483646!important;object-fit:contain!important;background:#000!important}html,body{overflow:hidden!important}body{background:#000!important}.media-control,.media-control-layer,.player-poster,[data-poster],.play-wrapper,.spinner-three-bounce,.seek-time,.dvr-controls,.jw-controls,.jw-display,.jw-display-icon-container,.jw-logo,.jw-dock,.jw-title,.jw-nextup-container,.vjs-control-bar,.vjs-big-play-button,.plyr__controls,.plyr__control--overlaid{display:none!important}"
        let hide="(function(){var s=document.createElement('style');s.textContent='\(css)';(document.head||document.documentElement).appendChild(s);})()"
        config.userContentController.addUserScript(WKUserScript(source:hide,injectionTime:.atDocumentEnd,forMainFrameOnly:false))
        let view=WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate=coordinator;view.uiDelegate=coordinator
        #if os(macOS)
        view.setValue(false,forKey:"drawsBackground")
        #else
        view.isOpaque=false;view.backgroundColor = .black;view.scrollView.backgroundColor = .black
        view.scrollView.isScrollEnabled=false;view.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
        EmbedControls.shared.register(view,for:tileID)
        var request=URLRequest(url:url);request.setValue(StreamedAPI.site,forHTTPHeaderField:"Referer")
        view.load(request)
        return view
    }
    @MainActor fileprivate func update(_ view:WKWebView,_ coordinator:Coordinator) {
        let muted=muted || Self.testMuted
        guard coordinator.muted != muted else {return}
        coordinator.muted=muted
        view.evaluateJavaScript("var v=document.querySelector('video');if(v){v.muted=\(muted);}") {_,_ in}
    }
    @MainActor fileprivate static func dismantle(_ view:WKWebView,_ coordinator:Coordinator) {coordinator.stopWatching();view.stopLoading();view.loadHTMLString("",baseURL:nil)}
    final class Coordinator:NSObject,WKNavigationDelegate,WKUIDelegate {
        let host:String
        var muted:Bool
        let onDead:((String)->Void)?
        init(host:String,muted:Bool,onDead:((String)->Void)?) {self.host=host;self.muted=muted;self.onDead=onDead}
        // Health check (Oct 25): every 8 s after a 15 s grace. Dead = video error, never loads,
        // stops advancing, or a frame whose text reads like an offline/ended card. Checked live
        // on streamed.pk: the frame grab is readable (the video is an MSE blob) and caught
        // "stream offline" and a full-time stats card.
        private var timer:Timer?
        private var strikes=0
        private var lastTime = -1.0
        private var checks=0
        private var reported=false
        static let deadWords=["offline","unavailable","stream down","stream ended","has ended","no signal","signal lost","caída","caida","transmisión caída","fuera del aire","not available","full time"]
        func startWatching(_ webView:WKWebView) {
            guard timer==nil,onDead != nil else {return}
            DispatchQueue.main.asyncAfter(deadline:.now()+15) {[weak self,weak webView] in
                guard let self,webView != nil,self.timer==nil else {return}
                self.timer=Timer.scheduledTimer(withTimeInterval:8,repeats:true) {[weak self,weak webView] _ in
                    MainActor.assumeIsolated {if let webView {self?.check(webView)} else {self?.stopWatching()}}
                }
                if let webView {self.check(webView)}
            }
        }
        func stopWatching() {timer?.invalidate();timer=nil}
        private func report(_ reason:String) {
            guard !reported else {return}
            reported=true;stopWatching();onDead?(reason)
        }
        private func check(_ webView:WKWebView) {
            checks+=1
            let probe="(function(){var v=document.querySelector('video');if(!v)return 'none';return [v.readyState,v.currentTime,v.paused?1:0,v.error?1:0,v.videoWidth].join(',')})()"
            webView.evaluateJavaScript(probe) {[weak self,weak webView] result,_ in
                guard let self,let webView else {return}
                let parts=((result as? String) ?? "none").split(separator:",").map(String.init)
                if parts.first=="none" || parts.count<5 {self.strikes+=1;if self.strikes>=3 {self.report("didn’t load")};return}
                let ready=Int(parts[0]) ?? 0,time=Double(parts[1]) ?? 0,paused=parts[2]=="1",failed=parts[3]=="1",width=Int(parts[4]) ?? 0
                if failed {self.report("stopped with an error");return}
                // A paused video is the viewer's choice, not a dead stream.
                let advancing=paused || time>self.lastTime+0.5
                if ready<2 || width==0 || !advancing {self.strikes+=1} else {self.strikes=0}
                self.lastTime=time
                if self.strikes>=3 {self.report(width==0 || ready<2 ? "stopped loading" : "froze");return}
                // Read the picture every other check: offline and ended cards are playing video too.
                if self.checks % 2 == 1 && width>0 {self.readFrame(webView)}
            }
        }
        private static func cgImage(_ data:Data)->CGImage? {
            #if os(macOS)
            NSImage(data:data)?.cgImage(forProposedRect:nil,context:nil,hints:nil)
            #else
            UIImage(data:data)?.cgImage
            #endif
        }
        private func readFrame(_ webView:WKWebView) {
            let grab="(function(){var v=document.querySelector('video');if(!v||!v.videoWidth)return '';var c=document.createElement('canvas');c.width=480;c.height=270;c.getContext('2d').drawImage(v,0,0,480,270);try{return c.toDataURL('image/jpeg',0.7)}catch(e){return ''}})()"
            webView.evaluateJavaScript(grab) {[weak self] result,_ in
                guard let self,let text=result as? String,let comma=text.firstIndex(of:","),let data=Data(base64Encoded:String(text[text.index(after:comma)...])),
                      let cg=Self.cgImage(data) else {return}
                DispatchQueue.global(qos:.utility).async {
                    let request=VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    try? VNImageRequestHandler(cgImage:cg).perform([request])
                    let words=(request.results ?? []).compactMap {$0.topCandidates(1).first?.string}.joined(separator:" ").lowercased()
                    guard let hit=Self.deadWords.first(where:{words.contains($0)}) else {return}
                    let reason=["full time","has ended","stream ended"].contains(hit) ? "has ended" : "is offline"
                    DispatchQueue.main.async {[weak self] in self?.report(reason)}
                }
            }
        }
        /// The embed's player waits for a click on Play; start it (sound on, muted if WebKit refuses), a few times while it loads.
        func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {
            startWatching(webView)
            #if DEBUG
            if host=="127.0.0.1", ProcessInfo.processInfo.environment["BLACKBOX_GRID_PORT"] != nil {
                for delay in [3.5,8.5] {
                    DispatchQueue.main.asyncAfter(deadline:.now()+delay) {[weak webView] in
                        webView?.evaluateJavaScript("(()=>{let v=document.querySelector('video');if(!v)return [];let c=document.createElement('canvas');c.width=16;c.height=9;let ctx=c.getContext('2d');ctx.drawImage(v,0,0,16,9);let pixels=ctx.getImageData(0,0,16,9).data;return [v.readyState,v.videoWidth,v.currentTime,v.muted,v.paused,v.getVideoPlaybackQuality().totalVideoFrames,v.webkitDecodedFrameCount||0,document.hidden,v.clientWidth,v.clientHeight,pixels.reduce((sum,x,i)=>i%4==3?sum:sum+x,0)]})()") {value,_ in
                            if let frames=value as? [NSNumber] {print("QA local tile",frames)}
                        }
                    }
                }
            }
            #endif
            for delay in [1.0,3.0,6.0] {
                DispatchQueue.main.asyncAfter(deadline:.now()+delay) {[weak webView,weak self] in
                    let muted=self?.muted ?? false
                    webView?.evaluateJavaScript("var v=document.querySelector('video');if(v){v.muted=\(muted);if(v.paused){v.play().catch(function(){v.muted=true;v.play();});}}") {_,_ in}
                }
            }
        }
        func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,for action:WKNavigationAction,windowFeatures:WKWindowFeatures)->WKWebView? {nil}
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping @MainActor (WKNavigationActionPolicy)->Void) {
            let mainFrame=action.targetFrame?.isMainFrame ?? true
            if mainFrame,let target=action.request.url?.host,webView.url != nil,target != host,!target.hasSuffix("."+host) {decisionHandler(.cancel);return}
            decisionHandler(.allow)
        }
    }
}
#if os(macOS)
extension EmbedWebView:NSViewRepresentable {
    func makeNSView(context:Context)->WKWebView {makeWebView(context.coordinator)}
    func updateNSView(_ view:WKWebView,context:Context) {update(view,context.coordinator)}
    static func dismantleNSView(_ view:WKWebView,coordinator:Coordinator) {dismantle(view,coordinator)}
}
#else
extension EmbedWebView:UIViewRepresentable {
    func makeUIView(context:Context)->WKWebView {makeWebView(context.coordinator)}
    func updateUIView(_ view:WKWebView,context:Context) {update(view,context.coordinator)}
    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) {dismantle(view,coordinator)}
}
#endif
