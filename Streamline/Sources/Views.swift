import SwiftUI
import UniformTypeIdentifiers
import SafariServices

// Debug builds only: `--screen=<name>` opens one screen directly, so screenshots
// can be captured in a headless simulator. Release builds always start on Home.
enum ScreenshotRoute {
    static var screen: String {
        #if DEBUG
        ProcessInfo.processInfo.arguments.first(where:{$0.hasPrefix("--screen=")}).map { String($0.dropFirst(9)) } ?? ""
        #else
        ""
        #endif
    }
    static var tab: Int { ["foryou":1,"live":2,"live-player":2,"live-controls":2,"library":3,"downloads":3,"search":4,"search-results":4][screen] ?? 0 }
}
// Real horizontal safe-area insets (the Duo's side status/tab column), read once around the TabView by `.sideColumn()`.
private struct SideInsetsKey: EnvironmentKey {static let defaultValue = EdgeInsets()}
extension EnvironmentValues {
    var sideInsets:EdgeInsets {get {self[SideInsetsKey.self]} set {self[SideInsetsKey.self] = newValue}}
}
// Backgrounds, artwork and shelves run under the column; text and controls use `pageInset`/`BBLayout.padLeading`.
// Read once around the TabView: inside a tab the side column is already taken out, so it reads as zero.
extension EdgeInsets {
    var hasPhoneRail:Bool { UIDevice.current.userInterfaceIdiom == .phone && max(leading,trailing) >= 44 }
}
struct BBSideColumn: ViewModifier {
    func body(content:Content) -> some View {
        GeometryReader { geometry in content.environment(\.sideInsets,EdgeInsets(top:0,leading:geometry.safeAreaInsets.leading,bottom:0,trailing:geometry.safeAreaInsets.trailing)) }
    }
}
extension View {
    func sideColumn() -> some View {modifier(BBSideColumn())}
    func accountRail(_ side:EdgeInsets) -> some View {
        overlay {
            if side.hasPhoneRail {
                GeometryReader { geo in
                    ProfileButton()
                        .position(x:side.leading>side.trailing ? side.leading/2 : geo.size.width-side.trailing/2,
                                  y:geo.size.height/3)
                }.ignoresSafeArea(.container,edges:.horizontal)
            }
        }
    }
    func fullBleed() -> some View {ignoresSafeArea(.container,edges:.horizontal)}
    func pageInset(_ layout:BBLayout,_ sign:CGFloat = 1) -> some View {padding(.leading,sign*layout.padLeading).padding(.trailing,sign*layout.padTrailing)}
}
struct BBLayout {
    let regular:Bool
    var side = EdgeInsets()
    var padLeading:CGFloat {pagePadding+side.leading}
    var padTrailing:CGFloat {pagePadding+side.trailing}
    var posterWidth:CGFloat {regular ? 168 : 132}
    var resumeWidth:CGFloat {regular ? 300 : 285}
    var resumeHeight:CGFloat {regular ? 178 : 170}
    var pagePadding:CGFloat {regular ? 28 : 20}
    var gridGutter:CGFloat {regular ? 16 : 12}
    var posterColumns:[GridItem] {regular ? [GridItem(.adaptive(minimum:150),spacing:16)] : Array(repeating:GridItem(.flexible(),spacing:12),count:3)}
    func sectionSpacing(_ compact:CGFloat) -> CGFloat {regular ? 32 : compact}
    // Shelf cards (fixed width) grow; full-width list cards fill their grid cell instead.
    func matchWidth(_ compact:CGFloat?) -> CGFloat? {regular && compact != nil ? 340 : compact}
}
struct BBReadableColumn: ViewModifier {
    let regular:Bool
    func body(content:Content) -> some View {
        if regular {content.frame(maxWidth:680).frame(maxWidth:.infinity)} else {content}
    }
}
private struct BBTabStyle: ViewModifier {
    func body(content:Content) -> some View {
        if #available(iOS 18.0, *) {content.tabViewStyle(.sidebarAdaptable)} else {content}
    }
}
struct RootView: View {
    @EnvironmentObject var library: MediaLibrary
    @State private var tab = ScreenshotRoute.tab
    @State private var detailDemo = ScreenshotRoute.screen == "detail"
    @Environment(\.scenePhase) var scenePhase
    @State private var demo: PlaybackRequest?
    @State private var chatGPTDemo=false
    @State private var seasonDemo=false
    @ObservedObject private var homeTaste = TasteStore.shared
    @ObservedObject private var liveEmbed = LiveEmbed.shared
    var body: some View {
        TabView(selection:$tab) {
            DiscoverView().tabItem {Label("Home",systemImage:"house.fill")}.tag(0)
            ForYouView().tabItem {Label("For You",systemImage:"person.fill")}.tag(1)
            LiveView().tabItem {Label("Live",systemImage:"sportscourt")}.tag(2)
            LibraryView().tabItem {Label("Library",systemImage:"square.stack.fill")}.tag(3)
            SearchView().tabItem {Label("Search",systemImage:"magnifyingglass")}.tag(4)
        }
        .modifier(BBTabStyle())
        .sideColumn()
        .sheet(isPresented:$detailDemo) {NavigationStack {DetailView(item:MediaItem(id:"tt1486217",type:"series",name:"Archer"))}}
        .task(id:library.scheduleKey) {await library.loadEpisodeDetails()}
        .task(id:HomeFeedPolicy.key(history:library.history,bookmarks:library.bookmarks,revision:homeTaste.revision)) {await HomeFeedStore.shared.load(library)}
        .onChange(of:library.scope) { _,_ in liveEmbed.close() }
        .onChange(of:scenePhase) { _, phase in
            if phase == .background { Task { await library.flushSync() } }
            if phase == .active { DownloadStore.shared.connectQueue(library); Task { if library.accountEmail.isEmpty { await library.flushSync() } else { await library.refreshAccount() } } }
        }
        .sheet(isPresented:$seasonDemo) {
            #if DEBUG
            NavigationStack { DetailView(item:SeasonDownloadPolicy.fixture) }
            #endif
        }
        .sheet(isPresented:$chatGPTDemo) {NavigationStack {ChatGPTSettingsView()}}
        .fullScreenCover(item: $demo) { PlayerScreen(request: $0) }
        .fullScreenCover(isPresented:Binding(get:{!liveEmbed.tiles.isEmpty},set:{ if !$0 { liveEmbed.close() } })) { LivePlayerScreen() }
        .task {
            await library.restoreConnection()
            DownloadStore.shared.connectQueue(library)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--season-download-demo") {seasonDemo=true}
            if ["live-player","live-controls"].contains(ScreenshotRoute.screen) { EmbedWebView.testMuted = true; await LiveStore.shared.load(); if let match = LiveStore.shared.live.first { LiveEmbed.shared.open(match) } }
            if ProcessInfo.processInfo.arguments.contains("--chatgpt-settings-demo") {chatGPTDemo=true}
            DownloadStore.shared.seedLayoutDownloads()
            if (ProcessInfo.processInfo.arguments.contains("--playback-demo") || ProcessInfo.processInfo.arguments.contains("--controls-demo") || ProcessInfo.processInfo.arguments.contains("--subtitle-layout-demo") || ProcessInfo.processInfo.arguments.contains("--skip-demo") || ProcessInfo.processInfo.arguments.contains("--skip-auto-demo")), let url = Bundle.main.url(forResource: "Demo", withExtension: "mkv") {
                demo = PlaybackRequest(title: "Playback test", videoID: "test", streams: [], localURL: url)
            }
            if ProcessInfo.processInfo.arguments.contains("--thermal-bridgerton-demo"),
               let entry = library.history.first(where:{$0.item.name.localizedCaseInsensitiveContains("Bridgerton")}),
               let streams = try? await library.streams(entry.item,videoID:entry.videoID) {
                demo = PlaybackRequest(title:"Muted playback diagnostic",videoID:entry.videoID,streams:StreamPolicy.candidates(streams),item:entry.item)
            }
            if ProcessInfo.processInfo.arguments.contains("--thermal-fixture-demo"), let url = Bundle.main.url(forResource:"HEVCTest",withExtension:"mp4") {
                demo = PlaybackRequest(title:"Muted HEVC diagnostic",videoID:"thermal-test",streams:[],localURL:url)
            }
            if ProcessInfo.processInfo.arguments.contains("--pip-demo") {
                let fixture = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("NativePlaybackTest.mp4")
                demo = PlaybackRequest(title:"Native PiP test",videoID:"pip-test",streams:[MediaStream(url:"https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8")],localURL:FileManager.default.fileExists(atPath:fixture.path) ? fixture : nil)
            }
            if ProcessInfo.processInfo.arguments.contains("--hevc-demo"), let url = Bundle.main.url(forResource:"HEVCTest",withExtension:"mp4") {
                demo = PlaybackRequest(title:"1080p HEVC 10-bit test",videoID:"hevc-test",streams:[],localURL:url)
            }
            if ProcessInfo.processInfo.arguments.contains("--resume-demo"), let url = Bundle.main.url(forResource:"Demo",withExtension:"mkv") {
                library.remember(MediaItem(id:"local:resume",name:"Resume test"),videoID:"resume-test",label:"Resume test")
                library.progress(videoID:"resume-test",seconds:35,duration:75)
                demo = PlaybackRequest(title:"Resume test",videoID:"resume-test",streams:[],localURL:url)
            }
            if ProcessInfo.processInfo.arguments.contains("--next-demo"), let url = Bundle.main.url(forResource:"HEVCTest",withExtension:"mp4") {
                let item = MediaItem(id:"fixture-series",type:"series",name:"Next episode test",videos:[Episode(id:"fixture:1:1",title:"First",season:1,episode:1),Episode(id:"fixture:1:2",title:"Second",season:1,episode:2)])
                demo = PlaybackRequest(title:"Next episode test · First",videoID:"fixture:1:1",streams:[],localURL:url,item:item)
                library.remember(item,videoID:"fixture:1:1",label:"First")
            }
            if ProcessInfo.processInfo.arguments.contains("--fallback-demo") {
                demo = PlaybackRequest(title:"Fallback test", videoID:"test", streams:[
                    MediaStream(name:"Unavailable",url:"https://download.blender.org/peach/trailer/missing-test-stream.mov"),
                    MediaStream(name:"Blender trailer",url:"https://download.blender.org/peach/trailer/trailer_480p.mov")
                ])
            }
            if ProcessInfo.processInfo.arguments.contains("--live-recovery-demo") {
                let item = MediaItem(id:"fixture-live",type:"tv",name:"HLS recovery test",behaviorHints:MetadataHints(isLive:true))
                demo = PlaybackRequest(title:item.name,videoID:item.id,streams:[MediaStream(name:"Unavailable test source",url:"https://example.com/missing-live.m3u8")],item:item)
                library.remember(item,videoID:item.id,label:item.name)
            }
            if ProcessInfo.processInfo.arguments.contains("--download-demo") {
                try? DownloadStore.shared.start(stream:MediaStream(name:"Trailer",url:"https://download.blender.org/peach/trailer/trailer_480p.mov"),title:"Big Buck Bunny trailer · Download test",videoID:"download-test")
            }
            if ProcessInfo.processInfo.arguments.contains("--download-error-demo") {
                try? DownloadStore.shared.start(stream:MediaStream(name:"HTML",url:"https://example.com/"),title:"Invalid video · Error test",videoID:"error-test")
            }
            if ProcessInfo.processInfo.arguments.contains("--offline-demo"), let item = DownloadStore.shared.items.first(where: {$0.state == "Ready"}), let url = DownloadStore.shared.localURL(item) {
                demo = PlaybackRequest(title:"Offline playback test",videoID:item.videoID,streams:[],localURL:url)
            }
            #endif
        }
    }
}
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
struct ProfileButton: View {
    @EnvironmentObject var library: MediaLibrary
    @State private var settings = ["settings","pictures"].contains(ScreenshotRoute.screen)
    var body: some View {
        Button { settings = true } label: { Image(systemName:"person.crop.circle.fill").font(.system(size:36)).symbolRenderingMode(.hierarchical).foregroundStyle(.white).frame(width:44,height:44).background(.ultraThinMaterial,in:Circle()).overlay { ProfilePortrait(library.accountEmail,size:44) } }.buttonStyle(.plain).accessibilityLabel("Account and settings")
            .sheet(isPresented:$settings) { SettingsView() }
    }
}
struct PageHeading: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    let title:String
    var body: some View { HStack { Text(title).font(.system(size:34,weight:.bold)); Spacer(); if !side.hasPhoneRail {ProfileButton()} }.pageInset(layout).padding(.top,12).padding(.bottom,12) }
}
struct PosterCard: View {
    let item:MediaItem
    var showTitle = false
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Artwork(item:item).aspectRatio(2/3,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:12)).overlay { RoundedRectangle(cornerRadius:12).stroke(.white.opacity(0.12),lineWidth:0.5) }
            if showTitle { Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(2) }
        }.accessibilityElement(children:.ignore).accessibilityLabel(item.name)
    }
}
struct PosterShelf: View {
    var captions:[String:String]=[:]
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    let title:String
    let items:[MediaItem]
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text(title).font(.title2.bold()).pageInset(layout)
            ScrollView(.horizontal) { LazyHStack(alignment:.top,spacing:layout.gridGutter) { ForEach(items.prefix(20)) { item in NavigationLink { DetailView(item:item) } label: {
                VStack(alignment:.leading) {
                    PosterCard(item:item)
                    if let caption=captions[item.id] {Text(caption).font(.caption).foregroundStyle(.secondary)}
                }.frame(width:layout.posterWidth)
            }.buttonStyle(.plain) } }.pageInset(layout) }.scrollIndicators(.hidden)
        }.task(id:items) { await MediaArtworkCache.shared.warm(items) }
    }
}
struct ContinueShelf: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @EnvironmentObject var library:MediaLibrary
    @State private var playback:PlaybackRequest?
    @State private var playbackIssue:String?
    @State private var pending:String?
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Continue Watching").font(.title2.bold()).pageInset(layout)
            ScrollView(.horizontal) { HStack(spacing:layout.gridGutter) { ForEach(library.continueWatching.prefix(12)) { entry in
                NavigationLink { DetailView(item:entry.item,preferredVideo:entry.targetID) } label: {
                    ZStack(alignment:.bottomLeading) {
                        Artwork(item:entry.item,wide:true,title:"")
                        LinearGradient(colors:[.clear,.black.opacity(0.9)],startPoint:.center,endPoint:.bottom)
                        VStack(alignment:.leading,spacing:8) {
                            Text(entry.item.name).font(.headline).lineLimit(1)
                            HStack(spacing:8) {
                                if pending == entry.id { ProgressView() } else { Image(systemName:"play.fill") }
                                if entry.upNext == nil && entry.duration > 0 {
                                    ProgressView(value:min(entry.seconds,entry.duration),total:entry.duration).tint(.white).frame(width:42)
                                }
                                Text(entry.shelfLabel).lineLimit(1)
                            }.font(.caption).foregroundStyle(.white.opacity(0.8))
                        }.padding(14)
                    }.frame(width:layout.resumeWidth,height:layout.resumeHeight).clipShape(RoundedRectangle(cornerRadius:13))
                }.buttonStyle(.plain).disabled(pending != nil)
                .contextMenu {
                    library.cardMenu(entry) { episode, restart in
                        guard pending == nil else {return}
                        pending = entry.id
                        Task {
                            defer { pending = nil }
                            do { playback = try await library.playCard(entry,episode:episode,startOver:restart) }
                            catch { playbackIssue = error.localizedDescription }
                        }
                    }
                }
            } }.pageInset(layout) }.scrollIndicators(.hidden)
        }
        .fullScreenCover(item:$playback) { PlayerScreen(request:$0) }
        .alert("Playback Unavailable",isPresented:Binding(get:{playbackIssue != nil},set:{if !$0 {playbackIssue=nil}})) {
            Button("OK") {}
        } message:{Text(playbackIssue ?? "")}
    }
}
struct StatusScrim: View {
    let height:CGFloat
    var body: some View { LinearGradient(colors:[.black.opacity(0.75),.clear],startPoint:.top,endPoint:.bottom).frame(height:height+28).frame(maxHeight:.infinity,alignment:.top).ignoresSafeArea(.container,edges:[.top,.horizontal]).allowsHitTesting(false).accessibilityHidden(true) }
}
struct DiscoverView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @ObservedObject private var taste=TasteStore.shared
    @EnvironmentObject var library:MediaLibrary
    @ObservedObject private var home=HomeFeedStore.shared
    private var feed:HomeFeed {home.feed}
    private var error:String? {home.error}
    private var loading:Bool {home.loading}
    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let width = geometry.size.width+side.leading+side.trailing
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:layout.sectionSpacing(30)) {
                        if let hero = feed.hero {
                            heroView(hero,height:layout.regular ? min(width*0.62,600) : min(680,width*1.46),top:geometry.safeAreaInsets.top)
                        } else {
                            ZStack {
                                LinearGradient(colors:[Theme.surface,.black],startPoint:.top,endPoint:.bottom)
                                Group { if loading { ProgressView().accessibilityLabel("Loading titles") } else { Image(systemName:"film").font(.largeTitle) } }.foregroundStyle(.secondary)
                            }.frame(height:layout.regular ? min(width*0.62,600) : min(680,width*1.46)).overlay(alignment:.top) {
                                PageHeading(title:"Home").padding(.top,max(52,geometry.safeAreaInsets.top))
                            }
                        }
                        if !library.continueWatching.isEmpty { ContinueShelf() }
                        HomeLiveShelf()
                        let upcoming=library.comingUp
                        if !upcoming.isEmpty {PosterShelf(captions:Dictionary(uniqueKeysWithValues:upcoming.map {($0.item.id,$0.caption)}),title:"Coming Up",items:upcoming.map(\.item))}
                        if let error { StatusCard(title:"Could not load titles",detail:error,symbol:"wifi.exclamationmark") { Task { await load(refresh:true) } }.pageInset(layout) }
                        if let personal = feed.shelves.first(where:{$0.id == "personal"}) { PosterShelf(title:personal.title,items:personal.items) }
                        if !library.bookmarks.isEmpty { PosterShelf(title:"Your Watchlist",items:library.bookmarks) }
                        ForEach(feed.shelves.filter {$0.id != "personal"}) { shelf in PosterShelf(title:shelf.title,items:shelf.items) }
                    }.padding(.bottom,30)
                }.ignoresSafeArea(.container,edges:[.top,.horizontal]).accountRail(side).background(.black).overlay(alignment:.top) { StatusScrim(height:geometry.safeAreaInsets.top) }.toolbar(.hidden,for:.navigationBar).refreshable { await load(refresh:true) }
            }.task(id:HomeFeedPolicy.key(history:library.history,bookmarks:library.bookmarks,revision:taste.revision)) { await load() }
        }
    }
    private func heroView(_ item:MediaItem,height:CGFloat,top:CGFloat) -> some View {
        ZStack(alignment:.bottom) {
            // Unfolded the banner is wide, so the landscape backdrop fits where the tall poster would be cropped.
            Artwork(item:item,wide:layout.regular,title:"")
            LinearGradient(stops:[.init(color:.black.opacity(0.2),location:0),.init(color:.clear,location:0.35),.init(color:.black.opacity(0.85),location:0.78),.init(color:.black,location:1)],startPoint:.top,endPoint:.bottom)
            VStack(alignment:layout.regular ? .leading : .center,spacing:12) {
                Text(item.name).font(.system(size:32,weight:.bold)).multilineTextAlignment(layout.regular ? .leading : .center).lineLimit(2)
                Text(([item.type == "movie" ? "Movie" : "TV Show"] + Array((item.genres ?? []).prefix(2))).joined(separator:" · ")).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                HStack(spacing:12) {
                    NavigationLink { DetailView(item:item) } label: { Label("More Info",systemImage:"info.circle").font(.headline).foregroundStyle(.black).frame(width:210,height:50).background(.white,in:Capsule()) }.buttonStyle(.plain)
                    Button { library.toggleBookmark(item) } label: { Image(systemName:library.bookmarks.contains(where:{$0.id == item.id}) ? "checkmark" : "plus").font(.title2).frame(width:50,height:50).background(.ultraThinMaterial,in:Circle()) }.buttonStyle(.plain).accessibilityLabel("Save for later")
                }.padding(.top,4)
            }.frame(maxWidth:layout.regular ? 520 : nil,alignment:.leading)// Centred text (compact) sits in the middle of the screen: even margins, not the space beside the Duo column.
            .padding(.leading,(layout.regular ? 28 : 24)+(layout.regular ? side.leading : even)).padding(.trailing,(layout.regular ? 28 : 24)+(layout.regular ? side.trailing : even)).padding(.bottom,20).frame(maxWidth:layout.regular ? .infinity : nil,alignment:.leading)
        }.frame(height:height).clipped().overlay(alignment:.top) { PageHeading(title:"Home").padding(.top,max(52,top)) }
    }
    private func load(refresh:Bool = false) async {await home.load(library,refresh:refresh)}
}
struct SearchView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @EnvironmentObject var library:MediaLibrary
    @State private var query = ScreenshotRoute.screen == "search-results" ? "archer" : ""
    @State private var pool:[MediaItem] = []
    @State private var results:[MediaItem] = []
    @State private var loading = false
    @State private var error:String?
    let categories = ["Action","Adventure","Animation","Comedy","Documentary","Drama","Fantasy","Horror","Mystery","Romance","Science Fiction","Thriller"]
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:18,pinnedViews:[.sectionHeaders]) {
                    PageHeading(title:"Search")
                    Section {
                        if loading { ProgressView().frame(maxWidth:.infinity).padding(20) }
                        if let error { StatusCard(title:"Search unavailable",detail:error,symbol:"wifi.exclamationmark") { Task { await search() } }.pageInset(layout) }
                        if query.isEmpty {
                            LazyVGrid(columns:layout.posterColumns,spacing:layout.gridGutter) {
                                ForEach(Array(categories.enumerated()),id:\.element) { index,genre in
                                    NavigationLink { GenreView(genre:genre) } label: {
                                        ZStack(alignment:.bottomLeading) {
                                            Artwork(url:pool.first(where:{$0.genres?.contains(genre) == true})?.poster)
                                            LinearGradient(colors:[.clear,.black.opacity(0.9)],startPoint:.center,endPoint:.bottom)
                                            Text(genre).font(.system(size:16,weight:.bold)).multilineTextAlignment(.leading).padding(10)
                                        }.aspectRatio(2/3,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:12))
                                    }.buttonStyle(.plain)
                                }
                            }.pageInset(layout)
                        } else {
                            if !loading && results.isEmpty && error == nil { ContentUnavailableView.search(text:query) }
                            LazyVGrid(columns:layout.posterColumns,spacing:layout.regular ? 16 : 20) { ForEach(results) { item in NavigationLink { DetailView(item:item) } label: { PosterCard(item:item,showTitle:true) }.buttonStyle(.plain) } }.pageInset(layout)
                        }
                    } header: {
                        HStack(spacing:10) {
                            Image(systemName:"magnifyingglass").font(.title3)
                            TextField("Shows, Movies, and More",text:$query).font(.body).autocorrectionDisabled().submitLabel(.search)
                            if !query.isEmpty { Button { query = "" } label: { Image(systemName:"xmark.circle.fill") }.accessibilityLabel("Clear search") }
                        }.padding(.horizontal,16).frame(height:48).background(.ultraThinMaterial,in:Capsule()).pageInset(layout).padding(.bottom,8)
                    }
                }.padding(.bottom,30)
            }.fullBleed().accountRail(side).background(.black).toolbar(.hidden,for:.navigationBar).scrollDismissesKeyboard(.interactively)
                .task { if pool.isEmpty { async let s = library.api.browse("series"); async let m = library.api.browse("movie"); pool = (try? await Array(s.prefix(30)) + Array(m.prefix(30))) ?? [] } }
                .task(id:query) { guard !query.isEmpty else { results = [];loading = false;error = nil;return }; try? await Task.sleep(for:.milliseconds(350)); guard !Task.isCancelled else { return }; await search() }
        }
    }
    private func search() async {
        loading = true; error = nil
        do { async let s = library.api.browse("series",search:query); async let m = library.api.browse("movie",search:query);let combined = try await s+m; guard !Task.isCancelled else { return };var ids = Set<String>();results = combined.filter {ids.insert($0.id).inserted} }
        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        if !Task.isCancelled { loading = false }
    }
}
struct GenreView: View {
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    let genre:String
    @EnvironmentObject var library:MediaLibrary
    @State private var shows:[MediaItem] = []
    @State private var movies:[MediaItem] = []
    @State private var error:String?
    @State private var loading = true
    var body: some View {
        ScrollView { VStack(alignment:.leading,spacing:28) { Text(genre).font(.largeTitle.bold()).padding(.leading,20+side.leading).padding(.trailing,20+side.trailing);if loading { ProgressView().frame(maxWidth:.infinity) };if let error { Text(error).padding(20).padding(.leading,side.leading).padding(.trailing,side.trailing) };if !shows.isEmpty { PosterShelf(title:"TV Shows",items:shows) };if !movies.isEmpty { PosterShelf(title:"Movies",items:movies) } }.padding(.vertical,24) }.fullBleed().background(.black).navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden,for:.navigationBar)
            .task { do { async let s = library.api.browse("series",genre:genre);async let m = library.api.browse("movie",genre:genre);(shows,movies) = try await (s,m) } catch { self.error = error.localizedDescription };loading = false }
    }
}
struct LibraryView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @EnvironmentObject var library:MediaLibrary
    @State private var tab = ScreenshotRoute.screen == "downloads" ? "Downloads" : "Watchlist"
    var body: some View {
        NavigationStack {
            VStack(spacing:16) {
                PageHeading(title:"Library")
                Picker("Library section",selection:$tab) {Text("Watchlist").tag("Watchlist");Text("Downloads").tag("Downloads")}.pickerStyle(.segmented).pageInset(layout)
                ScrollView {VStack(alignment:.leading,spacing:layout.sectionSpacing(24)) {
                    if tab == "Downloads" {DownloadsView().pageInset(layout)}
                    else {
                        if !library.continueWatching.isEmpty {ContinueShelf()}
                        if library.bookmarks.isEmpty {ContentUnavailableView("Your Watchlist Is Empty",systemImage:"rectangle.stack",description:Text("Save shows and movies with the + button.")).pageInset(layout)}
                        else {LazyVGrid(columns:layout.posterColumns,spacing:layout.regular ? 16 : 20) {ForEach(library.bookmarks) {item in NavigationLink {DetailView(item:item)} label: {PosterCard(item:item,showTitle:true)}.buttonStyle(.plain)}}.pageInset(layout)}
                    }
                }.padding(.bottom,30)}
            }.fullBleed().accountRail(side).background(.black).toolbar(.hidden,for:.navigationBar)
        }
    }
}

struct DetailView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    let item: MediaItem
    var preferredVideo: String?
    @Environment(\.dismiss) private var dismissDetail
    @State private var expandedDescription = false
    @State private var related:[MediaItem] = []
    @EnvironmentObject var library: MediaLibrary
    @EnvironmentObject var downloads: DownloadStore
    @State private var seasonDownload = false
    @State private var downloadMessage: String?
    var seasonDownloadCount: Int { SeasonDownloadPolicy.episodes(metadata ?? item,season:season,items:downloads.items).count }
    @State private var metadata: MediaItem?
    @State private var season = 1
    @State private var selectedVideo: String?
    @State private var label = ""
    @State private var streams: [MediaStream] = []
    @State private var loading = false
    @State private var error: String?
    @State private var sheet = false
    @State private var playback: PlaybackRequest?
    var episodes: [Episode] { (metadata?.videos ?? []).filter { ($0.season ?? 1) == season }.sorted { ($0.episode ?? 0) < ($1.episode ?? 0) } }
    var seasons: [Int] { Array(Set((metadata?.videos ?? []).compactMap(\.season))).sorted() }
    var primaryEpisode:Episode? {
        let data = metadata ?? item
        if let preferredVideo, let selected = data.videos?.first(where:{$0.id == preferredVideo}) { return selected }
        if let entry = library.history.first(where:{$0.item.id == item.id}), let current = data.videos?.first(where:{$0.id == entry.videoID}) {
            if entry.duration > 0 && entry.seconds >= entry.duration*0.95 { return EpisodePolicy.next(in:data,after:entry.videoID) ?? current }
            return current
        }
        return EpisodePolicy.available(in:data).first
    }
    @State private var connectSource=false
    private var needsSource:Bool {
        !library.connected && downloads.ready(primaryEpisode?.id ?? metadata?.behaviorHints?.defaultVideoId ?? item.id)==nil
    }
    var primaryTitle:String {
        if let episode = primaryEpisode { return library.resume(episode.id)>0 ? "Resume Episode \(episode.episode ?? 1)" : "Play S\(episode.season ?? 1), E\(episode.episode ?? 1)" }
        return "Play"
    }
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width+side.leading+side.trailing
            ScrollView {
                LazyVStack(alignment:.leading,spacing:layout.sectionSpacing(28)) {
                    detailHero(height:layout.regular || UIDevice.current.userInterfaceIdiom == .pad
                        ? min(width*0.56,geometry.size.height*0.56,560) : min(660,width*1.4))
                    VStack(alignment:.leading,spacing:14) {
                        HStack(spacing:12) {
                            Button {
                                if needsSource {connectSource=true}
                                else {Task {await choose(videoID:primaryEpisode?.id ?? metadata?.behaviorHints?.defaultVideoId ?? item.id,title:primaryEpisode?.label ?? item.name)}}
                            } label: {
                                Label(needsSource ? "Connect a Source" : (loading ? "Finding streams…" : primaryTitle),systemImage:needsSource ? "link" : "play.fill")
                                    .font(.headline).foregroundStyle(.black).frame(maxWidth:.infinity).frame(height:52).background(.white,in:Capsule())
                            }.buttonStyle(.plain).disabled(loading)
                            .sheet(isPresented:$connectSource) { SettingsView() }
                            Button { library.toggleBookmark(metadata ?? item) } label: { Image(systemName:library.bookmarks.contains(where:{$0.id == item.id}) ? "checkmark" : "plus").font(.title2).frame(width:52,height:52).background(.ultraThinMaterial,in:Circle()) }.buttonStyle(.plain).accessibilityLabel("Save for later")
                            Menu { Button("Choose stream or download",systemImage:"arrow.down.circle") { Task { await choose(videoID:primaryEpisode?.id ?? metadata?.behaviorHints?.defaultVideoId ?? item.id,title:primaryEpisode?.label ?? item.name,auto:false) } } } label: { Image(systemName:"ellipsis").font(.title2).frame(width:44,height:52) }.accessibilityLabel("Title options").disabled(loading || !library.connected)
                        }
                        HStack {Text("Your opinion").font(.subheadline).foregroundStyle(.secondary);Spacer();TasteMenu(item:metadata ?? item)}
                        if downloads.ready(primaryEpisode?.id ?? item.id) != nil { Label("Available offline",systemImage:"arrow.down.circle.fill").font(.caption).foregroundStyle(Theme.accent) }
                        else if !library.connected { Text("Link Stremio or add a source to watch. You can also import a video in Library → Downloads.").font(.callout).foregroundStyle(.secondary) }
                        if let description = metadata?.description ?? item.description {
                            Text(description).font(.subheadline).foregroundStyle(.white.opacity(0.72)).lineLimit(expandedDescription ? nil : 3).frame(maxWidth:layout.regular ? 620 : nil,alignment:.leading)
                            Button(expandedDescription ? "LESS" : "MORE") { expandedDescription.toggle() }.font(.caption.bold()).foregroundStyle(.white.opacity(0.8))
                        }
                        Text([metadata?.releaseInfo ?? item.releaseInfo,metadata?.runtime].compactMap {$0}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)
                        if let error { StatusCard(title:"Could not continue",detail:error,symbol:"exclamationmark.circle") { self.error = nil } }
                    }.pageInset(layout)
                    if !seasons.isEmpty {
                        VStack(alignment:.leading,spacing:16) {
                            HStack(spacing:12) {
                                Menu { ForEach(seasons,id:\.self) { value in Button(value == 0 ? "Specials" : "Season \(value)") { season = value } } } label: { HStack(spacing:8) { Text(season == 0 ? "Specials" : "Season \(season)").font(.title2.bold());Image(systemName:"chevron.up.chevron.down").font(.subheadline.bold()).foregroundStyle(.secondary) }.foregroundStyle(.white) }
                                Spacer(minLength:0)
                                Button { seasonDownload = true } label: { Image(systemName:"arrow.down.circle").font(.title2).frame(width:44,height:44) }.accessibilityLabel("Download season").disabled(seasonDownloadCount == 0 || !library.connected)
                            }.pageInset(layout)
                            if let downloadMessage { Text(downloadMessage).font(.caption).foregroundStyle(.secondary).pageInset(layout) }
                            ScrollView(.horizontal) { LazyHStack(alignment:.top,spacing:layout.gridGutter) { ForEach(episodes) { episode in episodeCard(episode) } }.pageInset(layout) }.scrollIndicators(.hidden)
                        }
                    }
                    if !related.isEmpty { PosterShelf(title:"Related",items:related) }
                    if let cast = metadata?.cast, !cast.isEmpty {
                        VStack(alignment:.leading,spacing:16) {
                            Text("Cast & Crew").font(.title2.bold()).pageInset(layout)
                            ScrollView(.horizontal) { HStack(alignment:.top,spacing:20) { ForEach(Array(cast.prefix(12).enumerated()),id:\.offset) { _,name in
                                VStack(spacing:10) { Text(name.split(separator:" ").prefix(2).compactMap {$0.first}.map(String.init).joined()).font(.system(size:30,weight:.medium)).foregroundStyle(.white.opacity(0.5)).frame(width:92,height:92).background(Theme.surface,in:Circle());Text(name).font(.caption).multilineTextAlignment(.center).frame(width:92) }
                            } }.pageInset(layout) }.scrollIndicators(.hidden)
                        }
                    }
                }.padding(.bottom,35)
            }.ignoresSafeArea(.container,edges:[.top,.horizontal]).background(.black)
                .overlay(alignment:.top) { StatusScrim(height:geometry.safeAreaInsets.top) }
                .overlay(alignment:.topLeading) { Button { dismissDetail() } label: { Image(systemName:"chevron.left").font(.title3.weight(.semibold)).frame(width:44,height:44).background(.ultraThinMaterial,in:Circle()) }.buttonStyle(.plain).accessibilityLabel("Back").padding(.leading,20+side.leading).padding(.top,8) }
        }.toolbar(.hidden,for:.navigationBar)
        .task {
            metadata = downloads.items.compactMap(\.media).first(where:{$0.id == item.id}) ?? library.history.first(where:{$0.item.id == item.id})?.item ?? item
            do {
                metadata = try await library.metadata(item)
                if let preferredVideo, let episode = metadata?.videos?.first(where:{$0.id == preferredVideo}) { season = episode.season ?? 1 }
                else { season = primaryEpisode?.season ?? seasons.first(where:{$0>0}) ?? 1 }
                if ["movie","series","anime"].contains(item.type) && item.id != "fixture-season" {
                    related = await HomeFeedPolicy.withArtwork(RecommendationEngine.shared.similar(to:metadata ?? item,api:library.api,history:library.history,taste:TasteStore.shared.snapshot),api:library.api)
                }
            } catch { self.error = error.localizedDescription }
        }
        .confirmationDialog("Download \(seasonDownloadCount) \(seasonDownloadCount == 1 ? "episode" : "episodes") from \(season == 0 ? "Specials" : "Season \(season)")?",isPresented:$seasonDownload,titleVisibility:.visible) {
            Button("Download \(seasonDownloadCount) \(seasonDownloadCount == 1 ? "episode" : "episodes")") {
                let count = downloads.enqueueSeason(metadata ?? item,season:season,library:library)
                downloadMessage = "\(count) \(count == 1 ? "episode" : "episodes") queued. Find them in Library → Downloads."
            }
        } message: {
            Text("Uses your stream quality order and skips episodes already saved or queued. Downloads use your Wi-Fi and storage settings. Keep BlackBox open while it finds each episode’s source.")
        }
        .sheet(isPresented:$sheet) {
            NavigationStack {
                List {
                    if !StreamPolicy.candidates(streams).isEmpty {
                        Section {
                            Button { play(StreamPolicy.candidates(streams)) } label: {
                                Label { VStack(alignment:.leading,spacing:4) { Text("Auto play").font(.headline); Text("Uses your cached-first quality order; tries another stream if needed.").font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName:"play.circle.fill").font(.title) }
                            }
                        }
                    }
                    Section("Choose a stream") { ForEach(Array(streams.enumerated()),id:\.offset) { _,stream in
                        VStack(alignment:.leading,spacing:10) {
                            Text(stream.name ?? "Stream").font(.headline).foregroundStyle(Theme.accent)
                            Text(stream.detail).font(.caption).lineLimit(4)
                            HStack {
                                Button("Play",systemImage:"play.fill") { play([stream]) }.buttonStyle(.bordered).disabled(stream.playableURL == nil)
                                Button("Download",systemImage:"arrow.down") {
                                    do { library.remember(metadata ?? item,videoID:selectedVideo ?? item.id,label:label); try downloads.start(stream:stream,title:"\(item.name) · \(label)",videoID:selectedVideo ?? item.id,media:metadata ?? item,episodeLabel:label); sheet = false }
                                    catch { self.error = error.localizedDescription; sheet = false }
                                }.buttonStyle(.bordered).disabled(stream.playableURL == nil)
                            }
                            if stream.playableURL == nil { Text("This source needs a direct HTTPS link to play in BlackBox.").font(.caption).foregroundStyle(.secondary) }
                        }.padding(.vertical,8)
                    }}
                    if streams.isEmpty { Text("No streams available for this episode.") }
                }.navigationTitle("\(label)").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement:.topBarTrailing) { Button("Done") { sheet = false } } }
            }
        }
        .fullScreenCover(item:$playback) { PlayerScreen(request:$0) }
    }
    private func detailHero(height:CGFloat) -> some View {
        ZStack(alignment:.bottom) {
            // Unfolded the banner is wide, so use the landscape backdrop; the tall poster stays for the normal iPhone.
            Artwork(item:metadata ?? item,wide:layout.regular || UIDevice.current.userInterfaceIdiom == .pad,title:"")
            LinearGradient(stops:[.init(color:.clear,location:0.3),.init(color:.black.opacity(0.6),location:0.7),.init(color:.black,location:1)],startPoint:.top,endPoint:.bottom)
            VStack(alignment:layout.regular ? .leading : .center,spacing:12) {
                if let logo = metadata?.logo {
                    AsyncImage(url:URL(string:logo)) { phase in
                        if let image = phase.image { image.resizable().scaledToFit().frame(maxWidth:280,maxHeight:95) }
                        else { Text(item.name).font(.system(size:32,weight:.bold)).multilineTextAlignment(layout.regular ? .leading : .center) }
                    }
                } else { Text(item.name).font(.system(size:32,weight:.bold)).multilineTextAlignment(layout.regular ? .leading : .center) }
                Text(([item.type == "movie" ? "Movie" : item.type == "tv" ? "Live" : "TV Show"] + Array((metadata?.genres ?? item.genres ?? []).prefix(2))).joined(separator:" · ")).font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }.frame(maxWidth:layout.regular ? 520 : nil,alignment:.leading).padding(.leading,24+(layout.regular ? side.leading : even)).padding(.trailing,24+(layout.regular ? side.trailing : even)).padding(.bottom,layout.regular ? 20 : 6).frame(maxWidth:layout.regular ? .infinity : nil,alignment:.leading)
        }.frame(height:height).clipped()
    }
    private func episodeCard(_ episode:Episode) -> some View {
        VStack(alignment:.leading,spacing:0) {
            Button { Task { await choose(videoID:episode.id,title:episode.label) } } label: {
                VStack(alignment:.leading,spacing:10) {
                    Artwork(item:metadata ?? item,wide:true,first:episode.thumbnail,title:episode.label).frame(height:153)
                    VStack(alignment:.leading,spacing:5) {
                        Text("EPISODE \(episode.episode ?? 1)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        Text(episode.title ?? "Episode \(episode.episode ?? 1)").font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(episode.description ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(3).frame(height:48,alignment:.top)
                    }.padding(.horizontal,12)
                }
            }.buttonStyle(.plain).disabled(loading || (!library.connected && downloads.ready(episode.id) == nil))
            HStack {
                if downloads.ready(episode.id) != nil { Label("Downloaded",systemImage:"arrow.down.circle.fill").font(.caption).foregroundStyle(Theme.accent) }
                else if let download = downloads.items.first(where:{$0.videoID == episode.id}) { Label(download.state == "Downloading" ? "Downloading" : download.state,systemImage:"arrow.down.circle").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                else if library.resume(episode.id)>0 { Text("Resume").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button { Task { await choose(videoID:episode.id,title:episode.label,auto:false) } } label: { Image(systemName:"ellipsis").frame(width:44,height:44) }.buttonStyle(.plain).accessibilityLabel("Streams and download for episode \(episode.episode ?? 1)").disabled(loading || !library.connected)
            }.padding(.horizontal,12)
        }.frame(width:layout.regular ? 300 : 272).background(Theme.surface,in:RoundedRectangle(cornerRadius:14)).clipShape(RoundedRectangle(cornerRadius:14)).overlay { RoundedRectangle(cornerRadius:14).stroke(.white.opacity(0.12),lineWidth:0.5) }
    }
    @MainActor private func choose(videoID:String,title:String, auto:Bool = true) async {
        loading = true; error = nil; selectedVideo = videoID; label = title
        if auto, let saved = downloads.ready(videoID), let url = downloads.localURL(saved) {
            library.remember(metadata ?? item,videoID:videoID,label:title)
            playback = PlaybackRequest(title:"\(item.name) · \(title)",videoID:videoID,streams:[],localURL:url,item:metadata ?? item)
            loading = false; return
        }
        do {
            streams = try await library.streams(metadata ?? item,videoID:videoID)
            let candidates = StreamPolicy.candidates(streams)
            if auto && !candidates.isEmpty { play(candidates) } else { sheet = true }
        }
        catch { self.error = error.localizedDescription }
        loading = false
    }
    private func play(_ streams:[MediaStream]) {
        let candidates = StreamPolicy.candidates(streams)
        guard !candidates.isEmpty else { return }
        let videoID = selectedVideo ?? item.id
        library.remember(metadata ?? item,videoID:videoID,label:label)
        sheet = false
        // Let the stream picker finish dismissing before presenting the full-screen player.
        Task { try? await Task.sleep(for:.milliseconds(350)); playback = PlaybackRequest(title:"\(item.name) · \(label)",videoID:videoID,streams:candidates,item:metadata ?? item) }
    }
}
struct DownloadGroup: Identifiable {
    let id:String
    let title:String
    let media:MediaItem?
    let items:[OfflineItem]
}
struct DownloadsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @EnvironmentObject var library: MediaLibrary
    @EnvironmentObject var downloads: DownloadStore
    @State private var importFile = false
    @State private var error:String?
    var groups:[DownloadGroup] {
        let grouped = Dictionary(grouping:downloads.items) { OfflinePolicy.groupID($0,history:library.history) }
        var seen = Set<String>()
        return downloads.items.compactMap { item in
            let id = OfflinePolicy.groupID(item,history:library.history)
            guard seen.insert(id).inserted else { return nil }
            return DownloadGroup(id:id,title:OfflinePolicy.title(item,history:library.history),media:OfflinePolicy.media(item,history:library.history),items:grouped[id] ?? [])
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:20) {
            HStack { Text(UIDevice.current.userInterfaceIdiom == .pad ? "On this iPad" : "On this iPhone").font(.title2.bold()); Spacer(); Button { importFile = true } label: { Image(systemName:"folder.badge.plus").frame(width:44,height:44) }.accessibilityLabel("Import video") }
            if downloads.indexUnavailable {
                ContentUnavailableView("Can’t open saved downloads",systemImage:"exclamationmark.circle",description:Text(downloads.indexError))
            } else if downloads.items.isEmpty { ContentUnavailableView("Watch anywhere",systemImage:"arrow.down.circle",description:Text("Download an episode or movie to keep it here for offline viewing.")) }
            ForEach(groups) { group in
                NavigationLink { DownloadEpisodesView(group:group) } label: {
                    HStack(spacing:16) {
                        Artwork(url:group.media?.poster).frame(width:76,height:108).clipShape(RoundedRectangle(cornerRadius:10))
                        VStack(alignment:.leading,spacing:7) {
                            Text(group.title).font(.headline).foregroundStyle(.white).lineLimit(2)
                            Text(summary(group)).font(.subheadline).foregroundStyle(.secondary)
                            if group.items.contains(where:{$0.state == "Downloading"}) { ProgressView(value:group.items.map(\.progress).reduce(0,+)/Double(max(1,group.items.count))).tint(Theme.accent) }
                        }
                        Spacer(minLength:0); Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                    }.padding(.vertical,6).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .modifier(BBReadableColumn(regular:layout.regular))
        .fileImporter(isPresented:$importFile,allowedContentTypes:[.movie,.video,.data]) { result in
            do {
                let source = try result.get()
                guard source.startAccessingSecurityScopedResource() else { throw AppFailure(message:"Could not open this file.") }
                defer { source.stopAccessingSecurityScopedResource() }
                _ = try downloads.importVideo(source)
            } catch { self.error = error.localizedDescription }
        }
    }
    private func summary(_ group:DownloadGroup) -> String {
        let ready = group.items.filter { downloads.localURL($0) != nil }.count
        let active = group.items.filter { SeasonDownloadPolicy.occupiesSlot($0.state) }.count
        let queued = group.items.filter { $0.state == "Queued" }.count
        if queued > 0 { return "\(ready) saved · \(active) downloading · \(queued) queued" }
        if active > 0 { return "\(ready) downloaded · \(active) downloading" }
        return "\(ready) of \(group.items.count) \(group.media?.type == "series" || group.items.count > 1 ? "episodes" : "videos") downloaded"
    }
}
struct DownloadEpisodesView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    let group:DownloadGroup
    @EnvironmentObject var library:MediaLibrary
    @EnvironmentObject var downloads:DownloadStore
    @State private var playback:PlaybackRequest?
    @State private var error:String?
    var items:[OfflineItem] { downloads.items.filter { OfflinePolicy.groupID($0,history:library.history) == group.id }.sorted { $0.videoID.localizedStandardCompare($1.videoID) == .orderedAscending } }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:22) {
                if items.isEmpty { ContentUnavailableView("No downloads",systemImage:"arrow.down.circle") }
                ForEach(items) { item in
                    VStack(alignment:.leading,spacing:12) {
                        HStack(spacing:12) {
                            Button { play(item) } label: {
                                HStack(spacing:12) {
                                    Image(systemName:downloads.localURL(item) == nil ? "arrow.down.circle" : "play.circle.fill").font(.system(size:34)).foregroundStyle(Theme.accent)
                                    VStack(alignment:.leading,spacing:5) {
                                        Text(OfflinePolicy.episodeLabel(item,history:library.history)).font(.headline).foregroundStyle(.white).multilineTextAlignment(.leading)
                                        Label(item.state == "Ready" ? "Downloaded" : item.state,systemImage:item.state == "Ready" ? "checkmark.circle.fill" : "arrow.down.circle").font(.caption).foregroundStyle(.secondary)
                                    }
                                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(downloads.localURL(item) == nil)
                            Menu {
                                if item.state == "Downloading" { Button("Pause download",systemImage:"pause") { downloads.pause(item) } }
                                if item.state == "Paused" { Button("Resume download",systemImage:"play") { downloads.resume(item) } }
                                if item.state.hasPrefix("Failed") || item.state.hasPrefix("Interrupted") || item.state == "Cancelled" { Button("Retry download",systemImage:"arrow.clockwise") { Task { do { try await downloads.retry(item,library:library) } catch { self.error = error.localizedDescription } } } }
                                Button("Remove download",systemImage:"trash",role:.destructive) { downloads.remove(item) }
                            } label: { Image(systemName:"ellipsis").frame(width:44,height:44) }.accessibilityLabel("Download options for \(OfflinePolicy.episodeLabel(item,history:library.history))")
                        }
                        if item.state == "Downloading" || item.state == "Paused" { ProgressView(value:item.progress); Text("\(Int(item.progress*100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    }.padding(16).background(Theme.surface,in:RoundedRectangle(cornerRadius:16))
                }
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
            }.padding(.vertical,20).padding(.leading,20+side.leading).padding(.trailing,20+side.trailing).modifier(BBReadableColumn(regular:layout.regular))
        }.fullBleed().background(.black).navigationTitle(group.title).navigationBarTitleDisplayMode(.inline).toolbar(.visible,for:.navigationBar)
            .fullScreenCover(item:$playback) { PlayerScreen(request:$0) }
    }
    private func play(_ item:OfflineItem) {
        guard let url = downloads.localURL(item) else { return }
        let media = OfflinePolicy.media(item,history:library.history) ?? MediaItem(id:"local:\(item.id.uuidString)",name:item.title)
        library.remember(media,videoID:item.videoID,label:OfflinePolicy.episodeLabel(item,history:library.history))
        playback = PlaybackRequest(title:item.title,videoID:item.videoID,streams:[],localURL:url,item:media)
    }
}
struct SettingsView: View {
    @State private var choosingPicture = ScreenshotRoute.screen == "pictures"
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var even:CGFloat {max(side.leading,side.trailing)}
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var library: MediaLibrary
    @State private var link = ""
    @State private var email = ""
    @State private var password = ""
    @State private var saving = false
    @State private var message: String?
    @AppStorage("blackbox.autoSkipSegments") private var autoSkipSegments = false
    @AppStorage("streamline.autoplayNext") private var autoplay = true
    @State private var browserURL: URL?
    @State private var loginTask: Task<Void,Never>?
    var body: some View {
        NavigationStack {
            Form {
                if ProfilePictures.shared.available {
                    Section {
                        Button { choosingPicture = true } label: {
                            HStack {
                                Image(systemName:"person.crop.circle.fill").font(.largeTitle)
                                    .frame(width:44,height:44).overlay { ProfilePortrait(library.accountEmail,size:44) }
                                Text("Change Picture")
                            }
                        }.sheet(isPresented:$choosingPicture) {
                            PictureGallery(viewer:library.accountEmail,history:library.history)
                                .presentationDetents([.height(560),.large])
                                .presentationBackground(Theme.surface)
                        }
                    }
                }
                Section {
                    if library.accountEmail.isEmpty {
                        VStack(spacing:16) {
                            Image(systemName:"person.crop.circle").font(.system(size:48,weight:.light)).foregroundStyle(Theme.accent)
                            Text("Make it yours").font(.title2.bold())
                            Text("Bring your watchlist and progress with you.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button { linkLogin() } label: { HStack { if saving { ProgressView() }; Text(saving ? "Connecting…" : "Continue with Stremio").font(.headline) }.frame(maxWidth:.infinity).frame(height:48) }.buttonStyle(.borderedProminent).disabled(saving)
                        }.frame(maxWidth:.infinity).padding(.vertical,20)
                        DisclosureGroup("Use email and password") {
                            TextField("Email",text:$email).keyboardType(.emailAddress).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                            SecureField("Password",text:$password).textContentType(.password)
                            Button("Sign in") { Task { await signIn() } }.disabled(saving || email.isEmpty || password.isEmpty)
                        }
                    } else {
                        HStack(spacing:14) { Image(systemName:"person.crop.circle.fill").font(.largeTitle).foregroundStyle(Theme.accent); VStack(alignment:.leading,spacing:4) { Text("Your account").font(.headline); Text(library.accountEmail).font(.subheadline).foregroundStyle(.secondary) } }.padding(.vertical,8)
                        Button(library.syncing ? "Syncing…" : "Sync watchlist & progress",systemImage:"arrow.triangle.2.circlepath") { Task { await library.refreshAccount() } }.disabled(library.syncing)
                        if !library.syncMessage.isEmpty { Text(library.syncMessage).font(.caption).foregroundStyle(.secondary) }
                        Button("Sign out",role:.destructive) { library.signOut() }
                    }
                    if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
                Section { NavigationLink {ChatGPTSettingsView()} label: {Label("ChatGPT",systemImage:"bubble.left.and.bubble.right")} }
                Section("Playback") {
                    Toggle("Automatically play next episode",isOn:$autoplay);Toggle("Automatically skip intro, recap & ending",isOn:$autoSkipSegments)
                    Label("Subtitles start off",systemImage:"captions.bubble")
                    Label("Landscape viewing",systemImage:"iphone.gen3.radiowaves.left.and.right")
                    Label("Skip back / forward 15 seconds",systemImage:"goforward.15")
                }
                Section {
                    NavigationLink { advancedSettings } label: { Label("Advanced",systemImage:"slider.horizontal.3") }
                }
            }.modifier(BBReadableColumn(regular:layout.regular)).navigationTitle("Settings").toolbar { ToolbarItem(placement:.topBarTrailing) { Button("Done") { dismiss() } } }
            .sheet(isPresented:Binding(get:{browserURL != nil},set:{ if !$0 { browserURL = nil; loginTask?.cancel(); saving = false } })) {
                if let url = browserURL { SafariLogin(url:url) { browserURL = nil; loginTask?.cancel(); saving = false }.ignoresSafeArea() }
            }
        }
    }
    private var advancedSettings: some View {
        Form {
            Section {
                NavigationLink("Sources") {
                    Form {
                        Section {
                            Label(library.connected ? "Sources connected" : "Not connected",systemImage:library.connected ? "checkmark.circle.fill" : "link").foregroundStyle(Theme.accent)
                            SecureField("Private addon manifest link",text:$link).textInputAutocapitalization(.never).autocorrectionDisabled()
                            Button(saving ? "Checking…" : "Connect addon") { Task { await connect() } }.disabled(saving || link.isEmpty)
                            if let message { Text(message).font(.caption) }
                            ForEach(library.addons) { addon in Label(addon.manifest.name,systemImage:"puzzlepiece.extension") }
                        } footer: { Text("Private links stay in Keychain. Your addon controls source order; BlackBox tries another source if playback fails.") }
                    }.navigationTitle("Sources").navigationBarTitleDisplayMode(.inline)
                }
                NavigationLink("About BlackBox") {
                    Form {
                        Section { Text("BlackBox · \(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.3")").font(.headline); Text("Recommendations combine your local feedback and meaningful viewing progress with Apple Natural Language embeddings and a small public MovieLens item-similarity table. On supported devices, Apple Foundation Models interprets viewing requests on-device; other devices use a rule-based interpreter. An optional ChatGPT connection uses your eligible plan for For You messages; local recommendations do not require it. MovieLens covers movies through 2018; TV and anime use catalog metadata.").font(.caption).foregroundStyle(.secondary) }
                        Section("Credits") {
                            Text("Metadata: Cinemeta and your addons. Player: VideoLAN MobileVLCKit 3.7.4, LGPL 2.1.").font(.caption)
                            Link("VideoLAN source & license",destination:URL(string:"https://code.videolan.org/videolan/VLCKit")!)
                            NavigationLink("MovieLens data license") { ScrollView {Text((Bundle.main.url(forResource:"MovieLens",withExtension:"txt").flatMap {try? String(contentsOf:$0,encoding:.utf8)}) ?? "License unavailable").font(.caption).padding(20)}.navigationTitle("MovieLens") }
                            Text("League marks identify their respective competitions. Artwork supplied by ESPN; all marks belong to their owners.").font(.caption)
                        }
                    }.navigationTitle("About").navigationBarTitleDisplayMode(.inline)
                }
            }
        }.navigationTitle("Advanced").navigationBarTitleDisplayMode(.inline)
    }
    private func linkLogin() {
        saving = true; message = nil
        loginTask = Task {
            do {
                let connection = try await library.cloud.createLoginLink()
                browserURL = connection.url
                for _ in 0..<120 {
                    try await Task.sleep(for:.seconds(2))
                    if let account = try await library.cloud.linkedAccount(connection.code) {
                        try await library.acceptLinkedAccount(token:account.token,email:account.email)
                        browserURL = nil; saving = false; message = library.syncMessage; return
                    }
                }
                message = "Sign-in expired. Try again when ready."
            } catch { if !Task.isCancelled { message = error.localizedDescription } }
            browserURL = nil; saving = false
        }
    }
    private func signIn() async {
        saving = true; message = nil
        do { try await library.signIn(email:email,password:password); password = ""; message = library.syncMessage }
        catch { password = ""; message = error.localizedDescription }
        saving = false
    }
    private func connect() async {
        saving = true; message = nil
        do { try await library.connectAddon(link); link = ""; message = "Connected. Your sources are ready." }
        catch { message = error.localizedDescription }
        saving = false
    }
}
struct StatusCard: View {
    let title: String
    let detail: String
    let symbol: String
    let action: ()->Void
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Label(title,systemImage:symbol).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary)
            Button("Try again",action:action).buttonStyle(.bordered)
        }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(Theme.surface,in:RoundedRectangle(cornerRadius:16))
    }
}

struct SafariLogin: UIViewControllerRepresentable {
    let url: URL
    let onClose: ()->Void
    func makeCoordinator() -> Coordinator { Coordinator(onClose:onClose) }
    func makeUIViewController(context:Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url:url); controller.delegate = context.coordinator; return controller
    }
    func updateUIViewController(_ controller:SFSafariViewController,context:Context) {}
    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let onClose: ()->Void
        init(onClose:@escaping ()->Void) { self.onClose = onClose }
        func safariViewControllerDidFinish(_ controller:SFSafariViewController) { onClose() }
    }
}
