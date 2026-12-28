sub resetAccount()
    if m.upcomingJob<>invalid then m.upcomingJob.unobserveField("result")
    m.upcomingJob=invalid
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
        if not m.startup and req.kind<>"search" then m.message = ""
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
        if req.kind="episodes" or req.kind="resolve" then m.restartVideo=invalid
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
        m.opinions={}
        for each record in data.library
            if validLabel(record._id) and validLabel(record.blackboxTaste) then m.opinions[record._id]=record.blackboxTaste
        end for
        m.libraryRows=cloudRows(data.library,m.state)
        for each row in recentRows(m.libraryRows,m.state)
            if validLabel(row.lastEpisode) and m.state.pending[row.id]=invalid
                resumeSeconds=m.state.resumeAt[row.lastEpisode]
                if resumeSeconds=invalid then resumeSeconds=row.totalSeconds
                if resumeSeconds<>invalid then rememberViewerPosition(m.state,{id:row.id,video:row.lastEpisode,seconds:resumeSeconds,duration:row.totalSeconds})
            end if
        end for
        m.syncedSaves={}
        for each row in m.libraryRows
            if row.bookmarked=true then m.syncedSaves[row.id]=true
        end for
        sendProgress()
        m.rows = []
        m.rows.append(m.feedRows)
        m.rows.append(m.libraryRows)
        m.channels = data.channels
        m.rows.append(m.channels)
        m.holdHome=false
        m.feature=invalid
        loadUpcoming()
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
        lastId=req.row.lastEpisode
        if validLabel(req.row.finishedVideo) and lastId=req.row.finishedVideo
            upcoming=nextFromVideos(data.items,lastId,CreateObject("roDateTime").toISOString())
            if upcoming<>invalid
                lastId=upcoming.id
            else
                m.autoPlay=false
            end if
        end if
        prepareEpisodes(data.items,lastId)
        if validLabel(lastId) and (m.shown.count()=0 or m.shown[m.cursor].id<>lastId) then m.autoPlay=false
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
            m.syncJob=syncTask({kind:"bookmark",token:m.token,change:m.state.edits[name]},"progressSent")
            m.syncJob.control="run"
            return
        end for
    end if
    for each name in m.state.pending
        m.syncJob=syncTask({kind:"progress",token:m.token,change:m.state.pending[name]},"progressSent")
        m.syncJob.control="run"
        return
    end for
    if m.state.ratingEdits=invalid then return
    for each name in m.state.ratingEdits
        m.syncJob=syncTask({kind:"rating",token:m.token,change:m.state.ratingEdits[name]},"progressSent")
        m.syncJob.control="run"
        return
    end for
end sub

sub progressSent(event as object)
    if m.syncJob = invalid or not event.getRoSGNode().isSameNode(m.syncJob) then return
    kind=m.syncJob.request.kind
    change = m.syncJob.request.change
    m.syncJob = invalid
    if not event.getData().success then return
    if kind="rating"
        pending=m.state.ratingEdits[change.id]
        if pending<>invalid and pending.at=change.at and pending.value=change.value
            m.state.ratingEdits.delete(change.id)
            m.opinions[change.id]=change.value
            persist()
        end if
        sendProgress()
        return
    end if
    if kind="bookmark"
        pending=m.state.edits[change.id]
        if pending<>invalid and pending.at=change.at and pending.add=change.add
            m.state.edits.delete(change.id)
            m.syncedSaves[change.id]=change.add
            found=false
            for each row in m.libraryRows
                if row.id=change.id
                    row.bookmarked=change.add
                    found=true
                end if
            end for
            if not found and change.add and m.state.titles[change.id]<>invalid
                savedTitle=m.state.titles[change.id]
                savedTitle.bookmarked=true
                m.libraryRows.push(savedTitle)
                m.rows.push(savedTitle)
            end if
            m.state.saved.delete(change.id)
            if not change.add then m.state.titles.delete(change.id)
            persist()
        end if
        sendProgress()
        return
    end if
    pending = m.state.pending[change.id]
    if sameCheckpoint(pending,change)
        m.state.pending.delete(change.id)
        persist()
    end if
    sendProgress()
end sub


' Resolve finished shows in the background. Results belong to one title and viewer.
sub loadUpcoming()
    if m.upcomingJob<>invalid then m.upcomingJob.unobserveField("result")
    m.upcomingJob=invalid
    m.upcomingRows=[]
    for each entry in recentRows(m.libraryRows,m.state)
        if validLabel(entry.finishedVideo) and entry.lastEpisode=entry.finishedVideo
            m.upcomingRows.push(entry)
        end if
    end for
    fetchUpcoming()
end sub

sub fetchUpcoming()
    if m.upcomingRows.count()=0 then return
    row=m.upcomingRows.shift()
    m.upcomingJob=CreateObject("roSGNode","AccountTask")
    m.upcomingJob.request={kind:"upNext",id:row.id,video:row.finishedVideo}
    m.upcomingJob.observeField("result","onUpcoming")
    m.upcomingJob.control="run"
end sub

sub onUpcoming(event as object)
    if m.upcomingJob=invalid or not event.getRoSGNode().isSameNode(m.upcomingJob) then return
    request=m.upcomingJob.request
    m.upcomingJob=invalid
    reply=event.getData()
    if reply.success=true
        for each row in m.libraryRows
            if row.id=request.id and row.finishedVideo=request.video
                row.noNext=(reply.noNext=true)
                m.feature=invalid
                m.holdHome=false
                if validLabel(reply.video) then row.lastEpisode=reply.video
                if m.sectionIndex=1 and m.detail=invalid and m.player.visible=false then showShelf()
                exit for
            end if
        end for
    end if
    fetchUpcoming()
end sub

' The second viewer gets a separate authenticated writer. Never fall back
' to the primary key. Unsent checkpoints stay with their intended owner.
sub clearPartner()
    if m.partnerJob<>invalid then m.partnerJob.unobserveField("result")
    m.partnerJob=invalid
    m.partner=invalid
end sub

sub persistPartner()
    if m.partner=invalid or m.partner.key=m.key then return
    if not m.registry.write(m.partner.key,formatJson(m.partner.state)) or not m.registry.flush()
        m.message="Couldn’t store both viewers’ progress on this Roku."
    end if
end sub

sub sendPartnerProgress()
    if m.partner=invalid or m.partnerJob<>invalid or m.partner.key=m.key then return
    if not validLabel(m.partner.token) or m.partner.token=m.token then return
    for each id in m.partner.writes
        m.partnerJob=syncTask({kind:"progress",token:m.partner.token,change:m.partner.writes[id]},"partnerSent")
        m.partnerJob.control="run"
        return
    end for
end sub

sub partnerSent(event as object)
    if m.partnerJob=invalid or m.partner=invalid then return
    if not event.getRoSGNode().isSameNode(m.partnerJob) then return
    finishedChange=m.partnerJob.request.change
    m.partnerJob.unobserveField("result")
    m.partnerJob=invalid
    if not event.getData().success
        m.message="Couldn’t sync both profiles. BlackBox will retry."
        return
    end if
    if confirmPartnerProgress(m.partner,finishedChange) then persistPartner()
    sendPartnerProgress()
end sub
