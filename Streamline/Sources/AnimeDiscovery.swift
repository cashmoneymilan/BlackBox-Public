import Foundation

struct AnimeRecord:Codable,Sendable {
    struct Title:Codable,Sendable {var romaji:String?;var english:String?}
    struct Start:Codable,Sendable {var year:Int?}
    struct Tag:Codable,Sendable {var name:String;var rank:Int?;var isMediaSpoiler:Bool?}
    struct Relation:Codable,Sendable {
        struct Node:Codable,Sendable {var id:Int;var title:Title}
        var relationType:String?;var node:Node?
    }
    struct Relations:Codable,Sendable {var edges:[Relation]?}
    var id:Int
    var idMal:Int? = nil
    var title:Title
    var synonyms:[String]?
    var countryOfOrigin:String?
    var format:String?
    var status:String?
    var isAdult:Bool?
    var startDate:Start?
    var genres:[String]?
    var tags:[Tag]?
    var relations:Relations?
    var names:[String] {([title.english,title.romaji].compactMap {$0}+(synonyms ?? [])).filter {!$0.isEmpty}}
    var catalogType:String {format=="MOVIE" ? "movie" : "series"}
    var usable:Bool {countryOfOrigin=="JP" && isAdult != true && status != "NOT_YET_RELEASED" && ["TV","TV_SHORT","MOVIE","ONA","OVA"].contains(format ?? "")}
    var usefulTags:[String] {(tags ?? []).filter {($0.rank ?? 0)>=60 && $0.isMediaSpoiler != true}.map(\.name)}
    func matches(_ name:String)->Bool {names.contains {RecommendationEngine.sameTitle($0,name)}}
    func canStart(known:[MediaItem])->Bool {
        let prequels=(relations?.edges ?? []).filter {$0.relationType=="PREQUEL"}.compactMap(\.node)
        return prequels.allSatisfy {prequel in
            known.contains {item in item.anime?.id==prequel.id || [prequel.title.english,prequel.title.romaji].compactMap {$0}.contains {RecommendationEngine.sameTitle(item.name,$0)}}
        }
    }
    func matchesCatalog(_ item:MediaItem)->Bool {
        guard item.type==catalogType,matches(item.name) else {return false}
        if let expected=startDate?.year,let actual=item.releaseInfo.flatMap({Int($0.prefix(4))}),expected != actual {return false}
        // A title shared by a live-action adaptation is not an anime match.
        return item.genres?.contains("Animation") == true
    }
    func enriching(_ item:MediaItem)->MediaItem {
        var copy=item
        copy.anime=AnimeInfo(malID:idMal,id:id,aliases:names,tags:usefulTags)
        copy.country=copy.country ?? "Japan"
        return copy
    }
}

actor AnimeDiscovery {
    static let shared=AnimeDiscovery()
    struct Entry:Codable {var date:Date;var seed:AnimeRecord;var related:[AnimeRecord]}
    private struct Payload:Decodable {
        struct Body:Decodable {
            struct Page:Decodable {
                struct Media:Decodable {
                    struct Recommendations:Decodable {struct Node:Decodable {var rating:Int?;var mediaRecommendation:AnimeRecord?};var nodes:[Node]?}
                    var recommendations:Recommendations?
                    var record:AnimeRecord
                    init(from decoder:Decoder)throws {record=try AnimeRecord(from:decoder);let c=try decoder.container(keyedBy:Keys.self);recommendations=try c.decodeIfPresent(Recommendations.self,forKey:.recommendations)}
                    enum Keys:String,CodingKey {case recommendations}
                }
                var media:[Media]
            }
            var Page:Page
        }
        var data:Body?
    }
    private var cache:[String:Entry]=[:]
    private var nextRequest=Date.distantPast
    private var cooldown=Date.distantPast
    private let session:URLSession
    private let cacheURL:URL?
    init(session:URLSession?=nil,cacheURL:URL?=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("blackbox-anime-v1.json")) {
        let config=URLSessionConfiguration.ephemeral;config.timeoutIntervalForRequest=8;config.timeoutIntervalForResource=10
        self.session=session ?? URLSession(configuration:config);self.cacheURL=cacheURL
        if let cacheURL,let data=try? Data(contentsOf:cacheURL),data.count<5_000_000 {cache=(try? JSONDecoder().decode([String:Entry].self,from:data)) ?? [:]}
    }
    func lookup(_ title:String) async -> Entry? {
        let key=title.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if let value=cache[key],Date().timeIntervalSince(value.date)<7*86400 {return value}
        guard Date()>cooldown,!Task.isCancelled else {return cache[key]}
        let wait=max(0,nextRequest.timeIntervalSinceNow)
        nextRequest=Date().addingTimeInterval(wait+2.1)
        do {
            if wait>0 {try await Task.sleep(for:.seconds(wait))}
            try Task.checkCancellation()
            guard Date()>cooldown else {return cache[key]}
            var request=URLRequest(url:URL(string:"https://graphql.anilist.co")!)
            request.httpMethod="POST";request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody=try JSONSerialization.data(withJSONObject:["query":Self.query,"variables":["search":String(title.prefix(180))]])
            let (data,response)=try await session.data(for:request)
            guard let response=response as? HTTPURLResponse else {return cache[key]}
            if response.statusCode==429 {cooldown=Date().addingTimeInterval(max(60,Double(response.value(forHTTPHeaderField:"Retry-After") ?? "") ?? 60));return cache[key]}
            guard response.statusCode==200,data.count<2_000_000 else {return cache[key]}
            let payload=try JSONDecoder().decode(Payload.self,from:data)
            guard let match=payload.data?.Page.media.first(where:{$0.record.matches(title) && $0.record.usable}) else {return nil}
            let related=(match.recommendations?.nodes ?? []).filter {($0.rating ?? 0)>0}.compactMap(\.mediaRecommendation).filter(\.usable)
            let entry=Entry(date:Date(),seed:match.record,related:related)
            cache[key]=entry
            if cache.count>150 {cache=Dictionary(uniqueKeysWithValues:cache.sorted {$0.value.date>$1.value.date}.prefix(100).map {($0.key,$0.value)})}
            if let cacheURL,let encoded=try? JSONEncoder().encode(cache) {try? encoded.write(to:cacheURL,options:.atomic)}
            return entry
        } catch {return cache[key]}
    }
    func catalogMatch(_ record:AnimeRecord,api:MediaAPI) async -> MediaItem? {
        for name in Array(record.names.prefix(2)) {
            guard !Task.isCancelled else {return nil}
            let hits=(try? await api.browse(record.catalogType,search:name)) ?? []
            for candidate in hits.filter({record.matches($0.name)}).prefix(3) {
                guard let full=try? await api.metadata(candidate),record.matchesCatalog(full) else {continue}
                return record.enriching(full)
            }
        }
        return nil
    }
    static let fields="id idMal title{romaji english} synonyms countryOfOrigin format status isAdult startDate{year} genres tags{name rank isMediaSpoiler} relations{edges{relationType node{id title{romaji english}}}}"
    static let query="query($search:String){Page(perPage:5){media(search:$search,type:ANIME,isAdult:false){"+fields+" recommendations(perPage:10,sort:RATING_DESC){nodes{rating mediaRecommendation{"+fields+"}}}}}}"
}
