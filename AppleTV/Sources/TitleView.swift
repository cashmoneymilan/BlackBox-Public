import SwiftUI

struct TitleView: View {
    @Environment(\.dismiss) private var close
    @ObservedObject var library:TVLibrary
    @State var item:MediaItem
    @State private var screening:Screening?
    @State private var busy = true
    @State private var notice = ""
    @State private var season = 1
    var history:WatchEntry? { library.viewer.history.first { $0.item.id == item.id } }
    var saved:Bool { library.viewer.saved.contains { $0.id == item.id } }
    var episodes:[Episode] { (item.videos ?? []).filter { ($0.season ?? 1) > 0 } }
    @State private var highlighted:String?
    var firstID:String {
        if let highlighted, episodes.contains(where:{ $0.id == highlighted && ($0.season ?? 1) == season }) { return highlighted }
        if let selected = episodes.first(where: { $0.season == season }),
           !episodes.contains(where:{ $0.season == season && $0.id == history?.videoID }) {
            return selected.id
        }
        if let last = history {
            if ContinueWatchingPolicy.finished(last), let next = EpisodePolicy.next(in:item,after:last.videoID) { return next.id }
            return last.videoID
        }
        return item.behaviorHints?.defaultVideoId ?? episodes.first?.id ?? item.id
    }
    var action:String {
        if item.live { return "Watch live" }
        let name = episodes.first { $0.id == firstID }.map { "   S\($0.season ?? 1) E\($0.episode ?? 1)" } ?? ""
        if let last = history, last.videoID == firstID, !ContinueWatchingPolicy.finished(last) { return "Resume" + name }
        return "Play" + name
    }
    var automatic = false
    @FocusState private var selected:String?
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Feature(item:item,detail:true) {
                Button { play(firstID) } label: { Label(action,systemImage:"play.fill") }
                    .disabled(busy).focused($selected,equals:"play")
                Button { library.toggle(item) } label: {
                    Label(item.live ? (saved ? "Unpin" : "Pin channel") : (saved ? "Saved" : "Watchlist"),systemImage:saved ? "checkmark" : "plus")
                }
                if !item.live {
                    Button(library.viewer.hidden.contains(item.id) ? "Show in For You" : "Hide in For You") {
                        if !library.viewer.hidden.insert(item.id).inserted { library.viewer.hidden.remove(item.id) }
                        library.persist()
                    }
                }
                if busy { ProgressView() }
            }
            if !episodes.isEmpty {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        HStack(spacing:16) {
                            ForEach(Set(episodes.map { $0.season ?? 1 }).sorted(),id:\.self) { i in
                                Button("Season \(i)") { season = i }.buttonStyle(CapsuleStyle(active:i==season,height:54)).id(i)
                            }
                        }.padding(.horizontal,96).padding(.vertical,18)
                    }.scrollClipDisabled().focusSection()
                    .onAppear { reader.scrollTo(season,anchor:.center) }
                    .onChange(of:season) { _, number in reader.scrollTo(number,anchor:.center) }
                }
                ScrollView(.horizontal) {
                    LazyHStack(spacing:32) {
                        ForEach(episodes.filter { ($0.season ?? 1) == season }) { ep in
                            Button { play(ep.id) } label: {
                                VStack(alignment:.leading,spacing:10) {
                                    Cover {
                                        Still(url:ep.thumbnail.flatMap(TVFeed.source),fallback:item.backdrop,label:ep.label)
                                            .frame(width:404,height:227)
                                    }.padding(.bottom,6)
                                    Text("\(ep.episode ?? 1). \(ep.title ?? ep.label)").font(TV.strong(22)).lineLimit(1)
                                    Text(ep.description ?? "").font(TV.text(19)).foregroundStyle(TV.secondary).lineLimit(1)
                                }.frame(width:404,alignment:.leading)
                            }.buttonStyle(ShelfStyle()).disabled(busy).focused($selected,equals:ep.id)
                        }
                    }.padding(.horizontal,96).padding(.vertical,20)
                }.scrollClipDisabled().frame(height:360).focusSection().id(season)
            }
            Spacer(minLength:0)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(TV.background)
        .overlay(alignment:.bottom) {
            if !notice.isEmpty {
                Text(notice).font(TV.strong(24)).padding(20).background(TV.background.opacity(0.95),in:Capsule()).padding(.bottom,54)
            }
        }.ignoresSafeArea()
        .task {
            item = await library.enriched(item)
            season = episodes.first { $0.id == history?.videoID }?.season ?? episodes.first?.season ?? 1
            busy = false
            selected = "play"
            if automatic { play(firstID) }
            #if DEBUG
            let page = ProcessInfo.processInfo.environment["BB_PAGE"]
            if (page == "Archer" || page == "ArcherDetail"),
               let ep = episodes.first(where:{ $0.season == 10 && $0.episode == 4 }) {
                season = 10
                print("QA requested",ep.label)
                if page == "Archer" { play(ep.id) }
                else {
                    try? await Task.sleep(for:.milliseconds(300))
                    selected = ep.id
                }
            }
            if page == "play" { play(firstID) }
            #endif
        }
        .onChange(of:selected) { _,id in
            if let id, episodes.contains(where: { $0.id == id }) { highlighted = id }
        }
        .fullScreenCover(item:$screening) { run in
            ScreeningView(library:library,screening:run,next:{ ep in play(ep.id) }).id(run.id)
        }
    }
    func play(_ id:String) {
        busy = true; notice = ""
        Task {
            defer { busy = false }
            let urls = await library.streams(item,id)
            guard !urls.isEmpty else {
                screening = nil
                notice = "No direct stream. Connect a compatible source in Settings."
                return
            }
            let offset = history.flatMap { $0.videoID == id && !ContinueWatchingPolicy.finished($0) ? $0.seconds : nil } ?? 0
            screening = Screening(item:item,video:id,sources:urls,offset:offset)
        }
    }
}
