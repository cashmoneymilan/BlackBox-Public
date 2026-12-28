sub Main()
    ep2={id:"tt0373732:1:2",showId:"tt0373732",type:"series",cloud:true,series:"The Boondocks",season:1,episode:2}
    ep3={id:"tt0373732:1:3",showId:"tt0373732",type:"series",cloud:true,series:"The Boondocks",season:1,episode:3,released:"2005-11-21T06:30:00.000Z"}
    upcoming={id:"tt0373732:2:1",showId:"tt0373732",type:"series",cloud:true,series:"The Boondocks",season:2,episode:1,released:"2007-10-09T06:30:00.000Z"}
    wrong={id:"feed:3",type:"series",series:"The Boondocks",season:1,episode:3}
    today="2026-12-26T12:00:00Z"
    if nextPlayable([wrong,upcoming,ep2,ep3],ep2,today).id<>ep3.id then stop
    if nextPlayable([ep3,upcoming],ep3,today).id<>upcoming.id then stop
    if nextPlayable([ep2,ep3],ep3,today)<>invalid then stop
    if nextPlayable([ep2,ep3],ep2,"2005-11-16T00:00:00Z")<>invalid then stop
    req=introRequest(ep2,1270)
    if introAddress(req)<>"https://api.theintrodb.org/v3/media?imdb_id=tt0373732&season=1&episode=2&duration_ms=1270000" then stop
    if introRequest(wrong,1270)<>invalid then stop
    payload={season:1,episode:2,intro:[{start_ms:invalid,end_ms:31963}],credits:[{start_ms:1245104,end_ms:invalid}]}
    session={ready:true,marker:introMarker(payload,req)}
    if abs(introTarget(session,2,1270)-31.963)>0.01 then stop
    if introTarget(session,465,1270)<>invalid then stop
    if abs(creditStart(payload,req)-1245.104)>0.01 then stop
    if creditStart(payload,introRequest(ep3,1270))<>invalid then stop
    if abs(creditsAt(1270,invalid)-1240)>0.01 then stop
    if creditsAt(60,invalid)<>30 or creditsAt(4500,invalid)<>4470 then stop
    if introTarget({ready:true},10,1270)<>95 or introTarget({ready:false},10,1270)<>invalid then stop
    if introTarget({ready:true},240,1270)<>invalid or introTarget({ready:true},2,600)<>invalid then stop
    if introMarker(payload,introRequest(ep3,1270))<>invalid then stop
    payload.intro=[{start_ms:invalid,end_ms:1250000}]
    if introMarker(payload,req)<>invalid then stop
    payload.intro=[{start_ms:10000,end_ms:31963}]
    if introTarget({ready:true,marker:introMarker(payload,req)},4,1270)<>invalid then stop
    if subtitleID({trackName:"embedded/1",track:"wrong"})<>"embedded/1" then stop
    if subtitleID({language:"eng"})<>"" then stop
    print "PASS The Boondocks episode 2 intro, replay, resume, captions and next episode"
    waves={id:"tt2425520",cloud:true,type:"movie",title:"Waves",poster:"https://images.metahub.space/poster/small/tt2425520/img"}
    options=artworkChoices(waves,true)
    if options.count()<>2 or options[1]<>waves.poster then stop
    if artworkChoices(waves,false)[0]<>waves.poster then stop
    if publicArtId({id:"tt0387199:1:1",cloud:true,type:"series",showId:"tt0387199"})<>"tt0387199" then stop
    if publicArtId({id:"tt28511296",cloud:false,type:"movie"})<>"" then stop
    if publicArtId({id:"tt28511296?token=x",cloud:true,type:"movie"})<>"" then stop
    if publicArtId({id:"tt0387199",cloud:true,type:"live"})<>"" then stop
    response={d:[{id:"tt8652728",i:{imageUrl:"https://m.media-amazon.com/images/M/wrong.jpg"}},{id:"tt2425520",i:{imageUrl:"https://m.media-amazon.com/images/M/right._V1_.jpg"}}]}
    if backupPoster(response,waves.id)<>"https://m.media-amazon.com/images/M/right._V1_UX500_.jpg" then stop
    if backupPoster(response,"tt28511296")<>"" then stop
    print "PASS Roku wide card fallback, exact ID, missing art and feed isolation"
    exited="2026-12-25T10:00:00Z"
    atExit=CreateObject("roDateTime")
    atExit.fromISO8601String(exited)
    seconds=atExit.asSeconds()
    if not recentViewerExit(exited,seconds+899) or recentViewerExit(exited,seconds+900) then stop
    if recentViewerExit(exited,seconds-1) or recentViewerExit("",seconds) or recentViewerExit(invalid,seconds) then stop
    print "PASS Roku quick return before 15 minutes, expiry and missing exit data"
    people=viewerRoster({_id:"owner",premiumPrefs:{userProfiles:{owner:{name:"Main"},child:{name:"Second",hasPin:true}}}})
    if people.count()<>2 or not people[0].owner or people[1].owner or not people[1].locked then stop
    other=viewerRoster({_id:"owner",premiumPrefs:{userProfiles:[{_id:"child",name:"Second"}]}})
    if other.count()<>2 or other[1].id<>people[1].id then stop
    if viewerRoster(invalid).count()<>0 then stop
    mark={id:"tt1486217",title:"Archer",kind:"series",at:"2026-12-25T10:00:00Z",add:true}
    marked=cloudBookmark(mark,{_id:mark.id,removed:true,state:{timeOffset:930000}})
    if marked.removed or marked.state.timeOffset<>930000 then stop
    rating={id:mark.id,kind:"series",title:"Archer",value:"loved",at:"2026-12-26T10:00:00Z"}
    rated=cloudRating(rating,marked)
    if rated.blackboxTaste<>"loved" or rated._mtime<>mark.at or rated.state.timeOffset<>930000 then stop
    rating.value="cleared"
    rating.at="2026-12-27T10:00:00Z"
    cleared=cloudRating(rating,rated)
    if cleared.blackboxTaste<>"cleared" or cleared.state.timeOffset<>930000 then stop
    rating.at=mark.at
    if cloudRating(rating,cleared)<>invalid then stop
    mark.add=false
    if not cloudBookmark(mark,marked).removed then stop
    print "PASS Roku profile mapping, PIN flag and watchlist progress preservation"
    testHistory()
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
    ahead={resumeAt:{}}
    ahead.resumeAt[episode.id]=27
    if advanceFeedViewer(ahead,rows[1],rows,60,1200,"2026-12-25T11:00:00Z") then stop
    if not advanceFeedViewer(ahead,episode,rows,110,1200,"2026-12-25T11:01:00Z") then stop
    if ahead.resumeAt[episode.id]<>110 then stop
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
    viewer.homeMode="Football"
    football=homeShelves(rows,[title],[],viewer)
    if football[0].name<>"Football" or football[0].items.count()<>1 or football[0].items[0].id<>"nfl" then stop
    if homeFeature(football,[title]).episode<>4 then stop
    prem={type:"live",id:"epl",label:"Premier League",sport:"Football"}
    channels=preferredChannels([prem,rows[3],rows[2]],viewer)
    if channels.count()<>2 or channels[0].id<>"nfl" or channels[1].id<>"epl" then stop
    viewer.homeMode="Pinned"
    if homeShelves(rows,[],[],viewer)[0].name<>"Pinned" then stop
    viewer.homeMode="Shows"
    if homeShelves(rows,[],[],viewer)[0].name<>"Recent shows" then stop
    title.bookmarked=true
    watch=homeShelves([rows[2],title],[],[],viewer)
    if watch[0].name<>"Favourite shows" or homeFeature(watch,[]).id<>title.id then stop
    viewer.edits={}
    viewer.edits[title.id]={add:false}
    if homeShelves([title],[],[],viewer)[0].name="Favourite shows" then stop
    if homeShelves([rows[3]],[],[],viewer)[0].name<>"On Now" then stop
    print "PASS football, favourites, local pins, recent shows and missing-row fallback"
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
    ' A watched title can contain all three letters inside a word.
    watched={id:"tt1486217",label:"Archer",cloud:true,lastEpisode:"tt1486217:10:4"}
    partial={id:"tt0053604",label:"The Apartment",cloud:true}
    prefix={id:"tt0244365",label:"Star Trek: Enterprise",cloud:true}
    results=rankedSearch([partial],[prefix],"ENT")
    if results.count()<>1 or results[0].id<>prefix.id then stop
    results=rankedSearch([watched],[{id:"archer-film",label:"The Archer: Fugitive from the Empire"},title]," archer ")
    if results.count()<>2 or results[0].id<>title.id or results[0].lastEpisode<>watched.lastEpisode then stop
    if not validLabel(results[0].meta) then stop
    missing={}
    missing[title.id]=true
    if rankedSearch([],[title,{id:"archer-film",label:"The Archer: Fugitive from the Empire"}],"arch",missing)[0].id=title.id then stop
    offers.push({url:"https://video.invalid/audio",behaviorHints:{filename:"S03E01.x264.AAC.mkv"}})
    if playbackChoices(offers)[0].url<>"https://video.invalid/audio" then stop
    if playbackChoices(offers,4,false)[0].url<>offers[1].url then stop
    if usableAudio("none","track 1") or usableAudio("",invalid) then stop
    if not usableAudio("aac",invalid) or not usableAudio("eac3","eng") then stop
    mixed=[
        {url:"https://video.invalid/foreign",title:"ITA AAC"}
        {url:"https://video.invalid/hd",title:"1080p ENG AC3"}
    ]
    if playbackChoices(mixed,4,true,true)[0].url<>mixed[1].url then stop
    if playbackChoices(mixed,4,true,false)[0].url<>mixed[0].url then stop
    checkSourceLearning()
    print "PASS Roku weekend"
end sub

' Simulate the observed episode failure, a working copy from another
' provider and a later episode with new links after a profile reload.
sub checkSourceLearning()
    first={providerIdentity:"addon-a",providerNumber:1,url:"https://video.invalid/episode1?exp=1",behaviorHints:{filename:"Show.S03E01.1080p-x264.mkv"}}
    other={providerIdentity:"addon-b",providerNumber:3,url:"https://video.invalid/alt1",behaviorHints:{filename:"Show.S03E01.1080p.AC3-Group.mkv"}}
    nextFile={providerIdentity:"addon-b",providerNumber:1,url:"https://video.invalid/alt2?exp=2",behaviorHints:{filename:"Show.S03E02.1080p.AC3-Group.mkv"}}
    family=sourceFamily(other,sourceHint(other,streamFormatFor(other),true))
    if sourceFamily(nextFile,sourceHint(nextFile,streamFormatFor(nextFile),true))<>family then stop
    nextFile.providerIdentity="addon-a"
    if sourceFamily(nextFile,sourceHint(nextFile,streamFormatFor(nextFile),true))=family then stop
    nextFile.providerIdentity="addon-b"
    nextFile.behaviorHints.bingeGroup="different"
    if sourceFamily(nextFile,sourceHint(nextFile,streamFormatFor(nextFile),true))=family then stop
    if sustainedPlayback("playing",15,"none","en") or sustainedPlayback("playing",15,"ac3","") then stop
    if sustainedPlayback("playing",920,"aac","1") or sustainedPlayback("paused",15,"ac3","1") then stop
    if sustainedPlayback("playing",0,"aac","1") or not sustainedPlayback("playing",14.7,"ac3","3") then stop
    ' The device hashes families. Only opaque identifiers enter history.
    a={scope:"series1",family:"a",url:first.url}
    b={scope:"series1",family:"b",url:other.url}
    fresh={scope:"series1",family:"b",url:nextFile.url}
    c={scope:"series1",family:"c"}
    stamp=1798110000
    history=sourceOutcome(invalid,a,"silent",stamp)
    history=sourceOutcome(history,b,"good",stamp+15)
    restored=recentSources(parseJson(formatJson(history)),stamp+100)
    if restored.count()<>2 or restored[0].count()<>4 or restored[0].url<>invalid then stop
    choices=orderByPlayback([a,c,fresh],restored,3)
    if choices[0].url<>fresh.url or choices[1].family<>"c" or choices[2].family<>"a" then stop
    if orderByPlayback([a,c,fresh],restored,1)[0].family<>"b" then stop
    if orderByPlayback([a,c],restored,2)[0].family<>"c" then stop
    if orderByPlayback([a,c,fresh],[],1)[0].family<>"a" then stop
    different={scope:"series2",family:"a"}
    if orderByPlayback([different,c],restored,1)[0].scope<>"series2" then stop
    changed=sourceOutcome(restored,fresh,"switched",stamp+200)
    if orderByPlayback([fresh,c],changed,1)[0].family<>"c" then stop
    changed=sourceOutcome(changed,a,"good",stamp+220)
    if orderByPlayback([fresh,c,a],changed,1)[0].family<>"a" then stop
    changed=sourceOutcome(changed,a,"failed",stamp+250)
    if orderByPlayback([a,c],changed,1)[0].family<>"c" then stop
    if orderByPlayback([a,c],recentSources(changed,stamp+2050),1)[0].family<>"a" then stop
    if recentSources(restored,stamp+2592020).count()<>0 then stop
    if recentSources([invalid,"bad",{expiry:"bad"}],stamp).count()<>0 then stop
    for i=1 to 18
        changed=sourceOutcome(changed,{scope:i.toStr(),family:"xyz"},"good",stamp+300+i)
    end for
    if changed.count()<>12 or changed[0].scope<>"18" then stop
    print "PASS Roku source memory"
end sub

sub testHistory()
    state={saved:{},resumeAt:{},pending:{},hidden:{}}
    movie={_id:"tt0086250",type:"movie",name:"Scarface",_mtime:"2026-12-25T10:00:00Z",state:{timeOffset:450000,duration:1000000}}
    archer={_id:"tt1486217",type:"series",name:"Archer",_mtime:"2026-12-25T10:00:00.345Z",state:{video_id:"tt1486217:10:4",timeOffset:930000,duration:1500000}}
    entourage={_id:"tt0387199",type:"series",name:"Entourage",_mtime:"2026-12-25T10:01:00Z",state:{video_id:"tt0387199:3:1",timeOffset:960000,duration:1000000}}
    records=[movie,entourage,archer]
    rows=cloudRows(records,state)
    recent=homeShelves(rows,[],[],state)[0].items
    if recent.count()<>3 or recent[0].id<>entourage._id or recent[1].id<>archer._id or recent[2].id<>movie._id then stop
    if resumeSubtitle(recent[0])<>"Watched · S3 E1" or resumeSubtitle(recent[1])<>"S10 E4 · 9 min left" then stop
    eps=[{id:"tt0387199:3:1",season:3,episode:1},{id:"tt0387199:3:2",season:3,episode:2,released:"2006-06-18T00:00:00Z"}]
    nextEp=nextFromVideos(eps,recent[0].lastEpisode,"2026-12-24T00:00:00Z")
    if nextEp=invalid then stop
    recent[0].lastEpisode=nextEp.id
    if resumeSubtitle(recent[0])<>"Up next · S3 E2" then stop
    if nextFromVideos(eps,nextEp.id,"2026-12-24T00:00:00Z")<>invalid then stop
    if nextFromVideos(eps,eps[0].id,"2006-06-17T12:00:00Z")<>invalid then stop
    recent.shift()
    if resumeEpisode(recent[0])<>"S10 E4" or resumeEpisode(recent[1])<>"" then stop
    if resumeEpisode({type:"series",lastEpisode:"unknown"})<>"" then stop
    if resumeEpisode({type:"series",lastEpisode:"tt:bad:3"})<>"" then stop
    state.pending[entourage._id]={id:entourage._id,video:"tt0387199:3:1",kind:"series",title:"Entourage",at:"2026-12-25T10:02:00Z",seconds:45,duration:1000}
    recent=recentRows(cloudRows(records,state),state)
    if recent.count()<>3 or resumeEpisode(recent[0])<>"S3 E1" then stop
    if state.resumeAt["tt0387199:3:1"]<>45 then stop
    entourage._mtime="2026-12-25T10:03:00.000Z"
    refreshed=recentRows(cloudRows(records,state),state)
    if refreshed[0].finishedVideo<>entourage.state.video_id then stop
    movie.state.timeOffset=960000
    if recentRows(cloudRows(records,state),state).count()<>2 then stop
    entourage.state.timeOffset=0
    entourage.state.timesWatched=1
    if recentRows(cloudRows(records,state),state).count()<>2 then stop
    state.pending={}
    state.resumeAt={}
    cards=cloudRows([archer],state)
    hideCard(state,cards[0])
    if recentRows(cards,state).count()<>0 or state.resumeAt["tt1486217:10:4"]<>930 then stop
    markCard(state,cards[0],"2026-12-25T11:01:00Z")
    pending=state.pending[archer._id]
    if not pending.marked or state.resumeAt[pending.video]<>invalid then stop
    if recentRows(cards,state).count()<>1 then stop
    cards[0].noNext=true
    if recentRows(cards,state).count()<>0 then stop
    completed=cloudProgress(pending,archer)
    if completed.state.timeOffset<>0 or completed.state.flaggedWatched<>1 then stop
    change={id:archer._id,video:"tt1486217:10:3",kind:"series",shared:true,seconds:300,duration:1500,at:"2026-12-25T11:10:00Z"}
    if cloudProgress(change,completed)<>invalid then stop
    change.video="tt1486217:10:4"
    if cloudProgress(change,completed)<>invalid then stop
    change.video="tt1486217:10:5"
    if cloudProgress(change,completed)=invalid then stop
    change.seconds=200
    if cloudProgress(change,completed)<>invalid then stop
    change.shared=false
    if cloudProgress(change,completed)=invalid then stop
    print "PASS dismiss, mark, finale, shared checkpoint ordering and solo replay"
    print "PASS Continue Watching order, labels, completion and pending writes"
end sub
