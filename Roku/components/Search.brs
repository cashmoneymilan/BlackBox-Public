' The native field receives whole phrases from Roku Voice. The D-pad and
' external keyboard update the same query, including an explicit clear.
sub prepareSearch()
    m.searchField=m.top.findNode("searchField")
    m.searchField.observeField("text","voiceQuery")
    m.searchField.observeField("isDictating","voiceQuery")
    m.alphabet="abcdefghijklmnopqrstuvwxyz1234567890"
    m.genres=["Action","Comedy","Crime","Drama","Animation","Sci-Fi","Horror","Thriller","Documentary","Romance"]
    m.keys=CreateObject("roSGNode","Group")
    ' Keep the native editor between the two half-height end caps.
    capsule(m.keys,96,142,1728,78,"Active")
    m.queryLabel=words(m.keys,"",135,142,1650,78,32,"Strong","0xffffffff","center")
    for i=0 to 38
        searchKey(m.keys,i,false)
    end for
    m.keyFocus=m.keys.createChild("Group")
    m.tiles=CreateObject("roSGNode","Group")
    for i=0 to 9
        x=596+(i mod 5)*252
        y=322+int(i/5)*110
        picture(m.tiles,"pkg:/images/Genre"+i.toStr()+".png",x,y,220,90)
        words(m.tiles,m.genres[i],14+x,y+32,196,48,23,"Strong")
    end for
end sub

sub syncSearch()
    if m.searchField=invalid then return
    active=m.sectionIndex=0 and m.detail=invalid and m.linkCode="" and m.selected=invalid
    if m.searchField.visible<>active
        m.searchField.visible=active
        m.searchField.active=active
        m.searchField.voiceEnabled=active
    end if
    if not active then return
    showQuery()
    if not m.searchField.isDictating and m.searchField.text<>m.query then m.searchField.text=m.query
end sub

' Keep the native editor for dictation and the keyboard dialog. The D-pad
' edits the entire string, so use the same centered Inter label as the keys.
sub showQuery()
    m.queryLabel.visible=not m.searchField.isDictating
    m.searchField.opacity=0
    if m.searchField.isDictating
        m.searchField.opacity=1
        return
    end if
    if m.query=""
        m.queryLabel.text=m.searchField.hintText
        m.queryLabel.color=m.searchField.hintTextColor
    else
        m.queryLabel.text=m.query
        m.queryLabel.color="0xffffffff"
    end if
end sub

sub searchClosed()
    if m.searchField.visible
        m.searchField.active=true
        m.searchField.voiceEnabled=true
    end if
end sub

sub voiceQuery()
    if not m.searchField.visible then return
    showQuery()
    if m.searchField.isDictating or m.searchField.text=m.query then return
    m.zone="keys"
    updateQuery(m.searchField.text)
end sub

sub updateQuery(value as string)
    m.query=left(value,75)
    m.missingArt={}
    m.genre=""
    m.cursor=0
    m.searchRows=[]
    m.message=""
    m.debounce.control="stop"
    if m.accountJob<>invalid and m.accountJob.request.kind="search"
        m.accountJob.unobserveField("result")
        m.accountJob=invalid
    end if
    if m.query.trim()<>"" then m.debounce.control="start"
    showShelf()
end sub

sub searchKey(group as object,i as integer,active as boolean)
    if i<36
        pill(group,96+(i mod 6)*78,322+int(i/6)*78,64,64,ucase(mid(m.alphabet,i+1,1)),active,"Glass")
    else if i=36
        pill(group,96,790,142,64,"Space",active)
    else if i=37
        pill(group,252,790,142,64,"",active,"Active","delete.left")
    else
        pill(group,408,790,142,64,"Clear",active)
    end if
end sub

sub highlightKey()
    clearGroup(m.keyFocus)
    if m.zone="keys" then searchKey(m.keyFocus,m.letter,true)
end sub

sub moveKey(dx as integer,dy as integer,key as string)
    i=m.letter
    if key="options"
        prompt("search")
        return
    else if key="play"
        if m.shown.count()>0 then m.zone="rows"
    else if key="OK"
        if i<36
            updateQuery(m.query+mid(m.alphabet,i+1,1))
        else if i=36
            updateQuery(m.query+" ")
        else if i=37 and m.query<>""
            updateQuery(left(m.query,len(m.query)-1))
        else
            updateQuery("")
        end if
        return
    else if dx<>0
        edge=(i<36 and i mod 6=5) or i=38
        if dx=1 and edge
            if m.query="" and m.genre=""
                m.zone="genres"
                m.chip=0
            else if m.shown.count()>0
                m.zone="rows"
            end if
        else if dx=1 or (i<36 and i mod 6>0) or i>36
            m.letter=i+dx
        end if
    else if dy<0
        if i<6
            m.zone="nav"
        else if i>=36
            m.letter=30+2*(i-36)
        else
            m.letter=i-6
        end if
    else if dy>0
        if i<30
            m.letter=i+6
        else if i<36
            m.letter=36+int((i-30)/2)
        else if m.shown.count()>0
            m.zone="rows"
        end if
    end if
    if m.zone="keys"
        highlightKey()
    else
        showShelf(true)
    end if
end sub

sub drawSearch()
    m.chrome.appendChild(m.keys)
    highlightKey()
    words(m.chrome,"Search",96,242,454,56,32,"Strong")
    words(m.chrome,"Play   Jump to results",96,878,454,48,22,"Text","0xc2c4ccff")
    words(m.chrome,"Options   Keyboard",96,926,454,48,22,"Text","0xc2c4ccff")
    m.columns=5
    heading="Results"
    empty=m.query="" and m.genre=""
    if empty
        m.shown=m.series
        words(m.chrome,"Browse",596,242,1200,56,32,"Strong")
        m.chrome.appendChild(m.tiles)
        if m.zone="genres"
            x=596+(m.chip mod 5)*252
            y=322+int(m.chip/5)*110
            picture(m.chrome,"pkg:/images/TileRing.png",x-10,y-10,240,110)
        end if
        heading="Worth a Look"
    else
        if m.genre<>""
            heading=m.genre
            m.shown=m.searchRows
        else
            m.shown=rankedSearch(m.rows,m.searchRows,m.query,m.missingArt)
        end if
    end if
    yy=242
    if empty then yy=548
    words(m.chrome,heading,596,yy,1200,56,32,"Strong")
    if m.shown.count()=0
        if m.zone="rows"
            m.zone="keys"
            highlightKey()
        end if
        if not empty
            note="No matches. Try another title."
            if m.debounce.control="start" or m.accountJob<>invalid then note="Searching…"
            words(m.chrome,note,596,yy+72,1200,56,27,"Text","0xc2c4ccff")
        end if
        return
    end if
    m.cursor=bounded(m.cursor,m.shown.count())
    gridCards()
end sub

' A catalogue can supply a well-formed poster URL that returns a 404.
' Try the alternate artwork and keep a readable card if both are missing.
sub searchArtStatus(event as object)
    image=event.getRoSGNode()
    status=image.loadStatus
    if status<>"failed" and status<>"ready" then return
    if m.sectionIndex<>0 or m.detail<>invalid then return
    for each slot in m.slots
        if slot.art<>invalid and slot.art.isSameNode(image) and slot.fallbackText<>invalid
            slot.fallbackText.visible=status<>"ready"
            if status="failed"
                if safeAddress(slot.background) and image.uri<>slot.background
                    image.uri=slot.background
                    return
                end if
                ' Never change the selection under a user browsing results.
                if m.zone<>"rows" and m.genre="" and m.missingArt[slot.titleId]<>true
                    m.missingArt[slot.titleId]=true
                    showShelf()
                end if
            end if
            return
        end if
    end for
end sub

sub searchGrid()
    y=322
    count=10
    if m.query="" and m.genre=""
        y=620
        count=5
    end if
    for i=0 to count-1
        idx=m.gridStart+i
        if idx>=m.shown.count() then exit for
        card(m.shown[idx],596+(i mod 5)*252,y+int(i/5)*432,false,idx)
    end for
end sub
