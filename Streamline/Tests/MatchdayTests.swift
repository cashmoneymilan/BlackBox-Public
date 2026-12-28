import Foundation

@main struct MatchdayTests {
    @MainActor static func main() async {
        let suite="blackbox.matchday.test.\(UUID())"
        let prefs=UserDefaults(suiteName:suite)!
        defer {prefs.removePersistentDomain(forName:suite)}
        func event(_ id:String,_ name:String,_ sport:String="american-football",start:Double=0)->StreamedMatch {
            let offers=(1...2).map {StreamedStream(id:"\(id)-\($0)",streamNo:$0,embedUrl:"https://example.invalid/\(id)/\($0)?expired=true",source:"")}
            return StreamedMatch(id:id,title:name,category:sport,date:start,alwaysLive:start==0,embeds:offers)
        }
        let kickoff=Date().addingTimeInterval(-900).timeIntervalSince1970*1000
        let game=event("1","Arizona State Sun Devils at Washington Huskies",start:kickoff)
        let nfl=event("2","NFL Network")
        let nhl=event("3","NHL Network","hockey")
        let tennis=event("4","Tennis Channel","tennis")
        let events=[game,nfl,nhl,tennis]
        let day=Matchday(defaults:prefs,scope:"one")
        let player=LiveEmbed(matchday:day)
        precondition(game.followOptions == ["Arizona State Sun Devils","Washington Huskies"])
        day.toggle(game.followOptions[1])
        precondition(day.ordered([nhl,game,nfl]) == [game,nhl,nfl])
        precondition(day.follows(event("5","Washington Huskies vs. Arizona State Sun Devils",start:kickoff+3600000)))
        precondition(!day.follows(event("6","Washington",start:kickoff)))
        player.openGrid(events+[game],restore:false)
        try! await Task.sleep(for:.milliseconds(100))
        precondition(player.tiles.count==4 && player.tiles.allSatisfy {$0.current != nil})
        let first=player.tiles[0].id, third=player.tiles[2].id
        player.audio=third
        player.silenced=true
        let other=player.tiles.dropFirst().map(\.current)
        player.failover(first,reason:"stalled")
        precondition(player.tiles.first?.current?.streamNo==2 && player.audio==third)
        player.failover(first,reason:"ended")
        precondition(player.tiles[0].exhausted && player.tiles.dropFirst().map(\.current)==other)
        player.retry(first)
        precondition(player.tiles[0].current?.streamNo==1)
        player.promote(third)
        player.close()
        player.open(nfl)
        player.close()
        let restarted=Matchday(defaults:prefs,scope:"one")
        var fresh=events.reversed().map {$0}
        for i in fresh.indices {fresh[i].embeds[0].embedUrl="https://example.invalid/renewed/\(i)"}
        let grid=LiveEmbed(matchday:restarted)
        grid.openGrid(fresh,restore:true)
        try! await Task.sleep(for:.milliseconds(100))
        precondition(grid.tiles.map(\.match.id)==["3","1","2","4"])
        precondition(grid.tiles.allSatisfy {$0.current?.embedUrl.contains("renewed")==true})
        precondition(grid.silenced && grid.audio==grid.tiles.first?.id)
        grid.close()
        var reused=game
        reused.date=kickoff+1
        var expired=game
        expired.end=kickoff+1000
        let remaining=restarted.restore([reused,expired,tennis,nfl])
        precondition(remaining.events==[nfl,tennis] && remaining.sound==nfl.fixtureKey)
        restarted.activate("two")
        precondition(restarted.names.isEmpty && restarted.restore(events).events.isEmpty)
        restarted.activate("one")
        precondition(restarted.follows(game))
        restarted.toggle("washington huskies")
        precondition(!restarted.follows(game))
        print("PASS Matchday follows, four tiles, isolated failover, retry, sound, mute, fresh links, expiry, relaunch and account switch")
    }
}
