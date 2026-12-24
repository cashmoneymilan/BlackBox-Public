sub Main()
    data = ParseJson("{""items"":[]}")
    data.items.push({id:"tt1486217:10:5",type:"series",title:"Episode 5",series:"Archer",season:10,episode:5,url:"https://video.invalid/5.mp4"})
    data.items.push({id:"tt1486217:10:4",type:"series",title:"Dining with the Zarglorp",series:"Archer",season:10,episode:4,url:"https://video.invalid/4.mp4"})
    data.items.push({id:"nfl",type:"live",title:"NFL Network",url:"https://video.invalid/nfl.m3u8"})
    data.items.push({id:"nhl",type:"live",title:"NHL Network",url:"https://video.invalid/nhl.m3u8"})
    data.items.push({id:"nfl",type:"live",title:"Duplicate",url:"https://video.invalid/nfl.m3u8"})
    data.items.push({id:"reject",type:"live",title:"Invalid",url:"http://invalid"})
    rows = catalogRows(data)
    if rows.count() <> 4 then stop
    episode = following(rows,rows[1])
    if episode.id <> "tt1486217:10:5" then stop
    if following(rows,episode) <> invalid then stop
    viewer = {saved:{nfl:true},resumeAt:{},hidden:{},favorite:"Archer"}
    viewer.resumeAt["tt1486217:10:4"] = 257
    if shelfItems(rows,"Search","archer",viewer).count() <> 2 then stop
    if shelfItems(rows,"Home","",viewer)[0].episode <> 4 then stop
    if shelfItems(rows,"Library","",viewer).count() <> 2 then stop
    if shelfItems(rows,"Pinned","",viewer)[0].id <> "nfl" then stop
    if shelfItems(rows,"Live","",viewer).count() <> 2 then stop
    viewer.hidden[episode.id] = true
    if shelfItems(rows,"For You","",viewer).count() <> 0 then stop
    guest = {saved:{},resumeAt:{},hidden:{},favorite:""}
    if shelfItems(rows,"Library","",guest).count() <> 0 then stop
    change = {id:"tt1486217",video:"tt1486217:10:4",kind:"series",title:"Archer",seconds:257,duration:1200,at:"2026-12-24T10:00:00Z"}
    old = {_id:"tt1486217", _mtime:"2026-12-23T09:00:00Z",state:{watched:"keep",timeOffset:547000}}
    revised = cloudProgress(change,old)
    if revised.state.watched <> "keep" or revised.state.timeOffset <> 257000 then stop
    if revised.state.video_id <> change.video then stop
    revised._mtime = "2026-12-25T09:00:00Z"
    if cloudProgress(change,revised) <> invalid then stop
    title = catalogTitle({id:"tt1486217",name:"Archer",genres:["Animation","Comedy"],releaseInfo:"2009–2023",imdbRating:"8.6"},"series")
    if title.meta <> "2009–2023     Animation · Comedy     IMDb 8.6" then stop
    rails = homeShelves(rows,[title],[],viewer)
    if rails[0].name <> "Continue Watching" or rails[0].items[0].episode <> 4 then stop
    if rails[1].name <> "Worth a Look" or rails[1].items[0].id <> title.id then stop
    if rails[2].wide <> true or rails[2].items.count() <> 2 then stop
    if channelGroup(rows[2]) <> "NFL" or channelGroup(rows[3]) <> "Hockey" then stop
    seasons = seasonNumbers([episode,rows[1],{season:2}])
    if seasons.count() <> 2 or seasons[1] <> 10 then stop
    if episodesIn(rows,10)[0].episode <> 4 then stop
    ' The reported 1080p episode had an opaque HTTPS link and an MKV hint.
    ' Use only reserved URLs. Exercise the order the actual player consumes.
    offers = [
        {externalUrl:"https://video.invalid/service"}
        {url:"https://video.invalid/opaque",behaviorHints:{filename:"Show.S03E01.1080p.MKV"}}
        {url:"https://video.invalid/opaque"}
        {url:"https://video.invalid/protected",behaviorHints:{proxyHeaders:{request:{}}}}
        {url:"https://video.invalid/next",description:"Show.S03E01.720p.mkv"+chr(10)+"English"}
        {url:"https://video.invalid/index.m3u8?token=file.mp4",title:"video.mkv"}
        {url:"https://video.invalid/master.mpd"}
        {url:"https://video.invalid/extra.mp4"}
    ]
    options = playbackChoices(offers)
    if options.count() <> 4 then stop
    first = options.shift()
    if first.format <> "mkv" or first.url <> offers[1].url then stop
    second = options.shift()
    if second.format <> "mkv" or second.url <> offers[4].url then stop
    if options[0].format <> "hls" or options[1].format <> "dash" then stop
    if streamFormatFor({url:"https://video.invalid/video.MP4?file=film.mkv"}) <> "mp4" then stop
    if streamFormatFor({url:"https://video.invalid/channel",format:"hls"}) <> "hls" then stop
    if streamFormatFor({url:"https://video.invalid/file"}) <> "mp4" then stop
    print "PASS Roku weekend"
end sub
