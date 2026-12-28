' Private QA package only. Two identifiers from the episode regression,
' a silent local clip and an in-memory viewer. Never use a household token.
sub startPlaybackCheck()
    resetAccount()
    m.startup=false
    m.picking=false
    m.picker.visible=false
    m.shown=[]
    m.rows=[]
    m.state={saved:{},resumeAt:{},hidden:{},pending:{},favorite:"",address:"",skipIntros:true,autoNext:true}
    for each n in [2,3]
        m.rows.push({id:"tt0373732:1:"+n.toStr(),type:"series",series:"The Boondocks",season:1,episode:n,title:"Local playback check",label:"Playback check S1 E"+n.toStr(),url:"__SILENT_MOVIE__",format:"mp4",cloud:false})
    end for
    m.qaTimer=m.top.createChild("Timer")
    m.qaTimer.duration=0.5
    m.qaTimer.repeat=true
    m.qaTimer.observeField("fire","playbackCheckTick")
    m.qaPhase=0
    m.qaTicks=0
    m.qaTimer.control="start"
    print "BBTEST start silent episode check"
end sub

sub playbackCheckTick()
    m.qaTicks++
    if m.qaTicks>100
        print "BBTEST fail phase "+m.qaPhase.toStr()
        m.player.control="stop"
        m.qaTimer.control="stop"
        return
    end if
    if m.qaPhase=0
        playItem(m.rows[0])
        m.qaPhase=1
    else if m.qaPhase=1
        if m.starting or m.player.state<>"playing" or m.player.position<1 or m.player.duration<30 then return
        if m.captionsEnabled or not m.player.suppressCaptions or not m.playerBar.visible then return
        print "BBTEST video playing audio "+m.player.audioFormat+" captions suppressed controls visible"
        playerKey("play")
        m.qaPhase=2
    else if m.qaPhase=2
        if m.player.state<>"paused" then return
        playerKey("play")
        m.qaPhase=3
    else if m.qaPhase=3
        if m.player.state<>"playing" then return
        print "BBTEST pause and resume passed"
        m.intro={looked:true,ready:true,marker:{startAt:0,stopAt:12},credits:22}
        dismissControls()
        checkIntro()
        m.qaPhase=4
    else if m.qaPhase=4
        if m.promptKind<>"intro" or not m.episodePrompt.visible or m.player.position>=12 then return
        playerKey("OK")
        m.qaPhase=5
    else if m.qaPhase=5
        if m.player.position<11 then return
        print "BBTEST manual intro button passed"
        seekTo(23)
        m.qaPhase=6
    else if m.qaPhase=6
        if m.promptKind<>"next" or not m.episodePrompt.visible then return
        playerKey("right")
        playerKey("OK")
        if m.nextCancelled<>true or m.episodePrompt.visible then return
        print "BBTEST countdown cancelled"
        m.nextCancelled=false
        checkIntro()
        m.qaPhase=7
    else if m.qaPhase=7
        if m.promptKind<>"next" or not m.episodePrompt.visible then return
        playerKey("OK")
        m.qaPhase=8
    else if m.qaPhase=8
        if m.selected=invalid or m.selected.episode<>3 or m.starting or m.player.state<>"playing" then return
        if m.captionsEnabled or not m.player.suppressCaptions then return
        print "BBTEST PASS next episode playing captions suppressed"
        m.qaTimer.control="stop"
        m.player.control="stop"
    end if
end sub
