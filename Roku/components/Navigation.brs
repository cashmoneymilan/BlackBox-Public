function positionOf(items as object, value as dynamic) as integer
    for i = 0 to items.count()-1
        if items[i] = value then return i
    end for
    return -1
end function

sub prepareEpisodes(items as object, lastId as dynamic)
    m.seasonRows = items
    m.seasons = seasonNumbers(items)
    m.seasonIndex = 0
    for each entry in items
        if entry.id = lastId then m.seasonIndex = positionOf(m.seasons,entry.season)
    end for
    m.shown = episodesIn(items,m.seasons[m.seasonIndex])
    m.cursor = 0
    for i = 0 to m.shown.count()-1
        if m.shown[i].id = lastId then m.cursor = i
    end for
end sub

sub openTitle(row as object,autoPlay as boolean)
    if m.detail = invalid
        m.previous = {zone:m.zone,cursor:m.cursor,action:m.action,shown:m.shown}
    end if
    m.zone = "hero"
    m.detail = row
    m.seasonRows = invalid
    m.shown = []
    m.cursor = 0
    m.action = 0
    m.autoPlay = autoPlay
    if row.type = "series"
        if row.cloud = true
            accountRequest({kind:"episodes",row:row})
        else
            items = []
            for each item in m.feedRows
                if item.type = "series" and item.series = row.series then items.push(item)
            end for
            if items.count() > 0 then prepareEpisodes(items,row.id)
        end if
    end if
    showShelf()
end sub

sub leaveTitle()
    m.restartVideo=invalid
    if m.accountJob <> invalid
        if m.accountJob.request.kind = "episodes" or m.accountJob.request.kind = "resolve"
            m.accountJob.unobserveField("result")
            m.accountJob = invalid
        end if
    end if
    m.autoPlay = false
    m.detail = invalid
    m.seasonRows = invalid
    m.zone = m.previous.zone
    m.cursor = m.previous.cursor
    m.action = m.previous.action
    m.shown = m.previous.shown
    showShelf()
end sub

sub searchNow()
    m.debounce.control = "stop"
    if m.sectionIndex <> 0 or m.detail <> invalid then return
    if m.query <> "" or m.genre <> "" then accountRequest({kind:"search",query:m.query,genre:m.genre})
end sub

sub toggleSaved(row as object)
    adding=not isSaved(row)
    if not adding
        m.state.saved.delete(row.id)
        m.state.titles.delete(row.id)
        m.message = "Removed"
    else
        m.state.saved[row.id] = true
        m.message = "Added to Watchlist"
        if row.type = "live"
            m.message = "Pinned"
        else if row.cloud = true
            m.state.titles[row.id] = {id:row.id,title:row.title,label:row.label,poster:row.poster,type:row.type,cloud:true}
        end if
    end if
    if m.token<>"" and row.cloud=true and (row.type="movie" or row.type="series")
        m.state.edits[row.id]={id:row.id,kind:row.type,title:row.title,add:adding,at:CreateObject("roDateTime").toISOString()}
        sendProgress()
    end if
    persist()
end sub

function isSaved(row as object) as boolean
    if m.state.edits<>invalid and m.state.edits[row.id]<>invalid then return m.state.edits[row.id].add
    if m.syncedSaves<>invalid and m.syncedSaves[row.id]<>invalid then return m.syncedSaves[row.id]
    return m.state.saved[row.id]=true
end function

sub changePage(idx as integer)
    m.holdHome = false
    m.sectionIndex = idx
    m.zone = "nav"
    m.chip = 0
    m.rail = 0
    m.action = 0
    m.cursor = 0
    m.debounce.control = "stop"
    m.shown = []
end sub

sub settingsAction()
    if m.controls = 0 then prompt("profiles")
    if m.controls = 1 and m.token = "" then accountRequest({kind:"link"})
    if m.controls = 2 then prompt("feed")
    if m.controls = 3 and m.state.address <> "" then loadFeed(m.state.address)
    if (m.controls = 1 or m.controls = 3) and m.token <> "" then accountRequest({kind:"library"})
    if m.controls = 3
        m.seriesJob = discover("series")
        m.movieJob = discover("movie")
    end if
    if m.controls=4 or m.controls=5
        if m.controls=4 then m.state.skipIntros=(m.state.skipIntros=false)
        if m.controls=5 then m.state.autoNext=(m.state.autoNext=false)
        persist()
        showShelf()
    end if
    if m.controls=6
        modes=["Continue","Football","Shows","Pinned"]
        m.state.homeMode=modes[(positionOf(modes,m.state.homeMode)+1) mod modes.count()]
        m.holdHome=false
        m.feature=invalid
        persist()
        discardTabs()
    end if
    if m.controls = 7 then prompt("disconnect")
end sub

function navigate(key as string) as boolean
    m.message = ""
    oldZone = m.zone
    oldRail = m.rail
    dx = 0
    dy = 0
    if key = "right" then dx = 1
    if key = "left" then dx = -1
    if key = "down" then dy = 1
    if key = "up" then dy = -1
    enter = key = "OK" or key = "play"
    if key = "back"
        if m.detail <> invalid
            leaveTitle()
            return true
        else if m.zone = "nav"
            if m.sectionIndex = 1 then return false
            changePage(1)
            m.zone = "hero"
        else if m.zone = "rows" and m.sectionIndex = 1
            m.zone = "hero"
            m.rail = 0
            m.cursor = 0
        else
            m.zone = "nav"
        end if
    else if m.zone = "nav"
        if dx <> 0
            idx = (positionOf(m.nav,m.sectionIndex)+dx+5) mod 5
            selectTab(m.nav[idx])
            return true
        else if enter or dy = 1
            if m.sectionIndex = 1 then m.zone = "hero"
            if m.sectionIndex = 0 then m.zone = "keys"
            if m.sectionIndex = 5 then m.zone = "settings"
            if m.sectionIndex = 3 or m.sectionIndex = 4 then m.zone = "chips"
        end if
    else if m.zone = "settings"
        if dy < 0 and m.controls = 0 then m.zone = "nav"
        m.controls = bounded(m.controls+dy,8)
        if enter then settingsAction()
    else if m.zone = "hero"
        m.action = bounded(m.action+dx,2)
        if m.detail <> invalid
            if dy > 0 and m.seasonRows <> invalid then m.zone = "seasons"
            if dy > 0 and m.detail.type = "movie" and m.movies.count()>0
                m.zone = "rows"
                m.shown = m.movies
            end if
            if (enter and m.action = 1) or key = "options"
                toggleSaved(m.detail)
            else if enter
                if m.seasonRows <> invalid
                    choose(m.shown[m.cursor])
                else
                    choose(m.detail)
                end if
                return true
            end if
        else if dy < 0
            m.zone = "nav"
        else if dy > 0 and m.rails.count() > 0
            m.zone = "rows"
            m.rail = 0
            if m.holdHome
                for i=0 to m.rails.count()-1
                    if m.rails[i].name=m.firstRail.name then m.rail=i
                end for
            end if
            m.holdHome = false
            m.cursor = 0
        else if enter
            if m.feature = invalid
                prompt("settings")
            else if m.action = 0
                choose(m.feature)
            else
                openTitle(m.feature,false)
            end if
            return true
        else if key = "options" and m.feature <> invalid
            toggleSaved(m.feature)
        end if
    else if m.zone = "seasons" or m.zone = "episodes"
        jump = 0
        if m.zone = "seasons" then jump = dx
        if key = "fastforward" then jump = 1
        if key = "rewind" then jump = -1
        if jump <> 0
            m.seasonIndex = bounded(m.seasonIndex+jump,m.seasons.count())
            m.shown = episodesIn(m.seasonRows,m.seasons[m.seasonIndex])
            m.cursor = 0
        else if m.zone = "seasons"
            if dy < 0 then m.zone = "hero"
            if dy > 0 or enter then m.zone = "episodes"
        else
            m.cursor = bounded(m.cursor+dx,m.shown.count())
            if dy < 0 then m.zone = "seasons"
            if enter
                choose(m.shown[m.cursor])
                return true
            end if
        end if
    else if m.zone = "chips"
        if dy < 0 then m.zone = "nav"
        if dx<>0
            m.chip = bounded(m.chip+dx,m.filters.count())
            m.cursor = 0
        end if
        if dy > 0 or enter
            m.zone = "rows"
            if m.shown.count() = 0 then m.zone = "empty"
        end if
    else if m.zone = "empty"
        if dy < 0 then m.zone = "chips"
        if enter
            if m.sectionIndex = 3
                changePage(5)
                m.zone = "settings"
            else
                changePage(1)
                m.zone = "hero"
            end if
        end if
    else if m.zone = "keys"
        moveKey(dx,dy,key)
        return true
    else if m.zone = "genres"
        if (dx<0 and m.chip mod 5=0) or (dy<0 and m.chip<5)
            m.zone = "keys"
        else if dy > 0 and m.chip>=5
            if m.shown.count()>0 then m.zone = "rows"
        else
            m.chip = bounded(m.chip+dx+dy*5,10)
        end if
        if enter
            m.searchRows=[]
            m.genre = m.genres[m.chip]
            if m.genre = "Sci-Fi" then m.genre = "Science Fiction"
            m.zone = "keys"
            m.cursor = 0
            searchNow()
        end if
    else if m.zone = "rows"
        if m.shown.count() = 0
            m.zone = "nav"
        else if enter
            row = m.shown[m.cursor]
            if key = "play" or row.type = "live"
                choose(row)
            else
                openTitle(row,false)
            end if
            return true
        else if key = "options"
            if m.sectionIndex=1 and m.detail=invalid and m.rails[m.rail].name="Continue Watching"
                m.cardAction=m.shown[m.cursor]
                prompt("card")
                return true
            end if
            optionRow=m.shown[m.cursor]
            if m.detail=invalid and optionRow.cloud=true and optionRow.type<>"live" and m.token<>""
                m.cardAction=optionRow
                prompt("titleActions")
                return true
            end if
            toggleSaved(optionRow)
        else if m.detail <> invalid
            m.cursor = bounded(m.cursor+dx,m.shown.count())
            if dy < 0
                m.zone = "hero"
                m.shown = []
                m.cursor = 0
            end if
        else if m.sectionIndex = 1
            if (key = "replay" or key = "instantreplay") and m.rails[m.rail].name = "For You"
                m.state.hidden[m.shown[m.cursor].id] = true
                persist()
            end if
            m.cursor = bounded(m.cursor+dx,m.shown.count())
            m.picks[m.rail.toStr()] = m.cursor
            if dy < 0 and m.rail = 0
                m.zone = "hero"
            else if dy <> 0
                m.rail = bounded(m.rail+dy,m.rails.count())
                m.cursor = 0
                if m.picks[m.rail.toStr()]<>invalid then m.cursor = m.picks[m.rail.toStr()]
            end if
        else if m.sectionIndex = 0
            if (dx<0 and m.cursor mod m.columns=0) or (dy<0 and m.cursor<m.columns)
                m.zone="keys"
                if dy<0 and m.query="" and m.genre="" then m.zone="genres"
            else
                m.cursor=bounded(m.cursor+dx+dy*m.columns,m.shown.count())
            end if
        else if dy < 0 and m.cursor < m.columns
            m.zone = "chips"
        else
            m.cursor = bounded(m.cursor+dx+dy*m.columns,m.shown.count())
        end if
    end if
    if oldZone=m.zone and (m.zone="rows" or m.zone="episodes") and (dx<>0 or dy<>0) and m.shown.count()>0
        scrollCards(oldRail)
    else
        showShelf((dx<>0 or dy<>0 or key="back") and m.detail=invalid)
    end if
    return true
end function
