' Only show sanitized stream metadata. Track changes apply to this video.
sub showPlayerMenu(kind as string)
    m.hideControls.control="stop"
    m.episodePrompt.visible=false
    m.playerMenu.visible=true
    m.menuKind=kind
    m.menuIndex=0
    m.items=[]
    if kind="episodes"
        m.menuTitle="Episodes"
        m.menuHint="Choose an episode"
        for each episode in m.episodeChoices
            m.items.push({title:resumeEpisode(episode),info:episode.label,kind:"episode",target:episode})
        end for
    else if kind="streams"
        m.menuTitle="Choose a stream"
        m.menuHint=m.streams.count().toStr()+" sources"
        if m.streams.count()=1 then m.menuHint="1 source"
        if m.starting then m.menuHint="Couldn’t start playback. Choose a source or press Back."
        for i=0 to m.streams.count()-1
            entry=m.streams[i]
            status="Direct feed"
            if entry.providerNumber<>invalid then status="Provider "+entry.providerNumber.toStr()
            if validLabel(entry.audioHint) then status+=" · "+entry.audioHint
            if i=m.streamPos and not m.starting
                status="Playing · "+ucase(m.player.audioFormat)+" · "+status
                m.menuIndex=i
            end if
            if m.rejected[i.toStr()]<>invalid then status=m.rejected[i.toStr()]
            m.items.push({title:"Source "+(i+1).toStr()+" · "+entry.label,info:status,kind:"source"})
        end for
    else
        m.menuTitle="Audio & Subtitles"
        m.menuHint="Switch streams if the picture itself contains captions."
        addTracks(m.player.availableAudioTracks,m.player.currentAudioTrack,"Audio")
        selected=""
        mode="Subtitles · Off"
        info="OK to use Roku captions for this video"
        if m.captionsEnabled=true
            selected=m.player.currentSubtitleTrack
            mode="Subtitles · Roku setting"
            info="OK to turn off for this video"
        end if
        m.menuIndex=m.items.count()
        m.items.push({title:mode,info:info,kind:"captionMode"})
        addTracks(m.player.availableSubtitleTracks,selected,"Subtitles")
    end if
    paintMenu()
end sub

sub addTracks(tracks as dynamic, current as dynamic, kind as string)
    if type(tracks)<>"roArray" then tracks=[]
    if tracks.count()=0
        info="No selectable tracks"
        if kind="Audio" and validLabel(m.player.audioFormat) then info=ucase(m.player.audioFormat)
        m.items.push({title:kind,info:info,kind:"info"})
        return
    end if
    for i=0 to tracks.count()-1
        track=tracks[i]
        name="Track "+(i+1).toStr()
        if validLabel(track.language) and track.language<>"und" then name=ucase(track.language)
        if name="RUS" then name="Russian"
        if name="UKR" then name="Ukrainian"
        if name="ENG" or name="EN" then name="English"
        if name="ITA" or name="IT" then name="Italian"
        if name="FRA" or name="FRE" or name="FR" then name="French"
        if name="SPA" or name="ES" then name="Spanish"
        if name="JPN" or name="JA" then name="Japanese"
        if validLabel(track.description) and track.description<>"und" then name=track.description
        info="Track "+(i+1).toStr()+" of "+tracks.count().toStr()
        id=track.track
        if kind="Subtitles" then id=subtitleID(track)
        if validLabel(id) and current=id
            info="Selected · "+info
            if kind="Audio"
                info+=" · "+ucase(m.player.audioFormat)
                m.menuIndex=m.items.count()
            end if
        end if
        if validLabel(track.language) and languageFor(m.state,m.selected,kind)=lcase(track.language) then info+=" · Preferred"
        if validLabel(id) then m.items.push({title:kind+" · "+name,info:info,kind:kind,track:id,locale:track.language})
    end for
end sub

sub paintMenu()
    clearGroup(m.menuRows)
    words(m.menuRows,m.menuTitle,36,20,832,54,33,"Strong")
    words(m.menuRows,m.menuHint,36,72,832,36,22,"Text","0xa6abb8ff")
    first=bounded(m.menuIndex-2,m.items.count()-5)
    for i=first to m.items.count()-1
        if i>=first+6 then exit for
        row=m.items[i]
        yy=112+(i-first)*94
        bg="MenuRow"
        ink="0xffffffff"
        secondary="0xa6abb8ff"
        if i=m.menuIndex
            bg="MenuFocus"
            ink="0x101114ff"
            secondary=ink
        end if
        picture(m.menuRows,"pkg:/images/"+bg+".png",24,yy,864,90)
        words(m.menuRows,row.title,48,yy+8,816,40,25,"Strong",ink)
        words(m.menuRows,row.info,48,yy+46,816,34,20,"Text",secondary)
    end for
end sub

function menuKey(key as string) as boolean
    if key="up" or key="down"
        stepBy=1
        if key="up" then stepBy=-1
        m.menuIndex=bounded(m.menuIndex+stepBy,m.items.count())
        paintMenu()
    else if key="OK"
        row=m.items[m.menuIndex]
        if row.kind="episode"
            target=row.target
            savePosition()
            leaveVideo()
            choose(target)
            return true
        else if row.kind="source" and (m.streamPos<>m.menuIndex or m.starting)
            selectStream(m.menuIndex)
            return true
        else if row.kind="Audio"
            m.player.audioTrack=row.track
            rememberLanguage(m.state,m.selected,row.kind,row.locale)
            persist()
        else if row.kind="captionMode" or row.kind="Subtitles"
            enabled=m.captionsEnabled<>true
            if row.kind="Subtitles"
                enabled=true
                m.player.subtitleTrack=row.track
                rememberLanguage(m.state,m.selected,row.kind,row.locale)
                persist()
            end if
            m.captionsEnabled=enabled
            m.player.suppressCaptions=not enabled
            m.playerMenu.visible=false
            note="Subtitles off"
            if enabled then note="Roku captions · "+m.player.globalCaptionMode
            showControls(note)
            return true
        end if
        m.playerMenu.visible=false
        showControls()
    else if key="back" or key="options"
        m.playerMenu.visible=false
        if m.starting
            leaveVideo()
        else
            showControls()
        end if
    else if key="play" and not m.starting
        togglePlayback()
    end if
    return true
end function
