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
    var requestedVideo:String?
    var restart = false
    var manage: () -> Void
    @FocusState private var selected:String?
    var body:some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Feature(item: item, detail: true) {
                    Button { play(firstID) } label: { Label(action, systemImage: "play.fill") }
                        .disabled(busy).focused($selected, equals: "play")
                    Button { library.toggle(item) } label: {
                        Label(item.live ? (saved ? "Unpin" : "Pin Channel") : (saved ? "Saved" : "Watchlist"),
                              systemImage: saved ? "checkmark" : (item.live ? "pin" : "plus"))
                    }
                    if !item.live {
                        Menu {
                            ForEach(["liked","loved","disliked","cleared"],id:\.self) { value in
                                let label=["liked":"Like","loved":"Love","disliked":"Not for Me","cleared":"Clear Rating"][value] ?? value
                                Button((library.viewer.ratings?[item.id]?.value==value && value != "cleared" ? "✓ " : "")+label) {library.rate(item,value)}
                            }
                            Button(library.viewer.hidden.contains(item.id) ? "Show on Home" : "Hide on Home") {
                                if !library.viewer.hidden.insert(item.id).inserted { library.viewer.hidden.remove(item.id) }
                                library.persist()
                            }
                        } label: { Image(systemName: "ellipsis") }.accessibilityLabel("More Options")
                    }
                    if busy { ProgressView() }
                }
                if !episodes.isEmpty {
                    HStack(spacing: 24) {
                        Picker("Season", selection: $season) {
                            ForEach(Set(episodes.map { $0.season ?? 1 }).sorted(), id: \.self) { i in
                                Text("Season \(i)").tag(i)
                            }
                        }.pickerStyle(.menu).tvActions()
                        Text("\(episodes.filter { ($0.season ?? 1) == season }.count) episodes")
                            .font(.callout).foregroundStyle(.secondary)
                    }.padding(.horizontal, 96).focusSection()
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 32) {
                            ForEach(episodes.filter { ($0.season ?? 1) == season }) { ep in
                                VStack(alignment: .leading, spacing: 10) {
                                    Button { play(ep.id) } label: {
                                        Still(request:ArtworkRequest(item:item,wide:true,first:ep.thumbnail),
                                              label: ep.label, fill: true).frame(width: 404, height: 227)
                                    }.buttonStyle(.card).disabled(busy).focused($selected, equals: ep.id)
                                        .accessibilityLabel(ep.label).padding(.bottom, 6)
                                    Text("\(ep.episode ?? 1). \(ep.title ?? ep.label)").font(.caption.bold()).lineLimit(1)
                                    Text(ep.description ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                }.frame(width: 404, alignment: .leading)
                            }
                        }.padding(.horizontal, 96).padding(.vertical, 32)
                    }.scrollClipDisabled().focusSection().id(season)
                }
                if let cast = item.cast, !cast.isEmpty {
                    Text("Starring").font(.title3.bold()).padding(.horizontal, 96)
                    Text(cast.prefix(6).joined(separator: ", ")).font(.callout).foregroundStyle(.secondary)
                        .padding(.horizontal, 96).padding(.top, 10)
                }
            }.padding(.bottom, 54)
        }.ignoresSafeArea().background(TV.background.ignoresSafeArea())
        .alert("Playback Unavailable", isPresented: Binding(get: { !notice.isEmpty }, set: { if !$0 { notice = "" } })) {
            Button("Manage Sources", action: manage)
            Button("Back", role: .cancel) {}
        } message: { Text(notice) }
        .task {
            item = await library.enriched(item)
            season = episodes.first { $0.id == history?.videoID }?.season ?? episodes.first?.season ?? 1
            busy = false
            selected = "play"
            if automatic {
                if let requestedVideo { play(requestedVideo,fromStart:restart) }
                else if let history, ContinueWatchingPolicy.finished(history), !item.live,
                        !episodes.isEmpty, EpisodePolicy.next(in:item,after:history.videoID) == nil {
                    notice = "You’ve finished the available episodes. Choose an episode to watch again."
                } else { play(firstID) }
            }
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
    func play(_ id:String,fromStart:Bool = false) {
        busy = true; notice = ""
        Task {
            defer { busy = false }
            let offers = await library.streamOptions(item,id)
            let urls = offers.compactMap { $0.url.flatMap(TVFeed.source) }
            guard !urls.isEmpty else {
                screening = nil
                notice = library.hasSource(for: item, video: id)
                    ? "Your sources didn’t return a compatible stream for this title."
                    : "Link Stremio or add a source that supports this title."
                return
            }
            let offset = history.flatMap { $0.videoID == id && !ContinueWatchingPolicy.finished($0) ? $0.seconds : nil } ?? 0
            screening = Screening(item:item,video:id,sources:urls,offset:fromStart ? 0 : offset,offers:offers)
        }
    }
}
