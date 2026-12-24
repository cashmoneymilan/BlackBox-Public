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
    var firstID:String {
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
    var body:some View {
        ZStack(alignment:.topLeading) {
            TV.background
            Artwork(item:item).frame(height:850)
            LinearGradient(colors:[TV.background,TV.background.opacity(0.85),.clear],startPoint:.leading,endPoint:.trailing)
            LinearGradient(colors:[.clear,TV.background],startPoint:.top,endPoint:.center)
            ScrollView {
                VStack(alignment:.leading,spacing:32) {
                    Text(item.type.uppercased()).font(.system(size:21,weight:.semibold)).foregroundStyle(TV.soft)
                    Text(item.name).font(.system(size:52,weight:.bold))
                    Text(item.description ?? "").font(.system(size:26)).lineLimit(3).frame(maxWidth:960,alignment:.leading)
                    HStack(spacing:32) {
                        Button(action) { play(firstID) }.disabled(busy)
                        Button(item.live ? (saved ? "Unpin" : "Pin channel") : (saved ? "Remove from Watchlist" : "Add to Watchlist")) { library.toggle(item) }
                        if !item.live {
                            Button(library.viewer.hidden.contains(item.id) ? "Show in For You" : "Hide in For You") {
                                if !library.viewer.hidden.insert(item.id).inserted { library.viewer.hidden.remove(item.id) }
                                library.persist()
                            }
                        }
                        Button("Back") { close() }
                    }
                    if busy { ProgressView() }
                    if !notice.isEmpty { Text(notice).foregroundStyle(TV.soft) }
                    if !episodes.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing:32) {
                                ForEach(Set(episodes.map { $0.season ?? 1 }).sorted(),id:\.self) { i in
                                    Button("Season \(i)") { season = i }.tint(i == season ? TV.accent : TV.surface)
                                }
                            }.padding(.vertical,16)
                        }.scrollClipDisabled()
                        LazyVStack(alignment:.leading,spacing:16) {
                            ForEach(episodes.filter { ($0.season ?? 1) == season }) { ep in
                                Button(ep.label) { play(ep.id) }.disabled(busy)
                            }
                        }
                    }
                }.padding(.horizontal,96).padding(.vertical,96).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.ignoresSafeArea().buttonStyle(.borderedProminent).tint(TV.accent)
        .task {
            item = await library.enriched(item)
            season = episodes.first { $0.id == history?.videoID }?.season ?? episodes.first?.season ?? 1
            busy = false
            #if DEBUG
            if ProcessInfo.processInfo.environment["BB_PAGE"] == "Archer",
               let ep = episodes.first(where:{ $0.season == 10 && $0.episode == 4 }) {
                season = 10
                print("QA requested",ep.label)
                play(ep.id)
            }
            if ProcessInfo.processInfo.environment["BB_PAGE"] == "play" { play(firstID) }
            #endif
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
