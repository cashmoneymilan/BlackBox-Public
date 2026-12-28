import SwiftUI

enum TV {
    static let background = Color(red:0.063,green:0.067,blue:0.078)
    static let surface = Color(red:0.106,green:0.114,blue:0.133)
    static let accent = Color(red:0.239,green:0.545,blue:1)
    static let soft = Color(red:0.5,green:0.7,blue:1)
    static let active = Color(red:48/255,green:52/255,blue:61/255)
    static let tabs = ["Search","Home","Live","Library","Settings"]
}
@main struct BlackBox: App {
    @Environment(\.scenePhase) private var phase
    @State private var route = "Home"
    @State private var viewer: TVViewer?
    @State private var session = ""
    @State private var generation = UUID()
    @AppStorage("viewerExitTime") private var exitTime = 0.0
    @AppStorage("returnViewer") private var returnViewer = ""
    @State private var inBackground = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let viewer {
                    Browse(viewer: viewer, session: session, route: $route, switchViewer: choose)
                        .id(viewer.storage)
                } else {
                    ViewerPicker(returnID: recent ? returnViewer : "") { choice, key in
                        exitTime = 0
                        returnViewer = ""
                        session = key
                        viewer = choice
                    }.id(generation)
                }
            }
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                if url.scheme == "blackboxtv", let tab = TV.tabs.first(where: { $0.lowercased() == url.host }) {
                    route = tab
                }
            }
            .onChange(of: phase) { _, phase in
                if phase == .background {
                    inBackground = true
                    exitTime = Date().timeIntervalSince1970
                    returnViewer = viewer?.id ?? ""
                } else if phase == .active && inBackground {
                    inBackground = false
                    if !recent { choose() }
                    exitTime = 0
                    returnViewer = ""
                }
            }
        }
    }

    private var recent: Bool {
        ViewerReturn.canResume(leftAt: exitTime, now: Date().timeIntervalSince1970)
    }

    private func choose() {
        exitTime = 0
        returnViewer = ""
        session = ""
        viewer = nil
        route = "Home"
        generation = UUID()
    }
}

struct Browse: View {
    @StateObject private var library: TVLibrary
    let viewer: TVViewer
    let switchViewer: () -> Void
    var profile: String { viewer.storage }
    @Binding var route:String
    @State private var query = ""
    @State private var results = [MediaItem]()
    private struct Destination: Identifiable {
        let item: MediaItem
        var play = false
        var video:String?
        var restart = false
        var id: String { item.id }
    }
    @State private var detail: Destination?
    @State private var grid = [Screening]()
    @State private var building = false
    @State private var error = ""
    @State private var feed = ""
    @State private var linking = false
    @State private var addingSource = false
    @State private var choosingPicture = false
    @State private var searching = false
    @State private var searchFailed = false
    @State private var confirm = false
    @FocusState private var focus:String?
    @State private var restore:String?
    @Environment(\.scenePhase) private var phase
    init(viewer: TVViewer, session: String, route: Binding<String>, switchViewer: @escaping () -> Void) {
        self.viewer = viewer
        self.switchViewer = switchViewer
        _route = route
        _library = StateObject(wrappedValue: TVLibrary(viewer.storage, session: session, owner: viewer.owner))
    }
    var featured:MediaItem? { library.recent.first ?? library.catalogue.first(where: { !$0.live }) }
    var live:[MediaItem] { library.catalogue.filter(\.live) }
    var pins:[MediaItem] { library.viewer.saved.filter(\.live).filter { item in live.contains { $0.id == item.id } } }
    @State private var firstLoad = true
    @State private var didFocus = false
    @State private var enriched: MediaItem?
    @State private var genre = ""
    @State private var filter = "All"
    @State private var collection = "Watchlist"

    var body: some View {
        Group {
            if route == "Home" && firstLoad && (featured == nil || (library.connected && library.account == .checking)) {
                ProgressView("Loading BlackBox").frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(TV.background.ignoresSafeArea())
            } else { tabs }
        }
        .task {
            if viewer != .local { ProfilePictures.shared.refresh(viewer.id) }
            await runStartup()
        }
        .task(id:library.scheduleKey) { await library.loadEpisodeDetails() }
    }

    private var tabs: some View {
        TabView(selection: $route) {
            search.tabItem { Label("Search", systemImage: "magnifyingglass") }.tag("Search")
            home.tabItem { Label("Home", systemImage: "house.fill") }.tag("Home")
            sports.tabItem { Label("Live", systemImage: "dot.radiowaves.left.and.right") }.tag("Live")
            saved.tabItem { Label("Library", systemImage: "rectangle.stack.fill") }.tag("Library")
            settings.tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag("Settings")
        }
        .tvNavigation()
        .defaultFocus($focus, library.sourceCount > 0 ? "hero" : "more")
        .fullScreenCover(isPresented: $linking) {
            LinkView(library: library) { success in
                linking = false
                if success { switchViewer() }
            }
        }
        .overlay(alignment: .bottom) {
            if !library.notice.isEmpty && !linking && !addingSource {
                Text(library.notice).font(.callout).padding(.horizontal, 36).padding(.vertical, 18)
                    .background(.regularMaterial, in: Capsule()).padding(.bottom, 54).allowsHitTesting(false)
                    .task(id: library.notice) {
                        do { try await Task.sleep(for: .seconds(6)) } catch { return }
                        library.notice = ""
                    }
            }
        }
        .fullScreenCover(item: $detail, onDismiss: {
            if let restore { focus = restore }
        }) { destination in
            TitleView(library: library, item: destination.item, automatic: destination.play, requestedVideo:destination.video, restart:destination.restart, manage: {
                detail = nil
                restore = nil
                route = "Settings"
            })
        }
        .fullScreenCover(isPresented: Binding(get: { !grid.isEmpty }, set: { if !$0 { grid = [] } })) {
            MatchGrid(matches:grid, preferred:library.viewer.gridSound) { sound in
                library.viewer.rememberGrid(grid.map(\.item),sound:sound)
                library.persist()
            }
        }
        .alert("Multiview", isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
            Button("OK") {}
        } message: { Text(error) }
        .onChange(of: phase) { _, value in
            if value == .active && viewer != .local { ProfilePictures.shared.refresh(viewer.id) }
            if value == .active && !firstLoad && detail == nil && grid.isEmpty && !linking && !addingSource {
                Task { await library.load() }
            }
        }
        .task(id: featured?.id) {
            enriched = nil
            guard let item = featured, item.description == nil else { return }
            let result = await library.enriched(item)
            if !Task.isCancelled { enriched = result }
        }
    }

    private func runStartup() async {
            guard firstLoad else { return }
            await library.load()
            firstLoad = false
            #if DEBUG
            if let mode = ProcessInfo.processInfo.environment["BB_PAGE"] {
                if mode == "Archer" || mode == "ArcherDetail" {
                    detail = Destination(item: MediaItem(id:"tt1486217",type:"series",name:"Archer"))
                } else if mode.hasPrefix("grid") { await startGrid(Array(live.prefix(mode == "grid2" ? 2 : 4))) }
                else if mode == "play" { detail = featured.map { Destination(item: $0) } }
                else if mode == "Entourage" { route = "Search"; query = "Entourage" }
                else if mode == "Source" { route = "Settings"; addingSource = true }
                else if TV.tabs.contains(mode) { route = mode }
            }
            #endif
    }

    var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let item = featured {
                    let shown = enriched.flatMap { $0.id == item.id ? $0 : nil } ?? item
                    Feature(item: shown) {
                        let resume = library.recent.first?.id == item.id
                        if library.sourceCount > 0 {
                            Button {
                                restore = "hero"; detail = Destination(item: shown, play: true)
                            } label: {
                                Label(resume ? (library.cards.first?.upNext == nil ? "Resume" : "Play Next Episode") : "Play", systemImage: "play.fill")
                            }.focused($focus, equals: "hero")
                        }
                        Button {
                            restore = "more"; detail = Destination(item: shown)
                        } label: {
                            Label("More Info", systemImage: "info.circle")
                        }.focused($focus, equals: "more")
                        if !library.connected && library.sourceCount == 0 && !library.busy {
                            Button { route = "Settings"; linking = true } label: {
                                Label("Link Stremio", systemImage: "link")
                            }
                        }
                    }.task {
                        guard !didFocus, route == "Home" else { return }
                        didFocus = true
                        // Let tvOS finish mounting its tab controller before
                        // requesting focus, and do not override a remote move.
                        do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                        guard route == "Home", focus == nil, detail == nil else { return }
                        focus = library.sourceCount > 0 ? "hero" : "more"
                    }
                } else if library.busy || firstLoad {
                    ProgressView("Loading BlackBox").frame(maxWidth: .infinity, minHeight: 696)
                } else {
                    empty("No titles available", "Check your connection or add a source.", symbol: "tv")
                }
                shelf("Continue Watching", library.recent, wide: true)
                let upcoming = library.comingUp
                shelf("Coming Up",upcoming.map(\.item),captions:Dictionary(uniqueKeysWithValues:upcoming.map {($0.item.id,$0.caption)}))
                if !library.viewer.history.isEmpty || !library.viewer.saved.isEmpty {
                    shelf("For You", library.viewer.picks(library.catalogue))
                }
                shelf("TV Shows", library.catalogue.filter { $0.type == "series" })
                shelf("Movies", library.catalogue.filter { $0.type == "movie" })
                shelf("On Now", live, wide: true)
            }.padding(.bottom, 54)
        }.ignoresSafeArea().background(TV.background.ignoresSafeArea())
    }

    func empty(_ title: String, _ description: String, symbol: String, go: String = "Settings") -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(description)
        } actions: {
            Button(go == "Settings" ? "Manage Sources" : "Browse " + go) { route = go }.tvActions()
        }.frame(maxWidth: .infinity, minHeight: 600)
    }

    func tile(_ item: MediaItem, _ key: String, wide: Bool, caption:String?=nil) -> some View {
        let progress = wide ? library.cards.first { $0.item.id == item.id } : nil
        return VStack(alignment: .leading, spacing: 16) {
            Button {
                restore = key
                detail = Destination(item: item, play: item.live || progress != nil,video:progress?.targetID)
            } label: {
                PosterTile(item: item, wide: wide, progress: progress)
            }
            .buttonStyle(.card).focused($focus, equals: key)
            .accessibilityLabel(item.name)
            .contextMenu {
                if let entry = progress {
                    Button("Start Over",systemImage:"arrow.counterclockwise") {
                        restore = key; detail = Destination(item:item,play:true,video:entry.targetID,restart:true)
                    }
                    ForEach(entry.episodeChoices) { episode in
                        Button(episode.label) {
                            restore = key; detail = Destination(item:item,play:true,video:episode.id)
                        }
                    }
                    Button("Mark as Watched",systemImage:"checkmark") { library.markWatched(entry) }
                    Button("Remove from Continue Watching",systemImage:"minus.circle") { library.dismissCard(entry) }
                }
                Button("More Info", systemImage: "info.circle") {
                    restore = key; detail = Destination(item: item)
                }
                let saved = library.viewer.saved.contains { $0.id == item.id }
                Button(item.live ? (saved ? "Unpin" : "Pin Channel") : (saved ? "Remove from Watchlist" : "Add to Watchlist"),
                       systemImage: item.live ? (saved ? "pin.slash" : "pin") : (saved ? "minus" : "plus")) {
                    library.toggle(item)
                }
            }
            Text(item.name).font(.caption.weight(.semibold)).lineLimit(1).accessibilityHidden(true)
            if let caption {Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)}
            if let progress { Text(progress.shelfLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }.frame(width: wide ? 404 : 220, alignment: .leading)
    }

    @ViewBuilder func shelf(_ label: String, _ items: [MediaItem], wide: Bool = false, captions:[String:String]=[:]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.title3.bold()).padding(.leading, 96)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 32) {
                        ForEach(items) { item in
                            tile(item, label + item.id, wide: wide, caption:captions[item.id])
                                .task(id:item) {
                                    guard let index = items.firstIndex(where: { $0.id == item.id }), index % 4 == 0 else { return }
                                    await MediaArtworkCache.shared.warm(Array(items.dropFirst(index).prefix(8)),wide:wide)
                                }
                        }
                    }.padding(.horizontal, 96).padding(.vertical, 24)
                }.scrollClipDisabled()
            }.padding(.bottom, 32).focusSection()
        }
    }

    func group(_ item:MediaItem) -> String {
        let text = item.name.lowercased()
        for (needle,name) in [("nfl","NFL"),("nba","Basketball"),("nhl","Hockey"),("tennis","Tennis"),("cricket","Cricket"),("soccer","Football"),("football","Football"),("ufc","Fights")] {
            if text.contains(needle) { return name }
        }
        return "Other"
    }

    var sports: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack(spacing: 32) {
                    Text("Live").font(.largeTitle.bold())
                    Spacer()
                    if !live.isEmpty {
                        Picker("Sport", selection: $filter) {
                            ForEach(["All"] + Set(live.map(group)).sorted(), id: \.self) { name in
                                Text(name == "All" ? "All Sports" : name).tag(name)
                            }
                        }.pickerStyle(.menu)
                    }
                    let previous=library.viewer.restoreGrid(from:live)
                    if previous.count>=2 && previous.map(\.id) != Array(pins.prefix(4)).map(\.id) {
                        Button("Restore Grid",systemImage:"arrow.counterclockwise") {Task {await startGrid(previous)}}.disabled(building)
                    }
                    if pins.count >= 2 {
                        Button {
                            Task { await startGrid(pins) }
                        } label: {
                            Label(building ? "Opening…" : (previous.count>=2 && previous.map(\.id) == Array(pins.prefix(4)).map(\.id) ? "Restore Grid" : "Multiview"), systemImage: "rectangle.split.2x2")
                        }.disabled(building)
                    }
                }.tvActions().padding(.horizontal, 96).focusSection()
                if live.isEmpty {
                    if library.busy { ProgressView("Loading channels").frame(maxWidth: .infinity, minHeight: 600) }
                    else { empty("No Live Channels", "Connect a source with live TV to watch here.", symbol: "dot.radiowaves.left.and.right") }
                } else {
                    if filter == "All" { shelf("Pinned", pins, wide: true) }
                    HStack {
                        Text("On Now").font(.title3.bold())
                        Spacer()
                        if pins.count < 2 {
                            Text("Hold Select to pin channels for Multiview").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.horizontal, 96)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(404), spacing: 32), count: 4), spacing: 44) {
                        ForEach(live.filter { filter == "All" || group($0) == filter }) { item in
                            tile(item, "live" + item.id, wide: true)
                        }
                    }.focusSection()
                }
            }.padding(.top, 164).padding(.bottom, 54)
        }.ignoresSafeArea().background(TV.background.ignoresSafeArea())
        .onChange(of: live) { _, items in
            if !items.contains(where: { group($0) == filter }) { filter = "All" }
        }
    }

    var saved: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 44) {
                HStack(spacing: 32) {
                    Text("Library").font(.largeTitle.bold())
                    Spacer()
                    Picker("Library", selection: $collection) {
                        ForEach(["Watchlist", "In progress", "Pinned"], id: \.self) { name in Text(name).tag(name) }
                    }.pickerStyle(.segmented).frame(width: 856)
                }.padding(.horizontal, 96).focusSection()
                let items = collection == "Watchlist" ? library.viewer.saved.filter { !$0.live } :
                    (collection == "Pinned" ? pins : library.recent)
                if items.isEmpty {
                    switch collection {
                    case "Pinned": empty("No Pinned Channels", "Hold Select on a live channel to pin it here.", symbol: "pin", go: "Live")
                    case "In progress": empty("Nothing in Progress", "Movies and episodes you start appear here.", symbol: "play.circle", go: "Home")
                    default: empty("Your Watchlist Is Empty", "Hold Select on a poster to add it to your watchlist.", symbol: "bookmark", go: "Home")
                    }
                } else {
                    let wide = collection != "Watchlist"
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(wide ? 404 : 220), spacing: 32),
                                             count: wide ? 4 : 7), spacing: 44) {
                        ForEach(items) { item in tile(item, collection + item.id, wide: wide) }
                    }.focusSection()
                }
            }.padding(.top, 164).padding(.bottom, 54)
        }.ignoresSafeArea().background(TV.background.ignoresSafeArea())
    }

    var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var search: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if term.isEmpty && genre.isEmpty {
                    Text("Browse by Genre").font(.title3.bold()).padding(.leading, 96)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(324), spacing: 26), count: 5), spacing: 26) {
                        ForEach(genres.indices, id: \.self) { index in
                            let pair = genres[index]
                            let tint = Color(red: Double(pair.1 >> 16)/255, green: Double(pair.1 >> 8 & 255)/255, blue: Double(pair.1 & 255)/255)
                            Button { genre = pair.0 } label: {
                                Text(pair.0).font(.headline).padding(22)
                                    .frame(width: 324, height: 132, alignment: .bottomLeading)
                                    .background(LinearGradient(colors: [tint, TV.surface], startPoint: .leading, endPoint: .trailing))
                            }.buttonStyle(.card)
                        }
                    }.focusSection()
                    shelf("TV Shows", library.catalogue.filter { $0.type == "series" })
                } else {
                    let matches = term.isEmpty ? [] : SearchRanking.sorted(library.catalogue,term)
                    if term.isEmpty {
                        Button("All Genres", systemImage: "chevron.left") { genre = "" }
                            .tvActions().padding(.leading, 96)
                    }
                    shelf("Your Sources", matches.filter { !$0.live })
                    shelf("Channels", matches.filter(\.live), wide: true)
                    if searching { ProgressView("Searching").frame(maxWidth: .infinity) }
                    else if results.isEmpty && matches.isEmpty {
                        ContentUnavailableView(searchFailed ? "Search Unavailable" : "No Results", systemImage: "magnifyingglass",
                            description: Text(searchFailed ? "Check your connection and try again." : "Try another title or genre."))
                    } else {
                        let other = results.filter { result in !matches.contains { $0.id == result.id } }
                        shelf("TV Shows", other.filter { $0.type != "movie" })
                        shelf("Movies", other.filter { $0.type == "movie" })
                    }
                }
            }.padding(.vertical, 32)
        }
        .ignoresSafeArea(edges: .horizontal)
        .searchable(text: $query, prompt: "Movies, shows and channels")
        .background(TV.background.ignoresSafeArea())
        .onChange(of: term) { _, value in if !value.isEmpty { genre = "" } }
        .task(id: term + "|" + genre) {
            results = []; searchFailed = false; searching = false
            guard !term.isEmpty || !genre.isEmpty else { return }
            searching = true
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            let category = term.isEmpty ? genre : ""
            async let shows = try? library.media.browse("series", search: term, genre: category)
            async let films = try? library.media.browse("movie", search: term, genre: category)
            let rows = await (shows, films)
            guard !Task.isCancelled else { return }
            searchFailed = rows.0 == nil && rows.1 == nil
            searching = false
            let all = (rows.0 ?? []) + (rows.1 ?? [])
            results = term.isEmpty ? all : SearchRanking.sorted(all,term)
        }
    }

    private var genres:[(String,Int)] {
        [("Action",0x8e2c2c),("Comedy",0x8a6a1f),("Crime",0x3a3f55),("Drama",0x5b2e6e),("Animation",0x1f6e6a),("Science Fiction",0x1e4c8f),("Horror",0x4a1414),("Thriller",0x2f4f3a),("Documentary",0x5a4a2e),("Romance",0x8c3a5e)]
    }

    @State private var showSkipButtons = true
    @State private var autoplayNext = true
    @State private var second:TVViewer?
    @State private var secondPIN=""
    var settings: some View {
        HStack(spacing: 96) {
            VStack(spacing: 24) {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 160)).foregroundStyle(TV.soft)
                    .overlay { ProfilePortrait(viewer.id,size:160) }
                Text(viewer.name).font(.title.bold()).lineLimit(1)
                Label(library.account.rawValue, systemImage: library.account == .verified ? "checkmark.circle.fill" : "link")
                    .font(.headline).foregroundStyle(.secondary)
                if library.account == .verified {
                    Text("\(library.sourceCount) streaming \(library.sourceCount == 1 ? "source" : "sources")")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }.frame(width: 696)
            List {
                Section("Profiles") {
                    if ProfilePictures.shared.available {
                        Button("Change Picture",systemImage:"person.crop.circle") { choosingPicture = true }
                    }
                    Button(action: switchViewer) { HStack(spacing: 24) { Image(systemName:"person.2"); Text("Switch Profile") } }
                }
                if library.connected && (!library.people.isEmpty || library.partner != nil) {
                    Section("Watch Together") {
                        if let partner=library.partner {
                            Button("Stop Watching Together · "+partner.name) {Task {await library.pair(nil,pin:"")}}
                        } else {
                            ForEach(library.people) { person in
                                Button(person.name) {
                                    if person.locked {second=person}
                                    else {Task {await library.pair(person,pin:"")}}
                                }
                            }
                        }
                    }
                    .alert("Profile PIN",isPresented:Binding(get:{second != nil},set:{if !$0 {second=nil;secondPIN=""}})) {
                        SecureField("PIN",text:$secondPIN)
                        Button("Continue") {
                            if let person=second {let pin=secondPIN;Task {await library.pair(person,pin:pin)}}
                        }
                        Button("Cancel",role:.cancel) {}
                    }
                }
                Section("Account") {
                    if !library.connected {
                        Button("Sign In to Stremio",systemImage:"link") {linking=true}.disabled(library.busy)
                    }
                    Button(library.connected ? "Sync Now" : "Refresh",systemImage:"arrow.clockwise") {
                        Task {await library.load()}
                    }.disabled(library.busy)
                    if viewer.owner && library.connected {
                        Button("Sign Out",systemImage:"rectangle.portrait.and.arrow.right",role:.destructive) {confirm=true}.disabled(library.busy)
                    }
                }
                Section("Sources") {
                    Button("Add Private Source",systemImage:"plus") {addingSource=true}.disabled(library.busy)
                }
                Section("Playback") {
                    Toggle("Autoplay next episode",isOn:$autoplayNext)
                        .onAppear {autoplayNext=UserDefaults.standard.object(forKey:"streamline.autoplayNext." + profile) as? Bool ?? true}
                        .onChange(of:autoplayNext) { _, value in UserDefaults.standard.set(value,forKey:"streamline.autoplayNext." + profile) }
                    Toggle("Show skip buttons",isOn:$showSkipButtons)
                        .onAppear {showSkipButtons=UserDefaults.standard.object(forKey:"blackbox.showSkipButtons."+profile) as? Bool ?? true}
                        .onChange(of:showSkipButtons) {_,value in UserDefaults.standard.set(value,forKey:"blackbox.showSkipButtons."+profile)}
                }
                Section("About") {
                    Text("BlackBox "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")+" ("+(Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "")+")")
                }
            }.frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 96)
        .background(TV.background.ignoresSafeArea())
        .task(id:library.connected) {await library.loadPeople()}
        .fullScreenCover(isPresented:$choosingPicture) {
            PictureGallery(viewer:viewer.id,history:library.viewer.history)
        }
        .confirmationDialog("Disconnect this TV and clear this profile’s local data?", isPresented: $confirm) {
            Button("Disconnect", role: .destructive) { library.disconnect(); switchViewer() }
        }
        .fullScreenCover(isPresented: $addingSource, onDismiss: { feed = "" }) {
            VStack(spacing: 32) {
                Text("Add a Source").font(.title.bold())
                Text("Use an HTTPS address for a Stremio manifest or a personal HLS or MP4 feed.")
                    .font(.callout).foregroundStyle(.secondary)
                SecureField("Manifest or playlist URL", text: $feed).textContentType(.URL)
                HStack(spacing: 24) {
                    Button("Connect") {
                        Task {
                            do { try await library.connect(feed); addingSource = false; route = "Home" }
                            catch { library.notice = "Check the address and feed format." }
                        }
                    }.disabled(feed.isEmpty || library.busy)
                    Button("Cancel") { addingSource = false }
                }.tvActions()
                if !library.notice.isEmpty { Text(library.notice).font(.callout) }
            }.frame(width: 856).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(TV.background.ignoresSafeArea())
        }
    }

    func startGrid(_ channels:[MediaItem]) async {
        let current = profile
        building = true
        defer { building = false }
        var games = [Screening]()
        for item in channels.prefix(8) {
            if games.count==4 || Task.isCancelled || current != profile {break}
            let id = item.behaviorHints?.defaultVideoId ?? item.id
            let urls = await library.streams(item,id)
            if !urls.isEmpty { games.append(Screening(item:item,video:id,sources:urls,offset:0)) }
        }
        guard current == profile,!Task.isCancelled else { return }
        if games.count >= 2 { grid = games } else { error = "Pin at least two channels with direct streams." }
    }
}

private struct LinkView: View {
    @ObservedObject var library: TVLibrary
    let done: (Bool) -> Void
    var body: some View {
    VStack(spacing: 32) {
        Text("Link Stremio").font(.title.bold())
        Text("Open link.stremio.com on your phone and enter this code.").foregroundStyle(.secondary)
        if library.code.isEmpty { ProgressView() }
        else { Text(library.code).font(.largeTitle.monospaced().bold()).tracking(10) }
        Button("Cancel") { done(false) }.tvActions()
    }.frame(maxWidth: .infinity, maxHeight: .infinity).background(TV.background.ignoresSafeArea()).task {
        let success = await library.link()
        if !Task.isCancelled { done(success) }
    }
    }
}

private struct ViewerPicker: View {
    let returnID: String
    let enter: (TVViewer, String) -> Void
    @StateObject private var library = TVLibrary("Home")
    @State private var people = [TVViewer]()
    @State private var pending: TVViewer?
    @State private var adding = false
    @State private var linking = false
    @State private var input = ""
    @State private var busy = true
    @State private var message = ""
    @State private var refresh = 0
    @State private var pictureViewer: TVViewer?
    @FocusState private var focused: String?

    var body: some View {
        VStack(spacing: 44) {
            Text("Who’s watching?").font(.largeTitle.bold())
            if busy {
                ProgressView()
            } else if pending != nil || adding {
                editor
            } else if people.isEmpty {
                HStack(spacing: 24) {
                    Button("Try Again") { refresh += 1 }
                    Button("Link Stremio") { linking = true }
                }.tvActions()
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 44) {
                        ForEach(people) { person in
                            choice(person.name, symbol: person.locked ? "lock.circle.fill" : "person.crop.circle.fill",
                                   id: person.id, action: {
                                message = ""
                                if person.locked { pending = person }
                                else { open(person) }
                            })
                            .contextMenu {
                                if !person.locked && ProfilePictures.shared.available {
                                    Button("Change Picture",systemImage:"person.crop.circle") { pictureViewer = person }
                                }
                            }
                        }
                        choice("Add Profile", symbol: "plus.circle", id: "new") {
                            message = ""
                            if TVLibrary.householdKey.isEmpty { linking = true }
                            else if let owner = people.first(where: { $0.owner && $0.locked }) {
                                pending = owner; adding = true
                            } else { adding = true }
                        }
                    }.padding(44)
                }.scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.center)
                if people == [.local] {
                    Button("Link Stremio", systemImage: "link") { linking = true }.tvActions()
                }
            }
            if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TV.background.ignoresSafeArea())
        .fullScreenCover(item: $pictureViewer) { person in
            PictureGallery(viewer:person.id,history:TVLibrary(person.storage).viewer.history)
        }
        .task(id: refresh) {
            #if DEBUG
            if ProcessInfo.processInfo.environment["BB_PAGE"] == "Pictures" {
                people = [.local]; busy = false; pictureViewer = .local; return
            }
            if ProcessInfo.processInfo.environment["BB_PAGE"] == "Profiles" {
                people = [.local]; busy = false; return
            }
            if let page = ProcessInfo.processInfo.environment["BB_PAGE"], page != "Profiles" {
                enter(.local, ""); return
            }
            #endif
            let key = TVLibrary.householdKey
            if key.isEmpty {
                people = [.local]; busy = false
                if returnID == TVViewer.local.id { enter(.local, "") }
                return
            }
            busy = true
            do {
                let roster = try await library.cloud.viewers(key)
                try Task.checkCancellation()
                people = roster
                message = ""
                if refresh == 0, let last = roster.first(where: { !$0.locked && $0.id == returnID }) {
                    busy = false
                    open(last)
                    return
                }
            } catch { message = "Couldn’t load Stremio profiles. Check your connection." }
            busy = false
        }
        .fullScreenCover(isPresented: $linking) {
            LinkView(library: library) { success in
                linking = false
                if success { refresh += 1 }
                else { message = library.notice }
            }
        }
    }

    private func choice(_ name: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 36) {
            Button(action: action) {
                Group {
                    if id == "new" || symbol == "lock.circle.fill" { Image(systemName: symbol) }
                    else { Text(String(name.prefix(1)).uppercased()).bold() }
                }.font(.system(size: 132))
                    .frame(width: 220, height: 220)
                    .background(id == "new" ? TV.surface : (people.first?.id == id ? TV.accent : TV.active))
                    .overlay {
                        if id != "new" && symbol != "lock.circle.fill" { ProfilePortrait(id,size:220) }
                    }
            }.buttonStyle(.card).focused($focused, equals: id).accessibilityLabel(name)
            Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(focused == id ? .primary : .secondary)
        }.frame(width: 220)
    }

    private var editor: some View {
        VStack(spacing: 24) {
            if let pending {
                SecureField("PIN for \(pending.name)", text: $input).keyboardType(.numberPad)
            } else {
                TextField("Profile name", text: $input)
                Text("This creates a profile on your Stremio account.").font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 24) {
                let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
                Button(pending == nil ? "Add Profile" : "Continue") {
                    if let pending { open(pending) } else { create(name) }
                }.disabled(name.isEmpty || name.count > 32)
                Button("Cancel", action: cancel)
            }.tvActions()
        }.frame(width: 696).onExitCommand(perform: cancel)
    }

    private func cancel() {
        input = ""; pending = nil; adding = false; message = ""
    }

    private func open(_ person: TVViewer) {
        if person == .local { enter(person, ""); return }
        let pin = input
        input = ""; busy = true
        Task {
            defer { busy = false }
            do {
                let key = try await library.cloud.openViewer(person, key: TVLibrary.householdKey, pin: pin)
                if adding { pending = nil; message = ""; return }
                if person.owner { TVLibrary.adoptHomeCache(for: person) }
                enter(person, key)
            } catch { message = person.locked ? "Check the PIN and try again." : "Couldn’t open this profile. Try again." }
        }
    }

    private func create(_ name: String) {
        guard !people.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) else {
            message = "Choose another name."; return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await library.cloud.createViewer(name, key: TVLibrary.householdKey)
                cancel(); refresh += 1
            } catch { message = "Couldn’t add a profile. Check your connection and Stremio profile limit." }
        }
    }
}
