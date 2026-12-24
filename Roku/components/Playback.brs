sub playItem(row as object)
    m.message = ""
    m.switcher.visible = false
    m.player.control = "stop"
    m.selected = row
    content = CreateObject("roSGNode","ContentNode")
    content.title = row.label
    content.url = row.url
    content.streamFormat = "mp4"
    if instr(1,lcase(row.url),".m3u8") > 0 or row.format = "hls" then content.streamFormat = "hls"
    if row.type = "live"
        content.live = true
    else if m.state.resumeAt[row.id] <> invalid
        content.playStart = m.state.resumeAt[row.id]
    end if
    m.browse.visible = false
    m.player.content = content
    m.player.visible = true
    m.player.setFocus(true)
    m.player.control = "play"
    m.checkpoint.control = "start"
end sub

sub savePosition()
    if m.selected = invalid then return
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
    status = event.getData()
    if status = "playing"
        m.fallback = invalid
    else if status = "error"
        if m.fallback <> invalid
            old = m.fallback
            m.fallback = invalid
            playItem(old)
        else
            m.message = "This source didn’t play. Press OK to retry."
            leaveVideo()
        end if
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
    m.message = ""
    if m.seasonRows <> invalid and (key = "back" or key = "up")
        m.seasonRows = invalid
        m.cursor = m.titleCursor
        showShelf()
        return true
    end if
    if key = "back"
        if m.topRow then return false
        m.topRow = true
    else if m.topRow
        if key = "left" or key = "right"
            if key = "left" then m.sectionIndex = (m.sectionIndex + 5) mod 6
            if key = "right" then m.sectionIndex = (m.sectionIndex + 1) mod 6
            m.cursor = 0
        else if key = "OK" or key = "down"
            if m.sectionIndex = 5
                prompt("settings")
            else if m.rows.count() = 0 and m.token = ""
                prompt("settings")
            else if m.sectionIndex = 0
                prompt("search")
            else if m.shown.count() > 0
                m.topRow = false
            end if
        else
            return false
        end if
    else if key = "up"
        m.topRow = true
    else if m.seasonRows <> invalid and (key = "fastforward" or key = "rewind")
        direction = 1
        if key = "rewind" then direction = -1
        current = m.seasonRows[m.cursor].season
        i = m.cursor+direction
        while i >= 0 and i < m.seasonRows.count()
            if m.seasonRows[i].season <> current
                m.cursor = i
                exit while
            end if
            i += direction
        end while
    else if key = "right" and m.cursor + 1 < m.shown.count()
        m.cursor = m.cursor+1
    else if key = "left" and m.cursor > 0
        m.cursor = m.cursor-1
    else if m.shown.count() > 0
        row = m.shown[m.cursor]
        if key = "OK" or key = "play"
            choose(row)
            return true
        else if key = "options"
            if m.state.saved[row.id] = true
                m.state.saved.delete(row.id)
            else
                m.state.saved[row.id] = true
            end if
            persist()
        else if key = "down" and m.sectionIndex = 2
            m.state.hidden[row.id] = true
            persist()
        else
            return false
        end if
    else
        m.topRow = true
        if m.sectionIndex = 0 and key = "OK" then prompt("search")
    end if
    showShelf()
    return true
end function
