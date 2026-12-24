sub playItem(row as object, choices = invalid as dynamic)
    m.message = ""
    m.switcher.visible = false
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
    else if m.state.resumeAt[row.id] <> invalid
        content.playStart = m.state.resumeAt[row.id]
    end if
    m.browse.visible = false
    m.player.content = content
    m.player.visible = true
    m.player.setFocus(true)
    m.starting = true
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
        m.alternates = []
        m.fallback = invalid
        m.checkpoint.control = "start"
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
    m.pin.text = "‹     " + m.pins[m.choice].label + "     ›       OK   Switch      Back   Cancel"
    m.switcher.visible = true
    m.top.setFocus(true)
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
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
            m.player.setFocus(true)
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
        if key = "back"
            savePosition()
            leaveVideo()
            return true
        else if key = "down" and m.selected.type = "live"
            m.pins = shelfItems(m.rows,"Pinned","",m.state)
            if m.pins.count() > 0
                m.choice = 0
                showPin()
                return true
            end if
        end if
        return false
    end if
    return navigate(key)
end function
