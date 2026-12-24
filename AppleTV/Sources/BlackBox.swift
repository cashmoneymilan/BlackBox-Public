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

struct Artwork: View {
    let item: MediaItem
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                TV.surface
                AsyncImage(url:(item.background ?? item.poster).flatMap(TVFeed.source)) { result in
                    if let image = result.image {
                        image.resizable().scaledToFill()
                    } else {
                        Text(item.name).font(.system(size:32,weight:.bold)).multilineTextAlignment(.center).lineLimit(2).padding(32)
                    }
                }
                .frame(width:proxy.size.width,height:proxy.size.height)
            }.clipped()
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
    var body:some View {
        VStack(alignment:.leading,spacing:32) {
            HStack(spacing:32) {
                Text("BLACKBOX").font(.system(size:32,weight:.heavy)).tracking(7)
                Spacer()
                ForEach(TV.tabs,id:\.self) { tab in
                    Button(tab) { route = tab }.buttonStyle(.borderedProminent).focused($focus,equals:"tab" + tab)
                        .tint(route == tab ? TV.accent : TV.surface)
                }
                Spacer()
                Button("Profile · " + profile) { route = "Settings" }.buttonStyle(.borderedProminent).tint(TV.surface)
            }.padding(.horizontal,96).focusSection()
            if !library.notice.isEmpty {
                HStack { Text(library.notice); Button("Refresh") { Task { await library.load() } } }.padding(.horizontal,96)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:32) {
                    switch route {
                    case "Settings": settings
                    case "Search": search
                    case "Live":
                        if live.isEmpty { empty("Connect a live source in Settings.") }
                        if pins.count >= 2 {
                            Button(building ? "Opening matches…" : "Multiview   ·   \(min(pins.count,4)) pinned") {
                                Task { await startGrid(pins) }
                            }.disabled(building).padding(.horizontal,96)
                        }
                        shelf("Pinned",pins)
                        shelf("Live now",live)
                    case "Library":
                        if library.viewer.recent.isEmpty && library.viewer.saved.isEmpty { empty("Save a title to see it here.") }
                        shelf("Continue Watching",library.viewer.recent)
                        shelf("Watchlist",library.viewer.saved)
                    default:
                        if let item = featured {
                            hero(item)
                        } else if library.busy {
                            ProgressView("Loading your library").frame(maxWidth:.infinity,minHeight:400)
                        } else { empty("Connect your sources to get started.") }
                        shelf("Continue Watching",library.viewer.recent)
                        if !library.viewer.history.isEmpty || !library.viewer.saved.isEmpty { shelf("For You",library.viewer.picks(library.catalogue)) }
                        shelf("Series",library.catalogue.filter { $0.type == "series" })
                        shelf("Movies",library.catalogue.filter { $0.type == "movie" })
                        shelf("Live now",live)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,54)
            }.id(route)
        }
        .padding(.top,54).background(TV.background).ignoresSafeArea().buttonStyle(.borderedProminent).tint(TV.accent)
        .fullScreenCover(item:$detail,onDismiss:{ focus = restore }) { item in
            TitleView(library:library, item:item)
        }
        .fullScreenCover(isPresented:Binding(get:{!grid.isEmpty},set:{ if !$0 { grid = [] } })) {
            MatchGrid(matches:grid)
        }
        .alert("Multiview",isPresented:Binding(get:{ !error.isEmpty },set:{ if !$0 { error = "" } })) { Button("OK") {} } message: { Text(error) }
        .onChange(of:phase) { _, value in if value == .active && detail == nil && grid.isEmpty { Task { await library.load() } } }
        .task {
            await library.load()
            #if DEBUG
            if let mode = ProcessInfo.processInfo.environment["BB_PAGE"] {
                if mode == "Archer" {
                    detail = MediaItem(id:"tt1486217",type:"series",name:"Archer")
                } else if mode.hasPrefix("grid") { await startGrid(Array(live.prefix(mode == "grid2" ? 2 : 4))) }
                else if mode == "play" { detail = featured }
                else { route = mode }
            }
            #endif
        }
    }
    func empty(_ text:String) -> some View {
        VStack(alignment:.leading,spacing:32) {
            Text(text).font(.system(size:32,weight:.semibold))
            Button("Settings") { route = "Settings" }
        }.padding(.horizontal,96).padding(.top,54)
    }
    func hero(_ item:MediaItem) -> some View {
        ZStack(alignment:.leading) {
            Artwork(item:item)
            LinearGradient(colors:[TV.background,TV.background.opacity(0.85),.clear],startPoint:.leading,endPoint:.trailing)
            VStack(alignment:.leading,spacing:16) {
                Text(item.type.uppercased()).font(.system(size:21,weight:.semibold)).foregroundStyle(TV.soft)
                Text(item.name).font(.system(size:52,weight:.bold)).lineLimit(2)
                if let description = item.description { Text(description).font(.system(size:26)).lineLimit(2) }
                Button(library.viewer.recent.first?.id == item.id ? "Continue Watching" : "View details") {
                    restore = "hero"; detail = item
                }.focused($focus,equals:"hero")
            }.frame(width:800,alignment:.leading).padding(.leading,96)
        }.frame(height:400).clipped()
    }
    @ViewBuilder func shelf(_ label:String, _ items:[MediaItem]) -> some View {
        if !items.isEmpty {
            VStack(alignment:.leading,spacing:16) {
                Text(label).font(.system(size:32,weight:.semibold)).padding(.leading,96)
                ScrollView(.horizontal) {
                    LazyHStack(spacing:32) {
                        ForEach(items) { item in
                            let key = label + item.id
                            Button { restore = key; detail = item } label: {
                                VStack(alignment:.leading,spacing:16) {
                                    Artwork(item:item).frame(width:400,height:225).clipShape(RoundedRectangle(cornerRadius:16))
                                    Text(item.name).foregroundStyle(.white).font(.system(size:24,weight:.semibold)).lineLimit(1)
                                }.frame(width:400,alignment:.leading)
                            }.buttonStyle(.plain).focused($focus,equals:key)
                        }
                    }.padding(.horizontal,96).padding(.vertical,16)
                }.scrollClipDisabled()
            }.focusSection()
        }
    }
    var search:some View {
        VStack(alignment:.leading,spacing:32) {
            TextField("Search movies, series and channels",text:$query).padding(.horizontal,96)
            if !query.isEmpty {
                shelf("Your sources", library.catalogue.filter { $0.name.localizedCaseInsensitiveContains(query) })
                shelf("Results",results)
            }
        }.task(id:query) {
            results = []
            guard query.count >= 2 else { return }
            do { try await Task.sleep(for:.milliseconds(400)) } catch { return }
            async let shows = try? library.media.browse("series",search:query)
            async let films = try? library.media.browse("movie",search:query)
            let rows = (await shows ?? []) + (await films ?? [])
            if !Task.isCancelled { results = rows }
        }
    }
    var settings: some View {
        VStack(alignment:.leading,spacing:32) {
            Text("Who’s watching?").font(.system(size:52,weight:.bold))
            HStack(spacing:32) {
                ForEach(["Home","Guest","Family"],id:\.self) { name in
                    Button(name) { route = "Home"; profile = name }.tint(name == profile ? TV.accent : TV.surface)
                }
            }
            Text("Sources for \(profile)").font(.system(size:32,weight:.semibold))
            HStack(spacing:32) {
                if !library.connected {
                    Button(linking ? "Cancel" : "Link Stremio") { linking.toggle() }
                        .task(id:linking) { if linking { await library.link(); linking = false } }
                }
                Button("Refresh") { Task { await library.load() } }.disabled(library.busy)
                Button("Disconnect") { confirm = true }.disabled(library.busy || linking)
            }
            .confirmationDialog("Disconnect this profile and remove its saved data from this TV?",isPresented:$confirm) {
                Button("Disconnect",role:.destructive) { library.disconnect(); feed = "" }
            }
            if !library.code.isEmpty { Text("Open link.stremio.com on your phone and enter \(library.code)").foregroundStyle(TV.soft) }
            Text("Add-on or direct video feed").font(.system(size:32,weight:.semibold))
            HStack {
                SecureField("HTTPS manifest or playlist URL",text:$feed).textContentType(.URL)
                Button("Connect") {
                    Task {
                        do { try await library.connect(feed); feed = ""; route = "Home" }
                        catch { library.notice = "Couldn’t open that feed. Check its address and format." }
                    }
                }.disabled(feed.isEmpty || library.busy)
            }
            Text("Use a Stremio manifest.json link or a feed of direct HLS or MP4 sources. Sign in separately for each profile.").font(.system(size:26)).foregroundStyle(.secondary)
        }.padding(.horizontal,96).padding(.vertical,32)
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
