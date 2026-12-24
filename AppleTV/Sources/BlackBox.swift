import SwiftUI

enum TV {
    static let background = Color(red:0.063,green:0.067,blue:0.078)
    static let surface = Color(red:0.106,green:0.114,blue:0.133)
    static let accent = Color(red:0.239,green:0.545,blue:1)
    static let soft = Color(red:0.5,green:0.7,blue:1)
    static let tabs = ["Search","Home","Live","Library","Settings"]
}
@main struct BlackBox: App {
    @AppStorage("activeViewer") private var profile = "Home"
    @State private var route = "Home"
    var body: some Scene {
        WindowGroup {
            Browse(profile:$profile,route:$route)
                .id(profile)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if url.scheme == "blackboxtv", let tab = TV.tabs.first(where: { $0.lowercased() == url.host }) { route = tab }
                }
        }
    }
}

struct Browse: View {
    @StateObject private var library: TVLibrary
    @Binding var profile:String
    @Binding var route:String
    @State private var query = ""
    @State private var results = [MediaItem]()
    @State private var detail:MediaItem?
    @State private var grid = [Screening]()
    @State private var building = false
    @State private var error = ""
    @State private var feed = ""
    @State private var linking = false
    @State private var confirm = false
    @FocusState private var focus:String?
    @State private var restore:String?
    @Environment(\.scenePhase) private var phase
    init(profile:Binding<String>,route:Binding<String>) {
        _profile = profile; _route = route
        _library = StateObject(wrappedValue:TVLibrary(profile.wrappedValue))
    }
    var featured:MediaItem? { library.viewer.recent.first ?? library.catalogue.first(where: { !$0.live }) }
    var live:[MediaItem] { library.catalogue.filter(\.live) }
    var pins:[MediaItem] { library.viewer.saved.filter(\.live).filter { item in live.contains { $0.id == item.id } } }
    @State private var firstLoad = true
    @State private var automatic = false
    @State private var enriched: MediaItem?
    @State private var genre = ""
    @State private var filter = "All"
    @State private var collection = "Watchlist"
    var body:some View {
        ZStack(alignment:.top) {
            TV.background
            ScrollView {
                VStack(alignment:.leading,spacing:32) {
                    if route != "Home" { Color.clear.frame(height:130) }
                    switch route {
                    case "Settings": settings
                    case "Search": search
                    case "Live": sports
                    case "Library": saved
                    default: home
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,54)
            }.id(route)
            navigation
                .background(alignment:.top) {
                    if route == "Home" && focus != nil && focus != "hero" && focus != "more" && !(focus?.hasPrefix("tab") ?? false) {
                        LinearGradient(colors:[TV.background,TV.background,.clear],startPoint:.top,endPoint:.bottom)
                            .frame(height:164).allowsHitTesting(false)
                    }
                }
            if !library.notice.isEmpty {
                VStack {
                    Spacer()
                    Text(library.notice).font(TV.strong(24)).padding(.horizontal,36).padding(.vertical,18)
                        .background(TV.background.opacity(0.95),in:Capsule()).padding(.bottom,54)
                }.allowsHitTesting(false)
            }
        }
        .ignoresSafeArea().buttonStyle(CapsuleStyle())
        .fullScreenCover(item:$detail,onDismiss:{ focus = restore; automatic = false }) { item in
            TitleView(library:library,item:item,automatic:automatic)
        }
        .fullScreenCover(isPresented:Binding(get:{!grid.isEmpty},set:{ if !$0 { grid = [] } })) {
            MatchGrid(matches:grid)
        }
        .alert("Multiview",isPresented:Binding(get:{ !error.isEmpty },set:{ if !$0 { error = "" } })) { Button("OK") {} } message: { Text(error) }
        .onChange(of:phase) { _, value in if value == .active && detail == nil && grid.isEmpty { Task { await library.load() } } }
        .task(id:featured?.id) {
            guard let item = featured else { return }
            if item.description == nil {
                let result = await library.enriched(item)
                if !Task.isCancelled { enriched = result }
            }
        }
        .task {
            focus = "tab"+route
            await library.load()
            firstLoad = false
            #if DEBUG
            if let mode = ProcessInfo.processInfo.environment["BB_PAGE"] {
                if mode == "Archer" || mode == "ArcherDetail" {
                    detail = MediaItem(id:"tt1486217",type:"series",name:"Archer")
                } else if mode.hasPrefix("grid") { await startGrid(Array(live.prefix(mode == "grid2" ? 2 : 4))) }
                else if mode == "play" { detail = featured }
                else if mode != "Home" { route = mode; focus = "tab"+mode }
            }
            #endif
        }
    }
    var navigation:some View {
        ZStack {
            HStack {
                Text("BLACKBOX").font(TV.display(24)).tracking(5.3)
                Spacer()
                Button { route = "Settings" } label: {
                    Text(String(profile.prefix(1))).font(TV.display(30))
                        .frame(width:64,height:64).background(TV.accent,in:RoundedRectangle(cornerRadius:16))
                }.buttonStyle(.plain).accessibilityLabel("Profile, \(profile)")
            }
            HStack(spacing:4) {
                ForEach(TV.tabs,id:\.self) { tab in
                    Button { route = tab } label: {
                        Group {
                            switch tab {
                            case "Search": Image(systemName:"magnifyingglass")
                            case "Settings": Image(systemName:"gearshape")
                            default: Text(tab).padding(.horizontal,28)
                            }
                        }.accessibilityLabel(tab)
                    }
                    .buttonStyle(CapsuleStyle(active:route == tab,bare:true,height:54))
                    .focused($focus,equals:"tab"+tab)
                }
            }.padding(6).background(TV.surface.opacity(0.88),in:Capsule())
        }.padding(.horizontal,96).padding(.top,44).focusSection()
    }
    var home:some View {
        VStack(alignment:.leading,spacing:0) {
            if let item = featured {
                let shown = enriched?.id == item.id ? enriched ?? item : item
                Feature(item:shown) {
                    let action = library.viewer.recent.first?.id == item.id ? "Resume" : (item.type == "series" ? "Play S1, E1" : "Play")
                    Button { restore = "hero"; automatic = true; detail = shown } label: {
                        Label(action,systemImage:"play.fill")
                    }.focused($focus,equals:"hero")
                    Button { restore = "more"; automatic = false; detail = shown } label: {
                        Label("More Info",systemImage:"info.circle")
                    }.focused($focus,equals:"more")
                }.onAppear { if focus == nil || focus == "tabHome" { focus = "hero" } }
            } else if library.busy || firstLoad {
                ProgressView().frame(maxWidth:.infinity,minHeight:600)
            } else { empty("Connect your sources to get started.") }
            shelf("Continue Watching",library.viewer.recent,wide:true)
            if !library.viewer.history.isEmpty || !library.viewer.saved.isEmpty { shelf("For You",library.viewer.picks(library.catalogue)) }
            shelf("Worth a Look",library.catalogue.filter { $0.type == "series" })
            shelf("Movies",library.catalogue.filter { $0.type == "movie" })
            shelf("On Now",live,wide:true)
        }
    }
    func empty(_ text:String,home:Bool=false) -> some View {
        VStack(spacing:32) {
            Text(text).font(TV.strong(42))
            Button(home ? "Browse Home" : "Manage sources") { route = home ? "Home" : "Settings" }
        }.frame(maxWidth:.infinity,minHeight:600)
    }
    func tile(_ item:MediaItem,_ key:String,wide:Bool) -> some View {
        Button { restore = key; automatic = false; detail = item } label: {
            PosterTile(item:item,wide:wide)
        }.buttonStyle(ShelfStyle()).focused($focus,equals:key)
    }
    @ViewBuilder func shelf(_ label:String, _ items:[MediaItem],wide:Bool=false) -> some View {
        if !items.isEmpty {
            VStack(alignment:.leading,spacing:16) {
                Text(label).font(TV.strong(33)).padding(.leading,96)
                ScrollView(.horizontal) {
                    LazyHStack(spacing:32) {
                        ForEach(items) { item in tile(item,label+item.id,wide:wide) }
                    }.padding(.horizontal,96).padding(.vertical,20)
                }.scrollClipDisabled()
            }.padding(.bottom,32).focusSection()
        }
    }
    func group(_ item:MediaItem) -> String {
        let text = item.name.lowercased()
        for (needle,name) in [("nfl","NFL"),("nba","Basketball"),("nhl","Hockey"),("tennis","Tennis"),("cricket","Cricket"),("soccer","Football"),("football","Football"),("ufc","Fights")] {
            if text.contains(needle) { return name }
        }
        return "Other"
    }
    var sports:some View {
        VStack(alignment:.leading,spacing:32) {
            HStack(spacing:24) {
                Text("Live").font(TV.display(46))
                ScrollView(.horizontal) {
                    HStack(spacing:12) {
                        ForEach(["All"]+Set(live.map(group)).sorted(),id:\.self) { name in
                            let count = name == "All" ? live.count : live.filter { group($0)==name }.count
                            Button("\(name)  \(count)") { filter = name }
                                .buttonStyle(CapsuleStyle(active:filter == name,height:54))
                        }
                    }
                }.scrollClipDisabled()
                if pins.count >= 2 {
                    Button(building ? "Opening matches…" : "Multiview  ·  \(min(pins.count,4))") {
                        Task { await startGrid(pins) }
                    }.disabled(building)
                }
            }.padding(.horizontal,96).focusSection()
            if live.isEmpty { empty("No live channels yet") }
            else {
                if filter == "All" { shelf("Pinned",pins,wide:true) }
                Text("On Now").font(TV.strong(32)).padding(.leading,96)
                LazyVGrid(columns:Array(repeating:GridItem(.fixed(404),spacing:32),count:4),spacing:44) {
                    ForEach(live.filter { filter == "All" || group($0) == filter }) { item in
                        tile(item,"live"+item.id,wide:true)
                    }
                }.focusSection()
            }
        }
    }
    var saved:some View {
        VStack(alignment:.leading,spacing:36) {
            HStack(spacing:16) {
                Text("Library").font(TV.display(46)).padding(.trailing,24)
                ForEach(["Watchlist","In progress","Pinned"],id:\.self) { name in
                    Button(name) { collection = name }.buttonStyle(CapsuleStyle(active:collection==name,height:54))
                }
            }.padding(.horizontal,96).focusSection()
            let items = collection == "Watchlist" ? library.viewer.saved.filter { !$0.live } : (collection == "Pinned" ? pins : library.viewer.recent)
            if items.isEmpty { empty(collection == "Watchlist" ? "Your watchlist is empty" : (collection == "Pinned" ? "No pinned channels" : "No shows in progress"),home:true) }
            else { shelf(collection,items,wide:collection != "Watchlist") }
        }
    }
    var search:some View {
        VStack(alignment:.leading,spacing:32) {
            TextField("Shows, movies, anime",text:$query).padding(.horizontal,96)
            if query.isEmpty {
                Text("Browse").font(TV.strong(32)).padding(.leading,96)
                LazyVGrid(columns:Array(repeating:GridItem(.fixed(324),spacing:26),count:5),spacing:22) {
                    ForEach(genres.indices,id:\.self) { index in
                        let pair = genres[index]
                        let tint = Color(red:Double(pair.1>>16)/255,green:Double(pair.1>>8 & 255)/255,blue:Double(pair.1 & 255)/255)
                        Button { genre = genre == pair.0 ? "" : pair.0 } label: {
                            Cover {
                                Text(pair.0).font(TV.strong(27)).padding(22)
                                    .frame(width:324,height:132,alignment:.bottomLeading)
                                    .background(LinearGradient(colors:[tint,TV.surface],startPoint:.leading,endPoint:.trailing))
                            }
                        }.buttonStyle(ShelfStyle())
                    }
                }.focusSection()
            } else { shelf("Your sources", library.catalogue.filter { $0.name.localizedCaseInsensitiveContains(query) }) }
            if query.isEmpty && genre.isEmpty { shelf("Worth a Look",library.catalogue.filter { $0.type=="series" }) }
            else { shelf(query.isEmpty ? genre : "Results",results) }
        }.task(id:query+"|"+genre) {
            results = []
            guard !query.isEmpty || !genre.isEmpty else { return }
            do { try await Task.sleep(for:.milliseconds(400)) } catch { return }
            let category = query.isEmpty ? genre : ""
            async let shows = try? library.media.browse("series",search:query,genre:category)
            async let films = try? library.media.browse("movie",search:query,genre:category)
            let rows = (await shows ?? []) + (await films ?? [])
            if !Task.isCancelled { results = rows }
        }
    }
    private var genres:[(String,Int)] {
        [("Action",0x8e2c2c),("Comedy",0x8a6a1f),("Crime",0x3a3f55),("Drama",0x5b2e6e),("Animation",0x1f6e6a),("Science Fiction",0x1e4c8f),("Horror",0x4a1414),("Thriller",0x2f4f3a),("Documentary",0x5a4a2e),("Romance",0x8c3a5e)]
    }
    var settings:some View {
        HStack(alignment:.top,spacing:44) {
            VStack(alignment:.leading,spacing:28) {
                Text("Who’s watching?").font(TV.display(46)).padding(.bottom,16)
                ForEach(["Home","Guest","Family"],id:\.self) { name in
                    Button {
                        route = "Home"
                        profile = name
                    } label: {
                        HStack(spacing:24) {
                            Image(systemName:"person")
                            Text(name)
                            Spacer()
                            if name == profile { Image(systemName:"checkmark") }
                        }.frame(width:478)
                    }.buttonStyle(CapsuleStyle(active:name == profile,height:78))
                }
            }.frame(width:574,alignment:.leading).focusSection()
            VStack(alignment:.leading,spacing:32) {
                HStack(spacing:26) {
                    Text(String(profile.prefix(1))).font(TV.display(40))
                        .frame(width:96,height:96).background(TV.accent,in:RoundedRectangle(cornerRadius:22))
                    VStack(alignment:.leading,spacing:8) {
                        Text(profile).font(TV.strong(36))
                        Text(library.connected ? "Stremio connected" : "Sign in to sync your watchlist and progress.").font(TV.text(26)).foregroundStyle(TV.secondary)
                    }
                }
                HStack(spacing:20) {
                    if !library.connected {
                        Button(linking ? "Cancel" : "Link Stremio") { linking.toggle() }
                            .task(id:linking) { if linking { await library.link(); linking = false } }
                    }
                    Button("Refresh") { Task { await library.load() } }.disabled(library.busy)
                    Button("Disconnect") { confirm = true }.disabled(library.busy || linking)
                }.buttonStyle(CapsuleStyle(active:true))
                .confirmationDialog("Disconnect this profile and remove its saved data from this TV?",isPresented:$confirm) {
                    Button("Disconnect",role:.destructive) { library.disconnect(); feed = "" }
                }
                if !library.code.isEmpty {
                    Text("Open link.stremio.com and enter \(library.code)").font(TV.strong(30)).foregroundStyle(TV.soft)
                }
                Divider().padding(.vertical,16)
                Text("Sources").font(TV.strong(32))
                Text("Add an HTTPS link to a Stremio manifest or a personal feed of HLS or MP4 videos.").font(TV.text(26)).foregroundStyle(TV.secondary)
                SecureField("HTTPS manifest or playlist URL",text:$feed).textContentType(.URL)
                Button("Connect") {
                    Task {
                        do { try await library.connect(feed); feed = ""; route = "Home" }
                        catch { library.notice = "Couldn’t open that feed. Check its address and format." }
                    }
                }.buttonStyle(CapsuleStyle(active:true)).disabled(feed.isEmpty || library.busy)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(52)
                .background(TV.surface,in:RoundedRectangle(cornerRadius:26)).focusSection()
        }.padding(.horizontal,96)
    }
    func startGrid(_ channels:[MediaItem]) async {
        let current = profile
        building = true
        defer { building = false }
        var games = [Screening]()
        for item in channels.prefix(4) {
            let id = item.behaviorHints?.defaultVideoId ?? item.id
            let urls = await library.streams(item,id)
            if !urls.isEmpty { games.append(Screening(item:item,video:id,sources:urls,offset:0)) }
        }
        guard current == profile else { return }
        if games.count >= 2 { grid = games } else { error = "Pin at least two channels with direct streams." }
    }
}
