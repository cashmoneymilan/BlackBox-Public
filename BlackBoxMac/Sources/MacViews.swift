import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum MacPage:String,CaseIterable,Identifiable {
    case home="Home",forYou="For You",live="Live",library="Library",downloads="Downloads",search="Search"
    var id:String {rawValue}
    var icon:String {switch self {case .home:return "house";case .forYou:return "person.fill";case .live:return "sportscourt";case .library:return "rectangle.stack";case .downloads:return "arrow.down.circle";case .search:return "magnifyingglass"}}

}
// Native navigation remains above a single full-window browsing canvas.
// Shelves use that canvas's real leading safe area, rather than a reflected
// copy of the detail view beneath the sidebar.
struct MacSidebarInsetKey:EnvironmentKey {static let defaultValue:CGFloat=0}
extension EnvironmentValues {
    var macSidebarInset:CGFloat {
        get {self[MacSidebarInsetKey.self]}
        set {self[MacSidebarInsetKey.self]=newValue}
    }
}
struct MacShelfViewport:ViewModifier {
    @Environment(\.macSidebarInset) private var sidebarInset
    func body(content:Content)->some View {
        content
            .contentMargins(.leading,sidebarInset+28,for:.scrollContent)
            .contentMargins(.trailing,28,for:.scrollContent)
            .padding(.leading,-(sidebarInset+28))
            .padding(.trailing,-28)
            .ignoresSafeArea(.container,edges:.leading)
    }
}
struct MacRoot:View {
    @EnvironmentObject var library:MediaLibrary
    @ObservedObject private var playback=DesktopPlayback.shared
    @ObservedObject private var chatGPT=ChatGPTConnection.shared
    @ObservedObject private var navigation=DesktopNavigation.shared
    @ObservedObject private var downloads=DownloadStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page:MacPage? = ["search":.search,"search-results":.search,"library":.library,"downloads":.downloads,"foryou":.forYou,"live":.live,"live-player":.live][MacScreenRoute.screen] ?? .home
    @State private var sidebarVisible=MacScreenRoute.screen != "sidebar-hidden"
    private var sidebarInset:CGFloat {MacRetroSidebar.inset(expanded:sidebarVisible)}
    @ObservedObject private var embed=LiveEmbed.shared
    private var browsing:Bool {(playback.request == nil || playback.miniPlayerActive) && embed.match == nil}
    private var sidebarSelection:Binding<MacPage?> {
        Binding(get:{navigation.settingsPresented ? nil : page},set:{destination in
            page=destination
            navigation.settingsPresented=false
        })
    }
    @ObservedObject private var homeTaste = TasteStore.shared
    private var accountName:String {
        let email=library.accountEmail.isEmpty ? (chatGPT.connected ? chatGPT.email : "") : library.accountEmail
        return email.isEmpty ? "Account" : email.components(separatedBy:"@").first ?? "Account"
    }
    var body:some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            NavigationStack {
                Group {
                    if MacScreenRoute.screen.hasPrefix("detail"),let show=library.history.first(where:{$0.item.name=="Archer"})?.item ?? library.history.first?.item {MacDetail(item:show)}
                    else if MacScreenRoute.screen=="category" {MacCategoryPage(category:MacCategory.all[4])}
                    else if MacScreenRoute.screen=="icons" {VStack(spacing:40) {ForEach([false,true],id:\.self) {on in HStack(spacing:40) {ForEach([BBIcon.Kind.search,.home,.forYou,.live,.library,.downloads,.sidebar],id:\.self) {BBIcon(kind:$0,selected:on,size:80)}}}}.frame(maxWidth:.infinity,maxHeight:.infinity).background(Theme.background)}
                    else {switch page ?? .home {
                    case .home:MacHome()
                    case .forYou:MacForYou()
                    case .live:MacLive()
                    case .library:MacLibrary(initialTab:"Watchlist")
                    case .downloads:MacLibrary(initialTab:"Downloads")
                    case .search:MacSearch()
                    }}
                }
            }.id(page)
                .safeAreaPadding(.leading,sidebarInset)
                .environment(\.macSidebarInset,sidebarInset)
                .opacity(navigation.settingsPresented ? 0 : 1)
                .allowsHitTesting(!navigation.settingsPresented && (playback.request == nil || playback.miniPlayerActive))
                .accessibilityHidden(navigation.settingsPresented || (playback.request != nil && !playback.miniPlayerActive))
                .overlay {
                    if navigation.settingsPresented {
                        MacSettings {navigation.settingsPresented=false}.padding(.leading,sidebarInset).background(Theme.background)
                    }
                }

            MacRetroSidebar(expanded:sidebarVisible,selection:sidebarSelection,accountName:accountName,pictureAccount:library.accountEmail,watchlistCount:library.bookmarks.count,
                            openSettings:{navigation.settingsPresented=true},toggle:{toggleSidebar()})
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).ignoresSafeArea()
            .allowsHitTesting(browsing).accessibilityHidden(!browsing).opacity(browsing ? 1 : 0)
            if embed.match != nil {MacEmbedPlayer().ignoresSafeArea().zIndex(4).transition(.opacity)}
            if let request=playback.request {
                MacPlayerScreen(request:request).id(request.id)
                    .ignoresSafeArea().opacity(playback.miniPlayerActive ? 0 : 1)
                    .allowsHitTesting(!playback.miniPlayerActive).accessibilityHidden(playback.miniPlayerActive).zIndex(3)
            }
        }
        .coordinateSpace(name:"macWindow")
        .background(WindowCapture(window:.constant(nil)))
        .background(MacTrafficLights(inset:browsing))
        .task {
            if ["settings","chatgpt"].contains(MacScreenRoute.screen) {navigation.settingsPresented=true}
            if !ProcessInfo.processInfo.arguments.contains("--sports-layout-demo") {await library.restoreConnection()}
            DownloadStore.shared.connectQueue(library)
            library.removeDemoHistory()
            #if DEBUG
            if MacScreenRoute.screen=="sidebar-anim" {try? await Task.sleep(for:.seconds(8));toggleSidebar()}
            if MacScreenRoute.screen=="live-player" {for _ in 0..<40 where LiveStore.shared.live.isEmpty {await LiveStore.shared.load();try? await Task.sleep(for:.milliseconds(500))};if let match=LiveStore.shared.live.first {LiveEmbed.shared.open(match)}}
            if MacScreenRoute.screen.hasPrefix("live-match=") || MacScreenRoute.screen.hasPrefix("live-controls=") {let name=String(MacScreenRoute.screen.split(separator:"=").last ?? "");for _ in 0..<40 where LiveStore.shared.live.isEmpty {await LiveStore.shared.load(force:true);try? await Task.sleep(for:.milliseconds(500))};if let match=LiveStore.shared.live.first(where:{$0.title.contains(name)}) {LiveEmbed.shared.open(match)}}
            if ProcessInfo.processInfo.arguments.contains("--sports-layout-demo"),
               let port=ProcessInfo.processInfo.environment["BLACKBOX_GRID_PORT"].flatMap(UInt16.init) {
                for (index,name) in ["Vision · Replay","Desire Path · Shortcuts","Desire Path · Park","Vision · The Architect"].enumerated() {
                    let url="http://127.0.0.1:\(port)/tile\(index).html"
                    let feed=StreamedStream(id:name,streamNo:1,embedUrl:url,source:"Local",viewers:nil)
                    LiveEmbed.shared.add(StreamedMatch(id:name,title:name,category:"football",date:0,alwaysLive:true,embeds:[feed]))
                }
            }
            if MacScreenRoute.screen.hasPrefix("multiview-") {for _ in 0..<40 where LiveStore.shared.live.count<4 {await LiveStore.shared.load(force:true);try? await Task.sleep(for:.milliseconds(500))};for match in LiveStore.shared.live.prefix(Int(MacScreenRoute.screen.dropFirst(10)) ?? 2) {LiveEmbed.shared.add(match)}}
            if let path=ProcessInfo.processInfo.arguments.first(where:{$0.hasPrefix("--mac-play=")})?.dropFirst(11) {playback.play(PlaybackRequest(title:"Player Test Pattern",videoID:"mac-test",streams:[],localURL:URL(fileURLWithPath:String(path))))}
            if (ProcessInfo.processInfo.arguments.contains("--controls-demo") || ProcessInfo.processInfo.arguments.contains("--skip-demo") || ProcessInfo.processInfo.arguments.contains("--skip-auto-demo")),let url=Bundle.main.url(forResource:"Demo",withExtension:"mkv") {playback.play(PlaybackRequest(title:"Public playback verification",videoID:"mac-test",streams:[],localURL:url))}
            #endif
        }
        .task(id:library.scheduleKey) {await library.loadEpisodeDetails()}
        .task(id:HomeFeedPolicy.key(history:library.history,bookmarks:library.bookmarks,revision:homeTaste.revision)) {await HomeFeedStore.shared.load(library)}
        .onChange(of:page) {_,_ in navigation.settingsPresented=false}
        .onChange(of:navigation.pageRequest) {_,request in if let request {page=request.page;navigation.settingsPresented=false}}
        .onChange(of:navigation.sidebarToggles) {_,_ in toggleSidebar()}
        .onChange(of:playback.request?.id) {_,id in if id != nil {navigation.settingsPresented=false}}
    }
    private func toggleSidebar() {withAnimation(reduceMotion ? nil : .spring(response:0.36,dampingFraction:0.9)) {sidebarVisible.toggle()}}
}
// Sidebar (Oct 25, Milan: use the new macOS sidebar): a floating Liquid Glass panel inset from the
// window's edges, as in macOS 26's own apps; artwork runs underneath it. Collapsing it leaves an
// icon-only rail (Milan: "what if you just did icons"), and the panel and page resize in one spring
// instead of the panel sliding away while the page jumped. Cmd-1…6 move between destinations.
struct MacRetroSidebar:View {
    // Oct 25, Milan: narrow, but wide enough for "Downloads" at full size (10+22+10+73+10 pt row, 10 pt panel inset each side).
    static let width:CGFloat=150
    static let railWidth:CGFloat=60
    static let margin:CGFloat=8
    /// The rail starts under the window buttons, which sit 28 pt down.
    static let railTop:CGFloat=44
    static func inset(expanded:Bool)->CGFloat {(expanded ? width : railWidth)+margin*2}
    var expanded:Bool
    @Binding var selection:MacPage?
    let accountName:String
    let pictureAccount:String
    let watchlistCount:Int
    var openSettings:()->Void
    var toggle:()->Void
    var body:some View {
        VStack(alignment:expanded ? .leading : .center,spacing:2) {
            Button(action:toggle) {BBIcon(kind:.sidebar,size:18).frame(width:28,height:24).contentShape(Rectangle())}
                .buttonStyle(.plain).help(expanded ? "Collapse sidebar (⌃⌘S)" : "Expand sidebar (⌃⌘S)").accessibilityLabel(expanded ? "Collapse sidebar" : "Expand sidebar")
                .frame(maxWidth:.infinity,alignment:expanded ? .trailing : .center).frame(height:24).padding(.top,8).padding(.bottom,16)
            ForEach(Array([MacPage.search,.home,.forYou,.live].enumerated()),id:\.element) {index,page in row(page,shortcut:index+1)}
            Group {
                if expanded {Text("Library").font(.system(size:11,weight:.semibold)).foregroundStyle(.white.opacity(0.38)).padding(.leading,10).padding(.top,20).padding(.bottom,6).transition(.opacity)}
                else {Rectangle().fill(BB.hairline).frame(width:24,height:1).padding(.vertical,14).transition(.opacity)}
            }
            row(.library,shortcut:5,count:watchlistCount)
            Spacer(minLength:12)
            Button(action:openSettings) {
                HStack(spacing:8) {
                    Text(String(accountName.prefix(1)).uppercased()).font(.system(size:12,weight:.semibold))
                        .frame(width:26,height:26).background(Theme.surface2,in:Circle()).overlay { ProfilePortrait(pictureAccount,size:26) }.overlay(Circle().strokeBorder(.white.opacity(0.12),lineWidth:0.5))
                    if expanded {Text(accountName).font(.system(size:13,weight:.semibold)).lineLimit(1).truncationMode(.tail).transition(.opacity);Spacer(minLength:0)}
                }.padding(6).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Account and settings").accessibilityLabel("Account and settings: "+accountName)
        }
        .padding(.horizontal,expanded ? 10 : 8).padding(.bottom,10)
        .frame(width:expanded ? Self.width : Self.railWidth).frame(maxHeight:.infinity)
        .clipped()
        .modifier(MacGlassPanel())
        .padding(.leading,Self.margin).padding(.bottom,Self.margin).padding(.top,expanded ? Self.margin : Self.railTop)
    }
    private func row(_ page:MacPage,shortcut:Int,count:Int?=nil)->some View {
        // Downloads lives inside Library now, so either selects the Library row.
        let selected=selection==page || (page == .library && selection == .downloads)
        return Button {selection=page} label: {
            HStack(spacing:10) {
                BBIcon(kind:page.drawnIcon,selected:selected).frame(width:22)
                if expanded {
                    Text(page.rawValue).font(.system(size:14,weight:.medium)).lineLimit(1).fixedSize().transition(.opacity)
                    Spacer(minLength:4)
                    if let count,count>0 {Text("\(count)").font(.system(size:12,weight:.medium)).foregroundStyle(.white.opacity(0.38)).monospacedDigit()}
                }
            }
            .padding(.horizontal,expanded ? 10 : 0).frame(maxWidth:.infinity,alignment:expanded ? .leading : .center).frame(height:34)
            .background {
                if selected {RoundedRectangle(cornerRadius:10,style:.continuous).fill(.white.opacity(0.12))}
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .help(page.rawValue+" (⌘\(shortcut))")
            .accessibilityLabel(page.rawValue).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
// Pushed pages draw their own back control; the hidden title bar has no toolbar to hold one.
struct MacBackButton:ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    func body(content:Content)->some View {
        content.navigationBarBackButtonHidden(true).overlay(alignment:.topLeading) {
            if isPresented {
                Button {dismiss()} label: {Image(systemName:"chevron.left").font(.system(size:14,weight:.semibold)).foregroundStyle(.white)
                    .frame(width:32,height:32).background(.black.opacity(0.5),in:Circle()).overlay(Circle().strokeBorder(.white.opacity(0.14),lineWidth:0.5))}
                    .buttonStyle(.plain).padding(.leading,24).padding(.top,14).help("Back").accessibilityLabel("Back")
                    .keyboardShortcut("[",modifiers:.command)
            }
        }
    }
}
extension View {func macBackButton()->some View {modifier(MacBackButton())}}
struct Artwork: View {
    let request: ArtworkRequest
    let title: String
    init(url:String?, title:String = "") {
        request = ArtworkRequest([url])
        self.title = title
    }
    init(item:MediaItem, wide:Bool = false, first:String? = nil, title:String? = nil) {
        request = ArtworkRequest(item:item,wide:wide,first:first)
        self.title = title ?? item.name
    }
    var body: some View {
        GeometryReader { geometry in
            CachedArtworkImage(request:request,title:title)
                .frame(width:geometry.size.width,height:geometry.size.height).clipped()
        }.clipped().accessibilityHidden(true)
    }
}
struct MacPoster:View {
    let item:MediaItem
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Artwork(item:item).aspectRatio(2/3,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.06),lineWidth:0.5))
            Text(item.name).font(.system(size:13,weight:.semibold)).lineLimit(2).padding(.top,8)
            if let year=item.releaseInfo {Text(year).font(.system(size:12)).foregroundStyle(.white.opacity(0.4)).padding(.top,1)}
        }.contentShape(Rectangle()).accessibilityElement(children:.ignore).accessibilityLabel(item.name)
    }
}
// Loads the first artwork that exists, so a missing episode still falls back to show art.
struct MacImage:View {
    let urls:[String]
    var fit=false
    @State private var image:NSImage?
    var body:some View {
        GeometryReader {g in
            ZStack {
                if !fit {Theme.surface}
                if let image {Image(nsImage:image).resizable().aspectRatio(contentMode:fit ? .fit : .fill).frame(width:g.size.width,height:g.size.height,alignment:fit ? .bottomLeading : .center)}
            }.frame(width:g.size.width,height:g.size.height).clipped()
        }.accessibilityHidden(true)
        .task(id:urls) {
            image=nil
            for value in urls {
                guard let url=URL(string:value),let data=await MediaArtworkCache.shared.data(for:url),!Task.isCancelled else {continue}
                if let decoded=NSImage(data:data) {image=decoded;return}
            }
        }
    }
}
// The show's logo artwork when the catalog has one; otherwise its name in bold type.
struct MacTitleArt:View {
    let item:MediaItem
    var height:CGFloat=110
    var fontSize:CGFloat=42
    @State private var logo:NSImage?
    @State private var failed=false
    var body:some View {
        Group {
            if let logo {Image(nsImage:logo).resizable().scaledToFit().frame(maxWidth:380,maxHeight:height,alignment:.bottomLeading)}
            else if item.logo == nil || failed {Text(item.name).font(.system(size:fontSize,weight:.bold)).lineLimit(2).minimumScaleFactor(0.7)}
            else {Color.clear.frame(width:1,height:height)}
        }.accessibilityElement().accessibilityLabel(item.name).accessibilityAddTraits(.isHeader)
        .task(id:item.logo) {
            logo=nil;failed=false
            guard let value=item.logo,let url=URL(string:value),let data=await MediaArtworkCache.shared.data(for:url),let image=NSImage(data:data) else {failed=true;return}
            logo=image
        }
    }
}
private struct MacHeroShade:View {
    var body:some View {
        ZStack {
            LinearGradient(stops:[.init(color:Theme.background.opacity(0.95),location:0),.init(color:Theme.background.opacity(0.55),location:0.38),.init(color:.clear,location:0.72)],startPoint:.leading,endPoint:.trailing)
            LinearGradient(stops:[.init(color:.clear,location:0.5),.init(color:Theme.background,location:1)],startPoint:.top,endPoint:.bottom)
        }.allowsHitTesting(false)
    }
}
struct MacSectionHeader:View {
    let title:String
    var trailing:AnyView?=nil
    var body:some View {
        HStack(alignment:.firstTextBaseline) {
            Text(title).font(.system(size:20,weight:.bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing {trailing}
        }
    }
}
private struct MacShelfArrows:View {
    let title:String
    let canGoBack:Bool
    let canGoForward:Bool
    var move:(Int)->Void
    var body:some View {
        HStack(spacing:6) {
            arrow("chevron.left","Previous in "+title,enabled:canGoBack) {move(-1)}
            arrow("chevron.right","Next in "+title,enabled:canGoForward) {move(1)}
        }
    }
    private func arrow(_ icon:String,_ label:String,enabled:Bool,_ action:@escaping ()->Void)->some View {
        Button(action:action) {Image(systemName:icon).font(.system(size:11,weight:.bold)).frame(width:26,height:26).background(Theme.surface2,in:Circle()).contentShape(Circle())}
            .buttonStyle(.plain).foregroundStyle(.white.opacity(enabled ? 0.7 : 0.25)).disabled(!enabled).accessibilityLabel(label)
    }
}
struct MacShelf:View {
    var captions:[String:String]=[:]
    let title:String
    let items:[MediaItem]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position:String?
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            MacSectionHeader(title:title,trailing:AnyView(MacShelfArrows(title:title,canGoBack:index>0,canGoForward:index<min(items.count,24)-1) {move($0*4)}))
            ScrollView(.horizontal) {
                LazyHStack(alignment:.top,spacing:16) {
                    ForEach(items.prefix(24)) {item in
                        NavigationLink {MacDetail(item:item)} label: {
                            VStack(alignment:.leading) {
                                MacPoster(item:item)
                                if let caption=captions[item.id] {Text(caption).font(.caption).foregroundStyle(.secondary)}
                            }.frame(width:168)
                        }
                            .buttonStyle(.plain).id(item.id)
                    }
                }.scrollTargetLayout()
            }.scrollPosition(id:$position,anchor:.leading).scrollIndicators(.hidden).modifier(MacShelfViewport())
        }
    }
    private var index:Int {items.firstIndex(where:{$0.id==position}) ?? 0}
    private func move(_ offset:Int) {
        guard !items.isEmpty else {return}
        let target=items[max(0,min(min(items.count,24)-1,index+offset))].id
        withAnimation(reduceMotion ? nil : .easeInOut(duration:0.25)) {position=target}
    }
}
private struct MacEditorialShelf:View {
    let title:String
    let items:[MediaItem]
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            MacSectionHeader(title:title)
            ScrollView(.horizontal) {
                LazyHStack(spacing:16) {
                    ForEach(items.prefix(12)) {item in
                        NavigationLink {MacDetail(item:item)} label: {
                            ZStack(alignment:.bottomLeading) {
                                Artwork(item:item,wide:true,title:"")
                                LinearGradient(stops:[.init(color:.clear,location:0.35),.init(color:.black.opacity(0.88),location:1)],startPoint:.top,endPoint:.bottom)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(([item.releaseInfo]+(item.genres ?? []).prefix(2).map {Optional($0)}).compactMap {$0}.joined(separator:" · ").uppercased())
                                        .font(.system(size:11,weight:.semibold)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                                    Text(item.name).font(.system(size:20,weight:.bold)).lineLimit(1)
                                    if let description=item.description {Text(description).font(.system(size:13)).foregroundStyle(.white.opacity(0.75)).lineLimit(2)}
                                }.padding(.horizontal,20).padding(.bottom,18)
                            }.frame(width:420,height:236).clipShape(RoundedRectangle(cornerRadius:18)).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(item.name)
                    }
                }
            }.scrollIndicators(.hidden).modifier(MacShelfViewport())
        }
    }
}
// Resume cards: the episode's own still (Cinemeta stills follow imdb:season:episode),
// time left, and finished series kept as an Up Next card.
private struct MacResumeCard:View {
    @EnvironmentObject var library:MediaLibrary
    @State private var issue:String?
    @State private var starting=false
    let entry:WatchEntry
    /// nil fills the grid column (Library); Home's shelf uses fixed 300 pt cards.
    var width:CGFloat?=300
    private var finished:Bool {ContinueWatchingPolicy.finished(entry)}
    private var still:String? {
        let parts=entry.videoID.split(separator:":")
        guard !finished,parts.count==3,parts[0].hasPrefix("tt") else {return nil}
        return "https://episodes.metahub.space/\(parts[0])/\(parts[1])/\(parts[2])/w780.jpg"
    }
    private var timeLeft:String? {
        guard !finished,entry.duration>0 else {return nil}
        return "\(max(1,Int((entry.duration-entry.seconds)/60))) min left"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Artwork(item:entry.item,wide:true,first:still)
                .frame(width:width,height:width.map {$0*169/300}).aspectRatio(16/9,contentMode:.fit)
                .overlay(alignment:.topLeading) {
                    if finished {Text("Up next").font(.system(size:11,weight:.semibold)).padding(.horizontal,8).padding(.vertical,3).background(Theme.accent,in:RoundedRectangle(cornerRadius:6)).padding(9)}
                }
                .overlay(alignment:.bottom) {
                    if !finished,entry.duration>0 {
                        GeometryReader {g in Capsule().fill(.white.opacity(0.28)).overlay(alignment:.leading) {Capsule().fill(.white).frame(width:g.size.width*min(1,entry.seconds/entry.duration))}}
                            .frame(height:4).padding(.horizontal,10).padding(.bottom,9)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius:14))
            Text(entry.item.name).font(.system(size:14,weight:.semibold)).lineLimit(1).padding(.top,9)
            HStack {
                Text(entry.shelfLabel).lineLimit(1)
                Spacer(minLength:6)
                if let timeLeft {Text(timeLeft)}
            }.font(.system(size:12)).foregroundStyle(.white.opacity(0.55)).padding(.top,2)
        }.frame(width:width).frame(maxWidth:width == nil ? .infinity : nil,alignment:.leading).contentShape(Rectangle())
        .overlay { if starting { ProgressView() } }
        .contextMenu {
            library.cardMenu(entry) { episode, restart in
                guard !starting else {return}
                starting=true
                Task {
                    defer {starting=false}
                    do { DesktopPlayback.shared.play(try await library.playCard(entry,episode:episode,startOver:restart)) }
                    catch {issue=error.localizedDescription}
                }
            }
        }
        .alert("Playback Unavailable",isPresented:Binding(get:{issue != nil},set:{if !$0 {issue=nil}})) {
            Button("OK") {}
        } message:{Text(issue ?? "")}
        .accessibilityElement(children:.ignore).accessibilityLabel(entry.item.name+", "+entry.shelfLabel+(timeLeft.map {", "+$0} ?? ""))
    }
}
private struct MacContinueShelf:View {
    let entries:[WatchEntry]
    var title="Continue Watching"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position:String?
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            MacSectionHeader(title:title,trailing:AnyView(MacShelfArrows(title:title,canGoBack:index>0,canGoForward:index<entries.count-1) {move($0*2)}))
            ScrollView(.horizontal) {
                LazyHStack(alignment:.top,spacing:16) {
                    ForEach(entries) {entry in
                        NavigationLink {MacDetail(item:entry.item,preferredVideo:entry.targetID)} label: {MacResumeCard(entry:entry)}
                            .buttonStyle(.plain).id(entry.id)
                    }
                }.scrollTargetLayout()
            }.scrollPosition(id:$position,anchor:.leading)
                .scrollIndicators(.hidden).modifier(MacShelfViewport())
        }
    }
    private var index:Int {entries.firstIndex(where:{$0.id==position}) ?? 0}
    private func move(_ offset:Int) {
        guard !entries.isEmpty else {return}
        let target=entries[max(0,min(entries.count-1,index+offset))].id
        withAnimation(reduceMotion ? nil : .easeInOut(duration:0.25)) {position=target}
    }
}
struct MacGrid:View {
    let items:[MediaItem]
    var body:some View {LazyVGrid(columns:[GridItem(.adaptive(minimum:160,maximum:190),spacing:18,alignment:.top)],alignment:.leading,spacing:24) {ForEach(items) {item in NavigationLink {MacDetail(item:item)} label: {MacPoster(item:item)}.buttonStyle(.plain)}}}
}
private struct MacHomeHero:View {
    let item:MediaItem
    @Environment(\.macSidebarInset) private var sidebarBleed
    @EnvironmentObject var library:MediaLibrary
    private var saved:Bool {library.bookmarks.contains(where:{$0.id==item.id})}
    var body:some View {
        ZStack(alignment:.bottomLeading) {
            Artwork(item:item,wide:true,title:"")
            MacHeroShade()
            VStack(alignment:.leading,spacing:10) {
                Text("Featured for You").font(.system(size:12,weight:.semibold)).foregroundStyle(.white.opacity(0.7))
                MacTitleArt(item:item,height:110,fontSize:44)
                Text(([item.releaseInfo]+(item.genres ?? []).prefix(3).map {Optional($0)}).compactMap {$0}.joined(separator:" · ")).font(.system(size:12)).foregroundStyle(.white.opacity(0.6))
                Text(item.description ?? "Find your next movie or series.").font(.system(size:14)).foregroundStyle(.white.opacity(0.82)).lineLimit(3).frame(maxWidth:520,alignment:.leading)
                HStack(spacing:10) {
                    NavigationLink {MacDetail(item:item)} label: {Label("More Info",systemImage:"info.circle")}.buttonStyle(MacPrimaryButton())
                    Button {library.toggleBookmark(item)} label: {Image(systemName:saved ? "checkmark" : "plus")}
                        .buttonStyle(MacGlassButton(icon:true)).help(saved ? "In your Watchlist" : "Add to Watchlist").accessibilityLabel(saved ? "Remove from Watchlist" : "Add to Watchlist")
                }.padding(.top,6)
            }.padding(.leading,28+sidebarBleed).padding(.bottom,56)
        }.frame(height:520).frame(maxWidth:.infinity).clipped()
    }
}
struct MacHome:View {
    @Environment(\.macSidebarInset) private var sidebarBleed
    @EnvironmentObject var library:MediaLibrary
    @ObservedObject private var taste=TasteStore.shared
    @ObservedObject private var home=HomeFeedStore.shared
    private var feed:HomeFeed {home.feed}
    private var error:String? {home.error}
    private var loading:Bool {home.loading}
    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:32) {
                if let hero=feed.hero {MacHomeHero(item:hero)}
                else {
                    ZStack {Theme.surface;if loading {ProgressView().accessibilityLabel("Loading titles")} else {Image(systemName:"film").font(.largeTitle).foregroundStyle(.white.opacity(0.2))}}.frame(height:520)
                }
                Group {
                    if !library.upNext.isEmpty {MacContinueShelf(entries:Array(library.upNext.prefix(12)))}
                    MacHomeLive()
                    if let personal=feed.shelves.first(where:{$0.id == "personal"}) {MacEditorialShelf(title:personal.title,items:personal.items)}
                    let upcoming=library.comingUp
                    if !upcoming.isEmpty {MacShelf(captions:Dictionary(uniqueKeysWithValues:upcoming.map {($0.item.id,$0.caption)}),title:"Coming Up",items:upcoming.map(\.item))}
                    if library.watchedTitles.count>=3 {MacShelf(title:"Shows You’ve Watched",items:library.watchedTitles)}
                    ForEach(feed.shelves.filter {$0.id != "personal"}) {shelf in MacShelf(title:shelf.title,items:shelf.items)}
                    if let error {VStack(alignment:.leading,spacing:10) {Text(error).foregroundStyle(.secondary);Button("Try Again") {Task {await load(refresh:true)}}.buttonStyle(MacGlassButton())}}
                }.padding(.horizontal,28).padding(.leading,sidebarBleed)
            }.padding(.bottom,40)
        }.ignoresSafeArea(.container,edges:[.top,.leading]).background(Theme.background)
        .task(id:HomeFeedPolicy.key(history:library.history,bookmarks:library.bookmarks,revision:taste.revision)) {await load()}.refreshable {await load(refresh:true)}
    }
    private func load(refresh:Bool=false) async {await home.load(library,refresh:refresh)}
}
struct MacLeagueCard:View {
    let league:SportsLeague
    var detail:String
    var selected=false
    var body:some View {
        HStack(spacing:14) {
            Image(league.macAsset).resizable().scaledToFit().frame(width:36,height:36).frame(width:52,height:52).background(.white,in:RoundedRectangle(cornerRadius:12))
            VStack(alignment:.leading,spacing:3) {Text(league.rawValue).font(.system(size:14,weight:.semibold)).lineLimit(1);Text(detail).font(.system(size:12)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)}
            Spacer(minLength:4)
            Image(systemName:selected ? "checkmark.circle.fill" : "chevron.right").font(.system(size:selected ? 18 : 14,weight:.semibold)).foregroundStyle(Theme.accentSoft)
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
        .background(selected ? Theme.accent.opacity(0.14) : Theme.surface,in:RoundedRectangle(cornerRadius:18))
        .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(selected ? Theme.accent.opacity(0.6) : .white.opacity(0.06),lineWidth:selected ? 1 : 0.5))
        .contentShape(RoundedRectangle(cornerRadius:18)).accessibilityElement(children:.ignore).accessibilityLabel(league.rawValue)
    }
}
struct MacForYou:View {
    @EnvironmentObject var library:MediaLibrary
    @StateObject private var store=ForYouStore()
    @ObservedObject private var chatGPT=ChatGPTConnection.shared
    @State private var message=""
    @State private var conversationOpen=false
    @FocusState private var editing:Bool
    private var picks:[MediaItem] {store.session.picks}
    var body:some View {
        ZStack(alignment:.bottom) {
            ScrollView {
                VStack(alignment:.leading,spacing:24) {
                    MacPageTitle(title:"For You",trailing:AnyView(BBMoreButton(help:"For You options") {
                        var items:[BBMenuItem]=[.button("Fresh Picks",icon:"sparkles") {store.refresh(library,fresh:true)},.button("New Conversation",icon:"square.and.pencil") {store.refresh(library,newConversation:true,fresh:true)}]
                        if !store.session.turns.isEmpty {items += [.divider,.button(conversationOpen ? "Hide Conversation" : "Show Conversation",icon:"text.bubble") {conversationOpen.toggle()}]}
                        return items
                    }))
                    if conversationOpen && !store.session.turns.isEmpty {
                        VStack(alignment:.trailing,spacing:8) {ForEach(store.session.turns) {turn in Text(turn.text).font(.system(size:14)).padding(.horizontal,14).padding(.vertical,9).background(Theme.accent,in:RoundedRectangle(cornerRadius:16)).frame(maxWidth:.infinity,alignment:.trailing)}}
                    }
                    if let reply=store.session.assistantReply,store.session.notice==nil {Text(reply).font(.system(size:14)).foregroundStyle(.white.opacity(0.7))}
                    if let error=store.error {HStack {Text(error).foregroundStyle(.secondary);Button("Try Again") {store.refresh(library)}.buttonStyle(MacGlassButton())}}
                    if let notice=store.session.notice,!store.loading {VStack(alignment:.leading,spacing:10) {Text("Let’s adjust the request").font(.headline);Text(notice).foregroundStyle(.secondary);Button("Edit Request") {message=store.session.turns.last?.text ?? "";editing=true}.buttonStyle(MacGlassButton())}.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(Theme.surface,in:RoundedRectangle(cornerRadius:18))}
                    if let primary=picks.first {
                        HStack(alignment:.top,spacing:18) {
                            primaryCard(primary).frame(maxWidth:.infinity)
                            VStack(spacing:12) {ForEach(Array(picks.dropFirst().prefix(3))) {alternative($0)}}.frame(width:420)
                        }.opacity(store.loading ? 0.5 : 1)
                        // At least a full row: the request's extra picks, then Home's personal picks (Oct 25: it showed 1–4 and blank space).
                        let shown=Set(picks.prefix(4).map(\.id))
                        let more=HomeFeedPolicy.items(Array(picks.dropFirst(4))+(HomeFeedStore.shared.feed.shelves.first {$0.id=="personal"}?.items ?? []).filter {!shown.contains($0.id)},limit:16)
                        if !more.isEmpty {MacShelf(title:"More Picks for You",items:more)}
                    } else if store.loading {ProgressView("Finding your picks…").frame(maxWidth:.infinity).padding(.top,60)}
                    else {BBEmpty(icon:"sparkles",title:"Find something worth watching",text:"Tell BlackBox what you’re in the mood for. Your ratings and viewing history shape your picks.").padding(.top,40)}
                }.padding(.horizontal,28).padding(.bottom,110)
            }
            composer
        }.background(Theme.background)
        .task {store.startIfNeeded(library)}.onChange(of:editing) {_,value in if !value {store.startIfNeeded(library)}}
    }
    private func primaryCard(_ item:MediaItem)->some View {
        ZStack(alignment:.bottomLeading) {
            Artwork(item:item,wide:true,title:"")
            LinearGradient(stops:[.init(color:.clear,location:0.3),.init(color:.black.opacity(0.9),location:1)],startPoint:.top,endPoint:.bottom)
            VStack(alignment:.leading,spacing:6) {
                Text(store.loading ? "FINDING NEW PICKS…" : "TONIGHT’S PICK").font(.system(size:11,weight:.semibold)).foregroundStyle(.white.opacity(0.7))
                Text(item.name).font(.system(size:30,weight:.bold)).lineLimit(2)
                Text(store.session.reasons[item.id] ?? "Picked around your taste").font(.system(size:13)).foregroundStyle(.white.opacity(0.78)).lineLimit(3).frame(maxWidth:560,alignment:.leading)
                HStack(spacing:10) {
                    NavigationLink {MacDetail(item:item)} label: {Label("View",systemImage:"play.fill")}.buttonStyle(MacPrimaryButton())
                    feedbackMenu(item)
                }.padding(.top,8)
            }.padding(24)
        }.frame(height:380).clipShape(RoundedRectangle(cornerRadius:20))
    }
    private func alternative(_ item:MediaItem)->some View {
        HStack(spacing:14) {
            NavigationLink {MacDetail(item:item)} label: {
                HStack(spacing:14) {
                    Artwork(item:item).frame(width:68,height:102).clipShape(RoundedRectangle(cornerRadius:8))
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.name).font(.system(size:14,weight:.semibold)).lineLimit(1)
                        Text(store.session.reasons[item.id] ?? ([item.releaseInfo]+(item.genres ?? []).prefix(2).map {Optional($0)}).compactMap {$0}.joined(separator:" · ")).font(.system(size:12)).foregroundStyle(.white.opacity(0.6)).lineLimit(3)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            feedbackMenu(item)
        }.padding(12).frame(height:126).background(Theme.surface,in:RoundedRectangle(cornerRadius:18)).overlay(RoundedRectangle(cornerRadius:18).strokeBorder(.white.opacity(0.06),lineWidth:0.5))
    }
    private func feedbackMenu(_ item:MediaItem)->some View {
        BBMoreButton(help:"Feedback for \(item.name)",width:288) {
            let saved=library.bookmarks.contains(where:{$0.id==item.id})
            return MacTitleMenu.items(item,taste:TasteStore.shared,set:{store.feedback($0,item:item,library:library)},extra:[.button(saved ? "Remove from Watchlist" : "Add to Watchlist",icon:saved ? "minus.circle" : "plus.circle") {library.toggleBookmark(item)}])
        }
    }
    private var composer:some View {
        HStack(spacing:12) {
            TextField("Ask for something… “short anime like Haikyuu”",text:$message,axis:.vertical).font(.system(size:15)).textFieldStyle(.plain).lineLimit(1...4).focused($editing).onSubmit(send)
            Button(action:send) {Image(systemName:"arrow.up").font(.system(size:16,weight:.semibold)).foregroundStyle(.white).frame(width:36,height:36).background(Theme.accent,in:Circle())}
                .buttonStyle(.plain).disabled(message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).accessibilityLabel("Send")
        }.padding(.leading,20).padding(.trailing,8).padding(.vertical,8)
        .background(Theme.surface2.opacity(0.92),in:RoundedRectangle(cornerRadius:26))
        .overlay(RoundedRectangle(cornerRadius:26).strokeBorder(editing ? Theme.accent.opacity(0.6) : .white.opacity(0.12),lineWidth:editing ? 1 : 0.5))
        .shadow(color:.black.opacity(0.4),radius:16,y:8)
        .frame(maxWidth:900).padding(.horizontal,28).padding(.bottom,20)
    }
    private func send() {let text=message.trimmingCharacters(in:.whitespacesAndNewlines);guard !text.isEmpty else {return};message="";editing=false;store.refresh(library,prompt:text)}
}
struct MacPageTitle:View {
    let title:String
    var trailing:AnyView?=nil
    var body:some View {
        HStack(alignment:.center) {
            Text(title).font(.system(size:30,weight:.bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing {trailing}
        }.padding(.top,26)
    }
}
/// Browse categories: ten fixed genres, each loading its own shows and movies from the catalog.
struct MacCategory:Identifiable,Hashable {
    let name:String
    let genre:String
    var id:String {genre}
    static let all=[MacCategory(name:"Action",genre:"Action"),MacCategory(name:"Comedy",genre:"Comedy"),MacCategory(name:"Drama",genre:"Drama"),
                    MacCategory(name:"Crime",genre:"Crime"),MacCategory(name:"Anime & Animation",genre:"Animation"),MacCategory(name:"Sci-Fi",genre:"Sci-Fi"),
                    MacCategory(name:"Thriller",genre:"Thriller"),MacCategory(name:"Horror",genre:"Horror"),MacCategory(name:"Fantasy",genre:"Fantasy"),
                    MacCategory(name:"Documentary",genre:"Documentary")]
}
enum SearchRanking {
    /// Cinemeta matches any title containing the words ("archer" also finds The Green Archer and Harper,
    /// whose hero is Lew Archer), in its own order. Exact titles first, then titles starting with the
    /// query, then whole-word matches, then the rest; titles without artwork go last.
    static func score(_ item:MediaItem,_ query:String)->Int {
        let name=item.name.lowercased(),text=query.lowercased()
        var value=RecommendationEngine.sameTitle(item.name,query) ? 0 : name.hasPrefix(text) ? 1 : name.split(whereSeparator:{!$0.isLetter && !$0.isNumber}).contains(where:{$0==Substring(text)}) || name.contains(text) ? 2 : 3
        if item.poster == nil && item.background == nil {value += 4}
        return value
    }
    static func sorted(_ items:[MediaItem],_ query:String)->[MediaItem] {
        items.enumerated().sorted {(score($0.element,query),$0.offset)<(score($1.element,query),$1.offset)}.map(\.element)
    }
}
struct MacSearch:View {
    @EnvironmentObject var library:MediaLibrary
    @ObservedObject private var home=HomeFeedStore.shared
    @State private var query=MacScreenRoute.screen=="search-results" ? "archer" : ""
    @State private var shows:[MediaItem]=[]
    @State private var movies:[MediaItem]=[]
    @State private var top:MediaItem?
    @State private var showsFailed=false
    @State private var moviesFailed=false
    @State private var loading=false
    @State private var retry=0
    @FocusState private var focused:Bool
    private var trimmed:String {query.trimmingCharacters(in:.whitespacesAndNewlines)}
    private func shelf(_ id:String)->HomeShelf? {home.feed.shelves.first {$0.id==id && !$0.items.isEmpty}}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:28) {
                MacPageTitle(title:"Search")
                HStack(spacing:10) {
                    Image(systemName:"magnifyingglass").font(.system(size:16)).foregroundStyle(.white.opacity(0.4))
                    TextField("Shows, movies, anime",text:$query).textFieldStyle(.plain).font(.system(size:16)).focused($focused)
                    if !query.isEmpty {Button {query=""} label: {Image(systemName:"xmark.circle.fill").foregroundStyle(.white.opacity(0.4))}.buttonStyle(.plain).accessibilityLabel("Clear search")}
                }.padding(.horizontal,14).frame(height:44).background(Theme.surface2,in:RoundedRectangle(cornerRadius:12))
                    .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(focused ? Theme.accent.opacity(0.6) : .white.opacity(0.08),lineWidth:focused ? 1 : 0.5))
                    .frame(maxWidth:680).frame(maxWidth:.infinity)
                if trimmed.isEmpty {browse}
                else if loading && shows.isEmpty && movies.isEmpty {ProgressView().frame(maxWidth:.infinity).padding(.top,40).accessibilityLabel("Searching")}
                else if shows.isEmpty && movies.isEmpty {
                    if showsFailed && moviesFailed {failure("Search isn’t responding","The catalog didn’t answer. Check your connection and try again.")}
                    else {BBEmpty(icon:"magnifyingglass",title:"No results for “\(trimmed)”",text:"Check the spelling or try the show’s full title.")}
                } else {results}
            }.padding(.horizontal,28).padding(.bottom,40).frame(maxWidth:.infinity,alignment:.leading)
        }.background(Theme.background)
            .task(id:"\(trimmed)|\(retry)") {await search()}
    }
    private var browse:some View {
        VStack(alignment:.leading,spacing:32) {
            VStack(alignment:.leading,spacing:14) {
                MacSectionHeader(title:"Browse")
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:14),count:5),spacing:14) {
                    ForEach(MacCategory.all) {category in
                        NavigationLink {MacCategoryPage(category:category)} label: {MacCategoryTile(category:category)}
                            .buttonStyle(.plain).accessibilityLabel(category.name)
                    }
                }
            }
            if let shows=shelf("shows") {MacShelf(title:"Popular Shows",items:shows.items)}
            if let fresh=shelf("new-shows") {MacShelf(title:fresh.title,items:fresh.items)}
            if let movies=shelf("movies") {MacShelf(title:"Popular Movies",items:movies.items)}
            if home.feed.shelves.isEmpty && home.loading {ProgressView().frame(maxWidth:.infinity).padding(.top,20)}
        }
    }
    private var results:some View {
        VStack(alignment:.leading,spacing:32) {
            if let top {MacTopResult(item:top)}
            let restShows=shows.filter {$0.id != top?.id},restMovies=movies.filter {$0.id != top?.id}
            if !restShows.isEmpty {MacShelf(title:"Shows",items:restShows)}
            if !restMovies.isEmpty {MacShelf(title:"Movies",items:restMovies)}
            if showsFailed != moviesFailed {
                HStack(spacing:10) {
                    Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text((moviesFailed ? "Movie" : "Show")+" results aren’t available right now. That catalog didn’t respond.").font(.system(size:13))
                    Spacer()
                    Button("Try Again") {retry+=1}.buttonStyle(BBSoftButton())
                }.padding(.horizontal,14).padding(.vertical,10).background(.orange.opacity(0.12),in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).strokeBorder(.orange.opacity(0.3),lineWidth:0.5))
            }
        }
    }
    private func failure(_ title:String,_ text:String)->some View {
        VStack(spacing:12) {
            BBEmpty(icon:"wifi.exclamationmark",title:title,text:text)
            Button("Try Again") {retry+=1}.buttonStyle(BBSoftButton())
        }.frame(maxWidth:.infinity)
    }
    private func search() async {
        let text=trimmed
        guard !text.isEmpty else {shows=[];movies=[];top=nil;showsFailed=false;moviesFailed=false;loading=false;return}
        loading=true
        // Shows and movies are separate catalog requests. One slow or failing
        // half (Cinemeta's movie search returns 504/520 at times) must not hide
        // the other half's results.
        do {try await Task.sleep(for:.milliseconds(300))} catch {return}
        async let a=library.api.searchResult("series",text);async let b=library.api.searchResult("movie",text)
        let (s,m)=await (a,b)
        guard !Task.isCancelled else {return}
        shows=SearchRanking.sorted((try? s.get()) ?? [],text);movies=SearchRanking.sorted((try? m.get()) ?? [],text)
        if case .failure=s {showsFailed=true} else {showsFailed=false}
        if case .failure=m {moviesFailed=true} else {moviesFailed=false}
        // The best match across both kinds; a show wins a tie.
        let best=[shows.first,movies.first].compactMap {$0}.min {SearchRanking.score($0,text)<SearchRanking.score($1,text)}
        top=best
        loading=false
        if let best,let full=try? await library.metadata(best),!Task.isCancelled,top?.id==best.id {top=full}
    }
}
/// The top search result: the title's backdrop, logo, facts, story, cast and the main actions.
struct MacTopResult:View {
    let item:MediaItem
    @EnvironmentObject var library:MediaLibrary
    private var saved:Bool {library.bookmarks.contains(where:{$0.id==item.id})}
    private var seasons:Int {Set((item.videos ?? []).compactMap(\.season).filter {$0>0}).count}
    private var facts:[String] {
        var values=[item.type=="movie" ? "Movie" : "Series"]
        if let year=item.releaseInfo {values.append(year)}
        if seasons>0 {values.append("\(seasons) \(seasons==1 ? "season" : "seasons")")}
        else if let runtime=item.runtime {values.append(runtime)}
        values += (item.genres ?? []).prefix(3)
        return values
    }
    private var progress:WatchEntry? {library.history.first {$0.item.id==item.id}}
    var body:some View {
        NavigationLink {MacDetail(item:item)} label: {
            ZStack(alignment:.leading) {
                Theme.surface
                Artwork(item:item,wide:true,title:"").mask(LinearGradient(stops:[.init(color:.clear,location:0.25),.init(color:.black,location:0.7)],startPoint:.leading,endPoint:.trailing))
                LinearGradient(stops:[.init(color:Theme.surface,location:0.3),.init(color:Theme.surface.opacity(0),location:0.75)],startPoint:.leading,endPoint:.trailing)
                HStack(alignment:.center,spacing:24) {
                    Artwork(item:item).frame(width:150,height:225).clipShape(RoundedRectangle(cornerRadius:12))
                        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(.white.opacity(0.08),lineWidth:0.5)).shadow(color:.black.opacity(0.4),radius:12,y:6)
                    VStack(alignment:.leading,spacing:10) {
                        Text("TOP RESULT").font(.system(size:11,weight:.bold)).foregroundStyle(Theme.accentSoft).tracking(0.6)
                        MacTitleArt(item:item,height:70,fontSize:30)
                        Text(facts.joined(separator:" · ")).font(.system(size:12,weight:.medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        if let text=item.description {Text(text).font(.system(size:13)).foregroundStyle(.white.opacity(0.78)).lineLimit(3).frame(maxWidth:560,alignment:.leading)}
                        if let cast=item.cast,!cast.isEmpty {Text("Starring "+cast.prefix(3).joined(separator:", ")).font(.system(size:12)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)}
                        HStack(spacing:10) {
                            Label(progress == nil ? "View" : "Continue",systemImage:progress == nil ? "info.circle" : "play.fill").font(.system(size:14,weight:.semibold)).foregroundStyle(.white)
                                .padding(.horizontal,18).frame(height:36).background(Theme.accent,in:Capsule())
                            Button {library.toggleBookmark(item)} label: {Label(saved ? "In Watchlist" : "Watchlist",systemImage:saved ? "checkmark" : "plus")}.buttonStyle(MacGlassButton())
                            if let progress,progress.label != item.name {Text(progress.label).font(.system(size:12)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)}
                        }.padding(.top,4)
                    }
                    Spacer(minLength:0)
                }.padding(24)
            }.frame(height:273).clipShape(RoundedRectangle(cornerRadius:20)).overlay(RoundedRectangle(cornerRadius:20).strokeBorder(.white.opacity(0.06),lineWidth:0.5)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Top result: "+item.name)
    }
}
private struct MacCategoryTile:View {
    let category:MacCategory
    @EnvironmentObject var library:MediaLibrary
    @State private var art:[String]=[]
    var body:some View {
        ZStack(alignment:.bottomLeading) {
            Theme.surface
            MacImage(urls:art)
            LinearGradient(stops:[.init(color:.clear,location:0.3),.init(color:.black.opacity(0.8),location:1)],startPoint:.top,endPoint:.bottom)
            Text(category.name).font(.system(size:16,weight:.bold)).lineLimit(1).minimumScaleFactor(0.8).padding(14)
        }.frame(height:120).clipShape(RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.06),lineWidth:0.5)).contentShape(Rectangle())
        .task {
            guard art.isEmpty,let items=try? await library.api.browse("series",genre:category.genre) else {return}
            // Skip the first title: several genres share the same top show.
            let pick=items.dropFirst(MacCategory.all.firstIndex(of:category).map {$0 % 3} ?? 0).first {$0.background != nil}
            art=[pick?.background,pick?.poster].compactMap {$0}
        }
    }
}
struct MacCategoryPage:View {
    let category:MacCategory
    @EnvironmentObject var library:MediaLibrary
    @State private var kind="series"
    @State private var items:[String:[MediaItem]]=[:]
    @State private var failed=false
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:24) {
                MacPageTitle(title:category.name,trailing:AnyView(BBSegmented(options:[("series","Shows"),("movie","Movies")],selection:$kind))).padding(.leading,44)
                if let values=items[kind],!values.isEmpty {MacGrid(items:values)}
                else if failed {BBEmpty(icon:"wifi.exclamationmark",title:"Couldn’t load \(category.name)",text:"The catalog didn’t answer. Try again in a moment.")}
                else {ProgressView().frame(maxWidth:.infinity).padding(.top,60)}
            }.padding(.horizontal,28).padding(.bottom,40)
        }.background(Theme.background).macBackButton().navigationTitle(category.name)
        .task(id:kind) {
            guard items[kind]==nil else {return}
            do {items[kind]=try await library.api.browse(kind,genre:category.genre).filter {RecommendationEngine.released($0)};failed=false} catch {failed=true}
        }
    }
}
struct MacDetail:View {
    let item:MediaItem
    @Environment(\.macSidebarInset) private var sidebarBleed
    var preferredVideo:String?
    @EnvironmentObject var library:MediaLibrary
    @ObservedObject private var downloads=DownloadStore.shared
    @State private var seasonDownload=false
    @State private var downloadMessage:String?
    var seasonDownloadCount:Int {SeasonDownloadPolicy.episodes(data,season:season,items:downloads.items).count}
    @State private var metadata:MediaItem?
    @State private var season=1
    @State private var loading=false
    @State private var streams:[MediaStream]=[]
    @State private var selection:Episode?
    @State private var sourceSheet=false
    @State private var error:String?
    @State private var related:[MediaItem]=[]
    @ObservedObject private var taste=TasteStore.shared
    var data:MediaItem {metadata ?? item}
    var seasons:[Int] {Array(Set((data.videos ?? []).compactMap(\.season))).sorted()}
    var episodes:[Episode] {(data.videos ?? []).filter {($0.season ?? 1)==season}.sorted {($0.episode ?? 0)<($1.episode ?? 0)}}
    var primary:Episode? {
        if let preferredVideo,let episode=data.videos?.first(where:{$0.id==preferredVideo}) {return episode}
        if let entry=library.history.first(where:{$0.item.id==item.id}),let episode=data.videos?.first(where:{$0.id==entry.videoID}) {return entry.duration>0 && entry.seconds>=entry.duration*0.95 ? EpisodePolicy.next(in:data,after:entry.videoID) ?? episode : episode}
        return EpisodePolicy.available(in:data).first
    }
    private var saved:Bool {library.bookmarks.contains(where:{$0.id==item.id})}
    private var playTitle:String {
        if loading {return "Finding streams…"}
        guard let primary else {return "Play"}
        return (library.resume(primary.id)>0 ? "Resume" : "Play")+" S\(primary.season ?? 1), E\(primary.episode ?? 1)"
    }
    private var facts:String {(Array((data.genres ?? []).prefix(3))+[data.releaseInfo,data.runtime].compactMap {$0}).joined(separator:" · ")}
    private var watchedBefore:Bool {library.history.contains(where:{$0.item.id==item.id})}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:32) {
                hero
                VStack(alignment:.leading,spacing:32) {
                    if let error {Label(error,systemImage:"exclamationmark.circle").font(.callout).foregroundStyle(.secondary)}
                    if !seasons.isEmpty {seasonSection}
                    if !related.isEmpty {MacShelf(title:"More Like "+data.name,items:related)}
                    if let cast=data.cast,!cast.isEmpty {castRow(cast)}
                }.padding(.horizontal,28).padding(.leading,sidebarBleed)
            }.padding(.bottom,40)
        }.ignoresSafeArea(.container,edges:[.top,.leading]).background(Theme.background).macBackButton().navigationTitle(item.name).task {
            metadata=downloads.items.compactMap(\.media).first(where:{$0.id==item.id}) ?? item
            do {metadata=try await library.metadata(item);season=primary?.season ?? seasons.first ?? 1
                if ["movie","series","anime"].contains(item.type) {related=await HomeFeedPolicy.withArtwork(RecommendationEngine.shared.similar(to:data,api:library.api,history:library.history,taste:TasteStore.shared.snapshot),api:library.api)}
            } catch {self.error=error.localizedDescription}
        }.confirmationDialog("Download \(seasonDownloadCount) \(seasonDownloadCount == 1 ? "episode" : "episodes") from \(season == 0 ? "Specials" : "Season \(season)")?",isPresented:$seasonDownload,titleVisibility:.visible) {
            Button("Download \(seasonDownloadCount) \(seasonDownloadCount == 1 ? "episode" : "episodes")") {let count=downloads.enqueueSeason(data,season:season,library:library);downloadMessage="\(count) \(count == 1 ? "episode" : "episodes") queued. Find them in Downloads."}
        } message: {Text("Uses your stream quality order and skips episodes already saved or queued. Downloads use your Wi-Fi and storage settings. Keep BlackBox open while it finds each episode’s source.")}
        .sheet(isPresented:$sourceSheet) {
            MacStreamSheet(title:selection?.label ?? item.name,show:data.name,streams:streams,play:{play([$0]);sourceSheet=false},download:{stream in
                do {try downloads.start(stream:stream,title:data.name+" · "+(selection?.label ?? data.name),videoID:selection?.id ?? data.behaviorHints?.defaultVideoId ?? data.id,media:data,episodeLabel:selection?.label);sourceSheet=false} catch {self.error=error.localizedDescription;sourceSheet=false}
            },close:{sourceSheet=false})
        }
    }
    private var hero:some View {
        ZStack(alignment:.bottomLeading) {
            Artwork(item:data,wide:true,title:"")
            MacHeroShade()
            VStack(alignment:.leading,spacing:12) {
                MacTitleArt(item:data,height:110,fontSize:42)
                if !facts.isEmpty {Text(facts).font(.system(size:13)).foregroundStyle(.white.opacity(0.65))}
                if let text=data.description {Text(text).font(.system(size:14)).foregroundStyle(.white.opacity(0.85)).lineLimit(4).frame(maxWidth:560,alignment:.leading).textSelection(.enabled)}
                HStack(spacing:10) {
                    let needsSource = !library.connected && downloads.ready(primary?.id ?? data.behaviorHints?.defaultVideoId ?? data.id)==nil
                    Button {
                        if needsSource {DesktopNavigation.shared.settingsPresented=true}
                        else {Task {await choose(primary)}}
                    } label: {Label(needsSource ? "Connect a Source" : playTitle,systemImage:needsSource ? "link" : "play.fill")}.buttonStyle(MacPrimaryButton()).disabled(loading)
                    Button {library.toggleBookmark(data)} label: {Label(saved ? "In Watchlist" : "Watchlist",systemImage:saved ? "checkmark" : "plus")}.buttonStyle(MacGlassButton())
                    // One menu holds streams/download and taste feedback.
                    BBMoreButton(help:"More options for \(data.name)",width:288) {
                        MacTitleMenu.items(data,taste:taste,extra:[.button("Streams & Download",icon:"arrow.down.circle",enabled:!loading && library.connected) {Task {await choose(primary,automatic:false)}}])
                    }
                }.padding(.top,8)
                if watchedBefore,let primary,primary.season != nil {
                    Text(library.resume(primary.id)>0 ? "Continue: " : "Up next: ").foregroundStyle(.white.opacity(0.55))+Text(primary.title ?? primary.label).foregroundStyle(.white).fontWeight(.semibold)
                }
            }.font(.system(size:12)).padding(.leading,28+sidebarBleed).padding(.bottom,40)
        }.frame(height:560).frame(maxWidth:.infinity).clipped()
    }
    private var seasonSection:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(alignment:.firstTextBaseline,spacing:12) {
                Text("Episodes").font(.system(size:20,weight:.bold)).accessibilityAddTraits(.isHeader)
                let saved=episodes.filter {downloads.ready($0.id) != nil}.count
                Text("\(episodes.count) \(episodes.count==1 ? "episode" : "episodes")"+(saved>0 ? " · \(saved) downloaded" : "")).font(.system(size:12)).foregroundStyle(.white.opacity(0.4))
                Spacer()
                Button {seasonDownload=true} label: {Label("Download Season",systemImage:"arrow.down.circle")}.buttonStyle(BBSoftButton()).disabled(seasonDownloadCount==0 || !library.connected)
            }
            if seasons.count>1 {BBSeasonTabs(seasons:seasons,selection:$season).modifier(MacShelfViewport())}
            if let downloadMessage {Text(downloadMessage).font(.caption).foregroundStyle(.secondary)}
            ScrollView(.horizontal) {
                LazyHStack(alignment:.top,spacing:16) {ForEach(episodes) {episode in episodeCard(episode)}}
            }.scrollIndicators(.hidden).modifier(MacShelfViewport())
        }
    }
    private func episodeCard(_ episode:Episode)->some View {
        let entry=library.history.first(where:{$0.videoID==episode.id})
        let watched=entry.map(ContinueWatchingPolicy.finished) ?? false
        let current=episode.id==primary?.id
        let ready=downloads.ready(episode.id) != nil
        let job=downloads.items.first(where:{$0.videoID==episode.id && $0.state != "Ready"})
        return VStack(alignment:.leading,spacing:0) {
            Button {Task {await choose(episode)}} label: {
                Artwork(item:data,wide:true,first:episode.thumbnail,title:episode.label)
                    .frame(width:300,height:169)
                    .overlay {if watched {Color.black.opacity(0.35)}}
                    .overlay(alignment:.topTrailing) {
                        Group {
                            if watched {Image(systemName:"checkmark").font(.system(size:11,weight:.heavy)).foregroundStyle(.black).frame(width:24,height:24).background(.white.opacity(0.92),in:Circle())}
                            else if ready {Image(systemName:"arrow.down.circle.fill").font(.system(size:18)).foregroundStyle(.white).frame(width:26,height:26).background(.black.opacity(0.55),in:Circle())}
                            else if let job {Text(job.state).font(.system(size:11,weight:.semibold)).padding(.horizontal,8).padding(.vertical,3).background(.black.opacity(0.6),in:Capsule())}
                        }.padding(8)
                    }
                    .overlay(alignment:.bottom) {
                        if let entry,!watched,entry.duration>0,entry.seconds>0 {
                            GeometryReader {g in Capsule().fill(.white.opacity(0.28)).overlay(alignment:.leading) {Capsule().fill(.white).frame(width:g.size.width*min(1,entry.seconds/entry.duration))}}.frame(height:4).padding(.horizontal,10).padding(.bottom,9)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius:14))
                    .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(current ? Theme.accent : .white.opacity(0.06),lineWidth:current ? 2 : 0.5))
            }.buttonStyle(.plain).accessibilityLabel("Play \(episode.label)"+(watched ? ", watched" : "")+(ready ? ", downloaded" : ""))
            HStack {
                Text("Episode \(episode.episode ?? 1)")
                Spacer()
            }.font(.system(size:12)).foregroundStyle(.white.opacity(0.4)).padding(.top,10)
            Text(episode.title ?? episode.label).font(.system(size:14,weight:.semibold)).lineLimit(1).padding(.top,2)
            Text(episode.description ?? "").font(.system(size:12)).foregroundStyle(.white.opacity(0.55)).lineLimit(2).frame(height:32,alignment:.top).padding(.top,3)
        }.frame(width:300)
        .contextMenu {Button("Streams & Download") {Task {await choose(episode,automatic:false)}}.disabled(loading || !library.connected)}
    }
    private func castRow(_ cast:[String])->some View {
        VStack(alignment:.leading,spacing:14) {
            MacSectionHeader(title:"Cast")
            ScrollView(.horizontal) {
                HStack(alignment:.top,spacing:20) {
                    ForEach(Array(cast.prefix(12).enumerated()),id:\.offset) {_,name in
                        VStack(spacing:8) {
                            Text(name.split(separator:" ").prefix(2).compactMap(\.first).map(String.init).joined())
                                .font(.system(size:22,weight:.semibold)).foregroundStyle(.white.opacity(0.6))
                                .frame(width:80,height:80).background(Theme.surface2,in:Circle()).accessibilityHidden(true)
                            Text(name).font(.system(size:12,weight:.semibold)).multilineTextAlignment(.center).lineLimit(2).frame(width:96)
                        }
                    }
                }
            }.scrollIndicators(.hidden).modifier(MacShelfViewport())
        }
    }
    private func choose(_ episode:Episode?,automatic:Bool=true) async {
        selection=episode;let id=episode?.id ?? data.behaviorHints?.defaultVideoId ?? data.id
        if automatic,let offline=downloads.ready(id),let url=downloads.localURL(offline) {library.remember(data,videoID:id,label:episode?.label ?? data.name);DesktopPlayback.shared.play(PlaybackRequest(title:episode?.label ?? data.name,videoID:id,streams:[],localURL:url,item:data));return}
        guard library.connected else {error="Connect your own source in Settings, or open Library → Downloads → Import Video to play a local file.";return}
        loading=true;defer {loading=false}
        do {streams=try await library.streams(data,videoID:id);let eligible=StreamPolicy.candidates(streams);guard !eligible.isEmpty else {error="No playable streams are available. Try another episode or refresh your sources.";return};error=nil;if automatic {play(eligible)} else {sourceSheet=true}} catch {self.error=error.localizedDescription}
    }
    private func play(_ values:[MediaStream]) {let id=selection?.id ?? data.behaviorHints?.defaultVideoId ?? data.id;library.remember(data,videoID:id,label:selection?.label ?? data.name);DesktopPlayback.shared.play(PlaybackRequest(title:selection?.label ?? data.name,videoID:id,streams:StreamPolicy.candidates(values),item:data))}
}
// Library: In Progress, Watchlist and Watched as wrapping grids (episodes four across) under one
// filter, so a short watchlist no longer leaves a lone card and an empty page. Downloads: a storage
// meter and a grid of artwork cards per show.
struct MacLibrary:View {
    let initialTab:String
    @State private var tab=""
    @State private var suggestions:[(MediaItem,Episode)]=[]
    @State private var queued=Set<String>()
    @EnvironmentObject var library:MediaLibrary
    @ObservedObject private var downloads=DownloadStore.shared
    @AppStorage("blackbox.offline.limitGB") private var limitGB=50
    @State private var filter="All"
    @State private var allInProgress=false
    @State private var importing=false
    @State private var error:String?
    private var localGroups:[String:[OfflineItem]] {Dictionary(grouping:downloads.items,by:{OfflinePolicy.groupID($0,history:library.history)})}
    private func matches(_ item:MediaItem)->Bool {
        let anime=item.type=="anime" || item.anime != nil || ((item.genres ?? []).contains("Animation") && (item.country ?? "").contains("Japan"))
        switch filter {
        case "Shows":return item.type=="series" && !anime
        case "Movies":return item.type=="movie"
        case "Anime":return anime
        default:return true
        }
    }
    private var inProgress:[WatchEntry] {library.upNext.filter {matches($0.item)}}
    private var watchlist:[MediaItem] {library.bookmarks.filter(matches)}
    private var watched:[MediaItem] {let saved=Set(library.bookmarks.map(\.id));return library.watchedTitles.filter {matches($0) && !saved.contains($0.id)}}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:32) {
                header
                if (tab.isEmpty ? initialTab : tab)=="Downloads" {
                    if downloads.indexUnavailable {
                        BBEmpty(icon:"exclamationmark.circle",title:"Can’t open saved downloads",text:downloads.indexError)
                    } else {downloadsPage}
                } else {libraryPage}
                if let error {Label(error,systemImage:"exclamationmark.circle").font(.callout).foregroundStyle(.red)}
            }.padding(.horizontal,28).padding(.bottom,40).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Theme.background)
            .fileImporter(isPresented:$importing,allowedContentTypes:[.movie,.video,.data]) {result in do {let url=try result.get();let granted=url.startAccessingSecurityScopedResource();defer {if granted {url.stopAccessingSecurityScopedResource()}};_=try downloads.importVideo(url)} catch {self.error=error.localizedDescription}}
    }
    @ViewBuilder private var libraryPage:some View {
        if inProgress.isEmpty && watchlist.isEmpty && watched.isEmpty {
            BBEmpty(icon:"rectangle.stack",title:filter=="All" ? "Nothing here yet" : "No \(filter.lowercased()) here",text:filter=="All" ? "Shows you start, finish or save with + collect here." : "Nothing you’ve watched or saved matches this filter.")
        }
        if !inProgress.isEmpty {
            VStack(alignment:.leading,spacing:14) {
                MacSectionHeader(title:"In Progress",trailing:inProgress.count>8 ? AnyView(Button(allInProgress ? "Show Less" : "Show All \(inProgress.count)") {withAnimation(.easeOut(duration:0.2)) {allInProgress.toggle()}}.buttonStyle(.plain).font(.system(size:13,weight:.medium)).foregroundStyle(Theme.accentSoft)) : nil)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:18,alignment:.top),count:4),alignment:.leading,spacing:22) {
                    ForEach(inProgress.prefix(allInProgress ? 48 : 8)) {entry in
                        NavigationLink {MacDetail(item:entry.item,preferredVideo:entry.targetID)} label: {MacResumeCard(entry:entry,width:nil)}.buttonStyle(.plain)
                    }
                }
            }
        }
        if !watchlist.isEmpty {
            VStack(alignment:.leading,spacing:14) {
                MacSectionHeader(title:"Watchlist",trailing:AnyView(Text("\(watchlist.count) saved").font(.system(size:12)).foregroundStyle(BB.faint)))
                MacGrid(items:watchlist)
            }
        }
        if !watched.isEmpty {
            VStack(alignment:.leading,spacing:14) {
                MacSectionHeader(title:"Watched",trailing:AnyView(Text("\(watched.count) titles").font(.system(size:12)).foregroundStyle(BB.faint)))
                MacGrid(items:watched)
            }
        }
    }
    @ViewBuilder private var downloadsPage:some View {
        if !suggestions.isEmpty {
            VStack(alignment:.leading,spacing:14) {
                MacSectionHeader(title:"Suggested",trailing:AnyView(Text("Next episodes of what you’re watching").font(.system(size:12)).foregroundStyle(BB.faint)))
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:18,alignment:.top),count:4),alignment:.leading,spacing:22) {
                    ForEach(suggestions.prefix(8),id:\.1.id) {media,episode in suggestionCard(media,episode)}
                }
            }
        }
        let keys=Array(localGroups.keys).sorted {title($0).localizedStandardCompare(title($1)) == .orderedAscending}
        storageCard(count:keys.count)
        if keys.isEmpty {BBEmpty(icon:"arrow.down.circle",title:"No downloads yet",text:"Choose Import Video to play a file from your Mac. You can also download episodes from your connected sources.")}
        else {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:18,alignment:.top),count:3),alignment:.leading,spacing:22) {
                ForEach(keys,id:\.self) {key in NavigationLink {MacDownloadEpisodes(groupID:key)} label: {downloadCard(key)}.buttonStyle(.plain)}
            }
        }
    }
    /// "Library  Downloads" as two title tabs; the filter or Import sits on the right.
    private var header:some View {
        let current=tab.isEmpty ? initialTab : tab
        return HStack(alignment:.firstTextBaseline,spacing:22) {
            ForEach([("Watchlist","Library"),("Downloads","Downloads")],id:\.0) {value,name in
                Button {withAnimation(.easeOut(duration:0.18)) {tab=value}} label: {
                    Text(name).font(.system(size:30,weight:.bold)).foregroundStyle(current==value ? .white : .white.opacity(0.3)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(current==value ? .isSelected : [])
            }
            Spacer()
            if current=="Downloads" {Button {importing=true} label: {Label("Import Video",systemImage:"plus")}.buttonStyle(BBSoftButton())}
            else {BBSegmented(options:["All","Shows","Movies","Anime"].map {($0,$0)},selection:$filter).alignmentGuide(.firstTextBaseline) {$0[VerticalAlignment.center]+5}}
        }.padding(.top,26)
        .task(id:current) {if current=="Downloads" {await loadSuggestions()}}
    }
    /// The episode after the one you're on, for each show in progress, when it isn't saved yet.
    private func loadSuggestions() async {
        var found:[(MediaItem,Episode)]=[]
        for entry in library.upNext.filter({$0.item.type != "movie" && !$0.item.id.hasPrefix("local:")}).prefix(8) {
            guard let full=try? await library.metadata(entry.item),let next=EpisodePolicy.next(in:full,after:entry.videoID) else {continue}
            if downloads.items.contains(where:{$0.videoID==next.id}) {continue}
            found.append((full,next))
        }
        suggestions=found
    }
    private func suggestionCard(_ media:MediaItem,_ episode:Episode)->some View {
        let isQueued=queued.contains(episode.id) || downloads.items.contains(where:{$0.videoID==episode.id})
        return VStack(alignment:.leading,spacing:0) {
            ZStack(alignment:.bottomTrailing) {
                Artwork(item:media,wide:true,first:episode.thumbnail)
                Button {if downloads.enqueue(media,episode:episode,library:library) {queued.insert(episode.id)}} label: {
                    Label(isQueued ? "Queued" : "Download",systemImage:isQueued ? "checkmark" : "arrow.down").font(.system(size:12,weight:.semibold)).foregroundStyle(.white)
                        .padding(.horizontal,10).frame(height:28).background(isQueued ? .white.opacity(0.2) : Theme.accent,in:Capsule())
                }.buttonStyle(.plain).disabled(isQueued || !library.connected).padding(10)
            }.aspectRatio(16/9,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:14)).overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.06),lineWidth:0.5))
            Text(media.name).font(.system(size:14,weight:.semibold)).lineLimit(1).padding(.top,10)
            Text("S\(episode.season ?? 1) · E\(episode.episode ?? 1)  "+(episode.title ?? "")).font(.system(size:12)).foregroundStyle(BB.faint).lineLimit(1).padding(.top,2)
        }
    }
    private func storageCard(count:Int)->some View {
        let limit=Int64(limitGB)*1_000_000_000
        let active=downloads.items.filter {$0.state=="Downloading"}.count
        return VStack(alignment:.leading,spacing:12) {
            HStack(alignment:.firstTextBaseline) {
                Text("On this Mac").font(.system(size:14,weight:.semibold))
                Text("\(count) \(count==1 ? "title" : "titles")"+(active>0 ? " · \(active) downloading" : "")).font(.system(size:12)).foregroundStyle(BB.faint)
                Spacer()
                Text(downloads.usedBytes>0 ? ByteCountFormatter.string(fromByteCount:downloads.usedBytes,countStyle:.file) : "Nothing saved").font(.system(size:13,weight:.semibold)).monospacedDigit()
                Text("of \(limitGB) GB").font(.system(size:12)).foregroundStyle(BB.faint)
            }
            BBMeter(fraction:Double(downloads.usedBytes)/Double(max(1,limit)))
        }.padding(.horizontal,18).padding(.vertical,16).background(Theme.surface,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.06),lineWidth:0.5))
    }
    private func media(_ key:String)->MediaItem? {localGroups[key]?.first.flatMap {OfflinePolicy.media($0,history:library.history)}}
    private func title(_ key:String)->String {media(key)?.name ?? localGroups[key]?.first.map {OfflinePolicy.title($0,history:library.history)} ?? "Video"}
    private func downloadCard(_ key:String)->some View {
        let local=localGroups[key] ?? []
        let active=local.first {$0.state=="Downloading"}
        return VStack(alignment:.leading,spacing:0) {
            ZStack(alignment:.bottomLeading) {
                LibraryArtwork(media:media(key),landscape:true)
                LinearGradient(stops:[.init(color:.clear,location:0.45),.init(color:.black.opacity(0.75),location:1)],startPoint:.top,endPoint:.bottom)
                if let active {
                    VStack(alignment:.leading,spacing:6) {
                        Text("Downloading · \(Int(active.progress*100))%").font(.system(size:11,weight:.semibold))
                        BBMeter(fraction:active.progress,height:4)
                    }.padding(12)
                } else {
                    Image(systemName:"play.fill").font(.system(size:12,weight:.bold)).frame(width:30,height:30).background(.black.opacity(0.5),in:Circle()).overlay(Circle().strokeBorder(.white.opacity(0.2),lineWidth:0.5)).padding(12)
                }
            }.aspectRatio(16/9,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:14)).overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.06),lineWidth:0.5))
            Text(title(key)).font(.system(size:14,weight:.semibold)).lineLimit(1).padding(.top,10)
            Text(summary(local:local)).font(.system(size:12)).foregroundStyle(BB.faint).lineLimit(1).padding(.top,2)
        }.contentShape(Rectangle()).accessibilityElement(children:.ignore).accessibilityLabel(title(key)+", "+summary(local:local))
    }
    private func summary(local:[OfflineItem])->String {
        let count=local.count
        let ready=local.filter {downloads.localURL($0) != nil}.count
        let bytes=local.reduce(Int64(0)) {$0+($1.expectedBytes ?? 0)}
        return "\(count) \(count==1 ? "video" : "videos")"+(ready<count ? " · \(ready) ready" : "")+(bytes>0 ? " · "+ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file) : "")
    }
}
struct LibraryArtwork:View {
    let media:MediaItem?
    var landscape=false
    var body:some View {
        if let media {Artwork(item:media,wide:landscape)}
        else {ZStack {
            LinearGradient(colors:[Color(white:0.19),Color(white:0.07)],startPoint:.topLeading,endPoint:.bottomTrailing)
            Image(nsImage:Bundle.main.url(forResource:"BlackBox",withExtension:"icns").flatMap {NSImage(contentsOf:$0)} ?? NSImage()).resizable().scaledToFit().padding(36)
        }.accessibilityHidden(true)}
    }
}
struct MacDownloadEpisodes:View {
    let groupID:String
    @EnvironmentObject var library:MediaLibrary
    @ObservedObject private var downloads=DownloadStore.shared
    @State private var error:String?
    var items:[OfflineItem] {downloads.items.filter {OfflinePolicy.groupID($0,history:library.history)==groupID}}
    var videoIDs:[String] {Array(Set(items.map(\.videoID))).sorted {$0.localizedStandardCompare($1) == .orderedAscending}}
    var media:MediaItem? {items.first.flatMap {OfflinePolicy.media($0,history:library.history)}}
    var title:String {media?.name ?? items.first.map {OfflinePolicy.title($0,history:library.history)} ?? "Downloads"}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:30) {
                HStack(alignment:.bottom,spacing:26) {
                    LibraryArtwork(media:media).frame(width:132,height:198).clipShape(RoundedRectangle(cornerRadius:10))
                    VStack(alignment:.leading,spacing:12) {
                        Text("ON THIS MAC").font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
                        Text(title).font(.system(size:30,weight:.bold)).lineLimit(3)
                        Text("\(videoIDs.count) \(videoIDs.count==1 ? "video" : "videos")").font(.callout).foregroundStyle(.secondary)
                        if let media,let description=media.description {Text(description).font(.callout).foregroundStyle(.secondary).lineLimit(3).frame(maxWidth:580,alignment:.leading)}
                        if let first=videoIDs.first(where:{downloads.ready($0) != nil}),let item=downloads.ready(first) {Button {play(item)} label: {Label("Play",systemImage:"play.fill")}.buttonStyle(MacPrimaryButton())}
                    };Spacer(minLength:0)
                }
                Divider().opacity(0.35)
                Text(media?.type=="movie" ? "Downloaded Movie" : "Episodes & Videos").font(.title2.bold())
                LazyVGrid(columns:[GridItem(.adaptive(minimum:260,maximum:360),spacing:22,alignment:.top)],alignment:.leading,spacing:26) {
                    ForEach(videoIDs,id:\.self) {id in episode(id)}
                }
                if let error {Label(error,systemImage:"exclamationmark.circle").foregroundStyle(.red)}
                if videoIDs.isEmpty {BBEmpty(icon:"arrow.down.circle",title:"No videos here",text:"Your other downloads are still in Downloads.")}
            }.padding(.horizontal,36).padding(.top,64).padding(.bottom,36).frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Theme.background).macBackButton().navigationTitle(title)
    }
    private func episode(_ id:String)->some View {
        let item=items.first {$0.videoID==id} ?? downloads.ready(id)
        let metadata=media?.videos?.first {$0.id==id}
        let ready=downloads.ready(id)
        return VStack(alignment:.leading,spacing:10) {
            Button {if let ready {play(ready)}} label: {
                ZStack(alignment:.bottomLeading) {
                    if let image=metadata?.thumbnail {Artwork(url:image)} else {LibraryArtwork(media:media,landscape:true)}
                    LinearGradient(colors:[.clear,.black.opacity(0.65)],startPoint:.center,endPoint:.bottom)
                    Image(systemName:ready != nil ? "play.circle.fill" : "arrow.down.circle").font(.system(size:28)).padding(12)
                }.aspectRatio(16/9,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:10))
            }.buttonStyle(.plain).disabled(ready==nil).accessibilityLabel("Play \(item?.episodeLabel ?? item?.title ?? id)")
            HStack(alignment:.top) {Text(item?.episodeLabel ?? item?.title ?? "Video").font(.system(size:14,weight:.semibold)).lineLimit(2);Spacer(minLength:4);BBMoreButton(help:"Episode options",size:28,width:220) {
                guard let item else {return []}
                var values:[BBMenuItem]=[]
                if item.state=="Downloading" {values.append(.button("Pause Download",icon:"pause.circle") {downloads.pause(item)})}
                else if item.state=="Paused" {values.append(.button("Resume Download",icon:"arrow.down.circle") {downloads.resume(item)})}
                else if item.state != "Ready" {values.append(.button("Retry Download",icon:"arrow.clockwise") {Task {do {try await downloads.retry(item,library:library)} catch {self.error=error.localizedDescription}}})}
                return values+[.divider,.button("Remove from This Mac",icon:"trash",destructive:true) {downloads.remove(item)}]
            }}
            HStack(spacing:6) {
                Image(systemName:ready != nil ? "arrow.down.circle.fill" : "arrow.down.circle");Text(ready != nil ? "Available Offline" : item?.state ?? "Unavailable")
                Spacer()
                if let bytes=item?.expectedBytes,bytes>0 {Text(ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file))}
            }.font(.system(size:12)).foregroundStyle(.secondary)
            if let item,item.state=="Downloading" || item.state=="Paused" {ProgressView(value:item.progress)}
            if let text=metadata?.description {Text(text).font(.system(size:12)).foregroundStyle(.secondary).lineLimit(3)}
        }.accessibilityElement(children:.contain)
    }
    private func play(_ item:OfflineItem) {guard let url=downloads.localURL(item) else {return};let media=OfflinePolicy.media(item,history:library.history);if let media {library.remember(media,videoID:item.videoID,label:item.episodeLabel ?? item.title)};DesktopPlayback.shared.play(PlaybackRequest(title:item.title,videoID:item.videoID,streams:[],localURL:url,item:media))}
}
extension SportsLeague {var macAsset:String {switch self {case .premier:return "PremierLeague";case .laLiga:return "LaLiga";case .champions:return "ChampionsLeague";case .nba:return "NBA"}}}
struct MacChannels:View {
    var league:SportsLeague?
    var embedded=false
    @EnvironmentObject var library:MediaLibrary
    @State private var listings:[SportsListing]=[]
    @State private var all:[MediaItem]=[]
    @State private var query=""
    @State private var loading=false
    @State private var error:String?
    @State private var playError:String?
    @State private var starting:String?
    @State private var playbackTask:Task<Void,Never>?
    @State private var showGeneral=false
    @State private var limit=6
    private var isFixture:Bool {ProcessInfo.processInfo.arguments.contains("--sports-layout-demo")}
    private var grouped:[SportsChannelGroup] {SportsPolicy.groups(listings,league:league).filter {group in query.isEmpty || group.listings.contains {matches($0.item)}}}
    private var exact:[SportsChannelGroup] {grouped.filter {$0.league==league}}
    private var general:[SportsChannelGroup] {grouped.filter {$0.league==nil}}
    private var suggested:[SportsChannelGroup] {Array(general.filter {group in league.map {SportsPolicy.broadcasterPriority(group.item,league:$0)<100} ?? false}.prefix(6))}
    private var other:[SportsChannelGroup] {let ids=Set(suggested.map(\.id));return general.filter {!ids.contains($0.id)}}
    private func matches(_ item:MediaItem)->Bool {query.isEmpty || item.name.localizedCaseInsensitiveContains(query)}
    var body:some View {
        Group {
            if embedded {content}
            else {ScrollView {content.padding(.horizontal,28).padding(.top,64).padding(.bottom,40)}.background(Theme.background).navigationTitle(league?.rawValue ?? "All channels")}
        }.task {await load()}.onDisappear {playbackTask?.cancel()}
    }
    private var content:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Text(league.map {$0.rawValue+" broadcasters"} ?? "All Channels").font(.system(size:20,weight:.bold))
                Spacer()
                if loading {ProgressView().controlSize(.small)}
                else {Button {Task {await load()}} label: {Image(systemName:"arrow.clockwise")}.buttonStyle(.borderless).help("Refresh channels").accessibilityLabel("Refresh channels")}
            }
            if league==nil || listings.count>6 {
                HStack(spacing:8) {Image(systemName:"magnifyingglass").foregroundStyle(.white.opacity(0.4));TextField("Find a channel",text:$query).textFieldStyle(.plain)}
                    .font(.system(size:14)).padding(.horizontal,12).frame(width:320,height:36).background(Theme.surface2,in:RoundedRectangle(cornerRadius:10))
                    .onChange(of:query) {_,_ in limit=6}
            }
            if let playError {Label(playError,systemImage:"exclamationmark.circle").font(.callout).foregroundStyle(.secondary)}
            if let error {Text(error).font(.callout).foregroundStyle(.secondary)}
            if league != nil {
                if !exact.isEmpty {
                    channelGrid(Array(exact.prefix(limit)))
                    if exact.count>limit {Button("Show more (\(exact.count-limit))") {limit+=6}.buttonStyle(.borderless)}
                } else if !loading {
                    Text(general.isEmpty ? "No channels are available from your sources right now." : "Check the broadcasters below for coverage of your game.").foregroundStyle(.secondary).font(.callout)
                }
                if !suggested.isEmpty {
                    Text("Sports broadcasters").font(.headline)
                    Text("Coverage varies by region and schedule.").font(.caption).foregroundStyle(.secondary)
                    channelGrid(suggested)
                }
                if !other.isEmpty {
                    BBDisclosure(title:"Other sports channels (\(other.count))") {
                        VStack(alignment:.leading,spacing:14) {
                            Text("These broadcasters cover multiple sports. Check their schedule for your match.").font(.caption).foregroundStyle(.secondary)
                            channelGrid(Array(other.prefix(limit)))
                            if other.count>limit {Button("Show more broadcasters") {limit+=6}.buttonStyle(BBSoftButton())}
                        }.padding(.top,4)
                    }
                }
            } else {
                let filtered=SportsPolicy.groups(all.map {SportsListing(item:$0,sourceName:"",league:nil)}).filter {group in query.isEmpty || group.listings.contains {matches($0.item)}}
                channelGrid(Array(filtered.prefix(limit)))
                if filtered.count>limit {Button("Show more channels") {limit+=12}.buttonStyle(.borderless)}
                if !loading && filtered.isEmpty {Text("No channels found.").foregroundStyle(.secondary)}
            }
            if loading && listings.isEmpty && all.isEmpty {Text("Finding channels…").font(.callout).foregroundStyle(.secondary)}
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func channelGrid(_ rows:[SportsChannelGroup])->some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:270,maximum:480),spacing:14)],alignment:.leading,spacing:14) {
            ForEach(rows) {listing in
                Button {start(listing)} label: {
                    HStack(spacing:12) {
                        if let logo=listing.item.logo ?? listing.item.poster {MacImage(urls:[logo],fit:true).padding(6).frame(width:72,height:48).background(Theme.surface2,in:RoundedRectangle(cornerRadius:10))}
                        else {Image(systemName:"tv").font(.title2).foregroundStyle(.secondary).frame(width:56,height:42)}
                        VStack(alignment:.leading,spacing:5) {Text(listing.name).font(.system(size:14,weight:.medium)).lineLimit(2);if !listing.sourceName.isEmpty {Text(listing.sourceName).font(.caption).foregroundStyle(.secondary).lineLimit(1)}}
                        Spacer(minLength:4)
                        if starting==listing.id {ProgressView().controlSize(.small)} else {Image(systemName:"play.fill").foregroundStyle(Theme.accent)}
                    }.padding(16).frame(maxWidth:.infinity,minHeight:76,alignment:.leading).background(Theme.surface,in:RoundedRectangle(cornerRadius:18)).overlay(RoundedRectangle(cornerRadius:18).strokeBorder(.white.opacity(0.06),lineWidth:0.5)).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(starting != nil).accessibilityLabel("Play "+listing.name)
            }
        }
    }
    private func start(_ channel:SportsChannelGroup) {
        let item=channel.item
        playError=nil;starting=channel.id
        playbackTask=Task {@MainActor in
            defer {starting=nil}
            if isFixture {playError="Layout preview only; no provider was contacted.";return}
            do {
                let streams=await library.sportsStreams(channel.items)
                try Task.checkCancellation()
                guard !streams.isEmpty else {playError="This channel has no playable stream right now. Try another channel.";return}
                DesktopPlayback.shared.play(PlaybackRequest(title:channel.name,videoID:item.behaviorHints?.defaultVideoId ?? item.id,streams:streams,item:item,liveItems:channel.items))
            } catch is CancellationError {} catch {playError="This channel couldn’t start. Try again or choose another channel."}
        }
    }
    private func load() async {
        guard !loading else {return}
        loading=true;defer {loading=false};listings=[];all=[];error=nil;playError=nil;limit=6;showGeneral=false
        if isFixture {
            let choices=SportsLeague.allCases.map {MediaItem(id:"layout-"+$0.id,type:"tv",name:$0.rawValue+" channel preview")}
            if let league {listings=choices.filter {league.matches($0.name)}.map {SportsListing(item:$0,sourceName:"Layout fixture",league:league)}+[SportsListing(item:MediaItem(id:"general-fixture",type:"tv",name:"General sports preview"),sourceName:"Layout fixture",league:nil)]} else {all=choices}
            if league == .premier {
                listings=["SKY SPORT PREMIER LEAGUE","SKY SPORTS PREMIER LEAGUE HD","SKY SPORTS PREMIER LEAGUE [LIVE DURING EVENTS ONLY]"].enumerated().map {index,name in SportsListing(item:MediaItem(id:"sky-\(index)|group:uk",type:"tv",name:name),sourceName:"Layout fixture",league:.premier)}
                listings.append(SportsListing(item:MediaItem(id:"sky-main",type:"tv",name:"Sky Sports Main Event"),sourceName:"Layout fixture",league:nil))
            } else if league == .nba {
                listings=["ESPN1 HD","ESPN1","NBC","Sportsnet","TSN1","Sky Sports Main Event"].map {SportsListing(item:MediaItem(id:$0+"|group:uk",type:"tv",name:$0),sourceName:"Layout fixture",league:nil)}
            }
            return
        }
        var failures=0
        let requests=league.map {SportsPolicy.requests(library.catalogs,league:$0)} ?? library.catalogs.filter(SportsPolicy.isLiveCatalog).map {SportsCatalogRequest(choice:$0,genre:$0.catalog.required.contains("genre") ? ($0.catalog.extra?.first(where:{$0.name=="genre"})?.options?.first ?? "") : "")}
        await withTaskGroup(of:(SportsCatalogRequest,[MediaItem],Bool).self) {group in
            for request in requests.prefix(12) {
                group.addTask {
                    do {return (request,try await library.api.catalog(request.choice,genre:request.genre),false)}
                    catch {return (request,[],true)}
                }
            }
            for await (request,items,failed) in group {
                guard !Task.isCancelled else {group.cancelAll();return}
                if failed {failures+=1}
                if let league {listings=SportsPolicy.unique(listings+SportsPolicy.listings(items,request:request,league:league))} else {all += items}
            }
        }
        var seen=Set<String>();all=all.filter {seen.insert(($0.sourceID ?? "")+":"+$0.type+":"+$0.id).inserted}
        if failures>0 {error="Some sources are unavailable. You can refresh to try again."}
    }
}
// Settings: one centred column of grouped rows (Relay's settings layout), with ChatGPT as a
// sub-page in the same column and a single back control.
struct MacSettings:View {
    @State private var choosingPicture=false
    var close:()->Void
    @EnvironmentObject var library:MediaLibrary
    @ObservedObject private var chatGPT=ChatGPTConnection.shared
    @State private var link=""
    @State private var message=""
    @State private var signingIn=false
    @State private var showingChatGPT=MacScreenRoute.screen=="chatgpt"
    @State private var loginTask:Task<Void,Never>?
    @AppStorage("blackbox.autoSkipSegments") private var autoSkipSegments = false
    @AppStorage("blackbox.preferEfficientStreams") private var preferEfficient = true
    @AppStorage("streamline.autoplayNext") private var autoplay=true
    @AppStorage("blackbox.offline.limitGB") private var limit=50
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:26) {
                HStack(spacing:10) {
                    Button {if showingChatGPT {withAnimation(.easeOut(duration:0.18)) {showingChatGPT=false}} else {close()}} label: {
                        Image(systemName:"chevron.left").font(.system(size:13,weight:.semibold)).frame(width:30,height:30).background(.white.opacity(0.08),in:Circle())
                    }.buttonStyle(.plain).help(showingChatGPT ? "Back to Settings" : "Back to browsing").accessibilityLabel(showingChatGPT ? "Back to Settings" : "Back to browsing").keyboardShortcut("[",modifiers:.command)
                    Text(showingChatGPT ? "ChatGPT" : "Settings").font(.system(size:28,weight:.bold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                }
                if showingChatGPT {MacChatGPTSettings()} else {groups}
            }.frame(maxWidth:640).padding(.horizontal,28).padding(.top,26).padding(.bottom,48).frame(maxWidth:.infinity)
        }.scrollIndicators(.never).background(Theme.background).environment(\.colorScheme,.dark)
        .sheet(isPresented:$choosingPicture) {
            PictureGallery(viewer:library.accountEmail,history:library.history)
        }
        .onDisappear {loginTask?.cancel();signingIn=false}
    }
    @ViewBuilder private var groups:some View {
        BBGroup(title:"Account",footer:[message,library.syncMessage].filter {!$0.isEmpty}.joined(separator:" ").nilIfEmpty) {
            if ProfilePictures.shared.available {
                BBRow(title:"Profile picture",detail:"",icon:"person.crop.circle") {
                    ProfilePortrait(library.accountEmail,size:36)
                    Button("Change Picture") {choosingPicture=true}.buttonStyle(BBSoftButton())
                }
            }
            if library.accountEmail.isEmpty {
                BBRow(title:"Stremio",detail:"Connect to bring over your sources, watchlist and progress.",icon:"person.crop.circle") {
                    if signingIn {Button("Cancel") {loginTask?.cancel();signingIn=false}.buttonStyle(BBSoftButton())}
                    Button(signingIn ? "Waiting for browser…" : "Sign In") {beginSignIn()}.buttonStyle(MacPrimaryButton()).disabled(signingIn)
                }
            } else {
                BBRow(title:library.accountEmail,detail:"Stremio · \(library.addons.count) sources",icon:"person.crop.circle") {
                    Button(library.syncing ? "Syncing…" : "Sync Now") {Task {await library.refreshAccount()}}.buttonStyle(BBSoftButton()).disabled(library.syncing)
                }
                BBRowButton(title:"Sign Out",icon:"rectangle.portrait.and.arrow.right",destructive:true) {library.signOut()}
            }
        }
        BBGroup(title:"For You") {
            BBRowButton(title:"ChatGPT",detail:chatGPT.connected ? (chatGPT.enabled ? "On · " : "Off · ")+(chatGPT.models.first {$0.slug==chatGPT.model}?.displayName ?? "Connected") : "Not connected",icon:"sparkles",chevron:true) {
                withAnimation(.easeOut(duration:0.18)) {showingChatGPT=true}
            }
        }
        BBGroup(title:"Playback",footer:"Subtitles start off. Space pauses, ← and → skip 15 seconds, F toggles full screen.") {
            BBRow(title:"Play the next episode automatically") {BBSwitch(isOn:$autoplay)}
            BBRow(title:"Skip intros, recaps and endings") {BBSwitch(isOn:$autoSkipSegments)}
            BBRow(title:"Prefer energy-efficient streams",detail:"Picks streams your Mac decodes in hardware, usually 1080p over heavy 4K files.") {BBSwitch(isOn:$preferEfficient)}
        }
        BBGroup(title:"Downloads") {
            BBRow(title:"Storage limit",detail:"How much space downloads can use on this Mac.") {
                BBChoiceButton(options:[10,25,50,100,200,500].map {($0,"\($0) GB")},selection:$limit,width:140)
            }
        }
        BBGroup(title:"Sources") {
            BBRow(title:"\(library.addons.count) \(library.addons.count==1 ? "source" : "sources") connected",icon:"puzzlepiece.extension")
            BBRow(title:"Add a private source",detail:"Paste an addon manifest link.") {
                SecureField("Manifest link",text:$link).textFieldStyle(.plain).font(.system(size:13)).padding(.horizontal,10).frame(width:200,height:30)
                    .background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:8).strokeBorder(BB.hairline,lineWidth:0.5))
                Button("Connect") {Task {do {try await library.connectAddon(link);link="";message="Source connected."} catch {message=error.localizedDescription}}}.buttonStyle(BBSoftButton()).disabled(link.isEmpty)
            }
        }
        BBGroup(title:"About") {
            BBRow(title:"BlackBox 1.6",detail:"Video playback: VideoLAN VLCKit (LGPL 2.1). MovieLens-derived recommendation data is for personal, noncommercial use.",icon:"info.circle")
            BBRowButton(title:"VideoLAN source and license",icon:"arrow.up.right.square",chevron:true) {NSWorkspace.shared.open(URL(string:"https://code.videolan.org/videolan/VLCKit")!)}
        }
    }
    private func beginSignIn() {
        signingIn=true;message=""
        loginTask=Task {@MainActor in
            defer {signingIn=false}
            do {let connection=try await library.cloud.createLoginLink();NSWorkspace.shared.open(connection.url)
                for _ in 0..<100 {try await Task.sleep(for:.seconds(3));try Task.checkCancellation();if let account=try await library.cloud.linkedAccount(connection.code) {try await library.acceptLinkedAccount(token:account.token,email:account.email);message="Connected";return}}
                message="Sign-in expired. Try again."
            } catch {if !Task.isCancelled {message=error.localizedDescription}}
        }
    }
}
private extension String {var nilIfEmpty:String? {isEmpty ? nil : self}}

/// ChatGPT for For You, drawn inside Settings' column.
struct MacChatGPTSettings:View {
    @ObservedObject private var connection=ChatGPTConnection.shared
    var body:some View {
        VStack(alignment:.leading,spacing:24) {
            Text("Tell For You what you’re in the mood for. ChatGPT helps turn it into something to watch, using your ChatGPT plan and its limits.")
                .font(.system(size:14)).foregroundStyle(.white.opacity(0.6)).fixedSize(horizontal:false,vertical:true)
            if connection.connected {
                BBGroup(footer:connection.working || connection.failure != nil ? nil : connection.status) {
                    BBRow(title:connection.email,detail:"ChatGPT connected",icon:"checkmark.seal") {
                        BBMoreButton(help:"ChatGPT account",size:28,width:200) {[.button("Sign In Again",icon:"arrow.clockwise") {connection.signIn()},.button("Disconnect",icon:"xmark.circle",destructive:true) {Task {await connection.disconnect()}}]}
                    }
                    BBRow(title:"Use ChatGPT in For You") {BBSwitch(isOn:$connection.enabled)}
                    if !connection.models.isEmpty {
                        BBRow(title:"Model",detail:"Bigger models think longer before answering.") {BBChoiceButton(options:connection.models.map {($0.slug,$0.displayName)},selection:$connection.model,width:220)}
                    }
                }
            } else {
                Button {connection.signIn()} label: {
                    Text(connection.working ? "Waiting for sign-in…" : "Continue with ChatGPT").font(.system(size:14,weight:.semibold)).foregroundStyle(.black)
                        .frame(maxWidth:.infinity).frame(height:42).background(.white,in:RoundedRectangle(cornerRadius:12,style:.continuous))
                }.buttonStyle(.plain).disabled(connection.working).accessibilityIdentifier("chatgpt.signin")
            }
            if connection.working {
                HStack(spacing:10) {ProgressView().controlSize(.small);Text(connection.status).font(.system(size:13)).foregroundStyle(.white.opacity(0.7));Spacer();Button("Cancel") {connection.cancelSignIn()}.buttonStyle(BBSoftButton())}
                    .padding(.horizontal,16).padding(.vertical,10).background(Theme.surface,in:RoundedRectangle(cornerRadius:14))
            } else if let failure=connection.failure {
                HStack(spacing:10) {
                    Image(systemName:"exclamationmark.circle.fill").foregroundStyle(.orange)
                    Text(connection.status).font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    if failure.kind != .consent {Button("Check Again") {Task {await connection.refreshModels()}}.buttonStyle(BBSoftButton())}
                }.padding(.horizontal,16).padding(.vertical,10).background(.orange.opacity(0.1),in:RoundedRectangle(cornerRadius:14))
            }
            BBGroup {
                BBRowButton(title:"Manage ChatGPT usage",detail:"Opens ChatGPT’s settings. No separate API billing.",icon:"arrow.up.right.square",chevron:true) {NSWorkspace.shared.open(URL(string:"https://chatgpt.com/settings/usage")!)}
                if connection.connected {BBRowButton(title:"Check connection",icon:"antenna.radiowaves.left.and.right") {Task {await connection.refreshModels()}}}
            }
            BBDisclosure(title:"What’s shared with ChatGPT") {
                Text("When it’s on, your For You messages, the recent conversation and titles you’ve rated go to OpenAI. Streaming credentials never do. BlackBox can’t read your ChatGPT history, and local recommendations keep working without it.")
                    .font(.system(size:12)).foregroundStyle(BB.faint).fixedSize(horizontal:false,vertical:true).padding(.leading,16)
            }
        }
        .task {await connection.restore();if connection.connected {await connection.refreshModels()}}
        .onChange(of:connection.browser?.id) {_,id in
            if id != nil,let url=connection.browser?.url {NSWorkspace.shared.open(url)}
        }
        .onChange(of:connection.working) {wasWorking,isWorking in
            if wasWorking && !isWorking {NSApp.activate(ignoringOtherApps:true)}
        }
        .alert("You’re using your ChatGPT plan",isPresented:$connection.welcome) {Button("Got it",role:.cancel) {}} message: {Text("Eligible For You requests use your ChatGPT plan. Manage app usage and access in ChatGPT Settings.")}
    }
}
extension MediaLibrary {
    // Mac resume shelves keep a finished series as an Up Next card.
    var upNext:[WatchEntry] {continueWatching}
    /// Every title with real viewing, most recent first, one card per show.
    var watchedTitles:[MediaItem] {
        var seen=Set<String>()
        return history.sorted {$0.updated>$1.updated}.filter {ViewingSignal.meaningful($0) && ["series","movie","anime"].contains($0.item.type)}.map(\.item).filter {seen.insert($0.type+":"+$0.id).inserted}
    }
}

struct DesktopSheetLayout: ViewModifier {
    var height: CGFloat = 540
    func body(content: Content) -> some View {
        content.frame(width: 680, height: height)
    }
}

/// The "…" menu on a title: its card, a rating chip row, then actions (Oct 25 redesign).
enum MacTitleMenu {
    @MainActor static func items(_ item:MediaItem,taste:TasteStore,set:((TasteOpinion)->Void)?=nil,extra:[BBMenuItem])->[BBMenuItem] {
        let current=taste.snapshot.entries.first(where:{$0.id==item.id})?.opinion
        func apply(_ opinion:TasteOpinion) {if current==opinion {taste.remove(item.id)} else if let set {set(opinion)} else {taste.set(opinion,for:item)}}
        let facts=([item.releaseInfo]+(item.genres ?? []).prefix(2).map {Optional($0)}).compactMap {$0}.joined(separator:" · ")
        var items:[BBMenuItem]=[
            .card(item.name,detail:facts.isEmpty ? nil : facts,artwork:[item.poster,item.background].compactMap {$0}),
            .chips("Your rating",[
                BBChip(title:"Love",icon:"heart",on:current == .love,tint:Color(red:1,green:0.36,blue:0.48)) {apply(.love)},
                BBChip(title:"Like",icon:"hand.thumbsup",on:current == .like) {apply(.like)},
                BBChip(title:"Not for me",icon:"hand.thumbsdown",on:current == .dislike,tint:.orange) {apply(.dislike)}
            ]),
            .divider
        ]
        items += extra
        items += [.button("Already Watched",icon:"checkmark.circle",checked:current == .watched) {apply(.watched)},
                  .button("Not Tonight",icon:"moon",checked:current == .tonight) {apply(.tonight)}]
        if current != nil || taste.snapshot.snoozed[item.id] != nil {items += [.divider,.button("Clear Rating",icon:"arrow.uturn.backward") {taste.remove(item.id)}]}
        return items
    }
}

/// The sidebar's surface: Liquid Glass on macOS 26, a dark material before it.
struct MacGlassPanel:ViewModifier {
    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:20,style:.continuous)
        if #available(macOS 26,*) {
            content.glassEffect(.regular.tint(Theme.sidebar.opacity(0.35)),in:shape)
        } else {
            content.background(.ultraThinMaterial,in:shape).overlay(shape.strokeBorder(.white.opacity(0.1),lineWidth:0.5))
        }
    }
}
