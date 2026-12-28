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
    m.hideControls.control="stop"
    m.clockTick.control="stop"
    m.playerBar.visible=false
    m.playerZone="buttons"
    m.actionIndex=0
    m.skipIndex=0
end sub

sub refreshClock()
    if not m.playerBar.visible or m.selected=invalid or m.selected.type="live" then return
    progress=m.player.position
    total=m.player.duration
    m.elapsed.text=timeLabel(progress)
    m.remainingTime.text=""
    m.played.width=0
    if total>0
        m.remainingTime.text="-"+timeLabel(total-progress)
        if progress>=0 and progress<=total then m.played.width=1748*progress/total
    end if
end sub

function skipDestination() as dynamic
    if m.introDismissed=true or m.state.skipIntros=false then return invalid
    return introTarget(m.intro,m.player.position,m.player.duration)
end function

function skipTitle() as string
    if m.intro.marker=invalid then return "Skip Intro · 85s"
    return "Skip Intro"
end function

sub skipOpening()
    destination=skipDestination()
    if destination<>invalid then seekTo(destination)
end sub

sub drawNextButtons()
    clearGroup(m.nextButtons)
    pill(m.nextButtons,0,0,246,64,"Play Now",not m.cancelFocus,"Surface","play.fill")
    pill(m.nextButtons,262,0,198,64,"Cancel",m.cancelFocus,"Surface")
end sub

sub drawNextCard()
    item=m.nextItem
    title="S"+item.season.toStr()+" E"+item.episode.toStr()
    if validLabel(item.episodeName)
        title+=" · "+item.episodeName
    else if validLabel(item.title)
        title+=" · "+item.title
    end if
    panel=groupAt(m.episodePrompt,1316,592)
    picture(panel,"pkg:/images/Menu.png",0,0,508,416)
    if validLabel(item.poster)
        picture(panel,item.poster,24,20,460,192,"scaleToZoom")
        picture(panel,"pkg:/images/PlayerFade.png",24,20,460,192)
    end if
    capsule(panel,286,36,182,44,"Surface")
    m.countLabel=words(panel,"",286,36,182,44,20,"Strong","0xffffffff","center")
    words(panel,"UP NEXT",24,208,460,36,20,"Strong","0xd6d9e0ff")
    words(panel,title,24,244,460,72,26,"Strong","0xffffffff","left",2)
    m.nextButtons=groupAt(panel,24,328)
    m.cancelFocus=false
    m.ticksLeft=20
    drawNextButtons()
end sub

' Called by the half-second player timer. Keep the still and the focused
' buttons mounted. Only the countdown label changes during playback.
sub updateEpisodePrompt()
    if m.playerMenu.visible or m.switcher.visible then return
    kind=""
    if m.atEpisodeEnd=true
        kind="next"
    else if m.nextItem<>invalid and m.nextCancelled<>true
        if m.player.position>=creditsAt(m.player.duration,m.intro.credits) then kind="next"
    end if
    if kind="next"
        if m.playerBar.visible then dismissControls()
        if m.promptKind<>"next"
            clearGroup(m.episodePrompt)
            drawNextCard()
        else if m.episodePrompt.visible and m.atEpisodeEnd=true and m.state.autoNext<>false
            m.ticksLeft--
        end if
        if m.ticksLeft<=0
            finishEpisode()
            return
        end if
        label="Up Next"
        if m.player.state="paused" then label="Paused"
        if m.atEpisodeEnd=true and m.state.autoNext<>false then label="Playing in "+int((m.ticksLeft+1)/2).toStr()
        if m.countLabel.text<>label then m.countLabel.text=label
    else
        available=skipDestination()<>invalid
        if m.playerBar.visible
            if available<>m.hasSkip then showControls()
        else if available
            kind="intro"
            if m.promptKind<>kind
                clearGroup(m.episodePrompt)
                pill(m.episodePrompt,96,944,270,64,skipTitle(),true,"Surface","next")
            end if
        end if
    end if
    m.promptKind=kind
    m.episodePrompt.visible=kind<>""
end sub

function episodeKey(key as string) as boolean
    if not m.episodePrompt.visible then return false
    if m.promptKind="next"
        if key="left" or key="right"
            m.cancelFocus=key="right"
            drawNextButtons()
        else if key="back" or (key="OK" and m.cancelFocus)
            m.nextCancelled=true
            if m.atEpisodeEnd=true then finishEpisode()
            m.episodePrompt.visible=false
            m.promptKind=""
        else if key="OK"
            finishEpisode(true)
        else
            return key="up" or key="down"
        end if
        return true
    end if
    if key="OK"
        skipOpening()
        return true
    else if key="down" or key="back"
        m.introDismissed=true
        m.episodePrompt.visible=false
        m.promptKind=""
        return true
    end if
    return false
end function

sub showControls(note="" as string)
    if m.selected=invalid or m.starting or m.switcher.visible or m.playerMenu.visible then return
    if m.episodePrompt.visible and m.promptKind="next"
        if m.player.state<>"playing" then m.countLabel.text="Paused"
        return
    end if
    m.episodePrompt.visible=false
    focused=""
    if m.playerBar.visible and m.commands<>invalid then focused=m.commands[m.actionIndex]
    m.hideControls.control="stop"
    clearGroup(m.nowPlaying)
    clearGroup(m.actions)
    live=m.selected.type="live"
    title=m.selected.title
    eyebrow=""
    if live
        eyebrow="LIVE"
    else if m.selected.type="series" and validLabel(m.selected.series)
        title=m.selected.series
        eyebrow="S"+m.selected.season.toStr()+" · E"+m.selected.episode.toStr()
        if validLabel(m.selected.episodeName)
            eyebrow+="  "+m.selected.episodeName
        else if m.selected.cloud<>true
            eyebrow+="  "+m.selected.title
        end if
    end if
    if m.partner<>invalid
        if eyebrow<>"" then eyebrow+="   ·   "
        eyebrow+=m.profiles[m.profileIndex]+" + "+m.people[m.partner.idx].name
    end if
    yy=0
    if live then yy=78
    words(m.nowPlaying,eyebrow,86,186+yy,1512,36,23,"Strong","0xd6d9e0ff")
    words(m.nowPlaying,title,86,226+yy,1512,66,53,"Display")
    m.durationBar.visible=not live
    m.played.visible=not live
    if not live
        pill(m.nowPlaying,1682,226,68,68,"",m.playerZone="skip" and m.skipIndex=0,"Round","back10")
        pill(m.nowPlaying,1766,226,68,68,"",m.playerZone="skip" and m.skipIndex=1,"Round","forward30")
        m.elapsed=words(m.nowPlaying,"",86,334,432,36,22,"Strong")
        m.remainingTime=words(m.nowPlaying,"",1402,334,432,36,22,"Text","0xa6abb8ff","right")
        m.durationBar.height=7
        m.played.color=m.accent
        if m.playerZone="bar"
            m.durationBar.height=12
            m.played.color="0xffffffff"
        end if
        m.played.height=m.durationBar.height
    end if
    m.playerBar.visible=true
    refreshClock()
    m.clockTick.control="start"
    primary="Pause"
    icon="pause"
    if m.player.state="paused"
        primary="Play"
        icon="play.fill"
    end if
    m.commands=["toggle","streams","tracks"]
    labels=[primary,"Streams","Audio & Subtitles"]
    icons=[icon,"streams","subtitles"]
    widths=[174,208,312]
    m.hasSkip=skipDestination()<>invalid
    if m.hasSkip
        m.commands=["toggle","intro","streams","tracks"]
        labels=[primary,skipTitle(),"Streams","Audio & Subtitles"]
        icons=[icon,"next","streams","subtitles"]
        widths=[174,270,208,312]
    end if
    if m.episodeChoices<>invalid and m.episodeChoices.count()>0 and not live
        m.commands.push("episodes")
        labels.push("Episodes")
        icons.push("streams")
        widths.push(208)
    end if
    if m.nextItem<>invalid and not live
        m.commands.push("next")
        labels.push("Next Episode")
        icons.push("next")
        widths.push(270)
    end if
    if not live
        m.commands.push("restart")
        labels.push("Start Over")
        icons.push("back10")
        widths.push(208)
    end if
    ' Keep focus on the same action when a late marker adds or removes Skip.
    if focused<>""
        m.actionIndex=0
        for i=0 to m.commands.count()-1
            if m.commands[i]=focused then m.actionIndex=i
        end for
    end if
    m.actionIndex=bounded(m.actionIndex,m.commands.count())
    x=86
    for i=0 to m.commands.count()-1
        pill(m.actions,x,388,widths[i],64,labels[i],m.playerZone="buttons" and m.actionIndex=i,"Surface",icons[i])
        x+=widths[i]+16
    end for
    if note=""
        note="Source "+(m.streamPos+1).toStr()+" of "+m.streams.count().toStr()
        fmt=m.player.audioFormat
        if validLabel(fmt) and fmt<>"none" then note+=" · "+ucase(fmt)
        if m.streams[m.streamPos].format<>invalid then note+=" · "+ucase(m.streams[m.streamPos].format)
        if m.playerZone="skip"
            note="Back 10 seconds"
            if m.skipIndex=1 then note="Forward 10 seconds"
        end if
        if m.player.state="buffering" then note="Buffering…"
    end if
    if x<1600 then words(m.actions,note,x,388,1834-x,64,20,"Text","0xa6abb8ff","right")
    if m.player.state="playing" then m.hideControls.control="start"
end sub

function togglePlayback() as boolean
    if m.starting then return false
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
    ' A deliberate seek or replay takes priority, even during a marker lookup.
    m.introDismissed=true
    m.episodePrompt.visible=false
    m.promptKind=""
    m.samplePosition=seconds
    m.player.seek = seconds
    showControls("Seeking to "+timeLabel(seconds))
    return result
end function

function playerKey(key as string) as boolean
    if m.playerMenu.visible then return menuKey(key)
    if episodeKey(key) then return true
    if key="back"
        if m.playerBar.visible and m.player.state="playing"
            dismissControls()
        else
            savePosition()
            leaveVideo()
        end if
        return true
    end if
    if m.starting then return true
    if key="options"
        showPlayerMenu("streams")
        return true
    end if
    live=m.selected.type="live"
    if key="play"
        m.playerZone="buttons"
        m.actionIndex=0
        togglePlayback()
    else if key="fastforward" or key="rewind" or key="replay" or key="instantreplay"
        delta=-10
        if key="fastforward" then delta=10
        seekTo(m.player.position+delta)
    else if key="down" and live
        m.pins=shelfItems(m.rows,"Pinned","",m.state)
        if m.pins.count()>0
            m.choice=0
            showPin()
        else
            showControls()
        end if
    else if not m.playerBar.visible
        if key="OK"
            togglePlayback()
        else if (key="left" or key="right") and not live
            m.playerZone="bar"
            n=10
            if key="left" then n=-10
            seekTo(m.player.position+n)
        else
            showControls()
        end if
    else if key="up" or key="down"
        if not live
            if key="up"
                if m.playerZone="bar"
                    m.playerZone="skip"
                else if m.playerZone="buttons"
                    m.playerZone="bar"
                end if
            else if m.playerZone="skip"
                m.playerZone="bar"
            else
                m.playerZone="buttons"
            end if
        end if
        showControls()
    else if key="left" or key="right"
        dx=1
        if key="left" then dx=-1
        if m.playerZone="bar"
            seekTo(m.player.position+dx*10)
        else
            if m.playerZone="skip"
                m.skipIndex=bounded(m.skipIndex+dx,2)
            else
                m.actionIndex=bounded(m.actionIndex+dx,m.commands.count())
            end if
            showControls()
        end if
    else if key="OK"
        if m.playerZone="skip"
            delta=-10
            if m.skipIndex=1 then delta=10
            seekTo(m.player.position+delta)
        else if m.playerZone="bar" or m.actionIndex=0
            togglePlayback()
        else
            command=m.commands[m.actionIndex]
            if command="intro"
                skipOpening()
            else if command="restart"
                m.player.seek=0
                if m.player.state="paused" then m.player.control="resume"
                showControls()
            else if command="next"
                nextRow=m.nextItem
                savePosition()
                leaveVideo()
                if nextRow<>invalid then choose(nextRow)
            else
                showPlayerMenu(command)
            end if
        end if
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
        seconds=10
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
