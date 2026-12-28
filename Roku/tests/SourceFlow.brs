' Keep device state and cloud writes in memory for this two-episode replay.
sub persist()
    m.disk = formatJson(m.state)
end sub

sub sendProgress()
    m.sent = formatJson(m.state.pending)
end sub

sub persistPartner()
    m.otherDisk=formatJson(m.partner.state)
end sub

sub sendPartnerProgress()
    m.secondSend=formatJson(m.partner.writes)
end sub

sub Main()
    m.selected={id:"tt1486217:10:4",showId:"tt1486217",type:"series",series:"Archer",title:"Episode 4",cloud:true}
    m.streamPos=0
    m.starting=false
    m.state={resumeAt:{},pending:{}}
    m.token="offline"
    m.learnedChoice=false
    m.player={state:"playing",position:915,duration:1500,audioFormat:"none",currentAudioTrack:""}
    m.samplePosition=900
    first={url:"https://video.invalid/a?exp=111",providerNumber:1,providerIdentity:"studio-A",title:"1080p English AAC",behaviorHints:{bingeGroup:"group1"}}
    second={url:"https://video.invalid/b?exp=222",providerNumber:2,providerIdentity:"studio-B",title:"1080p English AC3",behaviorHints:{bingeGroup:"group2"}}
    m.streams=rankedSources(m.selected,[first,second],true,invalid)
    if m.streams[0].url<>first.url then stop
    playbackCheckpoint()
    if m.learnedChoice then stop
    rememberSource("silent")
    m.streamPos=1
    m.player.position=930
    m.player.audioFormat="ac3"
    m.player.currentAudioTrack="3"
    playbackCheckpoint()
    reloaded=parseJson(m.disk)
    if not m.learnedChoice or reloaded.sourceHistory.count()<>2 then stop
    if reloaded.resumeAt[m.selected.id]<>930 or parseJson(m.sent)[m.selected.showId].seconds<>930 then stop
    if instr(1,m.sent,"sourceHistory")>0 or instr(1,m.disk,"https://")>0 or instr(1,m.disk,"studio-B")>0 then stop

    record=cloudProgress(parseJson(m.sent)[m.selected.showId],invalid)
    previous={_id:"tt1486217",name:"Archer",type:"series",_mtime:"2020-10-10T12:00:00Z",state:{timeoffset:450000,lastwatched:"2020-10-10T12:00:00Z",other:"keep"}}
    repaired=cloudProgress(parseJson(m.sent)[m.selected.showId],previous)
    if repaired.state.other<>"keep" then stop
    print "RESUME "+formatJson([record,repaired])
    first.url="https://video.invalid/d?exp=333"
    second.url="https://video.invalid/e?exp=444"
    second.providerNumber=1
    first.providerNumber=2
    m.selected.id="tt1486217:10:5"
    third={url:"https://video.invalid/f",providerNumber:3,providerIdentity:"studio-C",title:"1080p English AAC"}
    offers=[third,first,second]
    m.streams=rankedSources(m.selected,offers,true,reloaded.sourceHistory)
    if m.streams.count()<>3 or m.streams[0].url<>second.url or m.streams[2].url<>first.url then stop
    if rankedSources(m.selected,offers,true,invalid)[0].url<>third.url then stop
    if rankedSources({type:"movie",id:"tt0053604"},offers,true,reloaded.sourceHistory)[0].url<>third.url then stop
    if rankedSources({type:"live"},[first,second],true,reloaded.sourceHistory)[0].url<>first.url then stop
    m.streamPos=0
    rememberSource("switched")
    if rankedSources(m.selected,offers,true,parseJson(m.disk).sourceHistory)[0].url<>third.url then stop
    if validPair({id:"one"},{id:"one"},"a","b") or validPair({id:"one"},{id:"two"},"a","a") then stop
    if not validPair({id:"one"},{id:"two"},"a","b") then stop
    m.key="primary"
    m.partner={key:"second",token:"consider-local-only",writes:{},state:{saved:{nhl:true},resumeAt:{},pending:{},homeMode:"Shows"}}
    m.state.saved={nfl:true}
    m.state.homeMode="Football"
    m.selected={id:"tt0373732:1:2",showId:"tt0373732",type:"series",series:"The Boondocks",title:"The Trial of R. Kelly",cloud:true}
    m.player.position=64
    m.player.duration=1276
    later={id:"tt0373732",video:"tt0373732:1:4",seconds:700,duration:1276}
    rememberViewerPosition(m.state,later)
    savePosition()
    if m.state.pending["tt0373732"]<>invalid or m.partner.writes["tt0373732"].seconds<>64 then stop
    m.state.places=[]
    rememberViewerPosition(m.partner.state,later)
    m.player.position=121
    savePosition()
    if m.state.pending["tt0373732"].seconds<>121 or m.partner.writes["tt0373732"].seconds<>64 then stop
    m.partner.state.places=[]
    m.state.places=[]
    m.state.pending={}
    m.state.resumeAt={}
    m.player.position=64
    print "PASS either viewer can advance without rewinding the other"
    savePosition()
    firstChange=parseJson(m.secondSend)[m.selected.showId]
    if firstChange.seconds<>64 or firstChange.video<>m.selected.id or parseJson(m.sent)[m.selected.showId].seconds<>64 then stop
    stored=parseJson(m.otherDisk)
    if stored.saved.nhl<>true or stored.saved.nfl<>invalid or stored.homeMode<>"Shows" or stored.token<>invalid or stored.sourceHistory<>invalid then stop
    if parseJson(m.disk).saved.nhl<>invalid or parseJson(m.disk).homeMode<>"Football" then stop
    m.player.position=0
    savePosition(true)
    if confirmPartnerProgress(m.partner,firstChange) then stop
    newer=m.partner.writes[m.selected.showId]
    if newer.seconds<>1276 or m.partner.state.resumeAt[m.selected.id]<>invalid then stop
    if not confirmPartnerProgress(m.partner,newer) or m.partner.state.pending.count()<>0 then stop
    m.selected.id="tt0373732:1:3"
    m.player.position=41
    savePosition()
    after=parseJson(m.otherDisk)
    if after.resumeAt[m.selected.id]<>41 or after.pending[m.selected.showId].video<>m.selected.id then stop
    ' After a switch the next solo checkpoint must never leak to the previous viewer.
    m.partner=invalid
    m.player.position=140
    savePosition()
    if parseJson(m.otherDisk).resumeAt[m.selected.id]<>41 or parseJson(m.disk).resumeAt[m.selected.id]<>140 then stop
    print "PASS two isolated histories, stale acknowledgement, end, auto next and solo switch"
    print "PASS Roku playback flow"
end sub
