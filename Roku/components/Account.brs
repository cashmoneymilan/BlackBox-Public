sub resetAccount()
    if m.syncJob <> invalid then m.syncJob.unobserveField("result")
    m.syncJob = invalid
    m.linkTimer.control = "stop"
    if m.accountJob <> invalid then m.accountJob.unobserveField("result")
    m.accountJob = invalid
    m.seasonRows = invalid
    m.searchRows = []
    m.sources = []
    m.libraryRows = []
    m.channels = []
    m.linkCode = ""
    m.token = ""
end sub

sub accountRequest(req as object)
    if m.accountJob <> invalid then m.accountJob.unobserveField("result")
    req.token = m.token
    if req.kind="library" then req.household=m.household
    m.accountJob = CreateObject("roSGNode","AccountTask")
    m.accountJob.request = req
    m.accountJob.observeField("result","onAccount")
    m.accountJob.control = "run"
    if req.kind <> "poll"
        if not m.startup and req.kind<>"search" then m.message = "Connecting…"
        showShelf()
    end if
end sub

sub pollAccount()
    m.linkTimer.control = "stop"
    if m.linkCode <> "" then accountRequest({kind:"poll",code:m.linkCode})
end sub

sub onAccount(event as object)
    if m.accountJob = invalid then return
    if not event.getRoSGNode().isSameNode(m.accountJob) then return
    req = m.accountJob.request
    m.accountJob = invalid
    data = event.getData()
    m.message = ""
    if not data.success
        if req.kind = "poll" and m.remaining > 0
            m.remaining -= 1
            m.linkTimer.control = "start"
            return
        end if
        m.linkCode = ""
        m.message = "Couldn’t connect. Try again from Settings."
        if req.kind = "resolve"
            m.message = "No compatible stream. Check your sources in Settings."
            if m.player.visible
                m.switcher.visible = false
                m.top.setFocus(true)
                showControls("Couldn’t switch channel")
            end if
        end if
    else if req.kind = "link"
        m.remaining = 60
        m.linkCode = data.code
        m.linkTimer.control = "start"
    else if req.kind = "poll"
        m.linkCode = ""
        m.token = data.token
        m.registry.write("viewer0Auth",m.token)
        m.registry.flush()
        showProfiles()
        return
    else if req.kind = "library"
        m.sources = data.sources
        sendProgress()
        m.libraryRows = []
        m.syncedSaves={}
        for each item in data.library
            if validLabel(item._id) and validLabel(item.name) and (item.type = "series" or item.type = "movie")
                if item.removed<>true and item.temp<>true then m.syncedSaves[item._id]=true
                offset = 0
                if item.state <> invalid and item.state.timeOffset <> invalid then offset = int(item.state.timeOffset/1000)
                if item.removed <> true or offset > 0
                    row = {id:item._id,title:item.name,label:item.name,type:item.type,poster:item.poster,description:"",cloud:true,bookmarked:item.removed<>true}
                    if offset > 0
                        key = item._id
                        if validLabel(item.state.video_id) then key = item.state.video_id
                        row.lastEpisode = key
                        if m.state.pending[item._id] = invalid then m.state.resumeAt[key] = offset
                    end if
                    m.libraryRows.push(row)
                end if
            end if
        end for
        m.rows = []
        m.rows.append(m.feedRows)
        m.rows.append(m.libraryRows)
        m.channels = data.channels
        m.rows.append(m.channels)
        if not m.holdHome and m.zone = "hero" and m.detail = invalid then m.feature = invalid
        if m.rows.count() = 0 and not m.startup then m.message = "Linked. Go to Search to find a show."
    else if req.kind = "search"
        if m.sectionIndex <> 0 or req.query <> m.query or req.genre <> m.genre then return
        m.searchRows = data.items
        if m.zone="rows" and m.cursor<m.shown.count() and m.genre=""
            oldId=m.shown[m.cursor].id
            ranked=rankedSearch(m.rows,m.searchRows,m.query,m.missingArt)
            for i=0 to ranked.count()-1
                if ranked[i].id=oldId then m.cursor=i
            end for
        else
            m.cursor=0
        end if
    else if req.kind = "episodes"
        if m.detail = invalid or m.detail.id <> req.row.id then return
        if data.info <> invalid then m.detail.append(data.info)
        prepareEpisodes(data.items,req.row.lastEpisode)
        if m.autoPlay
            m.autoPlay = false
            choose(m.shown[m.cursor])
            return
        end if
    else if req.kind = "resolve"
        if m.player.visible then m.fallback = m.selected
        playItem(data.row,data.choices)
        return
    end if
    showShelf()
    if req.kind = "library" and m.pending <> "" then openLink()
end sub

sub choose(row as object)
    if row.cloud = true
        if row.type = "series" and row.episode = invalid
            openTitle(row,true)
        else
            if m.token = ""
                prompt("settings")
                return
            end if
            accountRequest({kind:"resolve",row:row,sources:m.sources,history:m.state.sourceHistory})
        end if
    else
        playItem(row)
    end if
end sub

sub sendProgress()
    if m.token = "" or m.syncJob <> invalid then return
    if m.state.edits<>invalid
        for each name in m.state.edits
            task=CreateObject("roSGNode","AccountTask")
            task.request={kind:"bookmark",token:m.token,change:m.state.edits[name]}
            task.observeField("result","progressSent")
            m.syncJob=task
            task.control="run"
            return
        end for
    end if
    for each name in m.state.pending
        task = CreateObject("roSGNode","AccountTask")
        task.request = {kind:"progress",token:m.token,change:m.state.pending[name]}
        task.observeField("result","progressSent")
        m.syncJob = task
        task.control = "run"
        return
    end for
end sub

sub progressSent(event as object)
    if m.syncJob = invalid or not event.getRoSGNode().isSameNode(m.syncJob) then return
    kind=m.syncJob.request.kind
    change = m.syncJob.request.change
    m.syncJob = invalid
    if not event.getData().success then return
    if kind="bookmark"
        pending=m.state.edits[change.id]
        if pending<>invalid and pending.at=change.at and pending.add=change.add
            m.state.edits.delete(change.id)
            m.syncedSaves[change.id]=change.add
            m.state.saved.delete(change.id)
            if not change.add then m.state.titles.delete(change.id)
            persist()
        end if
        sendProgress()
        return
    end if
    pending = m.state.pending[change.id]
    if pending <> invalid and pending.at = change.at
        m.state.pending.delete(change.id)
        persist()
    end if
    sendProgress()
end sub
