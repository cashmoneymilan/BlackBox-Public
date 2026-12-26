' Keep a small number of detached, decoded posters across scrolls. No feed
' address, title, or artwork is written to disk or shared across viewers.
sub resetArtwork()
    if m.artJobs<>invalid
        for each id in m.artJobs
            m.artJobs[id].unobserveField("result")
        end for
    end if
    m.artJobs={}
    m.artLookups={}
    m.artWins={}
    m.artWins.setModeCaseSensitive()
    m.recentArt=[]
    m.heroArt=invalid
end sub

sub retainArt(slot as object)
    if slot.art=invalid then return
    slot.art.unobserveField("loadStatus")
    if slot.art.loadStatus<>"ready" then return
    slot.area.removeChild(slot.art)
    m.recentArt.push(slot.art)
    if m.recentArt.count()>16 then m.recentArt.shift()
end sub

function reuseArt(uri as string,w as integer,h as integer) as dynamic
    if uri="" then return invalid
    for i=m.recentArt.count()-1 to 0 step -1
        node=m.recentArt[i]
        if node.uri=uri and node.width=w and node.height=h
            m.recentArt.delete(i)
            return node
        end if
    end for
    return invalid
end function

function artPlan(row as object,wide as boolean,first=invalid as dynamic) as object
    options=artworkChoices(row,wide,first)
    id=publicArtId(row)
    key=options.join("|")
    if key="" then key=id
    winner=m.artWins[key]
    if validLabel(winner)
        options.unshift(winner)
    end if
    return {artId:id,choices:options,cacheKey:key,tried:{},waiting:false}
end function

sub advanceArt(slot as object)
    slot.waiting=false
    while slot.choices.count()>0
        url=slot.choices.shift()
        if slot.tried[url]<>true
            slot.tried[url]=true
            if slot.art.uri<>url then slot.art.uri=url
            return
        end if
    end while
    id=slot.artId
    if id<>""
        result=m.artLookups[id]
        if result<>invalid and result.expires<=m.artTime.totalMilliseconds()
            m.artLookups.delete(id)
            result=invalid
        end if
        if result=invalid
            slot.waiting=true
            if m.artJobs[id]=invalid and m.artJobs.count()<2
                job=CreateObject("roSGNode","AccountTask")
                job.request={kind:"art",id:id}
                m.artJobs[id]=job
                job.observeField("result","onBackupArt")
                job.control="run"
            end if
            return
        end if
        if validLabel(result.url) and slot.tried[result.url]<>true
            slot.tried[result.url]=true
            slot.art.uri=result.url
            return
        end if
    end if
    if slot.search=true and m.sectionIndex=0 and m.detail=invalid and m.zone<>"rows" and m.genre="" and m.missingArt[slot.titleId]<>true
        m.missingArt[slot.titleId]=true
        m.artRank.control="start"
    end if
end sub

sub rankAfterArtwork()
    if m.sectionIndex=0 and m.detail=invalid and m.zone<>"rows" and m.genre="" and m.query<>"" then showShelf()
end sub

sub onBackupArt(event as object)
    job=event.getRoSGNode()
    id=job.request.id
    if m.artJobs[id]=invalid or not m.artJobs[id].isSameNode(job) then return
    job.unobserveField("result")
    m.artJobs.delete(id)
    result=event.getData()
    if m.artLookups.count()>=128 then m.artLookups={}
    ttl=30000
    if validLabel(result.url) then ttl=1800000
    m.artLookups[id]={url:result.url,expires:m.artTime.totalMilliseconds()+ttl}
    if m.heroArt<>invalid and m.heroArt.waiting then advanceArt(m.heroArt)
    for each slot in m.slots
        if slot.waiting then advanceArt(slot)
    end for
end sub

sub settleArt(slot as object)
    status=slot.art.loadStatus
    if slot.fallbackText<>invalid then slot.fallbackText.visible=status<>"ready"
    if status="ready"
        if m.artWins.count()>=128 then m.artWins.clear()
        m.artWins[slot.cacheKey]=slot.art.uri
    else if status="failed"
        advanceArt(slot)
    end if
end sub

sub cardArtStatus(event as object)
    image=event.getRoSGNode()
    for each slot in m.slots
        if slot.art<>invalid and slot.art.isSameNode(image)
            settleArt(slot)
            return
        end if
    end for
end sub
