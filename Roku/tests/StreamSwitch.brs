' Replay the S1E4 menu switch using the real player logic, a clock and two inert links.
sub persist()
    m.saved=formatJson(m.state)
end sub

sub dismissControls()
end sub

sub syncSearch()
end sub

sub showPlayerMenu(kind as string)
    m.playerMenu.visible=true
end sub

sub showControls(note="" as string)
    m.notice=note
end sub

function testVideo() as object
    return {
        position:0
        state:"buffering"
        duration:0
        availableAudioTracks:[]
        observeField:sub(field,fn)
        end sub
        unobserveField:sub(field)
        end sub
        isSameNode:function(other)
            return other.id=m.id
        end function
    }
end function

sub setUpSwitch()
    m.top={
        setfocus:sub(focused)
        end sub
        findNode:function(id)
            return {
                removeChild:sub(child)
                end sub
                createChild:function(kind)
                    return testVideo()
                end function
            }
        end function
    }
    m.state={resumeAt:{},sourceHistory:[],skipIntros:false}
    m.selected={type:"series",id:"tt0373732:1:4",showId:"tt0373732",series:"The Boondocks",label:"S1 E4",cloud:true}
    m.streams=[{format:"mkv",url:"https://video.invalid/first",scope:"episode",family:"first"},{format:"mp4",url:"https://video.invalid/second",scope:"episode",family:"second"}]
    m.streamPos=0
    m.starting=false
    m.token=""
    m.player=testVideo()
    m.player.position=145
    m.player.duration=1300
    m.player.state="playing"
    m.player.audioFormat="aac"
    m.player.currentAudioTrack="1"
    m.rejected={}
    m.loadingVideo={}
    m.loadTitle={}
    m.loadHint={}
    m.browse={}
    m.startTimeout={}
    m.checkpoint={}
    m.introTick={}
    m.checkAudio={}
    m.playerMenu={visible:true}
    m.heldArrow={}
    m.fallback=invalid
    m.previousStream=invalid
    m.returnNote=""
    rememberSource("good")
end sub

sub Main()
    setUpSwitch()
    selectStream(1)
    if m.streamPos<>1 or m.player.content.playStart<>145 or m.state.sourceHistory[0].good<>true
        print "FAIL working source demoted before alternate started"
        stop
    end if
    startupTimeout()
    if m.streamPos<>0 or m.player.content.playStart<>145 or m.playerMenu.visible then stop
    if orderByPlayback(m.streams,m.state.sourceHistory,2)[0].family<>"first" then stop
    if m.rejected["1"]<>"Timed out" then stop
    ' A second failure must not bounce between two failed links.
    startupTimeout()
    if not m.playerMenu.visible or m.streamPos<>0 then stop
    setUpSwitch()
    m.streams[1].family="first"
    selectStream(1)
    m.player.state="error"
    m.player.errorInfo={category:"http",errcode:-81,dbgmsg:"https://video.invalid/private"}
    event={
        player:m.player
        getRoSGNode:function()
            return m.player
        end function
        getData:function()
            return "error"
        end function
    }
    videoState(event)
    if m.streamPos<>0 or m.rejected["1"]<>"Stream request failed (-81)" then stop
    if m.state.sourceHistory.count()<>1 or not m.state.sourceHistory[0].good then stop
    if playbackFailure({category:"mediaerror"},-3)<>"Media error (-3)" then stop
    if playbackFailure(invalid,0)<>"Player error" then stop
    if playbackFailure({category:"drm",dbgmsg:"private"},invalid)<>"Playback protection error" then stop
    setUpSwitch()
    selectStream(1)
    m.player.state="playing"
    m.player.audioFormat="none"
    verifyAudio()
    if m.streamPos<>0 or m.rejected["1"]<>"No playable audio" then stop
    m.player.position=145
    m.player.state="playing"
    acceptChoice()
    if m.starting or m.playerMenu.visible or m.notice="" then stop
    setUpSwitch()
    selectStream(1)
    m.player.state="playing"
    m.player.position=145
    m.player.duration=1300
    m.player.audioFormat="aac"
    m.player.currentAudioTrack="1"
    acceptChoice()
    m.player.position=160
    playbackCheckpoint()
    if m.previousStream<>invalid or m.streamPos<>1 or m.state.sourceHistory[0].family<>"second" or not m.state.sourceHistory[0].good then stop
    rememberLanguage(m.state,m.selected,"Audio","eng")
    rememberLanguage(m.state,m.selected,"Subtitles","fra")
    tracks=[{language:"fra",track:"1"},{language:"eng",track:"3"}]
    if preferredTrack(tracks,languageFor(m.state,m.selected,"Audio"))<>"3" then stop
    if languageFor(m.state,m.selected,"Subtitles")<>"fra" or languageFor({},m.selected,"Audio")<>"" then stop
    if languageFor(m.state,{type:"series",showId:"tt1486217"},"Audio")<>"" then stop
    if preferredTrack(tracks,"spa")<>invalid then stop
    if preferredTrack(invalid,"eng")<>invalid then stop
    print "PASS episode source switch, timed return, retry limit and confirmed replacement"
end sub
