sub playItem(row as object, choices = invalid as dynamic)
    m.message = ""
    m.switcher.visible = false
    cancelRepeat()
    m.retryAt=invalid
    m.selected = row
    m.alternates = []
    if choices <> invalid then m.alternates.append(choices)
    if m.alternates.count() = 0
        m.alternates.push({url:row.url,format:streamFormatFor(row)})
    end if
    startChoice()
end sub

sub startChoice()
    m.startTimeout.control = "stop"
    m.checkpoint.control = "stop"
    m.player.control = "stop"
    m.checkAudio.control="stop"
    m.audioChecked=false
    m.actionMode=false
    m.actionIndex=0
    m.player.enableUI=false
    row = m.selected
    choice = m.alternates.shift()
    row.url = choice.url
    row.format = choice.format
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
    m.player.content = content
    m.player.visible = true
    m.top.setFocus(true)
    m.starting = true
    showControls()
    m.player.control = "play"
    m.startTimeout.control = "start"
end sub

sub startupTimeout()
    if m.selected = invalid or not m.starting then return
    if m.player.state = "playing" or m.player.state = "paused" then return
    failedChoice()
end sub

' Some Roku players emit "finished" immediately after an error. Detach the
' failed player before starting another URL so stale callbacks cannot advance
' the episode, mark it watched, or stop the replacement player.
sub failedChoice()
    m.startTimeout.control = "stop"
    if (m.starting and m.alternates.count() > 0) or m.fallback <> invalid
        layer = m.top.findNode("videoLayer")
        m.player.unobserveField("state")
        m.player.control = "stop"
        layer.removeChild(m.player)
        m.player = layer.createChild("Video")
        m.player.id = "player"
        m.player.width = 1920
        m.player.height = 1080
        m.player.observeField("state","videoState")
        if m.starting and m.alternates.count() > 0
            startChoice()
        else
            old = m.fallback
            m.fallback = invalid
            playItem(old)
        end if
    else
        m.message = "This source didn’t play. Press OK to retry."
        leaveVideo()
    end if
end sub

sub savePosition()
    if m.selected = invalid or m.starting then return
    if m.selected.type = "live" then return
    cursor = int(m.player.position)
    if cursor <= 0 then return
    id = m.selected.id
    if m.player.duration > 0 and cursor >= m.player.duration * 0.95
        m.state.resumeAt.delete(id)
    else
        m.state.resumeAt[id] = cursor
    end if
    if m.selected.type = "series" then m.state.favorite = m.selected.series
    if m.selected.cloud = true and m.token <> "" and m.player.duration > 0
        parent = id
        title = m.selected.title
        if m.selected.type = "series"
            parent = m.selected.showId
            title = m.selected.series
        end if
        stamp = CreateObject("roDateTime").toISOString()
        m.state.pending[parent] = {id:parent,video:id,title:title,kind:m.selected.type,seconds:cursor,duration:int(m.player.duration),at:stamp}
        sendProgress()
    end if
    persist()
end sub

sub leaveVideo()
    cancelRepeat()
    dismissControls()
    m.checkAudio.control="stop"
    if m.accountJob<>invalid and m.accountJob.request.kind="resolve"
        m.accountJob.unobserveField("result")
        m.accountJob=invalid
    end if
    m.startTimeout.control = "stop"
    m.alternates = []
    m.starting = false
    m.checkpoint.control = "stop"
    m.player.control = "stop"
    m.player.visible = false
    m.switcher.visible = false
    m.fallback = invalid
    m.browse.visible = true
    m.top.setFocus(true)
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
    if status = "playing"
        m.startTimeout.control = "stop"
        m.starting = false
        m.fallback = invalid
        if not m.audioChecked then m.checkAudio.control="start"
        m.checkpoint.control = "start"
        showControls()
    else if status="paused"
        m.checkAudio.control="stop"
        m.checkpoint.control="stop"
        savePosition()
        showControls()
    else if status="buffering"
        m.checkAudio.control="stop"
        showControls()
    else if status = "error" or (status = "finished" and m.starting)
        failedChoice()
    else if status = "finished"
        savePosition()
        m.nextUp = following(m.rows,m.selected)
        if m.seasonRows <> invalid then m.nextUp = following(m.seasonRows,m.selected)
        m.state.resumeAt.delete(m.selected.id)
        persist()
        leaveVideo()
        if m.nextUp <> invalid then prompt("next")
    end if
end sub

sub showPin()
    dismissControls()
    m.actionMode=false
    m.pin.text = "‹     " + m.pins[m.choice].label + "     ›       OK   Switch      Back   Cancel"
    m.switcher.visible = true
    m.top.setFocus(true)
end sub

function onKeyEvent(key as string, press as boolean) as boolean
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
    if m.player.visible then return playerKey(key)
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
    if m.heldKey="" or not m.top.hasFocus() or m.player.visible or m.linkCode<>""
        cancelRepeat()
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
