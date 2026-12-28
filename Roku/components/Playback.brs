sub playItem(row as object, choices = invalid as dynamic)
    m.message = ""
    m.switcher.visible = false
    cancelRepeat()
    m.retryAt=invalid
    if m.restartVideo=row.id then m.retryAt=0
    m.restartVideo=invalid
    m.previousStream=invalid
    m.returnNote=""
    m.introDismissed=false
    m.nextCancelled=false
    m.atEpisodeEnd=false
    m.selected = row
    m.streams = []
    if choices<>invalid then m.streams.append(choices)
    if m.streams.count()=0
        fmt=streamFormatFor(row)
        m.streams.push({url:row.url,format:fmt,label:ucase(fmt)})
    end if
    episodes=m.rows
    if m.seasonRows<>invalid and row.cloud=true then episodes=m.seasonRows
    m.episodeChoices=[]
    if row.type="series" and validLabel(row.showId)
        today=CreateObject("roDateTime").toISOString()
        for each episode in episodes
            if episode.showId=row.showId and episode.id<>row.id and validNumber(episode.episode) and validNumber(episode.season)
                if watchTime(episode.released)<=watchTime(today) then m.episodeChoices.push(episode)
            end if
        end for
    end if
    m.nextItem=nextPlayable(episodes,row,CreateObject("roDateTime").toISOString())
    ' A track identifier belongs to only one video, even on the same show.
    if m.player.content<>invalid then renewVideo()
    m.streamPos=0
    m.rejected={}
    m.manualChoice=false
    m.attempt=0
    startChoice()
end sub

sub startChoice()
    stopIntro()
    m.episodeDuration=0
    m.startTimeout.control = "stop"
    m.checkpoint.control = "stop"
    m.player.control = "stop"
    m.checkAudio.control="stop"
    dismissControls()
    m.playerMenu.visible=false
    m.attempt++
    m.triedTrack=false
    m.triedLanguage=false
    m.learnedChoice=false
    m.loadingVideo.visible=true
    m.loadTitle.text=m.selected.label
    m.loadHint.text="Loading…"
    if m.attempt>1 then m.loadHint.text="Trying source "+(m.streamPos+1).toStr()+" of "+m.streams.count().toStr()
    m.actionIndex=0
    m.player.enableUI=false
    row = m.selected
    choice=m.streams[m.streamPos]
    content = CreateObject("roSGNode","ContentNode")
    content.title = row.label
    content.url = choice.url
    content.streamFormat = choice.format
    if row.type = "live"
        content.live = true
    else if m.retryAt<>invalid
        content.playStart=m.retryAt
    else if m.state.resumeAt[row.id] <> invalid
        content.playStart = m.state.resumeAt[row.id]
    end if
    syncSearch()
    m.browse.visible = false
    ' Captions are opt-in for this stream only. Leave the device setting alone.
    m.captionsEnabled=false
    m.player.suppressCaptions=true
    m.player.content = content
    m.player.visible = true
    m.top.setFocus(true)
    m.starting = true
    m.player.control = "play"
    m.startTimeout.control = "start"
end sub

sub startupTimeout()
    if m.selected = invalid or not m.starting then return
    if m.player.state = "playing" or m.player.state = "paused" then return
    failedChoice("Timed out")
end sub

' Some Roku players emit "finished" immediately after an error. Detach the
' failed player before starting another URL so stale callbacks cannot advance
' the episode, mark it watched, or stop the replacement player.
sub renewVideo()
    layer=m.top.findNode("videoLayer")
    m.player.unobserveField("state")
    m.player.control="stop"
    layer.removeChild(m.player)
    m.player=layer.createChild("Video")
    m.player.id="player"
    m.player.width=1920
    m.player.height=1080
    m.player.observeField("state","videoState")
end sub

' Roku's raw errors may carry signed media URLs. Only expose known categories and numbers.
function playbackFailure(info as dynamic, code as dynamic) as string
    label="Player error"
    if type(info)="roAssociativeArray"
        if validLabel(info.category)
            category=lcase(info.category)
            if category="http" then label="Stream request failed"
            if category="mediaerror" then label="Media error"
            if category="drm" then label="Playback protection error"
        end if
        if validNumber(info.errcode) and info.errcode<>0 then code=info.errcode
    end if
    if validNumber(code) and code<>0 then label+=" ("+code.toStr()+")"
    return label
end function

sub failedChoice(reason="Could not play" as string)
    stopIntro()
    m.startTimeout.control="stop"
    m.checkAudio.control="stop"
    m.checkpoint.control="stop"
    ' Links can share a release ID. Keep the working release's ranking
    ' when an alternate link for the same release fails.
    previous=m.previousStream
    m.previousStream=invalid
    m.returnNote=""
    if previous=invalid or m.streams[previous].family<>m.streams[m.streamPos].family
        if reason="No playable audio"
            rememberSource("silent")
        else
            rememberSource("failed")
        end if
    end if
    m.rejected[m.streamPos.toStr()]=reason
    if previous<>invalid and previous<>m.streamPos
        ' Try the last working link exactly once. Keep the original offset
        ' when a failed decoder resets position to zero.
        if not m.starting and m.player.position>0 then m.retryAt=int(m.player.position)
        m.returnNote=reason+" · Back on source "+(previous+1).toStr()
        m.streamPos=previous
        m.manualChoice=true
        m.attempt=0
        renewVideo()
        startChoice()
        return
    end if
    if m.starting and not m.manualChoice and m.attempt<4
        for i=0 to m.streams.count()-1
            if m.rejected[i.toStr()]=invalid
                m.streamPos=i
                renewVideo()
                startChoice()
                return
            end if
        end for
    end if
    if m.fallback<>invalid
        old=m.fallback
        m.fallback=invalid
        renewVideo()
        playItem(old)
        return
    end if
    if m.streams.count()>1
        if not m.starting and m.selected.type<>"live" then m.retryAt=int(m.player.position)
        m.starting=true
        m.loadingVideo.visible=true
        m.loadTitle.text=""
        m.loadHint.text=""
        m.player.control="stop"
        showPlayerMenu("streams")
    else
        m.message=reason+". Press OK to retry."
        leaveVideo()
    end if
end sub

sub selectStream(index as integer)
    if index<0 or index>=m.streams.count() then return
    m.previousStream=invalid
    m.returnNote=""
    if not m.starting
        if index<>m.streamPos and m.selected.type<>"live" then m.previousStream=m.streamPos
        savePosition()
    end if
    if m.selected.type<>"live" and not m.starting then m.retryAt=int(m.player.position)
    m.manualChoice=true
    m.streamPos=index
    m.rejected.delete(index.toStr())
    m.attempt=0
    renewVideo()
    startChoice()
end sub

sub verifyAudio()
    if m.selected=invalid or m.player.state<>"playing" or not m.starting then return
    if usableAudio(m.player.audioFormat,m.player.currentAudioTrack)
        acceptChoice()
    else if not m.triedTrack and type(m.player.availableAudioTracks)="roArray" and m.player.availableAudioTracks.count()>0
        m.triedTrack=true
        tracks=m.player.availableAudioTracks
        chosen=tracks[0]
        for each track in tracks
            if track.track<>m.player.currentAudioTrack
                chosen=track
                exit for
            end if
        end for
        m.player.audioTrack=chosen.track
        m.checkAudio.control="start"
    else
        failedChoice("No playable audio")
    end if
end sub

sub acceptChoice()
    fresh=m.starting
    m.checkAudio.control="stop"
    m.startTimeout.control="stop"
    m.starting=false
    m.loadingVideo.visible=false
    m.fallback=invalid
    m.samplePosition=m.player.position
    m.checkpoint.control="start"
    if m.player.duration>0 then m.episodeDuration=m.player.duration
    if fresh
        m.player.suppressCaptions=true
        if m.selected.type="series" and (m.state.skipIntros<>false or m.nextItem<>invalid)
            m.intro={looked:false,ready:false,marker:invalid,credits:invalid}
            m.introTick.control="start"
            checkIntro()
        end if
    end if
    if validLabel(m.returnNote)
        showControls(m.returnNote)
        m.returnNote=""
    else
        showControls()
    end if
end sub

sub stopIntro()
    m.atEpisodeEnd=false
    m.introTick.control="stop"
    if m.introJob<>invalid then m.introJob.unobserveField("result")
    m.introJob=invalid
    m.intro=invalid
    if m.episodePrompt<>invalid
        m.episodePrompt.visible=false
        clearGroup(m.episodePrompt)
    end if
    m.promptKind=""
    m.countLabel=invalid
    m.nextButtons=invalid
    m.hasSkip=false
end sub

sub beginEpisodeEnd()
    if m.atEpisodeEnd=true then return
    if m.nextItem=invalid or m.nextCancelled=true or m.selected.type<>"series"
        finishEpisode()
        return
    end if
    m.atEpisodeEnd=true
    m.checkpoint.control="stop"
    m.checkAudio.control="stop"
    m.playerMenu.visible=false
    m.switcher.visible=false
    m.promptKind=""
    m.introTick.control="start"
    updateEpisodePrompt()
end sub

sub checkIntro()
    if m.atEpisodeEnd=true
        updateEpisodePrompt()
        return
    end if
    if m.intro=invalid or m.selected=invalid or m.starting or m.player.duration<=0 then return
    if m.player.state<>"playing" and m.player.state<>"paused" then return
    m.episodeDuration=m.player.duration
    if not m.intro.looked
        m.intro.looked=true
        req=introRequest(m.selected,m.player.duration)
        if req<>invalid
            m.introJob=CreateObject("roSGNode","AccountTask")
            m.introJob.request=req
            m.introJob.observeField("result","introReady")
            m.introJob.control="run"
        else
            m.intro.ready=true
        end if
    end if
    updateEpisodePrompt()
end sub

sub introReady(event as object)
    if m.introJob=invalid or not event.getRoSGNode().isSameNode(m.introJob) then return
    result=event.getData()
    m.introJob.unobserveField("result")
    m.introJob=invalid
    m.intro.ready=true
    m.intro.marker=result.marker
    m.intro.credits=result.credits
    checkIntro()
end sub

sub finishEpisode(playNow=false as boolean)
    savePosition(true)
    m.state.resumeAt.delete(m.selected.id)
    persist()
    m.nextUp=m.nextItem
    if m.nextCancelled=true then m.nextUp=invalid
    leaveVideo()
    if m.nextUp<>invalid
        if m.state.autoNext=false and not playNow
            prompt("next")
        else
            choose(m.nextUp)
        end if
    end if
end sub

sub rememberSource(result as string,index=invalid as dynamic)
    if m.selected=invalid or m.selected.type="live" or m.selected.cloud<>true then return
    if index=invalid then index=m.streamPos
    pick=m.streams[index]
    if pick=invalid or not validLabel(pick.scope) or not validLabel(pick.family) then return
    nowSec=CreateObject("roDateTime").asSeconds()
    m.state.sourceHistory=sourceOutcome(m.state.sourceHistory,pick,result,nowSec)
    ' A failed startup has no progress checkpoint that could persist this.
    if result<>"good" then persist()
end sub

' Only a full 15-second playback interval counts. A large resume offset, a
' seek, a paused start or a provider's codec label alone cannot earn a win.
sub playbackCheckpoint()
    if m.selected=invalid or m.starting or m.selected.type="live" then return
    if m.player.duration>0 then m.episodeDuration=m.player.duration
    sampleNow=m.player.position
    if not m.learnedChoice and sustainedPlayback(m.player.state,sampleNow-m.samplePosition,m.player.audioFormat,m.player.currentAudioTrack)
        if m.previousStream<>invalid then rememberSource("switched",m.previousStream)
        m.previousStream=invalid
        rememberSource("good")
        m.learnedChoice=true
    end if
    m.samplePosition=sampleNow
    savePosition()
end sub

sub savePosition(completed=false as boolean)
    if m.selected = invalid or m.starting then return
    if m.selected.type = "live" then return
    cursor = int(m.player.position)
    total=m.player.duration
    if completed
        if total<=0 then total=m.episodeDuration
        if total>0 then cursor=int(total)
    end if
    if cursor <= 0 then return
    id = m.selected.id
    stamp=CreateObject("roDateTime").toISOString()
    if m.selected.cloud=true and m.token<>"" and total>0
        parent=id
        title=m.selected.title
        if m.selected.type="series"
            parent=m.selected.showId
            title=m.selected.series
        end if
        change={id:parent,video:id,title:title,kind:m.selected.type,seconds:cursor,duration:int(total),at:stamp}
        if m.partner<>invalid and m.partner.key<>m.key
            change.shared=true
            ' Let the other viewer advance even when the first is ahead.
            if recordPartnerProgress(m.partner,change)
                persistPartner()
                sendPartnerProgress()
            end if
            if keepViewerPosition(m.state,change) then return
        end if
        rememberViewerPosition(m.state,change)
    end if
    if m.selected.cloud<>true and m.partner<>invalid and validLabel(m.state.address) and m.partner.state.address=m.state.address
        ' Feed episode IDs can be opaque. Compare season / episode from this feed.
        advanceFeedViewer(m.partner.state,m.selected,m.feedRows,cursor,total,stamp)
        persistPartner()
        if not advanceFeedViewer(m.state,m.selected,m.feedRows,cursor,total,stamp) then return
    end if
    if m.state.dismissed<>invalid
        if m.selected.cloud=true and validLabel(m.selected.showId)
            m.state.dismissed.delete("series:"+m.selected.showId)
        else
            m.state.dismissed.delete(cardKey(m.selected))
        end if
    end if
    if total > 0 and cursor >= total * 0.95
        m.state.resumeAt.delete(id)
    else
        m.state.resumeAt[id] = cursor
    end if
    if m.selected.type = "series" then m.state.favorite = m.selected.series
    if m.selected.cloud<>true
        if m.state.feedTimes=invalid then m.state.feedTimes={}
        if m.state.resumeAt[id]<>invalid
            m.state.feedTimes[id]=stamp
        else
            m.state.feedTimes.delete(id)
        end if
    end if
    if m.selected.cloud = true and m.token <> "" and total > 0
        parent = id
        title = m.selected.title
        if m.selected.type = "series"
            parent = m.selected.showId
            title = m.selected.series
        end if
        ' Keep the visible episode current even after a successful write clears pending.
        if m.libraryRows<>invalid
            target=invalid
            for each row in m.libraryRows
                if row.id=parent then target=row
            end for
            if target=invalid
                target={id:parent,title:title,label:title,type:m.selected.type,cloud:true,description:""}
                if m.detail<>invalid and m.detail.id=parent then target.poster=m.detail.poster
                m.libraryRows.push(target)
                m.rows.push(target)
            end if
            setResume(target,m.state,id,cursor,total,stamp)
            if m.detail<>invalid and m.detail.id=parent then m.detail.lastEpisode=target.lastEpisode
        end if
        if cursor>=60
            if type(m.state.seenShows)<>"roArray" then m.state.seenShows=[]
            seen=[parent]
            for each previousShow in m.state.seenShows
                if previousShow<>parent and seen.count()<20 then seen.push(previousShow)
            end for
            m.state.seenShows=seen
            if m.partner<>invalid
                partnerSeen=[parent]
                if type(m.partner.state.seenShows)="roArray"
                    for each previousShow in m.partner.state.seenShows
                        if previousShow<>parent and partnerSeen.count()<20 then partnerSeen.push(previousShow)
                    end for
                end if
                m.partner.state.seenShows=partnerSeen
            end if
        end if
        m.state.pending[parent] = change
        sendProgress()
    end if
    persist()
end sub

sub leaveVideo()
    stopIntro()
    cancelRepeat()
    dismissControls()
    m.checkAudio.control="stop"
    if m.accountJob<>invalid and m.accountJob.request.kind="resolve"
        m.accountJob.unobserveField("result")
        m.accountJob=invalid
    end if
    m.startTimeout.control = "stop"
    m.streams=[]
    m.loadingVideo.visible=false
    m.playerMenu.visible=false
    m.starting = false
    m.checkpoint.control = "stop"
    m.player.control = "stop"
    m.player.visible = false
    m.switcher.visible = false
    m.fallback = invalid
    m.browse.visible = true
    m.top.setFocus(true)
    m.holdHome=false
    m.feature=invalid
    if m.selected.cloud=true and m.selected.type="series" then loadUpcoming()
    selectedId = m.selected.id
    m.selected = invalid
    showShelf()
    for i = 0 to m.shown.count()-1
        if m.shown[i].id = selectedId then m.cursor = i
    end for
    showShelf()
end sub

sub videoState(event as object)
    if m.selected = invalid then return
    if not event.getRoSGNode().isSameNode(m.player) then return
    status = event.getData()
    if m.playerMenu.visible and m.starting then return
    if status = "playing"
        if m.starting and m.triedLanguage<>true and m.selected.type="series"
            m.triedLanguage=true
            picked=preferredTrack(m.player.availableAudioTracks,languageFor(m.state,m.selected,"Audio"))
            if picked<>invalid and picked<>m.player.currentAudioTrack
                m.player.audioTrack=picked
                m.loadHint.text="Checking audio…"
                m.checkAudio.control="start"
                return
            end if
        end if
        if m.starting and m.selected.type<>"live" and not usableAudio(m.player.audioFormat,m.player.currentAudioTrack)
            m.loadHint.text="Checking audio…"
            m.checkAudio.control="start"
        else
            acceptChoice()
        end if
    else if status="paused"
        m.checkAudio.control="stop"
        m.checkpoint.control="stop"
        savePosition()
        showControls()
    else if status="buffering"
        m.checkpoint.control="stop"
        m.checkAudio.control="stop"
        showControls()
    else if status = "error"
        failedChoice(playbackFailure(m.player.errorInfo,m.player.errorCode))
    else if status = "finished" and m.starting
        failedChoice("Ended during startup")
    else if status = "finished"
        beginEpisodeEnd()
    end if
end sub

sub showPin()
    dismissControls()
    m.playerZone="buttons"
    m.pin.text = "‹     " + m.pins[m.choice].label + "     ›       OK   Switch      Back   Cancel"
    m.switcher.visible = true
    m.top.setFocus(true)
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if m.picking=true then return press and profileKey(key)
    if not press
        if key=m.heldKey then cancelRepeat()
        return false
    end if
    if m.heldKey=key then return true
    cancelRepeat()
    if m.startup then revealHome()
    if m.linkCode <> ""
        if key = "back"
            m.linkTimer.control = "stop"
            if m.accountJob <> invalid then m.accountJob.unobserveField("result")
            m.accountJob = invalid
            m.linkCode = ""
            showShelf()
        end if
        return true
    end if
    if m.switcher.visible
        count = m.pins.count()
        if key = "right" then m.choice = (m.choice + 1) mod count
        if key = "left" then m.choice = (m.choice + count - 1) mod count
        if key = "back" or key = "OK"
            m.switcher.visible = false
            m.top.setFocus(true)
            if key = "OK" and m.pins[m.choice].id <> m.selected.id
                m.fallback = m.selected
                choose(m.pins[m.choice])
            end if
        else
            showPin()
        end if
        return true
    end if
    if m.player.visible
        if not m.playerMenu.visible and m.selected<>invalid and m.selected.type<>"live" and (key="fastforward" or key="rewind" or ((key="left" or key="right") and (not m.playerBar.visible or m.playerZone="bar")))
            m.heldKey=key
            m.heldArrow.duration=0.34
            m.heldArrow.control="start"
        else if m.playerMenu.visible and (key="up" or key="down")
            m.heldKey=key
            m.heldArrow.duration=0.34
            m.heldArrow.control="start"
        end if
        return playerKey(key)
    end if
    if m.sectionIndex=0 and m.detail=invalid and (left(key,4)="Lit_" or key="backspace")
        m.zone="keys"
        if key="backspace"
            if m.query<>"" then updateQuery(left(m.query,len(m.query)-1))
        else
            updateQuery(m.query+mid(key,5))
        end if
        return true
    end if
    zone=m.zone
    handled=navigate(key)
    if zone=m.zone and (key="left" or key="right" or key="up" or key="down")
        m.heldKey=key
        m.heldArrow.duration=0.34
        m.heldArrow.control="start"
    end if
    return handled
end function

sub cancelRepeat()
    m.heldKey=""
    m.heldArrow.control="stop"
end sub

sub repeatArrow()
    if m.heldKey="" or not m.top.hasFocus() or m.linkCode<>""
        cancelRepeat()
        return
    end if
    if m.player.visible
        if not m.playerMenu.visible and (m.heldKey="left" or m.heldKey="right" or m.heldKey="rewind" or m.heldKey="fastforward")
            playerKey(m.heldKey)
            m.heldArrow.duration=0.34
            m.heldArrow.control="start"
        else if m.playerMenu.visible
            menuKey(m.heldKey)
            m.heldArrow.duration=0.11
            m.heldArrow.control="start"
        else
            cancelRepeat()
        end if
        return
    end if
    zone=m.zone
    ' A long press stays on the keyboard. A fresh press can leave it.
    if zone="keys"
        edge=(m.letter<36 and m.letter mod 6=5) or m.letter=38
        if (m.heldKey="right" and edge) or (m.heldKey="up" and m.letter<6) or (m.heldKey="down" and m.letter>=36)
            cancelRepeat()
            return
        end if
    end if
    navigate(m.heldKey)
    if zone<>m.zone
        cancelRepeat()
        return
    end if
    m.heldArrow.duration=0.11
    m.heldArrow.control="start"
end sub
