' Retro uses the same FHD layout and weights as Android TV. Artwork stays
' mounted during focus changes, only visible windows of shelves are decoded.
sub clearGroup(group as object)
    if group.getChildCount() > 0 then group.removeChildrenIndex(group.getChildCount(),0)
end sub

function groupAt(parent as object, x as integer, y as integer) as object
    g = parent.createChild("Group")
    g.translation = [x,y]
    return g
end function

function picture(parent as object, uri as string, x as integer, y as integer, w as integer, h as integer, mode = "scaleToFill" as string) as object
    node = parent.createChild("Poster")
    node.translation = [x,y]
    node.width = w
    node.height = h
    node.loadDisplayMode = mode
    if left(uri,5) = "https"
        node.loadWidth = w
        node.loadHeight = h
    end if
    node.uri = uri
    return node
end function

sub fillArea(parent as object,x as integer,y as integer,w as integer,h as integer,ink as string)
    rect = parent.createChild("Rectangle")
    rect.translation = [x,y]
    rect.width = w
    rect.height = h
    rect.color = ink
end sub

function words(parent as object,value as dynamic,x as integer,y as integer,w as integer,h as integer,size as integer,weight="Text" as string,ink="0xffffffff" as string,align="left" as string,lines=1 as integer) as object
    label = parent.createChild("Label")
    label.translation = [x,y]
    label.width = w
    label.height = h
    label.horizAlign = align
    label.vertAlign = "center"
    label.wrap = lines > 1
    label.numLines = lines
    label.color = ink
    cacheKey = weight+size.toStr()
    if m.fonts[cacheKey] = invalid
        face = CreateObject("roSGNode","Font")
        face.uri = "pkg:/fonts/Inter"+weight+".ttf"
        face.size = size
        m.fonts[cacheKey] = face
    end if
    label.font = m.fonts[cacheKey]
    if validLabel(value) then label.text = value
    return label
end function

sub capsule(parent as object,x as integer,y as integer,w as integer,h as integer,shade as string)
    if shade = "" then return
    g = groupAt(parent,x,y)
    half = int(h/2)
    ink="0xffffffff"
    if shade="Accent"
        shade="Focus"
        ink=m.accent
    end if
    uri = "pkg:/images/"+shade+".png"
    if w = h
        circle=picture(g,uri,0,0,h,h)
        circle.blendColor=ink
        return
    end if
    a = groupAt(g,0,0)
    a.clippingRect = [0,0,half,h]
    head=picture(a,uri,0,0,h,h)
    center=picture(g,"pkg:/images/"+shade+"Center.png",half,0,w-h,h)
    b = groupAt(g,w-h,0)
    b.clippingRect = [half,0,half,h]
    tail=picture(b,uri,0,0,h,h)
    for each part in [head,center,tail]
        part.blendColor=ink
    end for
end sub

function pill(parent as object,x as integer,y as integer,w as integer,h as integer,title as string,active as boolean,shade="Active" as string,icon="" as string) as dynamic
    ink = "0xffffffff"
    if active
        shade = "Focus"
        ink = "0x101114ff"
        if icon <> "" then icon += "-dark"
    end if
    capsule(parent,x,y,w,h,shade)
    if icon <> ""
        ix = int((w-30)/2)
        if title <> "" then ix = 24
        picture(parent,"pkg:/images/"+icon+".png",x+ix,y+(h-30)/2,30,30)
    end if
    if title = "" then return invalid
    if icon <> "" then return words(parent,title,x+44,y,w-56,h,23,"Strong",ink,"center")
    return words(parent,title,x,y,w,h,23,"Strong",ink,"center")
end function

function episodeLabel(ep as object) as string
    if m.state.resumeAt[ep.id]<>invalid then return "Resume"
    return "Play S"+ep.season.toStr()+", E"+ep.episode.toStr()
end function

sub navigationBar()
    picture(m.chrome,"pkg:/images/Word.png",92,56,180,40)
    capsule(m.chrome,702,44,516,66,"Glass")
    for i = 0 to 4
        idx = m.nav[i]
        selected = idx = m.sectionIndex
        shade = ""
        if selected then shade = "Accent"
        title = m.names[idx]
        icon = ""
        if i = 0 then icon = "magnifyingglass"
        if i = 4 then icon = "gearshape"
        if icon <> "" then title = ""
        xx = [708,768,896,1008,1158]
        widths = [54,124,108,146,54]
        pill(m.chrome,xx[i],50,widths[i],54,title,selected and m.zone = "nav",shade,icon)
    end for
    if m.partner<>invalid
        other=m.people[m.partner.idx]
        style=pictureFor(other)
        accentCircle(m.chrome,1756,40,72,viewerAccent(style))
        drawViewer(m.chrome,other,style,1760,44,64)
    end if
    xx=1760
    if m.partner<>invalid then xx=1682
    who=m.people[m.profileIndex]
    accentCircle(m.chrome,xx-4,40,72,m.accent)
    drawViewer(m.chrome,who,pictureFor(who),xx,44,64)
end sub

sub heroStatus()
    if m.heroArt<>invalid then settleArt(m.heroArt)
end sub

sub logoStatus(event as object)
    if m.logo = invalid or not event.getRoSGNode().isSameNode(m.logo) then return
    m.headline.visible = m.logo.loadStatus <> "ready"
end sub

sub heroPanel(row as dynamic,detail as boolean)
    if row = invalid
        m.hero.visible = false
        m.scrim.visible = false
        if m.seriesJob <> invalid or m.movieJob <> invalid
            picture(m.chrome,"pkg:/images/Word.png",780,500,360,80)
        else
            words(m.chrome,"Your library",96,300,960,90,60,"Display")
            words(m.chrome,"Connect a feed or link your account to start watching.",96,408,1200,60,30)
            pill(m.chrome,96,512,236,64,"Add a source",m.zone = "hero")
        end if
        return
    end if
    if row.cloud=true and row.episode=invalid and row.type<>"live" and left(row.id,2)="tt" and (not validLabel(row.meta) or (detail and not validLabel(row.description))) and row.requested<>true
        row.requested = true
        if m.infoJob <> invalid then m.infoJob.unobserveField("result")
        m.infoJob = CreateObject("roSGNode","AccountTask")
        m.infoJob.request = {kind:"info",id:row.id,category:row.type}
        m.infoJob.observeField("result","onInfo")
        m.infoJob.control = "run"
    end if
    m.hero.visible = true
    m.scrim.visible = true
    offset = 0
    if detail then offset = -86
    ' Give the whole frame its native aspect, including the top of the subject.
    artWidth = int((700+offset)*16/9)
    for each layer in [m.hero,m.scrim]
        layer.width = artWidth
        layer.height = 700+offset
        layer.translation = [1920-artWidth,0]
    end for
    epLabel=resumeEpisode(row)
    detailLabel=resumeSubtitle(row)
    artKey = row.id + offset.toStr() + detailLabel
    if validLabel(row.meta) then artKey += row.meta
    if validLabel(row.description) then artKey += row.description
    if validLabel(row.background) then artKey+=row.background
    if validLabel(row.poster) then artKey+=row.poster
    if m.detailKey <> artKey
        m.detailKey = artKey
        clearGroup(m.copy)
        art = ""
        if safeAddress(row.poster) then art = row.poster
        if safeAddress(row.background) then art = row.background
        m.otherArt = art
        logo = row.logo
        if left(row.id,2) = "tt" and row.cloud = true and row.episode = invalid
            if not safeAddress(logo) then logo = "https://images.metahub.space/logo/medium/"+row.id+"/img"
            if not safeAddress(row.background) then m.otherArt = "https://images.metahub.space/background/medium/"+row.id+"/img"
            art = m.otherArt
            if row.type = "series"
                epPath="1/1"
                if epLabel<>"" then epPath=mid(epLabel,2).replace(" E","/")
                art="https://episodes.metahub.space/"+row.id+"/"+epPath+"/w1280.jpg"
            end if
        end if
        m.heroArt=artPlan(row,true,art)
        m.heroArt.art=m.hero
        if m.heroArt.choices.count()=0 then m.hero.uri=""
        advanceArt(m.heroArt)
        if m.hero.loadStatus="failed" then settleArt(m.heroArt)
        m.headline = words(m.copy,row.title,96,202+offset,928,176,62,"Display","0xffffffff","left",2)
        m.logo = invalid
        if safeAddress(logo)
            m.logo = picture(m.copy,logo,96,214+offset,384,156,"scaleToFit")
            m.logo.observeField("loadStatus","logoStatus")
            m.headline.visible = m.logo.loadStatus <> "ready"
        end if
        info = row.meta
        if not validLabel(info) then info = ucase(row.type)
        if detailLabel<>"" and not detail then info=detailLabel+"     ·     "+info
        words(m.copy,info,96,388+offset,1020,40,22,"Text","0xc2c4ccff")
        words(m.copy,row.description,96,434+offset,828,82,27,"Text","0xeeeeefff","left",2)
    end if
    primary = "Play"
    if row.type = "series" then primary = "Play S1, E1"
    if row.episode <> invalid then primary = "Play S"+row.season.toStr()+", E"+row.episode.toStr()
    if detail and m.seasonRows<>invalid and m.shown.count()>0
        primary = episodeLabel(m.shown[m.cursor])
    else if m.state.resumeAt[row.id] <> invalid or validLabel(row.lastEpisode)
        primary = "Resume"
        if validLabel(row.finishedVideo)
            primary="Episodes"
            if row.lastEpisode<>row.finishedVideo then primary="Up next"
        end if
    end if
    if row.type = "live" then primary = "Watch live"
    m.playCaption = pill(m.chrome,96,542+offset,236,64,primary,m.zone="hero" and m.action=0,"Active","play.fill")
    if detail
        label = "Watchlist"
        icon = "plus"
        if isSaved(row)
            icon = "checkmark"
            label = "Saved"
        end if
        pill(m.chrome,348,456,206,64,label,m.zone="hero" and m.action=1,"Active",icon)
    else
        pill(m.chrome,348,542,208,64,"More Info",m.zone="hero" and m.action=1,"Active","info.circle")
    end if
end sub

sub card(row as object,x as integer,y as integer,wide as boolean,idx as integer)
    w = 220
    h = 330
    shape = "Poster"
    if wide
        w = 404
        h = 227
        shape = "Wide"
    end if
    parent = m.cards
    if idx>=0 and m.band<>invalid then parent = m.tray
    progressLabel=""
    if wide and row.cloud=true and row.episode=invalid then progressLabel=resumeSubtitle(row)
    key = shape+row.id+"|"+progressLabel
    searchResult = m.sectionIndex=0 and m.detail=invalid and (m.query<>"" or m.genre<>"")
    if searchResult then key = "Search"+key
    ' Only reuse an unchanged presentation, including when a provider
    ' refreshes a title or poster in place.
    if m.pool[key]<>invalid and m.pool[key].count()>0
        slot = m.pool[key].pop()
        if slot.poster=row.poster and slot.background=row.background and slot.title=row.title and slot.caption=row.label and slot.description=row.description and slot.episodeName=row.episodeName and slot.kind=row.type and slot.cloud=row.cloud and slot.episode=row.episode and slot.year=row.year
            if not parent.isSameNode(slot.parent)
                slot.parent.removeChild(slot.group)
                parent.appendChild(slot.group)
                slot.parent = parent
            end if
            if x<>slot.x or y<>slot.y then slot.group.translation = [x,y]
            slot.x = x
            slot.y = y
            slot.idx = idx
            m.slots.push(slot)
            if m.startup and x=96 then m.firstArt = slot.art
            return
        end if
        slot.parent.removeChild(slot.group)
    end if
    g = groupAt(parent,x,y)
    g.scaleRotateCenter = [w/2,h/2]
    area = g.createChild("MaskGroup")
    area.maskUri = "pkg:/images/"+shape+"Mask.png"
    area.maskSize = [w,h]
    fillArea(area,0,0,w,h,"0x262931ff")
    plan=artPlan(row,wide)
    initial=""
    if plan.choices.count()>0 then initial=plan.choices[0]
    img=reuseArt(initial,w,h)
    if img=invalid
        img=picture(area,"",0,0,w,h,"scaleToFit")
        img.loadWidth=w
        img.loadHeight=h
    else
        area.appendChild(img)
    end if
    fallbackText=words(area,row.title,12,0,w-24,h,24,"Strong","0xffffffff","center",2)
    fallbackText.visible=img.loadStatus<>"ready"
    if m.startup and x=96 then m.firstArt=img
    if row.type = "live"
        capsule(g,14,14,90,34,"Black")
        words(g,"LIVE",14,14,90,34,18,"Display","0xffffffff","center")
    end if
    ring = picture(g,"pkg:/images/"+shape+"Ring.png",-10,-10,w+20,h+20)
    ring.visible = false
    caption = row.label
    if validLabel(row.episodeName) then caption = row.episode.toStr()+". "+row.episodeName
    words(g,caption,0,h+12,w,36,22,"Strong")
    if wide
        subtitle=row.description
        if progressLabel<>"" then subtitle=progressLabel
        words(g,subtitle,0,h+44,w,30,19,"Text","0xb8bbc4ff")
    end if
    if searchResult
        kind="Movie"
        if row.type="series" then kind="Series"
        if row.type="live" then kind="Live"
        if validLabel(row.year) then kind+=" · "+left(row.year,4)
        words(g,kind,0,h+44,w,30,19,"Text","0xb8bbc4ff")
    end if
    plan.append({
        area:area, search:searchResult, group:g, ring:ring, idx:idx, key:key, parent:parent, x:x, y:y, art:img
        fallbackText:fallbackText, year:row.year, titleId:row.id
        poster:row.poster, background:row.background, title:row.title, caption:row.label
        description:row.description, episodeName:row.episodeName, kind:row.type
        cloud:row.cloud, episode:row.episode
    })
    m.slots.push(plan)
    img.observeField("loadStatus","cardArtStatus")
    advanceArt(plan)
end sub

sub focusCards()
    ' Keep the outline stationary when the row slides beneath the same
    ' column. It uses the same center, scale and artwork as the selected card.
    if m.focusedSlot<>invalid
        m.focusedSlot.ring.visible = false
        m.focusedSlot.group.scale = [1,1]
        clearGroup(m.marker)
        m.focusedSlot.group.appendChild(m.focusedSlot.ring)
        m.focusedSlot = invalid
    end if
    if m.zone<>"rows" and m.zone<>"episodes" then return
    for each slot in m.slots
        if slot.idx=m.cursor
            slot.group.scale = m.marker.scale
            m.marker.translation = [slot.x,slot.y]
            m.marker.scaleRotateCenter = slot.group.scaleRotateCenter
            slot.group.removeChild(slot.ring)
            m.marker.appendChild(slot.ring)
            slot.ring.visible = true
            m.focusedSlot = slot
            return
        end if
    end for
end sub

sub strip(rail as object, start as integer, y as integer, active as boolean, heading=true as boolean)
    if heading and rail.name <> "" then words(m.headings,rail.name,96,y-72,1600,48,33,"Strong")
    stepX = 252
    limit = 7
    if rail.wide
        stepX = 436
        limit = 4
    end if
    low = 0
    if active and (m.zone="rows" or m.zone="episodes")
        m.band = {first:start,rail:rail,y:y,stride:stepX}
        ' Warm two neighbors on either side during remote scrolling.
        low=-bounded(start,3)
        limit+=2
    end if
    for i = low to limit
        if start+i >= rail.items.count() then exit for
        idx = -1
        if active then idx = start+i
        card(rail.items[start+i],96+i*stepX,y,rail.wide,idx)
    end for
end sub

function bounded(value as integer,count as integer) as integer
    if value < 0 or count <= 0 then return 0
    if value >= count then return count-1
    return value
end function

sub showShelf(keepTabs=false as boolean)
    if m.picking=true then return
    if not keepTabs then discardTabs()
    syncSearch()
    beginCards()
    clearGroup(m.chrome)
    clearGroup(m.toast)
    m.copy.visible = false
    m.hero.visible = false
    m.scrim.visible = false
    m.cards.visible = true
    m.copy.translation = [0,0]
    if m.linkCode <> ""
        m.cards.visible = false
        finishCards()
        words(m.chrome,"Link Stremio",96,260,1728,94,46,"Strong","0xffffffff","center")
        words(m.chrome,m.linkCode,96,382,1728,158,108,"Display","0xffffffff","center")
        words(m.chrome,"Open link.stremio.com on your phone and enter this code.",96,576,1728,64,30,"Text","0xc2c4ccff","center")
        return
    end if
    if m.detail <> invalid
        drawDetail()
    else
        navigationBar()
        if m.sectionIndex = 1
            drawHome()
        else if m.sectionIndex = 5
            drawSettings()
        else if m.sectionIndex = 0
            drawSearch()
        else
            drawGrid()
        end if
    end if
    finishCards()
    if m.message <> ""
        capsule(m.toast,424,956,1072,70,"Black")
        words(m.toast,m.message,448,956,1024,70,24,"Strong","0xffffffff","center")
    end if
end sub

sub drawHome()
    m.rails = homeShelves(m.rows,m.series,m.movies,m.state)
    m.shown = []
    m.rail = bounded(m.rail,m.rails.count())
    if m.rails.count() > 0
        m.shown = m.rails[m.rail].items
        m.cursor = bounded(m.cursor,m.shown.count())
        if m.feature = invalid
            m.feature = homeFeature(m.rails,m.series)
        end if
    end if
    if m.zone = "rows" and m.shown.count()=0 then m.zone = "hero"
    if m.zone <> "rows" or m.shown.count() = 0
        m.copy.visible = true
        heroPanel(m.feature,false)
        if m.rails.count() = 0
            m.cards.visible = false
            return
        end if
        first = m.rails[0]
        if m.holdHome
            first = m.firstRail
        else
            m.firstRail = first
        end if
        strip(first,0,774,false)
        return
    end if
    homeRows()
end sub

sub homeRows()
    current = m.rails[m.rail]
    start = windowStart(m.cursor,m.shown.count(),current.wide)
    strip(current,start,242,true)
    if m.rail+1 < m.rails.count()
        yy = 748
        if current.wide then yy = 664
        strip(m.rails[m.rail+1],0,yy,false)
    end if
end sub

function windowStart(index as integer, count as integer,wide as boolean) as integer
    n = 7
    if wide then n = 4
    return bounded(index-int(n/2),count-n+1)
end function

sub drawDetail()
    m.copy.visible = true
    heroPanel(m.detail,true)
    if m.seasonRows = invalid
        m.cards.visible = false
        if m.movies.count() > 0 and m.detail.type = "movie"
            m.cards.visible = true
            if m.zone="rows"
                m.shown = m.movies
                m.cursor = bounded(m.cursor,m.shown.count())
            end if
            strip(shelfGroup("Worth a Look",m.movies),windowStart(m.cursor,m.movies.count(),false),706,true)
        end if
        return
    end if
    idx = bounded(m.seasonIndex-5,m.seasons.count()-10)
    for i = 0 to 10
        if i+idx >= m.seasons.count() then exit for
        shade = "Glass"
        if i+idx = m.seasonIndex then shade = "Active"
        pill(m.chrome,96+i*158,620,146,54,"Season "+m.seasons[i+idx].toStr(),m.zone="seasons" and i+idx=m.seasonIndex,shade)
    end for
    start = windowStart(m.cursor,m.shown.count(),true)
    strip(shelfGroup("",m.shown,true),start,716,true)
    words(m.chrome,m.shown.count().toStr()+" episodes",96,1030,680,40,20,"Text","0xb8bbc4ff")
end sub

sub drawGrid()
    live = m.sectionIndex = 3
    title = m.names[m.sectionIndex]
    rows = shelfItems(m.rows,title,"",m.state)
    if live
        m.filters = ["All"]
        for each row in rows
            category = channelGroup(row)
            if positionOf(m.filters,category)<0 then m.filters.push(category)
        end for
    else
        m.filters = ["Watchlist","In progress","Pinned"]
        for each idx in m.state.titles
            found = false
            for each row in rows
                if row.id = idx then found = true
            end for
            if not found then rows.push(m.state.titles[idx])
        end for
    end if
    m.chip = bounded(m.chip,m.filters.count())
    m.shown = []
    for each row in rows
        if live
            if m.chip = 0 or m.filters[m.chip] = channelGroup(row) then m.shown.push(row)
        else if m.chip = 0 and row.type <> "live" and isSaved(row)
            m.shown.push(row)
        else if m.chip = 1 and (m.state.resumeAt[row.id]<>invalid or validLabel(row.lastEpisode))
            m.shown.push(row)
        else if m.chip = 2 and row.type = "live"
            m.shown.push(row)
        end if
    end for
    m.cursor = bounded(m.cursor,m.shown.count())
    if m.shown.count() = 0 and m.zone = "rows" then m.zone = "empty"
    words(m.chrome,title,96,148,248,78,46,"Display")
    xx = 344
    for i = 0 to m.filters.count()-1
        shade = "Glass"
        if m.chip = i then shade = "Active"
        label = m.filters[i]
        if live and i = 0 then label += "  "+rows.count().toStr()
        w = 58+len(label)*14
        pill(m.chrome,xx,160,w,56,label,m.zone="chips" and m.chip=i,shade)
        xx += w + 14
    end for
    if m.shown.count() = 0
        m.cards.visible = false
        empty = "Your watchlist is empty"
        if m.chip = 1 then empty = "No shows in progress"
        if m.chip = 2 then empty = "No pinned channels"
        action = "Browse Home"
        if live
            empty = "No live channels yet"
            action = "Manage sources"
        end if
        words(m.chrome,empty,96,412,1728,82,46,"Strong","0xffffffff","center")
        pill(m.chrome,824,544,272,66,action,m.zone="empty")
        return
    end if
    m.columns = 7
    if live or m.chip = 2 then m.columns = 4
    heading = m.filters[m.chip]
    if live then heading = "On Now"
    words(m.chrome,heading,96,246,1300,56,32,"Strong")
    gridCards()
end sub

sub gridCards()
    stride = 432
    if m.columns=4 then stride = 324
    first = int(m.cursor/m.columns)*m.columns
    m.gridStart = first
    if m.sectionIndex=0 and m.detail=invalid
        searchGrid()
        return
    end if
    for i = 0 to m.columns*3-1
        if first+i >= m.shown.count() then exit for
        yy = 322+int(i/m.columns)*stride
        if yy > 1080 then exit for
        card(m.shown[first+i],96+(i mod m.columns)*(1764\m.columns),yy,m.columns=4,first+i)
    end for
end sub

sub drawSettings()
    m.cards.visible = false
    words(m.chrome,"Settings",96,160,1200,94,48,"Display")
    labels=["Switch Profile","Sign In to Stremio","Add Private Source","Refresh","Autoplay next episode · On","Show skip buttons · On","Home · "+m.state.homeMode,"Disconnect"]
    if m.token<>"" then labels[1]="Sync Now"
    if m.token<>"" then labels[3]="Refresh Catalog"
    if m.state.autoNext=false then labels[4]="Autoplay next episode · Off"
    if m.state.skipIntros=false then labels[5]="Show skip buttons · Off"
    if m.token<>"" and m.people[m.profileIndex].owner then labels[7]="Sign Out"
    for i=0 to labels.count()-1
        pill(m.chrome,96,312+i*86,432,72,labels[i],m.zone="settings" and m.controls=i,"Glass")
    end for
    name=m.profiles[m.profileIndex]
    info="Choose Switch Profile to add a profile or start Watch Together. Press * on an unlocked profile to change its picture."
    if m.partner<>invalid
        name+=" + "+m.people[m.partner.idx].name
        info="Watch Together saves progress for both viewers. Choose Switch Profile to end the session."
    end if
    words(m.chrome,name,676,308,1000,74,44,"Strong")
    words(m.chrome,info,676,400,1000,148,28,"Text","0xb8bbc4ff","left",3)
    account="Stremio · Not linked"
    if m.token<>"" then account="Stremio · Connected"
    feed="Private source · Not connected"
    if m.state.address<>"" then feed="Private source · Connected"
    words(m.chrome,account,676,556,1100,52,26,"Strong")
    words(m.chrome,feed,676,634,1100,52,26,"Strong")
    headings=["Profiles","Account","Sources","Sources","Playback","Playback","Home","Account"]
    notes=["Each viewer has a separate watchlist and viewing history.","Sign in to bring your sources and progress to this Roku.","Connect a private feed with its HTTPS link.","Refresh the catalog and your private feed.","Up Next waits 10 seconds after the episode ends.","Press OK to skip an intro or recap. Subtitles start off.","Press OK to change the first row. Empty rows stay hidden.","Disconnecting clears local data for this profile."]
    if m.token<>"" then notes[1]="Sync this profile’s watchlist, progress and ratings."
    if m.token<>"" and m.people[m.profileIndex].owner then notes[7]="Signing out disconnects this Roku and clears this profile’s local data."
    words(m.chrome,headings[m.controls],676,764,1000,52,26,"Strong")
    words(m.chrome,notes[m.controls],676,820,1000,104,26,"Text","0xb8bbc4ff","left",2)
    if validLabel(m.settingsVersion) then words(m.chrome,"BlackBox "+m.settingsVersion,676,946,1000,52,23,"Text","0xb8bbc4ff")
end sub

sub onInfo(event as object)
    if m.infoJob = invalid or not event.getRoSGNode().isSameNode(m.infoJob) then return
    m.infoJob = invalid
    data = event.getData()
    if not data.success then return
    for each row in [m.feature,m.detail]
        if row<>invalid and row.id=data.info.id then row.append(data.info)
    end for
    showShelf()
end sub
