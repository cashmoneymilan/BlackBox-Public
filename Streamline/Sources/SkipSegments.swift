import Foundation

// Only public catalog identifiers, episode numbers and runtime leave the device.
// Stream URLs, source headers and account credentials never enter this service.
struct SkipSegment: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case intro, recap, ending
        var label: String { switch self { case .intro: return "Skip Intro"; case .recap: return "Skip Recap"; case .ending: return "Skip Ending" } }
    }
    var kind: Kind
    var start: Double
    var end: Double
    var source: String
    var id: String { "\(kind.rawValue):\(start):\(end)" }
}

enum SkipPolicy {
    static func valid(_ values: [SkipSegment], duration: Double) -> [SkipSegment] {
        guard duration.isFinite, duration > 10 else { return [] }
        var seen = Set<String>()
        return values.filter { value in
            let length = value.end-value.start
            guard value.start.isFinite, value.end.isFinite, value.start >= 0,
                  length >= 2, value.end <= duration+0.5,
                  // Crowd timings can be wrong: TheIntroDB had JoJo S2E12 credits at
                  // 941-1405 s of 1422 s, which auto-skipped 8 minutes of story. Real
                  // credits run ~1.5 min on TV; long movie credits scale with runtime.
                  length <= (value.kind == .ending ? max(180,duration*0.12) : 600),
                  value.kind != .ending || value.start >= duration*0.55,
                  value.kind != .recap || value.start < min(900,duration*0.4) else { return false }
            return seen.insert(value.id).inserted
        }.map { var copy=$0; copy.end=min(copy.end,duration); return copy }.sorted { $0.start < $1.start }
    }
    static func active(_ values: [SkipSegment], at seconds: Double) -> SkipSegment? {
        values.first { seconds >= $0.start && seconds < $0.end-0.5 }
    }
    static func chapterKind(_ name: String) -> SkipSegment.Kind? {
        let title=name.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        switch title {
        case "intro", "introduction", "opening", "opening credits", "op": return .intro
        case "recap", "previously", "previously on": return .recap
        case "ending", "ending credits", "end credits", "credits", "ed", "outro": return .ending
        default: return nil // Never infer segments from generic Chapter 1 / story chapter names.
        }
    }
    static func episode(_ request: PlaybackRequest) -> (season: Int, episode: Int)? {
        if let value=request.item?.videos?.first(where:{$0.id == request.videoID}),
           let season=value.season, let episode=value.episode, season>0,episode>0 { return (season,episode) }
        let parts=request.videoID.split(separator:":")
        guard parts.count==3, let season=Int(parts[1]),let episode=Int(parts[2]),season>0,episode>0 else { return nil }
        return (season,episode)
    }
    static func imdb(_ request: PlaybackRequest) -> String? {
        let value=request.item?.id ?? String(request.videoID.split(separator:":").first ?? "")
        return value.range(of:"^tt[0-9]{7,10}$",options:.regularExpression) != nil ? value : nil
    }
    // Catalog seasons merge MAL entries (JoJo season 2 = Stardust Crusaders 24 +
    // Egypt Arc 24). Map a catalog episode onto the MAL sequel chain, but only when
    // the season starts exactly on a MAL entry boundary; otherwise send nothing.
    static func malEpisode(chain:[(id:Int,episodes:Int)],seasonCounts:[Int:Int],season:Int,episode:Int) -> (id:Int,episode:Int)? {
        guard season>0,episode>0,!chain.isEmpty else {return nil}
        var previous=0
        for value in Swift.stride(from:1,to:season,by:1) {
            guard let count=seasonCounts[value],count>0 else {return nil}
            previous+=count
        }
        if let count=seasonCounts[season],episode>count {return nil}
        let absolute=previous+episode
        var start=0,aligned=previous==0
        for entry in chain {
            guard entry.episodes>0 else {return nil}
            if start==previous {aligned=true}
            if absolute<=start+entry.episodes {return aligned ? (entry.id,absolute-start) : nil}
            start+=entry.episodes
        }
        return nil
    }
    static func aniSkip(_ data: Data, duration: Double) throws -> [SkipSegment] {
        struct Response: Decodable {
            struct Result: Decodable { struct Interval: Decodable {var startTime:Double;var endTime:Double};var interval:Interval;var skipType:String;var episodeLength:Double }
            var found:Bool;var results:[Result]?
        }
        let response=try JSONDecoder().decode(Response.self,from:data)
        guard response.found else {return []}
        let values=(response.results ?? []).compactMap { value -> SkipSegment? in
            // Releases can have logos, recap cuts or different credits. Do not scale guessed timings.
            guard value.episodeLength.isFinite else {return nil}
            let kind:SkipSegment.Kind
            switch value.skipType {case "op":kind = .intro;case "recap":kind = .recap;case "ed":kind = .ending;default:return nil}
            let difference=duration-value.episodeLength
            if abs(difference)<=3 {return SkipSegment(kind:kind,start:value.interval.startTime,end:value.interval.endTime,source:"AniSkip")}
            // Endings sit at a fixed distance from the end of the file, so a release a few
            // seconds longer or shorter still lines up when measured from the end.
            guard kind == .ending, abs(difference)<=15 else {return nil}
            return SkipSegment(kind:kind,start:value.interval.startTime+difference,end:min(duration,value.interval.endTime+difference),source:"AniSkip")
        }
        return valid(values,duration:duration)
    }
    static func introDB(_ data: Data, duration: Double) throws -> [SkipSegment] {
        struct Response: Decodable { struct Interval:Decodable {var start_ms:Double?;var end_ms:Double?};var intro:[Interval]?;var recap:[Interval]?;var credits:[Interval]? }
        let response=try JSONDecoder().decode(Response.self,from:data)
        var values:[SkipSegment]=[]
        for (kind, intervals) in [(SkipSegment.Kind.intro,response.intro),(.recap,response.recap),(.ending,response.credits)] {
            for interval in intervals ?? [] {
                // A credits marker with no end cannot distinguish a post-credit scene.
                // Keep the controls instead of skipping blindly to EOF.
                guard let end=interval.end_ms, kind != .ending || interval.start_ms != nil else {continue}
                values.append(SkipSegment(kind:kind,start:(interval.start_ms ?? 0)/1000,end:end/1000,source:"TheIntroDB"))
            }
        }
        return valid(values,duration:duration)
    }
}

// A prompt offers an action. Playback only moves when the viewer accepts it.
enum EpisodePrompts {
    static let countdown = 10
    static func atEnd(seconds:Double,duration:Double,pausedByUser:Bool,seeking:Bool) -> Bool {
        !pausedByUser && !seeking && duration > 1 && seconds >= duration-1
    }
    static func skip(_ segments:[SkipSegment], seconds:Double, duration:Double, episodic:Bool,
                     ready:Bool, usedFallback:Bool) -> SkipSegment? {
        if let marker = SkipPolicy.active(segments,at:seconds) { return marker }
        guard ready, episodic, !usedFallback, duration.isFinite, duration > 600,
              seconds >= 0, seconds < 240, !segments.contains(where: { $0.kind == .intro }) else { return nil }
        return SkipSegment(kind:.intro,start:0,end:seconds+85,source:"Fallback")
    }

    static func showNext(seconds:Double, duration:Double, ending:Bool, ended:Bool) -> Bool {
        ended || ending || (duration.isFinite && duration > 60 && seconds >= duration-30)
    }
}

extension SkipSegment {
    var prompt: String { source == "Fallback" ? "Skip Intro · 85s" : kind.label }
}

actor SkipSegmentService {
    static let shared=SkipSegmentService()
    struct Entry:Codable {var date:Date;var segments:[SkipSegment]}
    private var cache:[String:Entry]=[:]
    private let cacheURL:URL?
    private let session:URLSession
    init(session:URLSession?=nil,cacheURL:URL?=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("blackbox-skip-v2.json")) {
        let config=URLSessionConfiguration.ephemeral;config.timeoutIntervalForRequest=6;config.timeoutIntervalForResource=8
        self.session=session ?? URLSession(configuration:config);self.cacheURL=cacheURL
        if let cacheURL,let data=try? Data(contentsOf:cacheURL),data.count<2_000_000 {cache=(try? JSONDecoder().decode([String:Entry].self,from:data)) ?? [:]}
    }
    func segments(for request:PlaybackRequest,duration:Double) async -> [SkipSegment] {
        guard !request.isLive,duration.isFinite,duration>10,duration<24*3600 else {return []}
        let key="\(request.item?.id ?? request.videoID)|\(request.videoID)|\(Int(duration.rounded()))"
        if let entry=cache[key],Date().timeIntervalSince(entry.date)<7*86400 {return SkipPolicy.valid(entry.segments,duration:duration)}
        var values:[SkipSegment]=[]
        let episode=SkipPolicy.episode(request)
        if let imdb=SkipPolicy.imdb(request),let episode {
            var url=URLComponents(string:"https://api.theintrodb.org/v3/media")!
            url.queryItems=[URLQueryItem(name:"imdb_id",value:imdb),URLQueryItem(name:"season",value:String(episode.season)),URLQueryItem(name:"episode",value:String(episode.episode)),URLQueryItem(name:"duration_ms",value:String(Int(duration*1000)))]
            if let data=await get(url.url!) {values=(try? SkipPolicy.introDB(data,duration:duration)) ?? []}
        }
        // Catalog seasons often merge several MAL series; malEpisode only maps on clean boundaries.
        if let episode,let item=request.item,
           item.type=="anime" || item.anime != nil || item.genres?.contains("Animation")==true,
           let baseID=await malID(for:item),
           let target=await malTarget(base:baseID,item:item,season:episode.season,episode:episode.episode) {
            var url=URLComponents(string:"https://api.aniskip.com/v2/skip-times/\(target.id)/\(target.episode)")!
            url.queryItems=["op","ed","recap"].map {URLQueryItem(name:"types",value:$0)}+[URLQueryItem(name:"episodeLength",value:String(format:"%.3f",duration))]
            if let data=await get(url.url!),let anime=try? SkipPolicy.aniSkip(data,duration:duration),!anime.isEmpty {
                let kinds=Set(anime.map(\.kind));values.removeAll {kinds.contains($0.kind)};values+=anime
            }
        }
        guard !Task.isCancelled else {return []}
        values=SkipPolicy.valid(values,duration:duration)
        // Only positive matches persist: outages/404s must not poison later lookups.
        if !values.isEmpty {
            cache[key]=Entry(date:Date(),segments:values)
            if cache.count>300 {cache=Dictionary(uniqueKeysWithValues:cache.sorted {$0.value.date>$1.value.date}.prefix(200).map {($0.key,$0.value)})}
            if let cacheURL,let data=try? JSONEncoder().encode(cache) {try? data.write(to:cacheURL,options:.atomic)}
        }
        return values
    }
    private func get(_ url:URL) async -> Data? {
        do {let (data,response)=try await session.data(from:url);guard (response as? HTTPURLResponse)?.statusCode==200,data.count<500_000,!Task.isCancelled else {return nil};return data} catch {return nil}
    }
    private var chains:[Int:[(id:Int,episodes:Int)]]=[:]
    private func malTarget(base:Int,item:MediaItem,season:Int,episode:Int) async -> (id:Int,episode:Int)? {
        var counts:[Int:Int]=[:]
        for video in item.videos ?? [] { if let value=video.season,value>0 {counts[value,default:0]+=1} }
        // No episode list: keep the old, safe season 1 behaviour.
        if counts.isEmpty {return season==1 ? (base,episode) : nil}
        guard let chain=await sequelChain(base) else {return season==1 && episode<=(counts[1] ?? 0) ? (base,episode) : nil}
        return SkipPolicy.malEpisode(chain:chain,seasonCounts:counts,season:season,episode:episode)
    }
    private func sequelChain(_ base:Int) async -> [(id:Int,episodes:Int)]? {
        if let cached=chains[base] {return cached}
        struct Response:Decodable {struct Body:Decodable {struct Media:Decodable {struct Relations:Decodable {struct Edge:Decodable {struct Node:Decodable {var idMal:Int?;var format:String?;var episodes:Int?};var relationType:String?;var node:Node};var edges:[Edge]};var episodes:Int?;var relations:Relations?};var Media:Media?};var data:Body?}
        var chain:[(id:Int,episodes:Int)]=[]
        var current:Int?=base
        while let id=current,chain.count<10,!chain.contains(where:{$0.id==id}) {
            var request=URLRequest(url:URL(string:"https://graphql.anilist.co")!)
            request.httpMethod="POST";request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody=try? JSONSerialization.data(withJSONObject:["query":"query($id:Int){Media(idMal:$id,type:ANIME){episodes relations{edges{relationType node{idMal format episodes}}}}}","variables":["id":id]])
            guard let (data,response)=try? await session.data(for:request),(response as? HTTPURLResponse)?.statusCode==200,
                  let media=(try? JSONDecoder().decode(Response.self,from:data))?.data?.Media,let count=media.episodes,count>0 else {break}
            chain.append((id,count))
            current=media.relations?.edges.first { $0.relationType=="SEQUEL" && ["TV","ONA","TV_SHORT"].contains($0.node.format ?? "") }?.node.idMal
        }
        guard !chain.isEmpty else {return nil}
        chains[base]=chain
        return chain
    }
    private func malID(for item:MediaItem) async -> Int? {
        struct Response:Decodable {struct Body:Decodable {struct Page:Decodable {struct Media:Decodable {struct Title:Decodable {var romaji:String?;var english:String?};struct Start:Decodable {var year:Int?};var idMal:Int?;var title:Title;var synonyms:[String]?;var countryOfOrigin:String?;var startDate:Start?};var media:[Media]};var Page:Page};var data:Body?}
        if let value=item.anime?.malID,value>0 {return value}
        if item.id.hasPrefix("mal:"),let value=Int(item.id.dropFirst(4)),value>0 {return value}
        var request=URLRequest(url:URL(string:"https://graphql.anilist.co")!)
        request.httpMethod="POST";request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody=try? JSONSerialization.data(withJSONObject:["query":"query($search:String){Page(perPage:5){media(search:$search,type:ANIME,isAdult:false){idMal title{romaji english} synonyms countryOfOrigin startDate{year}}}}","variables":["search":String(item.name.prefix(180))]])
        do {
            let (data,response)=try await session.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode==200,data.count<500_000,!Task.isCancelled else {return nil}
            let decoded=try JSONDecoder().decode(Response.self,from:data)
            let matches=(decoded.data?.Page.media ?? []).filter { record in
                let names=[record.title.english,record.title.romaji].compactMap {$0}+(record.synonyms ?? [])
                guard record.countryOfOrigin=="JP",names.contains(where:{Self.normalized($0)==Self.normalized(item.name) || Self.normalized(Self.untagged($0))==Self.normalized(item.name)}) else {return false}
                if let year=record.startDate?.year,let catalogYear=item.releaseInfo.flatMap({Int($0.prefix(4))}),year != catalogYear {return false}
                return (record.idMal ?? 0)>0
            }
            return matches.count==1 ? matches.first?.idMal : nil
        } catch {return nil}
    }
    // "JoJo's Bizarre Adventure (TV)" / "(2012)": the year check still guards remakes.
    static func untagged(_ value:String)->String {value.replacingOccurrences(of:#"\s*\((tv|\d{4})\)\s*$"#,with:"",options:[.regularExpression,.caseInsensitive])}
    private static func normalized(_ value:String)->String {value.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX")).unicodeScalars.filter {CharacterSet.alphanumerics.contains($0)}.map(String.init).joined()}
}
