sub persist()
end sub

sub choose(row as object)
    m.chosen=row.id
end sub

sub loadUpcoming()
end sub

sub prompt(kind as string)
    m.prompted=kind
end sub

sub episodeScene()
    m.state={resumeAt:{},autoNext:true,skipIntros:true}
    m.player={state:"playing",position:3,duration:1270,audioFormat:"aac"}
    m.top={setFocus:sub(active)
    end sub}
    m.selected={type:"series",cloud:true,series:"The Boondocks",id:"tt0373732:1:2",season:1,episode:2}
    m.nextItem={id:"tt0373732:1:3",season:1,episode:3}
    m.token=""
    m.chosen=""
    m.prompted=""
    m.fonts={}
    m.shown=[]
    m.picking=true
    m.starting=false
    m.streamPos=0
    m.streams=[{format:"mp4"}]
    m.nextCancelled=false
    m.atEpisodeEnd=false
    m.introDismissed=false
    m.promptKind=""
    m.intro={ready:true,looked:true,marker:{startAt:0,stopAt:31.963},credits:1245.104}
    for each id in ["playerBar","actions","nowPlaying","durationBar","played","episodePrompt","playerMenu","switcher","hideControls","clockTick","checkAudio","checkpoint","loadingVideo","browse","introTick","heldArrow","startTimeout"]
        m[id]=testNode(id)
        m[id].visible=false
    end for
    dismissControls()
end sub

sub Main()
    episodeScene()
    checkIntro()
    m.player.position=12
    checkIntro()
    if m.player.seek<>invalid or not m.episodePrompt.visible or m.promptKind<>"intro" then stop
    playerKey("OK")
    if abs(m.player.seek-31.963)>0.01 or not m.playerBar.visible then stop
    m.player.position=1220
    checkIntro()
    if m.episodePrompt.visible then stop
    m.player.position=1246
    checkIntro()
    if not m.episodePrompt.visible or m.playerBar.visible or m.countLabel.text<>"Up Next" then stop
    m.player.state="paused"
    for i=1 to 24
        checkIntro()
    end for
    if m.ticksLeft<>20 or m.countLabel.text<>"Paused" then stop
    m.player.state="playing"
    playerKey("right")
    playerKey("OK")
    checkIntro()
    if m.episodePrompt.visible or not m.nextCancelled then stop
    finishEpisode()
    if m.chosen<>"" or m.prompted<>"" then stop
    episodeScene()
    checkIntro()
    playerKey("down")
    checkIntro()
    if m.player.seek<>invalid or m.episodePrompt.visible then stop
    m.player.position=1250
    checkIntro()
    playerKey("OK")
    if m.chosen<>"tt0373732:1:3" then stop
    episodeScene()
    m.intro.ready=false
    showControls()
    playerKey("right")
    m.intro.ready=true
    checkIntro()
    if m.commands[m.actionIndex]<>"streams" then stop
    playerKey("left")
    playerKey("OK")
    if abs(m.player.seek-31.963)>0.01 then stop
    m.player.position=1246
    checkIntro()
    for i=1 to 24
        checkIntro()
    end for
    if m.chosen<>"" or m.ticksLeft<>20 then stop
    m.player.state="finished"
    beginEpisodeEnd()
    if m.countLabel.text<>"Playing in 10" then stop
    for i=1 to 19
        checkIntro()
    end for
    if m.chosen<>"" or m.countLabel.text<>"Playing in 1" then stop
    checkIntro()
    if m.chosen<>"tt0373732:1:3" then stop
    episodeScene()
    m.state.autoNext=false
    m.player.position=1250
    checkIntro()
    if not m.episodePrompt.visible then stop
    m.player.state="finished"
    beginEpisodeEnd()
    for i=1 to 24
        checkIntro()
    end for
    if m.chosen<>"" or m.prompted<>"" then stop
    playerKey("OK")
    if m.chosen<>"tt0373732:1:3" then stop
    print "PASS episode controls, intro confirmation, focus, dismissal, pause, cancel through EOF, play now and ten-second countdown"
end sub
