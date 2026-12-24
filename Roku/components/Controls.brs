' Route both remote and Roku Voice through the same transport operations.
function timeLabel(seconds as float) as string
    t = int(seconds)
    if t<0 then t=0
    mins = int(t/60)
    label = mins.toStr()
    if mins>=60 then label = int(mins/60).toStr()+":"+right("0"+(mins mod 60).toStr(),2)
    return label+":"+right("0"+(t mod 60).toStr(),2)
end function

sub dismissControls()
    m.hideControls.control = "stop"
    m.clockTick.control = "stop"
    m.playerBar.visible = false
    m.actionIndex = 0
end sub

sub refreshClock()
    if not m.playerBar.visible or m.selected=invalid then return
    progress = m.player.position
    total = m.player.duration
    m.played.width = 0
    if m.selected.type="live"
        m.elapsed.text = "LIVE"
    else if total>0
        m.elapsed.text = timeLabel(progress)+"   /   "+timeLabel(total)
        if progress>=0 and progress<=total then m.played.width = 1728*progress/total
    else
        m.elapsed.text = timeLabel(progress)
    end if
end sub

sub showControls(note="" as string)
    if m.selected=invalid or m.switcher.visible then return
    m.hideControls.control="stop"
    clearGroup(m.nowPlaying)
    clearGroup(m.actions)
    title = m.selected.label
    if m.selected.type="series" and validLabel(m.selected.series) and m.selected.cloud=true
        title = m.selected.series+"    "+title
    end if
    words(m.nowPlaying,title,96,24,1300,64,33,"Strong")
    m.elapsed = words(m.nowPlaying,"",1400,24,424,64,27,"Strong","0xffffffff","right")
    m.playerBar.visible = true
    refreshClock()
    m.clockTick.control = "start"
    paused = m.player.state="paused"
    primary = "Pause"
    if paused then primary = "Play"
    if m.starting or m.player.state="buffering" then primary = "Loading…"
    m.commands = ["toggle"]
    labels = [primary]
    if m.selected.type<>"live"
        m.commands.push("startover")
        labels.push("Start over")
    end if
    tracks = m.player.availableAudioTracks
    if tracks.count()>1
        m.commands.push("audio")
        label = "Audio"
        for each track in tracks
            if track.track=m.player.currentAudioTrack and validLabel(track.language) then label+=" · "+ucase(track.language)
        end for
        labels.push(label)
    end if
    if m.alternates.count()>0
        m.commands.push("source")
        labels.push("Switch source")
    end if
    m.actionIndex = bounded(m.actionIndex,m.commands.count())
    for i=0 to labels.count()-1
        pill(m.actions,96+i*222,152,206,64,labels[i],m.actionIndex=i)
    end for
    if note=""
        note="Left / Right   10s     ·     Down   Controls"
        if m.selected.type="live" then note="Down   Pinned channels"
        if m.actionMode then note="Left / Right   Choose     ·     OK   Select     ·     Up   Return"
    end if
    words(m.actions,note,996,152,828,64,22,"Text","0xc2c4ccff","right")
    if not paused and not m.starting and not m.actionMode then m.hideControls.control="start"
end sub

function togglePlayback() as boolean
    if m.player.state="playing"
        m.player.control="pause"
    else if m.player.state="paused"
        m.player.control="resume"
    else
        showControls("Waiting for playback")
        return false
    end if
    return true
end function

function seekTo(seconds as float) as string
    if m.selected.type="live"
        showControls("Live stream")
        return "error.live"
    end if
    if m.starting or m.player.duration<=0 then return "error.generic"
    result="success"
    if seconds<0
        seconds=0
        result="success.seek-start"
    else if seconds>=m.player.duration
        seconds=int(m.player.duration)-1
        if seconds<0 then seconds=0
        result="success.seek-end"
    end if
    m.player.seek = seconds
    showControls("Seeking to "+timeLabel(seconds))
    return result
end function

sub cycleAudio()
    tracks=m.player.availableAudioTracks
    if tracks.count()<2 then return
    nextTrack=0
    for i=0 to tracks.count()-1
        if tracks[i].track=m.player.currentAudioTrack then nextTrack=(i+1) mod tracks.count()
    end for
    track=tracks[nextTrack]
    m.player.audioTrack=track.track
    label="Audio "+(nextTrack+1).toStr()+" of "+tracks.count().toStr()
    if validLabel(track.language) then label+=" · "+ucase(track.language)
    showControls(label)
end sub

sub verifyAudio()
    if m.selected=invalid or m.player.state<>"playing" or m.audioChecked then return
    m.audioChecked=true
    if validLabel(m.player.currentAudioTrack) or m.player.availableAudioTracks.count()>0 then return
    format=m.player.audioFormat
    if validLabel(format) and lcase(format)<>"none" then return
    if m.selected.type="live" then return
    if m.alternates.count()>0
        switchSource(true)
    else
        showControls("No audio track detected")
    end if
end sub

sub switchSource(automatic as boolean)
    if m.alternates.count()=0 then return
    if m.selected.type<>"live" and not m.starting then m.retryAt=int(m.player.position)
    m.starting=true
    failedChoice()
    if automatic then showControls("No audio detected · Trying another source")
end sub

function playerKey(key as string) as boolean
    if key="back"
        if m.actionMode
            m.actionMode=false
            dismissControls()
        else
            savePosition()
            leaveVideo()
        end if
    else if key="play" or (key="OK" and not m.actionMode)
        m.actionMode=false
        m.actionIndex=0
        togglePlayback()
    else if key="down" or key="up"
        if key="down" and m.selected.type="live"
            m.pins = shelfItems(m.rows,"Pinned","",m.state)
            if m.pins.count()>0
                m.choice=0
                showPin()
                return true
            end if
        end if
        m.actionMode=key="down"
        m.actionIndex=0
        if m.actionMode and m.commands.count()>1 then m.actionIndex=1
        showControls()
    else if m.actionMode and (key="left" or key="right")
        stepBy=1
        if key="left" then stepBy=-1
        m.actionIndex=bounded(m.actionIndex+stepBy,m.commands.count())
        showControls()
    else if m.actionMode and key="OK"
        command=m.commands[m.actionIndex]
        m.actionMode=false
        m.actionIndex=0
        if command="toggle" then togglePlayback()
        if command="startover" then seekTo(0)
        if command="source" then switchSource(false)
        if command="audio" then cycleAudio()
    else if key="left" or key="right" or key="instantreplay" or key="replay" or key="fastforward" or key="rewind"
        delta=10
        if key="fastforward" or key="rewind" then delta=30
        if key<>"right" and key<>"fastforward" then delta=-delta
        seekTo(m.player.position+delta)
    else
        return false
    end if
    return true
end function

function handleTransport(evt as object) as object
    if m.selected=invalid or not m.player.visible then return {status:"unhandled"}
    cmd=evt.command
    status="success"
    if cmd="pause" or cmd="play" or cmd="resume"
        if cmd="pause" and m.player.state="paused" then return {status:status}
        if cmd<>"pause" and m.player.state="playing" then return {status:status}
        if not togglePlayback() then status="error.generic"
    else if cmd="stop"
        savePosition()
        leaveVideo()
    else if cmd="startover"
        status=seekTo(0)
    else if cmd="seek" or cmd="forward" or cmd="rewind" or cmd="replay"
        seconds=30
        if cmd="replay" then seconds=10
        if cmd="seek"
            if evt.duration=invalid then return {status:"error.generic"}
            seconds=val(evt.duration.toStr())
            if seconds<=0 then return {status:"error.generic"}
        end if
        if cmd="rewind" or cmd="replay" or evt.direction="backward" then seconds=-seconds
        status=seekTo(m.player.position+seconds)
    else
        status="unhandled"
    end if
    return {status:status}
end function
