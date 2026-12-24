import SwiftUI

struct AllChannelsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @EnvironmentObject var library: MediaLibrary
    @State private var choiceID = ""
    @State private var genre = ""
    @State private var query = ""
    @State private var items: [MediaItem] = []
    @State private var loading = false
    @State private var error: String?
    @State private var hasMore = true
    var choices: [CatalogChoice] { library.catalogs.filter(SportsPolicy.isLiveCatalog).sorted { priority($0) > priority($1) } }
    var selected: CatalogChoice? { choices.first(where:{$0.id == choiceID}) ?? choices.first }
    var visible: [MediaItem] { selected?.catalog.supports("search") == true || query.isEmpty ? items : items.filter {$0.name.localizedCaseInsensitiveContains(query)} }
    var body: some View {
        ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    if choices.isEmpty {
                        ContentUnavailableView("No channels connected",systemImage:"sportscourt",description:Text("Your connected live TV sources will appear here."))
                    } else {
                        Picker("Catalog",selection:Binding(get:{selected?.id ?? ""},set:{choiceID = $0; genre = ""; items = []})) { ForEach(choices) { Text($0.name).tag($0.id) } }.pickerStyle(.menu)
                        if let options = selected?.catalog.extra?.first(where:{$0.name == "genre"})?.options, !options.isEmpty {
                            Picker("Category",selection:$genre) { if selected?.catalog.required.contains("genre") != true { Text("All").tag("") }; ForEach(options,id:\.self) { Text($0).tag($0) } }.pickerStyle(.menu)
                        }
                        if loading { ProgressView("Refreshing catalog…").frame(maxWidth:.infinity) }
                        if let error { StatusCard(title:"Catalog unavailable",detail:error,symbol:"wifi.exclamationmark") { Task { await load() } } }
                        if !loading && error == nil && visible.isEmpty { ContentUnavailableView.search(text:query) }
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:layout.regular ? 140 : 110),spacing:layout.gridGutter,alignment:.top)],alignment:.leading,spacing:22) {
                            ForEach(visible) { item in NavigationLink { DetailView(item:item) } label: { PosterCard(item:item) }.buttonStyle(.plain) }
                        }
                        if selected?.catalog.supports("skip") == true && hasMore && !items.isEmpty { Button("Load more") { Task { await load(more:true) } }.disabled(loading).frame(maxWidth:.infinity) }
                    }
                }.padding(.vertical,20).padding(.leading,20+side.leading).padding(.trailing,20+side.trailing)
            }.fullBleed().background(Theme.background).navigationTitle("All channels").navigationBarTitleDisplayMode(.inline).toolbar(.visible,for:.navigationBar)
                .searchable(text:$query,prompt:"Find an event or channel")
                .task(id:"\(choiceID)|\(genre)|\(query)|\(library.addons.count)") { if !query.isEmpty { try? await Task.sleep(for:.milliseconds(350)); guard !Task.isCancelled else { return } }; await load() }
                .refreshable { await load() }
    }
    private func priority(_ choice: CatalogChoice) -> Int {
        let text = (choice.name + choice.catalog.type).lowercased()
        return ["sport","live","channel","tv"].contains(where:{text.contains($0)}) ? 1 : 0
    }
    private func load(more: Bool = false) async {
        guard let selected else { return }
        if genre.isEmpty, selected.catalog.required.contains("genre"), let first = selected.catalog.extra?.first(where:{$0.name == "genre"})?.options?.first { genre = first; return }
        loading = true; error = nil
        do {
            let result = try await library.api.catalog(selected,search:query,skip:more ? items.count : 0,genre:genre)
            guard !Task.isCancelled else { return }
            if more { var seen = Set(items.map(\.id)); items += result.filter {seen.insert($0.id).inserted} }
            else { items = result }
            hasMore = !result.isEmpty
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        if !Task.isCancelled { loading = false }
    }
}

struct ForYouView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @EnvironmentObject var library:MediaLibrary
    @StateObject private var store=ForYouStore()
    @ObservedObject private var chatGPT=ChatGPTConnection.shared
    @State private var message=""
    @FocusState private var typing:Bool
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:layout.sectionSpacing(24)) {
                    PageHeading(title:"For You").pageInset(layout,-1)
                    HStack {
                        Spacer()
                        Menu {
                            Button("Fresh picks",systemImage:"arrow.clockwise") {store.refresh(library,fresh:true)}
                            Button("New conversation",systemImage:"square.and.pencil") {store.refresh(library,newConversation:true,fresh:true)}
                        } label: {Image(systemName:"ellipsis").frame(width:44,height:44)}.accessibilityLabel("Recommendation options")
                    }.font(.subheadline.weight(.semibold))
                    if !store.session.turns.isEmpty {
                        DisclosureGroup("Your conversation") {
                            VStack(alignment:.trailing,spacing:10) {
                                ForEach(store.session.turns) {turn in Text(turn.text).padding(14).background(Theme.surface,in:RoundedRectangle(cornerRadius:18)).frame(maxWidth:.infinity,alignment:.trailing)}
                            }.padding(.top,10)
                        }.font(.subheadline).tint(.secondary)
                    }
                    if store.loading {HStack(spacing:10) {ProgressView();Text(store.session.picks.isEmpty ? "Finding your first picks…" : "Updating your picks…").foregroundStyle(.secondary)}}
                    if let error=store.error {StatusCard(title:store.session.picks.isEmpty ? "Couldn’t load picks" : "Your picks are saved",detail:error,symbol:"wifi.exclamationmark") {store.refresh(library)}}
                    if store.error != nil && chatGPT.usesPlan {
                        if chatGPT.failure?.kind == .usageLimit {Link("Manage ChatGPT usage",destination:URL(string:"https://chatgpt.com/settings/usage")!)}
                        Button("Use local recommendations") {store.refresh(library,useLocal:true)}
                    }
                    if let notice=store.session.notice,!store.loading {
                        VStack(alignment:.leading,spacing:10) {
                            Text("Let’s adjust the request").font(.headline)
                            Text(notice).font(.subheadline).foregroundStyle(.secondary)
                            Button("Edit request") {message=store.session.turns.last?.text ?? "";typing=true}
                        }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(Theme.surface,in:RoundedRectangle(cornerRadius:16))
                    }
                    if let reply=store.session.assistantReply,!store.loading,store.error==nil,store.session.notice==nil {Text(reply).font(.subheadline).foregroundStyle(.secondary)}
                    if let first=store.session.picks.first {
                        VStack(alignment:.leading,spacing:6) {
                            Text(store.loading || store.error != nil || store.session.notice != nil ? "Your saved picks" : "Your next watch").font(.title2.bold())
                            if !store.loading && store.error == nil && store.session.notice == nil {Text(store.session.intent.summary).font(.subheadline).foregroundStyle(.secondary)}
                        }
                        primary(first)
                        if store.session.picks.count>1 {
                            Text("A few other directions").font(.title2.bold())
                            ForEach(Array(store.session.picks.dropFirst().prefix(3))) {item in alternative(item)}
                        }
                        if store.session.picks.count>4 {
                            DisclosureGroup("More picks") {VStack(spacing:18) {ForEach(Array(store.session.picks.dropFirst(4))) {item in alternative(item)}}.padding(.top,16)}.tint(.secondary)
                        }
                    } else if !store.loading && store.error == nil {
                        ContentUnavailableView("Let’s find your next watch",systemImage:"film",description:Text("Try a different mood or tell me about a favourite."))
                        Button("Reset this request") {store.refresh(library,newConversation:true)}.frame(maxWidth:.infinity)
                    }
                }.pageInset(layout).padding(.bottom,24).modifier(BBReadableColumn(regular:layout.regular))
            }.fullBleed().accountRail(side).scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge:.bottom,spacing:0) {composer}
                .background(Theme.background).toolbar(.hidden,for:.navigationBar)
                .task {store.startIfNeeded(library)}
        }
    }
    private func primary(_ item:MediaItem) -> some View {
        VStack(alignment:.leading,spacing:14) {
            NavigationLink {DetailView(item:item)} label: {
                ZStack(alignment:.bottomLeading) {
                    Artwork(url:item.background ?? item.poster)
                    LinearGradient(colors:[.clear,.black.opacity(0.85)],startPoint:.center,endPoint:.bottom)
                    Text(item.name).font(.title.bold()).lineLimit(2).padding(18)
                }.aspectRatio(16/10,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:16))
            }.buttonStyle(.plain)
            Text(store.session.reasons[item.id] ?? "A new title to explore").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing:12) {
                NavigationLink {DetailView(item:item)} label: {Text("More Info").font(.headline).foregroundStyle(.black).frame(maxWidth:.infinity).frame(height:46).background(.white,in:Capsule())}.buttonStyle(.plain)
                Button {library.toggleBookmark(item)} label: {Image(systemName:library.bookmarks.contains(where:{$0.id==item.id}) ? "checkmark" : "plus").frame(width:44,height:44).background(.ultraThinMaterial,in:Circle())}.accessibilityLabel("Save for later")
                TasteMenu(item:item) {store.feedback($0,item:item,library:library)}
            }
        }
    }
    private func alternative(_ item:MediaItem) -> some View {
        HStack(spacing:14) {
            NavigationLink {DetailView(item:item)} label: {
                HStack(spacing:14) {
                    Artwork(url:item.poster).frame(width:70,height:105).clipShape(RoundedRectangle(cornerRadius:9))
                    VStack(alignment:.leading,spacing:6) {Text(item.name).font(.headline).lineLimit(2);Text(store.session.reasons[item.id] ?? "A new title to explore").font(.caption).foregroundStyle(.secondary).lineLimit(3)}.frame(maxWidth:.infinity,alignment:.leading)
                }
            }.buttonStyle(.plain)
            TasteMenu(item:item) {store.feedback($0,item:item,library:library)}
        }
    }
    private var composer:some View {
        VStack(spacing:0) {
        HStack(alignment:.center,spacing:2) {
            TextField("What do you want to watch?",text:$message,axis:.vertical).lineLimit(1...4).focused($typing).padding(.leading,18).padding(.vertical,15).accessibilityLabel("Recommendation message")
            Button {let text=message.trimmingCharacters(in:.whitespacesAndNewlines);guard !text.isEmpty else {return};message="";typing=false;store.refresh(library,prompt:text)} label: {
                Image(systemName:"arrow.up").font(.system(size:19,weight:.semibold)).frame(width:44,height:44).foregroundStyle(message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? Color.secondary : Color.black).background(message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? Color.white.opacity(0.1) : Color.white,in:Circle())
            }.buttonStyle(.plain).disabled(message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).accessibilityLabel("Send recommendation request").padding(5)
        }.background(Theme.surface,in:RoundedRectangle(cornerRadius:28)).overlay {RoundedRectangle(cornerRadius:28).stroke(.white.opacity(0.12),lineWidth:0.5)}.pageInset(layout).padding(.vertical,10).modifier(BBReadableColumn(regular:layout.regular)).background(Theme.background)
        }.background(Theme.background)
    }
}

struct AddonCatalogView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.sideInsets) private var side
    private var layout:BBLayout {BBLayout(regular:horizontalSizeClass == .regular,side:side)}
    @EnvironmentObject var library:MediaLibrary
    @State private var previews:[SportsLeague:SportsListing] = [:]
    @State private var loading = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:layout.sectionSpacing(24)) {
                    PageHeading(title:"Live").pageInset(layout,-1)
                    Text("Your leagues").font(.title2.bold())
                    LazyVGrid(columns:layout.regular ? [GridItem(.adaptive(minimum:220),spacing:16)] : [GridItem(.flexible(),spacing:14),GridItem(.flexible(),spacing:14)],spacing:layout.regular ? 16 : 14) {
                        ForEach(SportsLeague.allCases) { league in
                            VStack(alignment:.leading,spacing:0) {
                                NavigationLink { LeagueChannelsView(league:league) } label: {
                                    VStack(alignment:.leading,spacing:16) {
                                        Image(league.asset).resizable().scaledToFit().frame(maxWidth:.infinity).frame(height:78).padding(18).background(Color(white:0.96),in:RoundedRectangle(cornerRadius:14))
                                        Text(league.rawValue).font(.system(size:17,weight:.bold)).foregroundStyle(.white).frame(height:42,alignment:.topLeading)
                                    }.padding(14).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Divider().overlay(.white.opacity(0.08)).padding(.horizontal,14)
                                if let preview = previews[league] {
                                    NavigationLink { DetailView(item:preview.item) } label: {
                                        HStack(spacing:8) {
                                            Image(systemName:"play.circle.fill").foregroundStyle(Theme.accent)
                                            VStack(alignment:.leading,spacing:4) { Text("CHANNEL").font(.system(size:9,weight:.semibold)).foregroundStyle(.secondary); Text(preview.item.name).font(.caption.weight(.medium)).foregroundStyle(.white).lineLimit(2) }
                                            Spacer(minLength:0)
                                        }.frame(height:50,alignment:.leading).padding(14).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                } else {
                                    NavigationLink { LeagueChannelsView(league:league) } label: {
                                        HStack(spacing:8) { Image(systemName:"tv"); Text(loading ? "Finding channels…" : "Browse coverage").font(.caption); Spacer(minLength:0) }.foregroundStyle(.secondary).frame(height:50).padding(14)
                                    }.buttonStyle(.plain)
                                }
                            }.background(Theme.surface,in:RoundedRectangle(cornerRadius:22)).clipShape(RoundedRectangle(cornerRadius:22))
                        }
                    }
                    NavigationLink { AllChannelsView() } label: {
                        HStack(spacing:12) { Image(systemName:"tv"); Text("All channels"); Spacer(); Image(systemName:"chevron.right").font(.caption.bold()) }.font(.subheadline).foregroundStyle(.secondary).padding(.vertical,14)
                    }.buttonStyle(.plain)
                }.pageInset(layout).padding(.bottom,24)
            }.fullBleed().background(Theme.background).toolbar(.hidden,for:.navigationBar)
                .task(id:library.catalogs.map(\.id).joined(separator:"|")) { await loadPreviews() }
                .refreshable { await loadPreviews() }
        }
    }
    private func loadPreviews() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--sports-layout-demo") {
            for league in SportsLeague.allCases { previews[league] = SportsListing(item:MediaItem(id:"preview-"+league.id,type:"tv",name:league.rawValue+" TV"),sourceName:"Layout preview",league:league) }; return
        }
        #endif
        loading = true; defer { loading = false }
        var requests:[SportsCatalogRequest] = []; var seen = Set<String>()
        for league in SportsLeague.allCases {
            for request in SportsPolicy.requests(library.catalogs,league:league).prefix(3) where seen.insert(request.id).inserted { requests.append(request) }
        }
        var found:[SportsLeague:[SportsListing]] = [:]
        await withTaskGroup(of:(SportsCatalogRequest,[MediaItem]).self) { group in
            for request in requests { group.addTask { (request,(try? await library.api.catalog(request.choice,genre:request.genre)) ?? []) } }
            for await (request,items) in group {
                guard !Task.isCancelled else { group.cancelAll(); return }
                for league in SportsLeague.allCases { found[league,default:[]] += SportsPolicy.listings(items,request:request,league:league) }
            }
        }
        guard !Task.isCancelled else { return }
        previews = found.compactMapValues { rows in rows.first(where:{$0.league != nil}) ?? rows.first }
    }
}
private extension SportsLeague {
    var asset:String { switch self { case .premier: return "PremierLeague"; case .laLiga: return "LaLiga"; case .champions: return "ChampionsLeague"; case .nba: return "NBA" } }
    var tint: Color {
        switch self { case .premier: return Color(red:0.75,green:0.57,blue:1); case .laLiga: return Color(red:1,green:0.48,blue:0.38); case .champions: return Color(red:0.35,green:0.65,blue:1); case .nba: return Color(red:1,green:0.68,blue:0.28) }
    }
}
struct LeagueChannelsView: View {
    @Environment(\.sideInsets) private var side
    @EnvironmentObject var library: MediaLibrary
    let league: SportsLeague
    @State private var listings: [SportsListing] = []
    @State private var loading = false
    @State private var failures = 0
    @State private var requestCount = 0
    @State private var nextPages: [(SportsCatalogRequest,Int)] = []
    @State private var query = ""
    @State private var playback: PlaybackRequest?
    @State private var playbackTask: Task<Void,Never>?
    @State private var starting: String?
    @State private var playError: String?
    @State private var showGeneral = false
    private var visible: [SportsChannelGroup] { SportsPolicy.groups(listings,league:league).filter {group in query.isEmpty || group.listings.contains {$0.item.name.localizedCaseInsensitiveContains(query)} } }
    private var general: [SportsChannelGroup] { visible.filter {$0.league == nil} }
    private var suggested: [SportsChannelGroup] { Array(general.filter {SportsPolicy.broadcasterPriority($0.item,league:league)<100}.prefix(6)) }
    private var other: [SportsChannelGroup] {let ids=Set(suggested.map(\.id));return general.filter {!ids.contains($0.id)}}
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:24) {
                if loading { ProgressView("Finding channels…").frame(maxWidth:.infinity).padding(.vertical,24) }
                if failures > 0 {
                    StatusCard(title:listings.isEmpty ? "Sources didn’t respond" : "Some sources are unavailable",detail:"You can retry or browse All channels.",symbol:"wifi.exclamationmark") { Task { await load() } }
                }
                if !loading && failures == 0 && listings.isEmpty {
                    ContentUnavailableView(requestCount == 0 ? "No matching source connected" : "No league listings right now",systemImage:league.symbol,description:Text("Check All channels for other coverage. Listings depend on your connected sources."))
                } else if !loading && visible.isEmpty && !query.isEmpty { ContentUnavailableView.search(text:query) }
                if let playError { Text(playError).font(.subheadline).foregroundStyle(.secondary) }
                section(league.rawValue,rows:visible.filter { $0.league != nil })
                if !suggested.isEmpty {
                    VStack(alignment:.leading,spacing:8) {
                        Text("Sports broadcasters").font(.title2.bold())
                        Text("Coverage varies by region and schedule.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    rows(suggested)
                }
                if !other.isEmpty {
                    DisclosureGroup(isExpanded:$showGeneral) { rows(other).padding(.top,8) } label: { Text("Other sports channels (\(other.count))").foregroundStyle(.secondary) }
                }
                if !nextPages.isEmpty { Button("Find more channels") { Task { await load(more:true) } }.disabled(loading).frame(maxWidth:.infinity) }
                NavigationLink { AllChannelsView() } label: { Label("All channels",systemImage:"tv").frame(maxWidth:.infinity).padding(.vertical,10) }.buttonStyle(.bordered)
            }.padding(.vertical,20).padding(.leading,20+side.leading).padding(.trailing,20+side.trailing)
        }.fullBleed().background(Theme.background).navigationTitle(league.rawValue).navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible,for:.navigationBar).searchable(text:$query,prompt:"Find a channel")
            .task(id:library.catalogs.map(\.id).joined(separator:"|")) { await load() }.refreshable { await load() }
            .fullScreenCover(item:$playback) { PlayerScreen(request:$0) }
            .onDisappear {playbackTask?.cancel()}
    }
    @ViewBuilder private func section(_ title: String, rows values: [SportsChannelGroup]) -> some View {
        if !values.isEmpty { Text(title).font(.title2.bold()); rows(values) }
    }
    private func rows(_ values: [SportsChannelGroup]) -> some View {
        LazyVStack(spacing:0) {
            ForEach(values) { row in
                Button { start(row) } label: {
                    HStack(spacing:14) {
                        ZStack {
                            RoundedRectangle(cornerRadius:12).fill(Theme.surface)
                            if let poster = row.item.poster, let url = URL(string:poster) {
                                AsyncImage(url:url) { image in image.resizable().scaledToFit() } placeholder: { Image(systemName:league.symbol).foregroundStyle(league.tint) }.padding(8)
                            } else { Image(systemName:league.symbol).font(.title2).foregroundStyle(league.tint) }
                        }.frame(width:80,height:58)
                        VStack(alignment:.leading,spacing:5) { Text(row.name).font(.body.weight(.semibold)).foregroundStyle(.white).lineLimit(2); Text(row.sourceName).font(.caption).foregroundStyle(.secondary) }
                        Spacer(minLength:4)
                        if starting==row.id {ProgressView().tint(.white)} else {Image(systemName:"play.fill").font(.body).foregroundStyle(Theme.accent)}
                    }.padding(.vertical,12).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(starting != nil).accessibilityLabel("Play "+row.name)
                if row.id != values.last?.id { Divider().overlay(.white.opacity(0.08)) }
            }
        }
    }
    private func start(_ channel: SportsChannelGroup) {
        playError=nil;starting=channel.id
        playbackTask=Task {@MainActor in
            defer {starting=nil}
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--sports-layout-demo") {playError="Layout preview only; no provider was contacted.";return}
            #endif
            let streams=await library.sportsStreams(channel.items)
            guard !Task.isCancelled else {return}
            guard !streams.isEmpty else {playError="This channel has no playable stream right now. Try another channel.";return}
            let item=channel.item
            playback=PlaybackRequest(title:channel.name,videoID:item.behaviorHints?.defaultVideoId ?? item.id,streams:streams,item:item,liveItems:channel.items)
        }
    }
    private func load(more: Bool = false) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--sports-layout-demo") {
            listings = [SportsListing(item:MediaItem(id:"demo-league",type:"tv",name:league.rawValue + " TV"),sourceName:"Preview source",league:league),SportsListing(item:MediaItem(id:"demo-channel",type:"tv",name:"Sports Main Event"),sourceName:"Preview source",league:nil)]
            requestCount = 1; return
        }
        #endif
        let pages: [(SportsCatalogRequest,Int)] = more ? nextPages : SportsPolicy.requests(library.catalogs,league:league).map { ($0,0) }
        if !more { requestCount = pages.count; listings = [];playError=nil;showGeneral=false }
        failures = 0; nextPages = []; loading = !pages.isEmpty
        guard !pages.isEmpty else { return }
        await withTaskGroup(of:([SportsListing],Bool,SportsCatalogRequest,Int?).self) { group in
            for (request,skip) in pages {
                group.addTask {
                    do {
                        let items = try await library.api.catalog(request.choice,skip:skip,genre:request.genre)
                        let next = request.choice.catalog.supports("skip") && !items.isEmpty ? skip + items.count : nil
                        return (SportsPolicy.listings(items,request:request,league:league),false,request,next)
                    } catch { return ([],true,request,nil) }
                }
            }
            for await (result,failed,request,next) in group {
                guard !Task.isCancelled else { group.cancelAll(); return }
                listings = SportsPolicy.unique(listings + result)
                if failed { failures += 1 }
                if let next { nextPages.append((request,next)) }
            }
        }
        if !Task.isCancelled { loading = false }
    }
}
