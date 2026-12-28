import SwiftUI
import ImageIO
#if os(iOS)
import UIKit
#else
import AppKit
#endif

@MainActor final class HomeFeedStore:ObservableObject {
    static let shared=HomeFeedStore()
    @Published private(set) var feed=HomeFeed()
    private var discovery = HomeDiscovery.shared
    private(set) var scope = ""
    static func activate(_ scope:String) {
        DownloadStore.shared.activate(scope)
        let store = shared
        guard store.scope != scope else { return }
        store.scope = scope
        store.generation = UUID()
        store.artworkTask?.cancel()
        store.loading = false
        store.activeKey = nil
        store.error = nil
        let file = HomeFeedSnapshot.url.deletingLastPathComponent().appendingPathComponent("home-feed-v2-" + scope + ".json")
        store.discovery = HomeDiscovery(url:file)
        store.feed = HomeFeedSnapshot.read(from:file)?.feed ?? HomeFeed()
        LiveEmbed.shared.close()
        Matchday.shared.activate(scope)
        TasteStore.shared.activate(scope)
    }
    @Published private(set) var loading=false
    @Published private(set) var error:String?
    private var activeKey:String?
    private var generation=UUID()
    private var artworkTask:Task<Void,Never>?
    func load(_ library:MediaLibrary,refresh:Bool=false) async {
        let taste=TasteStore.shared
        let key=HomeFeedPolicy.key(history:library.history,bookmarks:library.bookmarks,revision:taste.revision)
        if loading && activeKey==key && !refresh {return}
        let id=UUID();generation=id;activeKey=key;loading=true;error=nil
        warm(feed)
        defer {if generation==id {loading=false;activeKey=nil}}
        do {
            let next=try await discovery.load(api:library.api,history:library.history,bookmarks:library.bookmarks,taste:taste.snapshot,revision:taste.revision,refresh:refresh,preview:{[weak self] early in
                await self?.preview(early,generation:id)
            })
            guard generation==id else {return}
            feed=next.retainingHero(from:feed,refresh:refresh);warm(feed)
        } catch {if generation==id {self.error=error.localizedDescription}}
    }
    private func preview(_ value:HomeFeed,generation id:UUID) {
        guard generation==id,feed.hero==nil else {return}
        feed=value;warm(value)
    }
    private func warm(_ value:HomeFeed) {
        let images=([value.hero?.poster,value.hero?.background]+value.shelves.prefix(3).flatMap {$0.items.prefix(6).map(\.poster)}).compactMap {$0}.compactMap {URL(string:$0)}
        artworkTask?.cancel();artworkTask=Task {await MediaArtworkCache.shared.prefetch(images)}
    }
}
struct CachedArtworkImage:View {
    let request: ArtworkRequest
    let title: String
    @State private var image: Image?
    @State private var displayed: ArtworkRequest?
    private static let decoded:NSCache<NSURL,CGImage> = {let cache=NSCache<NSURL,CGImage>();cache.totalCostLimit=48*1024*1024;return cache}()
    init(request: ArtworkRequest, title: String) {
        self.request = request
        self.title = title
        if let url = request.urls.first, let data = ArtworkMemory.shared.data(url) {
            _image = State(initialValue: Self.decode(data,url:url))
            _displayed = State(initialValue:request)
        }
    }
    init(url:String?) { self.init(request:ArtworkRequest([url]),title:"") }
    private static func decode(_ data:Data,url:URL)->Image? {
        if let cg=decoded.object(forKey:url as NSURL) {return Image(decorative:cg,scale:1)}
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1400,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else {return nil}
        decoded.setObject(cg,forKey:url as NSURL,cost:cg.bytesPerRow*cg.height)
        return Image(decorative:cg,scale:1)
    }
    var body:some View {
        Group {
            if displayed == request, let image { image.resizable().scaledToFill() }
            else {
                Theme.surface.overlay {
                    if title.isEmpty { Image(systemName:"film").font(.title).foregroundStyle(.white.opacity(0.2)) }
                    else {
                        Text(title).font(.headline).foregroundStyle(.white).lineLimit(2)
                            .multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(12)
                    }
                }
            }
        }.task(id:request) {
            guard displayed != request || image == nil else { return }
            guard let url = await MediaArtworkCache.shared.resolve(request),
                  let data = await MediaArtworkCache.shared.data(for:url), !Task.isCancelled else { return }
            image = Self.decode(data,url:url)
            displayed = request
        }
    }
}

@MainActor final class TasteStore:ObservableObject {
    static let shared=TasteStore()
    @Published private(set) var snapshot:TasteSnapshot
    @Published private(set) var revision=0
    private let defaults:UserDefaults
    init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        snapshot=TasteSnapshot()
    }
    private var storageKey = "blackbox.taste.local"
    func activate(_ scope:String) {
        storageKey = "blackbox.taste.v2." + scope
        revision += 1
        snapshot=defaults.data(forKey:storageKey).flatMap {try? JSONDecoder().decode(TasteSnapshot.self,from:$0)} ?? TasteSnapshot()
    }
    private weak var library:MediaLibrary?
    func bind(_ library:MediaLibrary) {
        self.library=library
        library.receiveRatings={ [weak self] values in self?.mergeRatings(values) }
    }
    private func mergeRatings(_ values:[ViewerRating]) {
        var changed=false
        var times=defaults.dictionary(forKey:storageKey+".ratingTimes") as? [String:Double] ?? [:]
        for rating in values {
            let id=rating.item.id,existing=snapshot.entries.first {$0.id==id}
            guard rating.at.timeIntervalSince1970 > (times[id] ?? 0), rating.at > (existing?.updated ?? .distantPast) else {continue}
            times[id]=rating.at.timeIntervalSince1970
            snapshot.entries.removeAll {$0.id==id}
            if rating.value != "cleared" {
                let opinion:TasteOpinion=rating.value=="liked" ? .like : rating.value=="loved" ? .love : .dislike
                snapshot.entries.append(TasteEntry(item:existing?.item ?? rating.item,opinion:opinion,updated:rating.at))
            }
            changed=true
        }
        if changed {defaults.set(times,forKey:storageKey+".ratingTimes"); save();revision+=1}
    }
    private func publish(_ item:MediaItem,_ value:String) {
        let now=Date()
        var times=defaults.dictionary(forKey:storageKey+".ratingTimes") as? [String:Double] ?? [:]
        times[item.id]=now.timeIntervalSince1970
        defaults.set(times,forKey:storageKey+".ratingTimes")
        library?.rate(ViewerRating(item:item,value:value,at:now))
    }
    func set(_ opinion:TasteOpinion,for item:MediaItem) {
        let names:[TasteOpinion:String]=[.love:"loved",.like:"liked",.dislike:"disliked"]
        if let name=names[opinion] {publish(item,name)}
        if opinion == .tonight {snapshot.snoozed[item.id]=Date().addingTimeInterval(12*3600)}
        else {
            var entry=snapshot.entries.first(where:{$0.id==item.id}) ?? TasteEntry(item:item,opinion:opinion)
            entry.opinion=opinion;entry.rating=nil;entry.updated=Date()
            snapshot.entries.removeAll {$0.id==item.id};snapshot.entries.insert(entry,at:0)
        }
        save();revision += 1
    }
    func remove(_ id:String) {
        if let old=snapshot.entries.first(where:{$0.id==id}),[.like,.love,.dislike].contains(old.opinion) {publish(old.item,"cleared")}
        snapshot.entries.removeAll {$0.id==id};snapshot.snoozed.removeValue(forKey:id);save();revision += 1}
    func exposed(_ items:[MediaItem]) {
        let cutoff=Date().addingTimeInterval(-7*86400)
        snapshot.seen=snapshot.seen.filter {$0.value>cutoff}
        for item in items {snapshot.seen[item.id]=Date()};save()
    }
    func enrich(using api:MediaAPI) async {
        let owner = storageKey
        let pending=snapshot.entries.filter {$0.weight>0 && ($0.item.description == nil || $0.item.genres == nil)}.prefix(12)
        for entry in pending {
            guard !Task.isCancelled else {return}
            guard let metadata=try? await api.metadata(entry.item),owner == storageKey,let index=snapshot.entries.firstIndex(where:{$0.id==entry.id}) else {continue}
            snapshot.entries[index].item=metadata
        }
        save()
    }
    private func save() {
        if let data=try? JSONEncoder().encode(snapshot) {defaults.set(data,forKey:storageKey)}
    }
}

@MainActor final class ForYouStore:ObservableObject {
    private let owner:String
    private var storageKey:String { "blackbox.foryou.v3." + owner }
    @Published private(set) var session:RecommendationSession
    @Published private(set) var loading=false
    @Published private(set) var error:String?
    @Published private(set) var usedLanguageModel=false
    private var task:Task<Void,Never>?
    private var generation=UUID()
    private var pendingPrompt:String?
    private let defaults:UserDefaults
    init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        owner=HomeFeedStore.shared.scope
        session=defaults.data(forKey:"blackbox.foryou.v3." + owner).flatMap {try? JSONDecoder().decode(RecommendationSession.self,from:$0)} ?? RecommendationSession()
        session.repairLegacyIntent()
        if session.conversationID==nil {session.conversationID=UUID().uuidString}
    }
    func startIfNeeded(_ library:MediaLibrary) {
        session.picks.removeAll {TasteStore.shared.snapshot.excludes($0.id)}
        if (session.picks.isEmpty || Date().timeIntervalSince(session.updated)>86400) && !loading {refresh(library)}
    }
    func refresh(_ library:MediaLibrary,prompt:String?=nil,newConversation:Bool=false,fresh:Bool=false,useLocal:Bool=false) {
        task?.cancel();let id=UUID();generation=id;error=nil;loading=true
        if newConversation {pendingPrompt=nil;session.intent=WatchIntent();session.turns=[];session.assistantReply=nil;session.notice=nil;session.conversationID=UUID().uuidString}
        if fresh {TasteStore.shared.exposed(session.picks)}
        if let prompt {pendingPrompt=prompt;session.turns.append(RecommendationTurn(text:prompt));session.turns=Array(session.turns.suffix(12))}
        let requestPrompt=prompt ?? pendingPrompt
        persist()
        task=Task { @MainActor in
            guard library.scope == owner else {return}
            var intent=session.intent
            if fresh {intent.avoidIDs=Array(Set(intent.avoidIDs+session.picks.map(\.id))).sorted();session.intent=intent;persist()}
            do {
            if let prompt=requestPrompt,ChatGPTConnection.shared.usesPlan,!useLocal {
                let reply=try await ChatGPTConnection.shared.interpret(prompt,previous:intent,turns:session.turns,taste:TasteStore.shared.snapshot)
                guard !Task.isCancelled,library.scope==owner,generation==id else {return}
                intent=reply.intent;session.intent=intent;session.assistantReply=reply.message;usedLanguageModel=true;persist()
            } else if let prompt=requestPrompt {
                session.assistantReply=nil
                let interpretation=await IntentInterpreter.refine(prompt,previous:intent)
                guard !Task.isCancelled,library.scope==owner,generation==id else {return}
                intent=interpretation.0;usedLanguageModel=interpretation.1
                session.intent=intent;persist()
            }
            guard library.scope == owner else {return}
            await TasteStore.shared.enrich(using:library.api)
            guard library.scope == owner else {return}
                let taste=TasteStore.shared.snapshot
                let result=try await RecommendationEngine.shared.recommendations(api:library.api,history:library.history,bookmarks:library.bookmarks,taste:taste,intent:intent)
                try Task.checkCancellation();guard generation==id else {return}
                let picks=Array(result.prefix(8))
                let reasons=await RecommendationEngine.shared.reasons(for:picks,history:library.history,bookmarks:library.bookmarks,taste:taste,intent:intent)
                guard !Task.isCancelled,library.scope==owner,generation==id else {return}
                session.applyPicks(picks,reasons:reasons);pendingPrompt=nil;persist()
                if picks.isEmpty && session.picks.isEmpty {
                    // Keep requested constraints intact; label broader personal picks explicitly.
                    let broader=try await RecommendationEngine.shared.recommendations(api:library.api,history:library.history,bookmarks:library.bookmarks,taste:taste,intent:WatchIntent())
                    guard !Task.isCancelled,library.scope==owner,generation==id else {return}
                    let fallback=Array(broader.prefix(8))
                    if !fallback.isEmpty {
                        let fallbackReasons=await RecommendationEngine.shared.reasons(for:fallback,history:library.history,bookmarks:library.bookmarks,taste:taste,intent:WatchIntent())
                        guard !Task.isCancelled,library.scope==owner,generation==id else {return}
                        session.picks=fallback;session.reasons=fallbackReasons
                        session.notice="No matches for that request. These are broader picks from your taste, not matches to the current filters."
                        persist()
                    }
                }
            } catch {if !Task.isCancelled,generation==id {self.error=error.localizedDescription;PlaybackLog.record("FOR YOU failed: \((error as? BBPlanFailure)?.diagnostic ?? String(describing:type(of:error)))")}}
            if generation==id {loading=false}
        }
    }
    func feedback(_ opinion:TasteOpinion,item:MediaItem,library:MediaLibrary) {
        TasteStore.shared.set(opinion,for:item)
        session.picks.removeAll {$0.id==item.id};persist()
        if session.picks.count<4 {refresh(library)}
    }
    private func persist() {
        session.updated=Date()
        if let data=try? JSONEncoder().encode(session) {defaults.set(data,forKey:storageKey)}
    }
}

struct TasteMenu:View {
    let item:MediaItem
    var onSelect:((TasteOpinion)->Void)?
    @ObservedObject private var taste=TasteStore.shared
    var body:some View {
        Menu {
            ForEach(TasteOpinion.allCases.filter {$0 != .unrated},id:\.rawValue) {opinion in
                Button {if let onSelect {onSelect(opinion)} else {taste.set(opinion,for:item)}} label: {Label(opinion.label,systemImage:opinion.icon)}
            }
            if taste.snapshot.entries.contains(where:{$0.id==item.id}) || taste.snapshot.snoozed[item.id] != nil {Button("Clear feedback") {taste.remove(item.id)}}
        } label: {Image(systemName:"ellipsis").font(.body.weight(.semibold)).frame(width:44,height:44).background(.ultraThinMaterial,in:Circle())}
            .accessibilityLabel("Feedback for \(item.name)")
    }
}
