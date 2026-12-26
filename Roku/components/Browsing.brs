' Tab previews are discarded after any content or profile change. Keep
' just the first viewport of each visited tab, with no copy of source data.
sub newPage()
    m.page = m.pages.createChild("Group")
    m.cards = m.page.createChild("Group")
    m.headings = m.cards.createChild("Group")
    m.chrome = m.page.createChild("Group")
    m.slots = []
end sub

sub discardTabs()
    for each key in m.tabs
        m.pages.removeChild(m.tabs[key].page)
    end for
    m.tabs = {}
end sub

sub selectTab(idx as integer)
    clearGroup(m.toast)
    if m.chip=0 and m.cursor=0 and m.rail=0 and not (m.sectionIndex=1 and m.holdHome)
        m.page.visible = false
        m.tabs[m.sectionIndex.toStr()] = {page:m.page,cards:m.cards,headings:m.headings,chrome:m.chrome,slots:m.slots}
    else
        m.pages.removeChild(m.page)
    end if
    changePage(idx)
    key = idx.toStr()
    cached = m.tabs[key]
    if cached = invalid
        newPage()
        showShelf(true)
        return
    end if
    m.tabs.delete(key)
    m.page = cached.page
    m.cards = cached.cards
    m.headings = cached.headings
    m.chrome = cached.chrome
    m.slots = cached.slots
    for each slot in m.slots
        if slot.waiting
            advanceArt(slot)
        else
            settleArt(slot)
        end if
    end for
    m.page.visible = true
    syncSearch()
    m.copy.visible = idx=1
    m.hero.visible = idx=1 and m.feature<>invalid
    m.scrim.visible = m.hero.visible
end sub

' Reconcile only the visible windows. An ID may appear twice on Home, so a
' matched slot must be consumed once. Don't retain a row or its playback URL.
sub beginCards(activeOnly=false as boolean)
    m.pool = {}
    m.pool.setModeCaseSensitive()
    liveSlots = []
    for each slot in m.slots
        if activeOnly and slot.idx<0
            liveSlots.push(slot)
        else
            if m.pool[slot.key]=invalid then m.pool[slot.key]=[]
            m.pool[slot.key].push(slot)
        end if
    end for
    m.slots = liveSlots
    if not activeOnly
        m.slide.control = "stop"
        m.tray.translation = [0,0]
        m.band = invalid
        clearGroup(m.headings)
    end if
end sub

sub finishCards()
    for each key in m.pool
        for each slot in m.pool[key]
            retainArt(slot)
            slot.parent.removeChild(slot.group)
        end for
    end for
    m.pool = invalid
    focusCards()
end sub

sub scrollCards(oldRail as integer)
    clearGroup(m.toast)
    if oldRail<>m.rail
        m.shown = m.rails[m.rail].items
        m.cursor = bounded(m.cursor,m.shown.count())
        beginCards()
        homeRows()
        finishCards()
        return
    end if
    if m.zone="episodes" then m.playCaption.text = episodeLabel(m.shown[m.cursor])
    if m.band=invalid
        if m.gridStart<>int(m.cursor/m.columns)*m.columns
            beginCards()
            gridCards()
            finishCards()
            return
        end if
    else
        band = m.band
        first = windowStart(m.cursor,m.shown.count(),band.rail.wide)
        if first<>band.first
            delta = (first-band.first)*band.stride
            displacement = m.tray.translation[0]+delta
            m.slide.control = "stop"
            beginCards(true)
            strip(band.rail,first,band.y,true,false)
            finishCards()
            ' A held key retargets from the current position, never queues moves.
            if abs(displacement)>band.stride then displacement=delta
            m.tray.translation = [displacement,0]
            m.glide.keyValue = [[displacement,0],[0,0]]
            m.slide.control = "start"
            return
        end if
    end if
    focusCards()
end sub
