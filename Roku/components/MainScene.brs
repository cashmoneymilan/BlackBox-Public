sub init()
    m.top.backgroundColor = "0x101114ff"
    m.top.backgroundURI = ""
    for each id in ["browse","tabs","profile","hero","eyebrow","title","description","hint","cards","counter","player","switcher","pin","checkpoint"]
        m[id] = m.top.findNode(id)
    end for
    m.linkTimer = m.top.findNode("linkTimer")
    m.linkTimer.observeField("fire","pollAccount")
    m.names = ["Search","Home","For You","Live","Library","Settings"]
    m.profiles = ["Home","Guest","Family"]
    m.sectionIndex = 1
    m.cursor = 0
    m.topRow = true
    m.selected = invalid
    m.fallback = invalid
    m.pending = ""
    m.job = invalid
    m.tabsList = []
    m.slots = []
    for i = 0 to 5
        panel = m.tabs.createChild("Rectangle")
        panel.width = 176
        panel.height = 64
        panel.translation = [i*180,0]
        caption = panel.createChild("Label")
        caption.text = m.names[i]
        caption.width = 176
        caption.height = 64
        caption.horizAlign = "center"
        caption.vertAlign = "center"
        caption.font = "font:SmallBoldSystemFont"
        m.tabsList.push({panel:panel,caption:caption})
    end for
    for i = 0 to 3
        panel = m.cards.createChild("Rectangle")
        panel.width = 408
        panel.height = 233
        panel.translation = [i*432,0]
        art = panel.createChild("Poster")
        art.width = 400
        art.height = 225
        art.translation = [4,4]
        art.loadDisplayMode = "scaleToZoom"
        caption = panel.createChild("Label")
        caption.translation = [0,249]
        caption.width = 408
        caption.font = "font:SmallBoldSystemFont"
        m.slots.push({panel:panel,art:art,caption:caption})
    end for
    m.player.observeField("state","videoState")
    m.checkpoint.observeField("fire","savePosition")
    m.top.setFocus(true)
    m.registry = CreateObject("roRegistrySection","BlackBox")
    index = 0
    if m.registry.exists("active") then index = val(m.registry.read("active"))
    loadProfile(index)
end sub

sub loadProfile(index as integer)
    if m.job <> invalid then m.job.unobserveField("result")
    m.job = invalid
    resetAccount()
    m.feedRows = []
    m.profileIndex = index
    m.profile.text = m.profiles[index]
    m.key = "viewer" + index.toStr()
    m.registry.write("active",index.toStr())
    m.registry.flush()
    m.rows = []
    m.shown = []
    m.query = ""
    m.message = ""
    m.sectionIndex = 1
    m.cursor = 0
    m.topRow = true
    m.state = {saved:{}, resumeAt:{}, hidden:{}, pending:{}, favorite:"", address:""}
    if m.registry.exists(m.key)
        stored = ParseJson(m.registry.read(m.key))
        if stored <> invalid then m.state = stored
    end if
    if m.state.pending = invalid then m.state.pending = {}
    if m.registry.exists(m.key+"Auth") then m.token = m.registry.read(m.key+"Auth")
    if m.token <> "" then accountRequest({kind:"library"})
    if m.state.address = ""
        showShelf()
    else
        loadFeed(m.state.address)
    end if
end sub

sub persist()
    if not m.registry.write(m.key,formatJson(m.state)) then m.message = "Storage full. Progress may not be saved."
    if not m.registry.flush() then m.message = "Could not save. Check storage."
end sub

sub loadFeed(url as string)
    if m.job <> invalid then m.job.unobserveField("result")
    m.job = CreateObject("roSGNode","FeedTask")
    m.job.address = url
    m.job.observeField("result","received")
    m.message = "Connecting…"
    showShelf()
    m.job.control = "run"
end sub

sub received(event as object)
    if m.job = invalid then return
    if not event.getRoSGNode().isSameNode(m.job) then return
    result = event.getData()
    if result.items.count() = 0
        m.message = "Couldn’t open this feed. Check the address or try again."
    else
        if m.state.address <> m.job.address
            m.state.address = m.job.address
            persist()
        end if
        m.feedRows = result.items
        m.rows = []
        m.rows.append(m.feedRows)
        m.rows.append(m.libraryRows)
        m.rows.append(m.channels)
        m.message = ""
        m.sectionIndex = 1
        m.cursor = 0
        m.topRow = false
    end if
    m.job = invalid
    showShelf()
    if m.pending <> "" and m.rows.count() > 0 then openLink()
end sub

sub openLink()
    if m.top.link = "" then return
    m.pending = m.top.link
    if m.rows.count() = 0 then return
    for i = 0 to m.rows.count()-1
        if m.rows[i].id = m.pending
            m.pending = ""
            m.sectionIndex = 1
            m.topRow = false
            showShelf()
            for j = 0 to m.shown.count()-1
                if m.shown[j].id = m.rows[i].id then m.cursor = j
            end for
            if m.player.visible then savePosition()
            choose(m.rows[i])
            return
        end if
    end for
    m.pending = ""
    m.message = "That title isn’t in this profile."
    showShelf()
end sub

sub showShelf()
    mode = m.names[m.sectionIndex]
    m.shown = shelfItems(m.rows,mode,m.query,m.state)
    if m.sectionIndex = 5 then m.shown = []
    if m.sectionIndex = 0 and m.searchRows.count() > 0 then m.shown.append(m.searchRows)
    if m.seasonRows <> invalid then m.shown = m.seasonRows
    if m.cursor >= m.shown.count() then m.cursor = m.shown.count()-1
    if m.cursor < 0 then m.cursor = 0
    for i = 0 to 5
        sectionIndex = m.tabsList[i]
        sectionIndex.panel.color = "0x1b1d22ff"
        sectionIndex.caption.color = "0xffffffff"
        if i = m.sectionIndex
            sectionIndex.panel.color = "0x3d8bffff"
            if m.topRow
                sectionIndex.panel.color = "0xffffffff"
                sectionIndex.caption.color = "0x101114ff"
            end if
        end if
    end for
    m.eyebrow.text = ucase(mode)
    m.title.text = "Add your library"
    m.description.text = "Link Stremio or connect a personal feed of movies, series and live channels."
    m.hint.text = "OK   Connect a source"
    m.counter.text = ""
    m.hero.uri = "pkg:/images/BlackBox.png"
    if m.sectionIndex = 5
        m.title.text = "Watching as " + m.profile.text
        m.description.text = "Each profile has its own feed, watchlist and progress on this TV."
        m.hint.text = "OK   Switch profile or manage sources"
    else if m.shown.count() > 0
        row = m.shown[m.cursor]
        if safeAddress(row.poster) then m.hero.uri = row.poster
        m.title.text = row.label
        m.description.text = ""
        if validLabel(row.description) then m.description.text = row.description
        m.eyebrow.text = ucase(row.type)
        action = "Play"
        if m.state.resumeAt[row.id] <> invalid then action = "Resume"
        save = "Save"
        if m.state.saved[row.id] = true then save = "Remove"
        if row.type = "live"
            action = "Watch live"
            save = "Pin"
            if m.state.saved[row.id] = true then save = "Unpin"
        end if
        m.hint.text = "OK   " + action + "      *   " + save
        if m.sectionIndex = 2 then m.hint.text = m.hint.text + "      ↓   Hide"
        if m.seasonRows <> invalid then m.hint.text = "OK   " + action + "     Rewind / Fast forward   Change season"
        m.counter.text = mode + "    " + (m.cursor+1).toStr() + " / " + m.shown.count().toStr()
    else if m.rows.count() > 0
        m.title.text = "No titles here yet"
        m.hint.text = "Up   Browse"
        m.description.text = "Press * on a title to save it to your Library."
        if m.sectionIndex = 0 then m.hint.text = "OK   Search again"
        if m.sectionIndex = 3 then m.description.text = "Your feed has no live channels."
    end if
    if m.message <> "" then m.hint.text = m.message
    if m.linkCode <> ""
        m.title.text = m.linkCode
        m.description.text = "Open link.stremio.com on your phone and enter this code."
        m.hint.text = "Back   Cancel"
    end if
    start = int(m.cursor / 4)*4
    for i = 0 to 3
        slot = m.slots[i]
        slot.panel.visible = start+i < m.shown.count()
        if slot.panel.visible
            entry = m.shown[start+i]
            slot.caption.text = entry.label
            slot.art.uri = "pkg:/images/BlackBox.png"
            if safeAddress(entry.poster) then slot.art.uri = entry.poster
            slot.panel.color = "0x262931ff"
            if not m.topRow and start+i = m.cursor then slot.panel.color = "0xffffffff"
        else
            slot.art.uri = ""
            slot.caption.text = ""
        end if
    end for
end sub

sub prompt(kind as string)
    m.dialogKind = kind
    if kind = "settings"
        dialog = CreateObject("roSGNode","Dialog")
        dialog.title = "Watching as " + m.profile.text
        dialog.buttons = ["Switch profile","Connect feed","Refresh","Disconnect","Cancel"]
        if m.token = "" then dialog.buttons = ["Switch profile","Connect feed","Refresh","Disconnect","Link Stremio","Cancel"]
    else if kind = "profiles"
        dialog = CreateObject("roSGNode","Dialog")
        dialog.title = "Who’s watching?"
        dialog.buttons = m.profiles
    else if kind = "disconnect"
        dialog = CreateObject("roSGNode","Dialog")
        dialog.title = "Remove this profile’s feed and history from the TV?"
        dialog.buttons = ["Cancel","Disconnect"]
    else if kind = "next"
        dialog = CreateObject("roSGNode","Dialog")
        dialog.title = "Next episode"
        dialog.message = m.nextUp.label
        dialog.buttons = ["Play","Back"]
    else
        dialog = CreateObject("roSGNode","KeyboardDialog")
        dialog.title = "Find a title or channel"
        dialog.buttons = ["Search","Cancel"]
        if kind = "feed"
            dialog.title = "HTTPS feed URL"
            dialog.buttons = ["Connect","Cancel"]
            dialog.keyboard.textEditBox.secureMode = true
        end if
    end if
    dialog.observeField("buttonSelected","answer")
    m.top.dialog = dialog
end sub

sub answer(event as object)
    n = event.getData()
    d = m.top.dialog
    d.unobserveField("buttonSelected")
    d.close = true
    if m.dialogKind = "profiles"
        m.pending = ""
        loadProfile(n)
    else if m.dialogKind = "settings"
        if n = 0 then prompt("profiles")
        if n = 1 then prompt("feed")
        if n = 2 and m.state.address <> "" then loadFeed(m.state.address)
        if n = 2 and m.token <> "" then accountRequest({kind:"library"})
        if n = 4 and m.token = "" then accountRequest({kind:"link"})
        if n = 3 then prompt("disconnect")
    else if m.dialogKind = "disconnect" and n = 1
        m.registry.delete(m.key+"Auth")
        m.registry.delete(m.key)
        m.registry.flush()
        loadProfile(m.profileIndex)
    else if m.dialogKind = "feed" and n = 0
        loadFeed(d.text.trim())
    else if m.dialogKind = "search" and n = 0
        m.query = d.text
        m.searchRows = []
        if m.token <> "" and m.query <> "" then accountRequest({kind:"search",query:m.query})
        m.cursor = 0
        m.topRow = false
        showShelf()
    else if m.dialogKind = "next" and n = 0
        choose(m.nextUp)
    end if
end sub
