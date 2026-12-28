import Foundation
import NaturalLanguage

struct NeighbourLink: Codable { let id:String; let score:Double }
struct NeighbourIndex: Codable {
    let version:Int
    let dataset:String
    let neighbours:[String:[NeighbourLink]]
    let catalog:[String:MediaItem]
    static func load(_ url:URL? = Bundle.main.url(forResource:"MovieNeighbours",withExtension:"json")) -> NeighbourIndex? {
        guard let url,let data=try? Data(contentsOf:url),let index=try? JSONDecoder().decode(Self.self,from:data),index.version == 1 else {return nil}
        return index
    }
}
actor RecommendationEngine {
    static let shared=RecommendationEngine()
    private let embedding=NLEmbedding.sentenceEmbedding(for:.english)
    private let neighbours:NeighbourIndex?
    private var vectors:[String:[Double]]=[:]
    private var animeReferences:[String:MediaItem]=[:]
    private var resolvedSeeds:[String:MediaItem]=[:]
    init(index:NeighbourIndex? = NeighbourIndex.load()) { neighbours=index }
    var usesMachineLearning:Bool { embedding != nil }
    var collaborativeTitleCount:Int { neighbours?.neighbours.count ?? 0 }
    nonisolated static func sameTitle(_ lhs:String,_ rhs:String)->Bool {
        func key(_ value:String)->String {value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX")).filter { $0.isLetter || $0.isNumber }}
        return !key(lhs).isEmpty && key(lhs)==key(rhs)
    }
    nonisolated static func requestedGenre(_ prompt:String) -> String { WatchIntent.refining(prompt,previous:WatchIntent()).genre ?? "" }
    nonisolated static func requestedType(_ prompt:String) -> String? { WatchIntent.refining(prompt,previous:WatchIntent()).type }
    nonisolated static func preferredGenres(history:[WatchEntry],bookmarks:[MediaItem]) -> [String] {
        var weights:[String:Double]=[:]; var seen=Set<String>()
        for (i,item) in (history.filter(ViewingSignal.meaningful).prefix(20).map(\.item)+bookmarks).enumerated() where seen.insert(item.id).inserted {
            for genre in item.genres ?? [] {weights[genre,default:0] += 1/(1+Double(i)*0.15)}
        }
        return weights.keys.sorted { weights[$0] == weights[$1] ? $0 < $1 : weights[$0]! > weights[$1]! }
    }
    private func vector(_ item:MediaItem) -> [Double]? {
        let text="\(item.name). \((item.genres ?? []).joined(separator:", ")). \(item.description ?? "")"
        if let cached=vectors[text] {return cached}
        guard let value=embedding?.vector(for:text) else {return nil}
        if vectors.count>2000 {vectors.removeAll(keepingCapacity:true)}
        vectors[text]=value; return value
    }
    private func similarity(_ a:MediaItem,_ b:MediaItem) -> Double {
        let ag=Set(a.genres ?? []),bg=Set(b.genres ?? [])
        let weight:(String)->Double = { $0 == "Animation" ? 0.15 : $0 == "Drama" ? 0.5 : 1 }
        let genres=ag.intersection(bg).reduce(0){$0+weight($1)}/max(1,ag.union(bg).reduce(0){$0+weight($1)})
        let semantics=vector(a).flatMap {av in vector(b).map {cosine(av,$0)}} ?? 0
        let cast=Double(Set(a.cast ?? []).intersection(b.cast ?? []).count)
        let anime=ag.contains("Animation") && bg.contains("Animation") && (a.country ?? "").contains("Japan") && (b.country ?? "").contains("Japan") ? 0.12 : 0
        let at=Set(a.anime?.tags ?? []),bt=Set(b.anime?.tags ?? [])
        let themes=Double(at.intersection(bt).count)/Double(max(1,at.union(bt).count))
        return genres*0.4+semantics*0.85+min(0.1,cast*0.03)+anime+themes*0.65
    }
    private func references(_ history:[WatchEntry],_ bookmarks:[MediaItem],_ taste:TasteSnapshot,seed:MediaItem?) -> [(MediaItem,Double)] {
        if let seed {return [(seed,1)]}
        var result:[(MediaItem,Double)]=[]; var seen=Set<String>()
        for entry in taste.entries.sorted(by:{$0.weight == $1.weight ? $0.updated > $1.updated : $0.weight > $1.weight}) where entry.weight>0 && seen.insert(entry.id).inserted {result.append((entry.item,entry.weight))}
        for entry in history.filter(ViewingSignal.meaningful).prefix(30) where !taste.negatives.contains(where:{$0.id==entry.item.id}) && seen.insert(entry.item.id).inserted {
            let episodes=history.filter {$0.item.id==entry.item.id && ViewingSignal.meaningful($0)}.count
            let days=max(0,Date().timeIntervalSince(entry.updated)/86400)
            result.append((entry.item,min(0.85,0.45+Double(episodes)*0.08)*pow(0.5,days/180)))
        }
        for item in bookmarks.prefix(20) where !taste.negatives.contains(where:{$0.id==item.id}) && seen.insert(item.id).inserted {result.append((item,0.35))}
        return Array(result.prefix(48)).map {(animeReferences[$0.0.id] ?? $0.0,$0.1)}
    }
    func rank(_ candidates:[MediaItem],history:[WatchEntry],bookmarks:[MediaItem],mood:String,seed:MediaItem?=nil,taste:TasteSnapshot=TasteSnapshot(),intent:WatchIntent?=nil) -> [MediaItem] {
        let request=intent ?? WatchIntent.refining(mood,previous:WatchIntent())
        let refs=references(history,bookmarks,taste,seed:seed)
        let watched=Set(history.filter(ViewingSignal.meaningful).map {$0.item.id})
        let moodVector=request.mood.isEmpty ? nil : embedding?.vector(for:request.mood)
        var seen=Set<String>(); var scored:[(MediaItem,Double)]=[]
        for (index,item) in candidates.enumerated() {
            guard Self.released(item),item.id != seed?.id,!watched.contains(item.id),!taste.excludes(item.id),seen.insert(item.type+":"+item.id).inserted else {continue}
            // Metadata enrichment follows retrieval. Missing runtime is rejected only in final filtering.
            var broad=request; broad.maxMinutes=nil;broad.animeOnly=nil;broad.theme=nil
            if !broad.accepts(item) {continue}
            var score=0.08/(1+Double(index)*0.02)
            if request.theme != nil && request.accepts(item) {score += 4}
            if request.catalogTitles?.contains(where:{$0.type==item.type && Self.sameTitle($0.name,item.name)}) == true {score += 2}
            let affinity=refs.map {similarity(item,$0.0)*$0.1}
            score += (affinity.max() ?? 0)*0.8 + affinity.reduce(0,+)/Double(max(1,affinity.count))*0.2
            var crowd=0.0,weight=0.0
            for (reference,w) in refs {
                if let links=neighbours?.neighbours[reference.id],let link=links.first(where:{$0.id==item.id}) {crowd += link.score*w;weight += w}
            }
            if weight>0 {score += min(0.4,crowd/weight)*0.8}
            if let v=vector(item),let moodVector {score += cosine(v,moodVector)*1.1}
            for disliked in taste.negatives { score -= max(0,similarity(item,disliked)-0.5)*0.6 }
            if let date=taste.seen[item.id],Date().timeIntervalSince(date)<86400 {score -= 0.18}
            if let seed,item.type==seed.type {score += 0.15}
            if seed==nil && refs.contains(where:{item.name.lowercased().hasPrefix($0.0.name.lowercased()+":") || item.name.lowercased().hasPrefix($0.0.name.lowercased()+" the movie")}) {score -= 0.25}
            scored.append((item,score))
        }
        var result:[MediaItem]=[]
        while !scored.isEmpty && result.count<160 {
            let best=scored.indices.max { adjusted(scored[$0],result)<adjusted(scored[$1],result) }!
            result.append(scored.remove(at:best).0)
        }
        return result
    }
    private func adjusted(_ candidate:(MediaItem,Double),_ selected:[MediaItem]) -> Double {
        let genres=Set(candidate.0.genres ?? [])
        let repeated=selected.suffix(4).filter {Set($0.genres ?? [])==genres}.count
        let prefix=candidate.0.name.lowercased().components(separatedBy:":").first ?? ""
        let franchise=selected.suffix(6).filter {$0.name.lowercased().components(separatedBy:":").first==prefix}.count
        return candidate.1-Double(repeated)*0.08-Double(franchise)*0.3
    }
    func recommendations(api:MediaAPI,history:[WatchEntry],bookmarks:[MediaItem],prompt:String="",seed:MediaItem?=nil,taste:TasteSnapshot=TasteSnapshot(),intent:WatchIntent?=nil) async throws -> [MediaItem] {
        let request=intent ?? WatchIntent.refining(prompt,previous:WatchIntent())
        var reference=seed
        if reference==nil,let name=request.seedTitle {
            reference=(taste.positives+history.map(\.item)+bookmarks).first {Self.sameTitle($0.name,name)}
            if reference==nil {
                async let shows=try? api.browse("series",search:name);async let movies=try? api.browse("movie",search:name)
                let found=await (shows ?? [])+(movies ?? [])
                reference=found.first {Self.sameTitle($0.name,name)}
            }
            if reference==nil,request.animeOnly==true,let anime=await AnimeDiscovery.shared.lookup(name) {
                reference=await AnimeDiscovery.shared.catalogMatch(anime.seed,api:api)
            }
            guard reference != nil else {throw AppFailure(message:"I couldn’t identify “\(name)”. Try its full title or a genre.")}
        }
        if let value=reference {reference=(try? await api.metadata(value)) ?? value; if let name=request.seedTitle {resolvedSeeds[name]=reference}}
        let rawInterests=reference?.genres ?? Self.preferredGenres(history:history,bookmarks:taste.positives+bookmarks)
        let interests=request.genre.map {[$0]} ?? Array(rawInterests.prefix(4))
        let types=request.type.map {[$0]} ?? seed.map {[$0.type == "movie" ? "movie" : "series"]} ?? ["series","movie"]
        var queries=types.map {($0,"")}
        for genre in interests {for type in types {queries.append((type,genre))}}
        if interests.isEmpty {for genre in ["Drama","Comedy","Animation"] {for type in types {queries.append((type,genre))}}}
        let batches=await withTaskGroup(of:(Int,[MediaItem]).self,returning:[(Int,[MediaItem])].self) {group in
            for (i,q) in queries.enumerated() {group.addTask {(i,Array(((try? await api.browse(q.0,genre:q.1)) ?? []).prefix(100)))}}
            var values:[(Int,[MediaItem])]=[];for await result in group {values.append(result)};return values.sorted {$0.0<$1.0}
        }
        try Task.checkCancellation()
        var candidates:[MediaItem]=[]
        for index in 0..<(batches.map {$0.1.count}.max() ?? 0) {for (_,items) in batches where items.indices.contains(index) {candidates.append(items[index])}}
        // Search by the theme, then enrich before genre checks: catalog search hits
        // frequently omit genre/country (notably Fena and Harlock).
        if let theme=request.theme {
            let found=await withTaskGroup(of:[MediaItem].self,returning:[MediaItem].self) {group in
                for type in types {group.addTask {(try? await api.browse(type,search:theme)) ?? []}}
                var values:[MediaItem]=[];for await batch in group {values += batch};return values
            }
            var seen=Set<String>()
            let unique=found.filter {seen.insert($0.type+":"+$0.id).inserted}.sorted {$0.id<$1.id}
            var themed:[MediaItem]=[]
            for start in stride(from:0,to:min(48,unique.count),by:8) {
                try Task.checkCancellation()
                let batch=Array(unique[start..<min(start+8,unique.count)])
                let values=await withTaskGroup(of:MediaItem.self,returning:[MediaItem].self) {group in
                    for item in batch {group.addTask {var full=(try? await api.metadata(item)) ?? item;full.anime=item.anime ?? full.anime;return full}}
                    var values:[MediaItem]=[];for await item in group {values.append(item)};return values
                }
                themed += values.filter(request.accepts)
            }
            candidates=themed.sorted {$0.id<$1.id}+candidates
        }
        // Model suggestions are title data only. Resolve exact catalog matches and
        // verify metadata; model-supplied URLs, IDs and availability are never used.
        if let suggestions=request.catalogTitles,!suggestions.isEmpty {
            let verified=await withTaskGroup(of:MediaItem?.self,returning:[MediaItem].self) {group in
                for suggestion in suggestions.prefix(8) {group.addTask {
                    let found=(try? await api.browse(suggestion.type,search:suggestion.name)) ?? []
                    guard let match=found.first(where: {item in
                        Self.sameTitle(item.name,suggestion.name) && (suggestion.year==nil || item.releaseInfo.flatMap {Int($0.prefix(4))}==suggestion.year)
                    }) else {return nil}
                    return try? await api.metadata(match)
                }}
                var result:[MediaItem]=[];for await item in group {if let item {result.append(item)}};return result
            }
            candidates=verified.filter(request.accepts).sorted {$0.id<$1.id}+candidates
        }
        // Anime audience recommendations complement the older movie-only table.
        // Only public title lookups leave the device; ratings and account data do not.
        let known=taste.entries.filter {$0.opinion != .dislike && $0.opinion != .unrated}.map(\.item)+history.filter(ViewingSignal.meaningful).map(\.item)
        let animeSeeds=reference.map {[$0]} ?? Array(references(history,bookmarks,taste,seed:nil).map(\.0).filter {($0.genres ?? []).contains("Animation") && ($0.country ?? "").contains("Japan")}.prefix(2))
        if request.animeOnly != false {
            var records:[AnimeRecord]=[];var seenAnime=Set<Int>()
            for item in animeSeeds.prefix(2) where request.animeOnly==true || (item.genres ?? []).contains("Animation") {
                guard let entry=await AnimeDiscovery.shared.lookup(item.name) else {continue}
                animeReferences[item.id]=entry.seed.enriching(item)
                if reference?.id==item.id {reference=animeReferences[item.id];if let name=request.seedTitle {resolvedSeeds[name]=reference}}
                records += entry.related.filter {$0.canStart(known:known) && seenAnime.insert($0.id).inserted && types.contains($0.catalogType)}
            }
            let discovered=await withTaskGroup(of:MediaItem?.self,returning:[MediaItem].self) {group in
                for record in records.prefix(10) {group.addTask {await AnimeDiscovery.shared.catalogMatch(record,api:api)}}
                var found:[MediaItem]=[];for await item in group {if let item {found.append(item)}};return found.sorted {$0.id<$1.id}
            }
            candidates=discovered+candidates
        }
        // Public, locally bundled neighbourhoods extend retrieval beyond the popular catalog.
        let refs=references(history,bookmarks,taste,seed:reference)
        if types.contains("movie"),let neighbours {
            for (ref,_) in refs.prefix(12) {for link in neighbours.neighbours[ref.id] ?? [] {if let item=neighbours.catalog[link.id] {candidates.append(item)}}}
        }
        guard !candidates.isEmpty else {throw AppFailure(message:"The catalog is unavailable. Your previous picks are still saved.")}
        let initial=rank(candidates,history:history,bookmarks:bookmarks,mood:prompt,seed:reference,taste:taste,intent:request)
        // Preserve verified theme matches before the bounded metadata pass. General
        // taste similarity must not crowd explicit requests out of the candidate set.
        let ranked=request.theme == nil ? initial : initial.filter(request.accepts)+initial.filter {!request.accepts($0)}
        var enriched:[MediaItem]=[]
        for start in stride(from:0,to:min(72,ranked.count),by:8) {
            try Task.checkCancellation()
            let batch=Array(ranked[start..<min(start+8,ranked.count)])
            let values=await withTaskGroup(of:MediaItem.self,returning:[MediaItem].self) {group in
                for item in batch {group.addTask {var full=(try? await api.metadata(item)) ?? item;full.anime=item.anime ?? full.anime;return full}}
                var results:[MediaItem]=[];for await value in group {results.append(value)};return results
            }
            let byID=Dictionary(values.map {($0.id,$0)},uniquingKeysWith:{a,_ in a})
            enriched += batch.map {byID[$0.id] ?? $0}
            if enriched.filter(request.accepts).count>=40 {break}
        }
        return rank(enriched.filter(request.accepts),history:history,bookmarks:bookmarks,mood:prompt,seed:reference,taste:taste,intent:request)
    }
    // Home uses public catalog batches plus the bundled audience neighbours.
    // Interactive For You keeps the deeper remote anime/metadata retrieval pass.
    func homePicks(_ candidates:[MediaItem],history:[WatchEntry],bookmarks:[MediaItem],taste:TasteSnapshot) -> [MediaItem] {
        var pool=candidates
        if let neighbours {
            let refs=references(history,bookmarks,taste,seed:nil)
            var seen=Set(pool.map(HomeFeedPolicy.identity))
            for (reference,_) in refs.prefix(12) {
                for link in (neighbours.neighbours[reference.id] ?? []).prefix(12) {
                    if let item=neighbours.catalog[link.id],seen.insert(HomeFeedPolicy.identity(item)).inserted {pool.append(item)}
                }
            }
        }
        return Array(rank(pool,history:history,bookmarks:bookmarks,mood:"",taste:taste).prefix(40))
    }
    // "Because You Watched" and "More Like": what the seed's own audience recommends comes first
    // (AniList for anime, the bundled MovieLens table for movies), then the taste ranker, kept to
    // the seed's kind (anime stays anime, live action stays live action) and to titles sharing a
    // real genre with it. Weak matches are dropped instead of padding the row with whatever is popular.
    func similar(to seed:MediaItem,api:MediaAPI,history:[WatchEntry],taste:TasteSnapshot,limit:Int=24) async -> [MediaItem] {
        let full=(try? await api.metadata(seed)) ?? seed
        let seedGenres=Set(full.genres ?? [])
        let animated=seedGenres.contains("Animation")
        let watched=Set(history.filter(ViewingSignal.meaningful).map(\.item.id))
        var audience:[MediaItem]=[]
        if animated,let entry=await AnimeDiscovery.shared.lookup(full.name) {
            animeReferences[full.id]=entry.seed.enriching(full)
            let known=history.filter(ViewingSignal.meaningful).map(\.item)+taste.positives
            let records=Array(entry.related.filter {$0.canStart(known:known)}.prefix(12))
            audience=await withTaskGroup(of:(Int,MediaItem?).self,returning:[MediaItem].self) {group in
                for (index,record) in records.enumerated() {group.addTask {(index,await AnimeDiscovery.shared.catalogMatch(record,api:api))}}
                var found:[(Int,MediaItem)]=[]
                for await (index,item) in group {if let item {found.append((index,item))}}
                return found.sorted {$0.0<$1.0}.map(\.1)
            }
        }
        if full.type=="movie",let neighbours {audience += (neighbours.neighbours[full.id] ?? []).prefix(16).compactMap {neighbours.catalog[$0.id]}}
        let anime=animated && (!audience.isEmpty || full.anime != nil || (full.country ?? "").contains("Japan"))
        let ranked=(try? await recommendations(api:api,history:history,bookmarks:[],seed:full,taste:taste)) ?? []
        let generic:Set<String>=["Animation","Drama","Comedy"]
        let core=seedGenres.subtracting(generic)
        var seen=Set([HomeFeedPolicy.identity(full)]);var result:[MediaItem]=[]
        func usable(_ item:MediaItem)->Bool {item.id != full.id && !watched.contains(item.id) && !taste.excludes(item.id) && Self.released(item)}
        for item in audience where usable(item) && seen.insert(HomeFeedPolicy.identity(item)).inserted {result.append(item)}
        // A full audience list is the answer; padding it only dilutes it (Korra under Eminence).
        for item in ranked where usable(item) && result.count<(audience.count>=8 ? 0 : limit) {
            let genres=Set(item.genres ?? [])
            let japanese=item.anime != nil || (item.country ?? "").contains("Japan")
            if anime && !(genres.contains("Animation") && japanese) {continue}
            if animated != genres.contains("Animation") {continue}
            if !core.isEmpty && genres.isDisjoint(with:core) {continue}
            if seen.insert(HomeFeedPolicy.identity(item)).inserted {result.append(item)}
        }
        return Array(result.prefix(limit))
    }
    func reasons(for items:[MediaItem],history:[WatchEntry],bookmarks:[MediaItem],taste:TasteSnapshot,intent:WatchIntent) -> [String:String] {
        let refs=references(history,bookmarks,taste,seed:intent.seedTitle.flatMap {resolvedSeeds[$0]})
        return Dictionary(items.map {item in
            var reason="A different direction to explore"
            if let theme=intent.theme,WatchTheme.matches(item,theme:theme) {reason="Matches your \(theme) theme"}
            else if let genre=intent.genre,(item.genres ?? []).contains(genre) {reason="Matches your request for \(genre.lowercased())"}
            else if let match=refs.max(by:{similarity(item,$0.0)*$0.1<similarity(item,$1.0)*$1.1})?.0 {
                let tags=Set(item.anime?.tags ?? []).intersection(match.anime?.tags ?? []).sorted()
                let common=(item.genres ?? []).filter {(match.genres ?? []).contains($0)}
                if !tags.isEmpty {reason="Shared \(tags.prefix(2).joined(separator:" & ").lowercased()) themes with \(match.name)"}
                else if !common.isEmpty {reason="Shared \(common.prefix(2).joined(separator:" & ").lowercased()) genres with \(match.name)"}
                else if neighbours?.neighbours[match.id]?.contains(where:{$0.id==item.id}) == true {reason="Audience-rating connection to \(match.name)"}
                else {reason="Similar description to \(match.name)"}
            } else if let genre=item.genres?.first {reason="Explore \(genre.lowercased())"}
            if let cap=intent.maxMinutes,let minutes=WatchIntent.minutes(item.runtime),minutes<=cap {reason += " · \(minutes) min"}
            return (item.id,reason)
        },uniquingKeysWith:{a,_ in a})
    }
    nonisolated static func released(_ item:MediaItem,now:Date=Date()) -> Bool {
        guard let text=item.releaseInfo,let year=Int(text.prefix(4)) else {return true}
        return year<=Calendar.current.component(.year,from:now)
    }
    private func cosine(_ a:[Double],_ b:[Double]) -> Double {
        let norm=sqrt(a.reduce(0){$0+$1*$1}*b.reduce(0){$0+$1*$1})
        return norm>0 ? zip(a,b).reduce(0){$0+$1.0*$1.1}/norm : 0
    }
}


struct HomeShelf: Identifiable, Codable {
    let id: String
    let title: String
    let items: [MediaItem]
}
struct HomeFeed: Codable {
    var hero: MediaItem?
    var shelves: [HomeShelf] = []
    // A refresh may choose a new feature; asynchronous shelf updates never replace it.
    func retainingHero(from previous: HomeFeed, refresh: Bool) -> HomeFeed {
        var next = self
        if !refresh, let hero = previous.hero, next.hero.map(HomeFeedPolicy.identity) != HomeFeedPolicy.identity(hero) { next.hero = hero }
        return next
    }
}
struct HomeFeedSnapshot: Codable {
    var feed:HomeFeed
    var key:String
    var updated:Date
    static var url:URL {FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("home-feed-v1.json")}
    static func read(from url:URL = Self.url)->Self? {
        guard let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=4_000_000,
              let data=try? Data(contentsOf:url),let value=try? JSONDecoder().decode(Self.self,from:data),value.feed.shelves.count<=30 else {return nil}
        return value
    }
    func write(to url:URL = Self.url) {
        guard let data=try? JSONEncoder().encode(self),data.count<=4_000_000 else {return}
        try? FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try? data.write(to:url,options:.atomic)
    }
}
enum HomeFeedPolicy {
    static let shelfLimit = 32
    static func identity(_ item: MediaItem) -> String { item.type + ":" + item.id }
    /// The bundled MovieLens table holds only an IMDb id, a "Hangover, The (2009)" style name and
    /// genres. Before a row shows such titles, each is looked up in the catalog for its real name,
    /// poster and backdrop; titles the catalog can't find are dropped rather than shown as grey cards.
    static func withArtwork(_ items: [MediaItem], api: MediaAPI, limit: Int = shelfLimit) async -> [MediaItem] {
        let head = Array(items.prefix(limit + 8))
        let resolved = await withTaskGroup(of: (Int, MediaItem?).self, returning: [MediaItem].self) { group in
            for (index, item) in head.enumerated() {
                group.addTask {
                    if item.poster != nil { return (index, item) }
                    guard item.id.hasPrefix("tt"), let full = try? await api.metadata(item), full.poster != nil else { return (index, nil) }
                    return (index, full)
                }
            }
            var values: [(Int, MediaItem)] = []
            for await (index, item) in group { if let item { values.append((index, item)) } }
            return values.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return resolved + items.dropFirst(head.count).filter { $0.poster != nil }
    }
    static func items(_ candidates: [MediaItem], excluding: Set<String> = [], limit: Int = shelfLimit) -> [MediaItem] {
        var seen = excluding
        return Array(candidates.filter { seen.insert(identity($0)).inserted }.prefix(max(0,limit)))
    }
    static func genres(preferred: [String]) -> [String] {
        let core = ["Adventure", "Action", "Animation", "Drama", "Comedy", "Thriller", "Mystery", "Science Fiction"]
        let allowed = Set(core + ["Fantasy", "Romance", "Documentary", "Horror", "Crime", "Sport"])
        var seen = Set<String>()
        return Array((core.prefix(3) + preferred.filter { allowed.contains($0) } + core.dropFirst(3)).filter { seen.insert($0).inserted }.prefix(9))
    }
    static func seeds(_ history: [WatchEntry], taste: TasteSnapshot, bookmarks: [MediaItem]) -> [(MediaItem, Bool)] {
        var seen = Set<String>()
        func eligible(_ item:MediaItem) -> Bool {
            !taste.negatives.contains(where:{$0.id == item.id}) && !(taste.snoozed[item.id].map {$0 > Date()} ?? false)
        }
        let watched = history.sorted { $0.updated > $1.updated }.filter { ViewingSignal.meaningful($0) && ["series","movie","anime"].contains($0.item.type) && eligible($0.item) }.map { ($0.item,true) }
        let saved = (taste.positives + bookmarks).filter(eligible).map { ($0,false) }
        return Array((watched + saved).filter { seen.insert(identity($0.0)).inserted }.prefix(3))
    }
    static func key(history: [WatchEntry], bookmarks: [MediaItem], revision: Int) -> String {
        history.filter(ViewingSignal.meaningful).prefix(20).map { identity($0.item) + ":" + $0.videoID }.joined(separator:"|") + ";" + bookmarks.map(identity).sorted().joined(separator:"|") + ";" + String(revision)
    }
}

/// One shared, settled feed for Home on iPhone and Mac. Warm tab visits reuse it.
actor HomeDiscovery {
    static let shared = HomeDiscovery()
    private var latest: HomeFeed?
    private var cachedKey = ""
    private var updated = Date.distantPast
    private var requests: [String: Task<HomeFeed, Error>] = [:]
    private var generation = 0
    private let snapshotURL: URL
    init(url:URL = HomeFeedSnapshot.url) {
        snapshotURL = url
        if let snapshot=HomeFeedSnapshot.read(from:url) {latest=snapshot.feed;cachedKey=snapshot.key;updated=snapshot.updated}
    }
    func cached() -> HomeFeed? { latest }
    func load(api: MediaAPI, history: [WatchEntry], bookmarks: [MediaItem], taste: TasteSnapshot, revision: Int, refresh: Bool = false, preview: (@Sendable (HomeFeed) async -> Void)? = nil) async throws -> HomeFeed {
        let key = HomeFeedPolicy.key(history:history,bookmarks:bookmarks,revision:revision)
        if !refresh, key == cachedKey, Date().timeIntervalSince(updated) < 600, let latest { return latest }
        if let request = requests[key] { return try await request.value }
        generation += 1
        let currentGeneration = generation
        let previous = latest ?? HomeFeed()
        let request = Task { try await Self.build(api:api,history:history,bookmarks:bookmarks,taste:taste,preview:{ early in
            await preview?(early.retainingHero(from:previous,refresh:false))
        }).retainingHero(from:previous,refresh:refresh) }
        requests[key] = request
        do {
            let feed = try await request.value
            requests[key] = nil
            if generation == currentGeneration { latest = feed; cachedKey = key; updated = Date(); HomeFeedSnapshot(feed:feed,key:key,updated:updated).write(to:snapshotURL) }
            return feed
        } catch { requests[key] = nil; throw error }
    }
    private static func build(api: MediaAPI, history: [WatchEntry], bookmarks: [MediaItem], taste: TasteSnapshot, preview: @Sendable (HomeFeed) async -> Void) async throws -> HomeFeed {
        async let showRequest = api.browse("series")
        async let movieRequest = api.browse("movie")
        let (shows,movies) = try await (showRequest,movieRequest)
        let earlyShows=HomeFeedPolicy.items(shows.filter {RecommendationEngine.released($0) && !taste.excludes($0.id)})
        let earlyMovies=HomeFeedPolicy.items(movies.filter {RecommendationEngine.released($0) && !taste.excludes($0.id)})
        if !earlyShows.isEmpty || !earlyMovies.isEmpty {
            await preview(HomeFeed(hero:earlyShows.first ?? earlyMovies.first,shelves:[HomeShelf(id:"shows",title:"Popular TV Shows",items:earlyShows),HomeShelf(id:"movies",title:"Popular Movies",items:earlyMovies)].filter {!$0.items.isEmpty}))
        }
        let engine = RecommendationEngine.shared
        let seeds = history.filter { ViewingSignal.meaningful($0) && ["movie","series","anime"].contains($0.item.type) }
        let preferred = RecommendationEngine.preferredGenres(history:seeds,bookmarks:taste.positives+bookmarks)
        let genres = HomeFeedPolicy.genres(preferred:preferred)
        // Public catalogs are cached by MediaAPI; all genres load together rather than
        // serially extending the visible Home layout one row at a time.
        async let genreRequest: [(String,[MediaItem])] = withTaskGroup(of:(Int,String,[MediaItem]).self) { group in
            for (index,genre) in genres.enumerated() { group.addTask {
                async let a = try? api.browse("series",genre:genre)
                async let b = try? api.browse("movie",genre:genre)
                return (index,genre,await Array((a ?? []).prefix(64)) + Array((b ?? []).prefix(64)))
            } }
            var values: [(Int,String,[MediaItem])] = []
            for await value in group {values.append(value)}
            return values.sorted {$0.0 < $1.0}.map {($0.1,$0.2)}
        }
        let genrePools = await genreRequest
        // Interleave sources so popular catalogs cannot crowd out genre discovery.
        let batches = [Array(shows.prefix(64)),Array(movies.prefix(64))] + genrePools.map { $0.1 }
        let candidates = (0..<(batches.map(\.count).max() ?? 0)).flatMap { index in batches.compactMap { index < $0.count ? $0[index] : nil } }
        let pool = HomeFeedPolicy.items(candidates,limit:600)
        let personal = await HomeFeedPolicy.withArtwork(engine.homePicks(pool,history:seeds,bookmarks:bookmarks,taste:taste),api:api)
        var shelves: [HomeShelf] = []
        func add(_ id: String, _ title: String, _ values: [MediaItem]) {
            let items = HomeFeedPolicy.items(values)
            if !items.isEmpty { shelves.append(HomeShelf(id:id,title:title,items:items)) }
        }
        add("personal", seeds.isEmpty && bookmarks.isEmpty && taste.positives.isEmpty ? "Worth a Look" : "Picked for You",personal)
        add("shows","Popular TV Shows",shows.filter {RecommendationEngine.released($0) && !taste.excludes($0.id)})
        add("movies","Popular Movies",movies.filter {RecommendationEngine.released($0) && !taste.excludes($0.id)})
        var highlighted = Set(personal.prefix(6).map(HomeFeedPolicy.identity))
        // Each seed asks for its own neighbours (not a re-rank of this week's popular titles,
        // which put Hunter x Hunter and House of the Dragon under The Eminence in Shadow).
        for (seed,watched) in HomeFeedPolicy.seeds(seeds,taste:taste,bookmarks:bookmarks) {
            let similar = await HomeFeedPolicy.withArtwork(engine.similar(to:seed,api:api,history:seeds,taste:taste),api:api)
            let values = HomeFeedPolicy.items(similar,excluding:highlighted)
            if values.count >= 5 {add("similar:"+HomeFeedPolicy.identity(seed),(watched ? "Because You Watched " : "More Like ")+seed.name,values)}
            highlighted.formUnion(values.prefix(6).map(HomeFeedPolicy.identity))
        }
        async let newShows = try? api.browse("series",genre:String(Calendar.current.component(.year,from:Date())),list:"year")
        async let animeShows = try? api.browse("series",genre:"Animation")
        async let crimeShows = try? api.browse("series",genre:"Crime")
        async let sciFiShows = try? api.browse("series",genre:"Sci-Fi")
        let (fresh,animation,crime,sciFi) = await (newShows,animeShows,crimeShows,sciFiShows)
        func released(_ values:[MediaItem]?)->[MediaItem] {(values ?? []).filter {RecommendationEngine.released($0) && !taste.excludes($0.id)}}
        add("new-shows","New Shows This Year",released(fresh))
        add("anime-shows","Anime Series",released(animation))
        add("crime-shows","Crime Shows",released(crime))
        add("scifi-shows","Sci-Fi Shows",released(sciFi))
        for (genre,candidates) in genrePools {
            let ranked = await engine.rank(candidates,history:seeds,bookmarks:bookmarks,mood:genre,taste:taste)
            add("genre:"+genre,genre == "Animation" ? "Animation & Anime" : "Explore "+genre,ranked)
        }
        let moviesForYou = await HomeFeedPolicy.withArtwork(engine.rank(pool.filter {$0.type == "movie"},history:seeds,bookmarks:bookmarks,mood:"",taste:taste),api:api)
        add("personal-movies","Movies for You",moviesForYou)
        let short = personal.filter { if let minutes = WatchIntent.minutes($0.runtime) { return minutes > 0 && minutes <= 35 }; return false }
        if short.count >= 4 {add("quick","Under 35 Minutes",short)}
        let candidate = earlyShows.first ?? earlyMovies.first
        let hero: MediaItem?
        if let candidate {hero = (try? await api.metadata(candidate)) ?? candidate} else {hero = nil}
        return HomeFeed(hero:hero,shelves:shelves)
    }
}
