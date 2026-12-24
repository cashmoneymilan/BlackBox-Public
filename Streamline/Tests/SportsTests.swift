import Foundation
import CoreGraphics
@main struct SportsTests {
    static func main() throws {
        var passed = 0
        func check(_ value: Bool, _ label: String) throws {
            guard value else { throw NSError(domain:"SportsTests",code:1,userInfo:[NSLocalizedDescriptionKey:label]) }
            passed += 1; print("PASS: \(label)")
        }
        func choice(_ name: String = "Live TV", type: String = "tv", options:[String]? = nil, required:Bool = false, source:String = "fixture") -> CatalogChoice {
            CatalogChoice(addon:AddonDescriptor(transportUrl:"https://example.org/manifest.json",manifest:AddonManifest(id:source,name:"Fixture")),catalog:AddonCatalog(id:name,type:type,name:name,extra:options.map { [CatalogExtra(name:"genre",isRequired:required,options:$0)] }))
        }
        try check(SportsLeague.premier.matches("UK: EPL HD"),"EPL alias matches")
        try check(SportsLeague.laLiga.matches("ES · LaLiga TV"),"LaLiga alias matches")
        try check(SportsLeague.champions.matches("UEFA Champions League"),"Champions League matches")
        try check(SportsLeague.nba.matches("NBA TV USA"),"NBA channel matches")
        try check(!SportsLeague.nba.matches("Günbatımı TV"),"NBA substring is not mistaken for NBA")
        try check(!SportsPolicy.isLiveCatalog(choice("Anime",type:"series")),"Anime catalog stays out of Live")
        let sportsChoice = choice(options:["News","Sports","Movies"],required:true)
        try check(SportsPolicy.requests([sportsChoice],league:.premier).map(\.genre) == ["Sports"],"Sports selected instead of first unrelated category")
        let exact = choice(options:["Sports","Premier League","NBA"],required:true)
        try check(SportsPolicy.requests([exact],league:.premier).map(\.genre) == ["Premier League"],"League-specific category takes precedence")
        try check(SportsPolicy.requests([choice(options:["Albania","USA","UK"],required:true)],league:.nba).map(\.genre) == ["UK","USA"],"Country-based directory uses relevant regions")
        try check(SportsPolicy.requests([choice(options:["Movies","News"],required:true)],league:.nba).isEmpty,"Unrelated required categories are not guessed")
        try check(SportsPolicy.requests([choice("NBA")],league:.premier).isEmpty,"Other league catalog is excluded")
        try check(!SportsLeague.premier.matches("Indian Premier League Cricket"),"Cricket is not grouped into Premier League soccer")
        try check(!SportsLeague.champions.matches("AFC Champions League"),"Other confederations are not grouped into UEFA")
        try check(SportsPolicy.isGeneralSportsChannel(MediaItem(id:"tsn",name:"TSN1"),for:.nba),"Numbered sports channel aliases remain discoverable")
        let generic = MediaItem(id:"main",type:"tv",name:"Sky Sports Main Event",sourceID:"one")
        try check(SportsPolicy.isGeneralSportsChannel(generic,for:.premier),"General sports channel remains a fallback")
        try check(!SportsPolicy.isGeneralSportsChannel(MediaItem(id:"golf",name:"Sky Sports Golf"),for:.premier),"Unwanted sport-specific channel hidden")
        try check(!SportsPolicy.isGeneralSportsChannel(MediaItem(id:"nba",name:"NBA TV"),for:.premier),"NBA channel hidden in soccer")
        try check(!SportsPolicy.isGeneralSportsChannel(MediaItem(id:"football",name:"Sky Sports Football"),for:.nba),"Soccer channel hidden in NBA")
        let request = SportsCatalogRequest(choice:sportsChoice,genre:"Sports")
        let items = [generic,MediaItem(id:"epl",type:"tv",name:"Premier League HD"),MediaItem(id:"news",type:"tv",name:"News 24")]
        let listings = SportsPolicy.listings(items,request:request,league:.premier)
        try check(listings.count == 2 && listings.first?.league == nil && listings.last?.league == .premier,"General coverage is not claimed as league-specific")
        let contextual = SportsPolicy.listings([MediaItem(id:"match",name:"Arsenal v Chelsea")],request:SportsCatalogRequest(choice:exact,genre:"Premier League"),league:.premier)
        try check(contextual.first?.league == .premier,"League category supplies context to team names")
        var other = generic; other.sourceID = "two"
        let rows = [SportsListing(item:generic,sourceName:"A",league:nil),SportsListing(item:generic,sourceName:"A",league:.premier),SportsListing(item:other,sourceName:"B",league:nil)]
        let unique = SportsPolicy.unique(rows)
        try check(unique.count == 2 && unique.first?.league == .premier,"Dedup preserves separate sources and strongest league context")
        let variants = ["SKY SPORT PREMIER LEAGUE","SKY SPORTS PREMIER LEAGUE","SKY SPORTS PREMIER LEAGUE HD","SKY SPORTS PREMIER LEAGUE [LIVE DURING EVENTS ONLY]"].enumerated().map {index,name in SportsListing(item:MediaItem(id:"channel-\(index)|group:uk",type:"tv",name:name,sourceID:"tvvoo"),sourceName:"TvVoo",league:.premier)}
        let groups=SportsPolicy.groups(variants,league:.premier)
        try check(groups.count==1 && groups[0].items.count==4,"Sky variants form one channel with all fallbacks")
        try check(groups[0].name=="SKY SPORTS PREMIER LEAGUE" && groups[0].item.name.hasSuffix("HD"),"HD preferred and event-only variant kept as fallback")
        let regional=[SportsListing(item:MediaItem(id:"us|group:us",name:"ESPN HD"),sourceName:"Fixture",league:nil),SportsListing(item:MediaItem(id:"uk|group:uk",name:"ESPN"),sourceName:"Fixture",league:nil)]
        try check(SportsPolicy.groups(regional).count==2,"Different regional channels are never merged")
        let unknown=[SportsListing(item:MediaItem(id:"feed-one",name:"ESPN HD",sourceID:"one"),sourceName:"Fixture",league:nil),SportsListing(item:MediaItem(id:"feed-two",name:"ESPN",sourceID:"two"),sourceName:"Fixture",league:nil)]
        try check(SportsPolicy.groups(unknown).count==2,"Unknown regional coverage is not merged across unrelated feeds")
        let numbered=["DAZN LALIGA 1 HD","DAZN LALIGA 2 HD"].map {SportsListing(item:MediaItem(id:$0,name:$0),sourceName:"Fixture",league:.laLiga)}
        try check(SportsPolicy.groups(numbered).count==2,"Numbered channels remain separate")
        let basketball=["Sky Sports Main Event","ESPN1 HD","Sportsnet","NBC"].map {SportsListing(item:MediaItem(id:$0,name:$0),sourceName:"Fixture",league:nil)}
        let ranked=SportsPolicy.groups(basketball,league:.nba)
        try check(ranked.first?.name=="ESPN1" && ranked.last?.name=="Sky Sports Main Event","NBA broadcaster discovery outranks unrelated general sports")
        try check(ranked.allSatisfy {$0.league==nil},"Broadcaster suggestions do not claim a scheduled NBA game")
        try check(SportsPolicy.isGeneralSportsChannel(MediaItem(id:"sn",name:"Sportsnet"),for:.nba),"Canadian basketball broadcaster remains discoverable")
        try check(LiveRecoveryPolicy.delay(attempt:1)==1 && LiveRecoveryPolicy.delay(attempt:4)==8 && LiveRecoveryPolicy.delay(attempt:100)==60,"Live renewal backs off with a bounded delay")
        let countries=(0..<20).map {choice("Other country \($0)",options:["Sport"])} + [choice("United Kingdom",options:["Sport"]),choice("Spain",options:["Sport"])]
        try check(SportsPolicy.requests(countries,league:.premier).first?.choice.catalog.name=="United Kingdom","UK catalogue survives the request cap for Premier League")
        try check(SportsPolicy.requests(countries,league:.laLiga).first?.choice.catalog.name=="Spain","Spanish catalogue is prioritized for LaLiga")
        for count in 1...4 {
            for size in [CGSize(width:900,height:540), CGSize(width:1440,height:872), CGSize(width:1920,height:1080)] {
                let frames = (0..<count).map { MatchLayout.tile($0,count:count,size:size) }
                let stage = CGRect(origin:.zero,size:size)
                try check(frames.allSatisfy { !$0.isEmpty && stage.contains($0) }, "Every match stays inside its stage")
                try check(frames.indices.allSatisfy { i in frames.prefix(i).allSatisfy { !$0.intersects(frames[i]) } }, "Match scoreboards stay clear")
            }
        }
        print("\(passed) sports checks passed")
    }
}
