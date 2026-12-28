sub init()
    m.settingsVersion=CreateObject("roAppInfo").getVersion()
    m.top.backgroundColor = "0x101114ff"
    m.top.backgroundURI = "pkg:/images/Splash.png"
    for each id in ["firstFrame","reveal","browse","pages","hero","scrim","copy","tray","marker","slide","glide","toast","player","switcher","pin","checkpoint","debounce"]
        m[id] = m.top.findNode(id)
    end for
    for each id in ["heldArrow","checkAudio","playerBar","nowPlaying","played","durationBar","actions","episodePrompt","playerMenu","menuRows","loadingVideo","hideControls","clockTick"]
        m[id] = m.top.findNode(id)
    end for
    m.heldArrow.observeField("fire","repeatArrow")
    m.hideControls.observeField("fire","dismissControls")
    m.checkAudio.observeField("fire","verifyAudio")
    m.clockTick.observeField("fire","refreshClock")
    m.introTick=m.top.findNode("introTick")
    m.introTick.observeField("fire","checkIntro")
    m.firstFrame.observeField("fire","checkFirstFrame")
    m.debounce.observeField("fire","searchNow")
    m.hero.observeField("loadStatus","heroStatus")
    m.artTime=CreateObject("roTimespan")
    m.artRank=m.top.findNode("artRank")
    m.artRank.observeField("fire","rankAfterArtwork")
    resetArtwork()
    m.signaled = false
    m.series = []
    m.movies = []
    m.tabs = {}
    m.fonts = {}
    m.nav = [0,1,3,4,5]
    m.linkTimer = m.top.findNode("linkTimer")
    m.linkTimer.observeField("fire","pollAccount")
    m.names = ["Search","Home","For You","Live","Library","Settings"]
    m.picker = m.top.findNode("picker")
    m.sectionIndex = 1
    m.cursor = 0
    m.selected = invalid
    m.fallback = invalid
    m.pending = ""
    m.job = invalid
    m.startTimeout = m.top.findNode("startTimeout")
    m.startTimeout.observeField("fire","startupTimeout")
    m.streams = []
    m.loadTitle=words(m.loadingVideo,"",96,456,1728,86,46,"Strong","0xffffffff","center")
    m.loadHint=words(m.loadingVideo,"",96,542,1728,56,27,"Text","0xc2c4ccff","center")
    m.player.observeField("state","videoState")
    m.checkpoint.observeField("fire","playbackCheckpoint")
    m.top.setFocus(true)
    m.registry = CreateObject("roRegistrySection","BlackBox")
    m.discoveryStarted = false
    prepareSearch()
    m.returnID=""
    if m.registry.exists("lastViewer") and recentViewerExit(m.global.bbExitTime,CreateObject("roDateTime").asSeconds())
        m.returnID=m.registry.read("lastViewer")
    end if
    showProfiles()
end sub

function syncTask(request as object,callback as string) as object
    task=CreateObject("roSGNode","AccountTask")
    task.request=request
    task.observeField("result",callback)
    return task
end function

function discover(category as string) as object
    job = CreateObject("roSGNode","AccountTask")
    job.request = {kind:"discover",category:category}
    job.observeField("result","onDiscover")
    job.control = "run"
    return job
end function

sub onDiscover(event as object)
    result = event.getData()
    if result.category = "series"
        m.series = result.items
        m.seriesJob = invalid
    else
        m.movies = result.items
        m.movieJob = invalid
    end if
    showShelf()
end sub

sub loadProfile(index as integer)
    if m.job <> invalid then m.job.unobserveField("result")
    m.job = invalid
    resetAccount()
    m.reveal.control = "stop"
    m.browse.opacity = 0
    m.startup = true
    m.holdHome = false
    m.firstRail = invalid
    m.firstArt = invalid
    m.loadTime = CreateObject("roTimespan")
    m.loadTime.mark()
    m.firstFrame.control = "start"
    m.feedRows = []
    m.profileIndex = index
    m.debounce.control = "stop"
    if m.infoJob <> invalid then m.infoJob.unobserveField("result")
    m.infoJob = invalid
    m.detail = invalid
    m.feature = invalid
    m.zone = "hero"
    m.action = 0
    m.rail = 0
    m.chip = 0
    m.letter = 0
    cancelRepeat()
    m.genre = ""
    discardTabs()
    clearGroup(m.pages)
    clearGroup(m.tray)
    newPage()
    m.detailKey = ""
    m.controls = 0
    m.picks = {}
    m.autoPlay = false
    who=m.people[index]
    m.key=viewerStorageKey(who)
    m.accent=viewerAccent(pictureFor(who))
    m.registry.write("active",index.toStr())
    m.registry.flush()
    m.rows = []
    m.shown = []
    m.query = ""
    resetArtwork()
    m.missingArt = {}
    m.message = ""
    m.sectionIndex = 1
    m.cursor = 0
    m.opinions={}
    m.state=readViewerState(m.key)
    m.restartVideo=invalid
    m.cardAction=invalid
    m.syncedSaves={}
    if not validLabel(m.state.homeMode)
        m.state.homeMode="Continue"
        if validLabel(m.homeDefaults[who.name]) then m.state.homeMode=m.homeDefaults[who.name]
    end if
    m.token=m.viewerKey
    if m.token <> "" then accountRequest({kind:"library"})
    if m.state.address = ""
        showShelf()
    else
        loadFeed(m.state.address)
    end if
end sub

function viewerStorageKey(who as object) as string
    storage="viewer-"+who.id
    if who.owner
        if m.household="" then storage="viewer0"
        if m.household<>"" and not m.registry.exists("originalOwner") then m.registry.write("originalOwner",who.id)
        if m.registry.read("originalOwner")=who.id then storage="viewer0"
    end if
    return storage
end function

function readViewerState(key as string) as object
    state = {saved:{}, resumeAt:{}, hidden:{}, pending:{}, favorite:"", address:""}
    if m.registry.exists(key)
        stored = ParseJson(m.registry.read(key))
        if type(stored)="roAssociativeArray" then state = stored
    end if
    if type(state.sourceHistory)<>"roArray" then state.sourceHistory=[]
    if state.ratingEdits=invalid then state.ratingEdits={}
    if state.edits=invalid then state.edits={}
    if state.titles = invalid then state.titles = {}
    if state.pending = invalid then state.pending = {}
    return state
end function

sub persist()
    if not m.registry.write(m.key,formatJson(m.state))
        ' Watch progress always has priority over disposable source history.
        m.state.sourceHistory=[]
        if not m.registry.write(m.key,formatJson(m.state)) then m.message = "Storage full. Progress may not be saved."
    end if
    if not m.registry.flush() then m.message = "Could not save. Check storage."
end sub

sub loadFeed(url as string)
    if m.job <> invalid then m.job.unobserveField("result")
    m.job = CreateObject("roSGNode","FeedTask")
    m.job.address = url
    m.job.observeField("result","received")
    if not m.startup then m.message = ""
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
        if not m.holdHome then m.feature = invalid
    end if
    m.job = invalid
    showShelf()
    if m.pending <> "" and m.rows.count() > 0 then openLink()
end sub

sub openLink()
    if m.top.link = "" then return
    m.pending = m.top.link
    if m.picking then return
    if m.rows.count() = 0 then return
    for i = 0 to m.rows.count()-1
        if m.rows[i].id = m.pending
            m.pending = ""
            m.sectionIndex = 1
            m.zone = "hero"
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

sub prompt(kind as string)
    cancelRepeat()
    m.dialogKind = kind
    if kind="card"
        dialog=CreateObject("roSGNode","Dialog")
        dialog.title=m.cardAction.title
        saved="Add to Watchlist"
        if isSaved(m.cardAction) then saved="Remove from Watchlist"
        detail="More Info"
        if m.cardAction.type="series" then detail="Choose Episode"
        buttons=["Start Over",detail,"Mark as Watched","Remove from Continue Watching",saved]
        if m.cardAction.cloud=true and m.token<>"" then buttons.push("Rate")
        buttons.push("Cancel")
        dialog.buttons=buttons
    else if kind="titleActions" or kind="rate"
        dialog=CreateObject("roSGNode","Dialog")
        row=m.cardAction
        dialog.title=row.title
        if kind="titleActions"
            action="Add to Watchlist"
            if isSaved(row) then action="Remove from Watchlist"
            dialog.buttons=[action,"Rate","Cancel"]
        else
            current=m.opinions[row.id]
            if m.state.ratingEdits[row.id]<>invalid then current=m.state.ratingEdits[row.id].value
            if validLabel(current) and current<>"cleared" then dialog.message="Your rating · "+current
            dialog.buttons=["Like","Love","Not for Me","Clear Rating","Cancel"]
        end if
    else if kind = "settings"
        dialog = CreateObject("roSGNode","Dialog")
        dialog.title = "Watching as " + m.profiles[m.profileIndex]
        dialog.buttons = ["Switch Profile","Add Private Source","Sync Now","Disconnect","Cancel"]
        if m.token = "" then dialog.buttons = ["Switch Profile","Add Private Source","Refresh","Disconnect","Sign In to Stremio","Cancel"]
    else if kind = "profiles"
        showProfiles()
        return
    else if kind="newViewer" or kind="viewerPin"
        dialog=CreateObject("roSGNode","KeyboardDialog")
        dialog.title="Add Profile to Stremio"
        dialog.buttons=["Add Profile","Cancel"]
        if kind="viewerPin"
            dialog.title="Enter PIN for "+m.people[m.pinIndex].name
            dialog.buttons=["Continue","Cancel"]
            dialog.keyboard.textEditBox.secureMode=true
        end if
    else if kind = "disconnect"
        dialog = CreateObject("roSGNode","Dialog")
        dialog.title = "Clear local data for this profile? The owner also signs out this TV."
        dialog.buttons = ["Cancel","Disconnect"]
    else if kind = "next"
        dialog = CreateObject("roSGNode","Dialog")
        dialog.title = "Next episode"
        dialog.message = m.nextUp.label
        dialog.buttons = ["Play","Back"]
    else if kind="search"
        m.searchField.voiceEnabled=false
        m.searchField.active=false
        dialog = CreateObject("roSGNode","StandardKeyboardDialog")
        dialog.title = "Find a title or channel"
        dialog.buttons = ["Search","Cancel"]
        dialog.keyboardDomain = "generic"
        dialog.text = m.query
        dialog.textEditBox.voiceEntryType = "generic"
        dialog.textEditBox.voiceEnabled = true
        dialog.observeField("wasClosed","searchClosed")
    else
        dialog = CreateObject("roSGNode","KeyboardDialog")
        dialog.title = "HTTPS feed URL"
        dialog.buttons = ["Connect","Cancel"]
        dialog.keyboard.textEditBox.secureMode = true
    end if
    dialog.observeField("buttonSelected","answer")
    m.top.dialog = dialog
end sub

sub answer(event as object)
    n = event.getData()
    d = m.top.dialog
    d.unobserveField("buttonSelected")
    d.close = true
    if m.dialogKind="titleActions" or m.dialogKind="rate"
        row=m.cardAction
        if row=invalid then return
        if m.dialogKind="titleActions"
            if n=1
                prompt("rate")
                return
            end if
            if n=0 then toggleSaved(row)
        else if n>=0 and n<4
            values=["liked","loved","disliked","cleared"]
            m.state.ratingEdits[row.id]={id:row.id,title:row.title,kind:row.type,value:values[n],at:CreateObject("roDateTime").toISOString("milliseconds")}
            persist()
            sendProgress()
        end if
        m.cardAction=invalid
        return
    end if
    if m.dialogKind="card"
        row=m.cardAction
        m.cardAction=invalid
        if row=invalid then return
        if n=0
            m.restartVideo=cardID(row)
            choose(row)
            return
        else if n=1
            openTitle(row,false)
            return
        else if n=2
            markCard(m.state,row,CreateObject("roDateTime").toISOString())
            sendProgress()
            loadUpcoming()
        else if n=3
            hideCard(m.state,row)
        else if n=4
            toggleSaved(row)
        else if n=5 and row.cloud=true and m.token<>""
            m.cardAction=row
            prompt("rate")
            return
        else
            return
        end if
        m.holdHome=false
        m.feature=invalid
        persist()
        showShelf()
    else if m.dialogKind="newViewer" and n=0
        title=d.text.trim()
        if title<>"" and len(title)<=32 then profileRequest({kind:"createViewer",name:title})
    else if m.dialogKind="viewerPin" and n=0
        idx=m.pinIndex
        if idx=invalid then return
        profileRequest({kind:"openViewer",id:m.people[idx].id,pin:d.text,owner:m.people[idx].owner})
    else if m.dialogKind = "settings"
        if n = 0 then prompt("profiles")
        if n = 1 then prompt("feed")
        if n = 2 and m.state.address <> "" then loadFeed(m.state.address)
        if n = 2 and m.token <> "" then accountRequest({kind:"library"})
        if n = 4 and m.token = "" then accountRequest({kind:"link"})
        if n = 3 then prompt("disconnect")
    else if m.dialogKind = "disconnect" and n = 1
        if m.people[m.profileIndex].owner then m.registry.delete("viewer0Auth")
        m.registry.delete(m.key)
        m.registry.delete("picture-"+m.people[m.profileIndex].id)
        m.registry.flush()
        showProfiles()
    else if m.dialogKind = "feed" and n = 0
        loadFeed(d.text.trim())
    else if m.dialogKind = "search" and n = 0
        updateQuery(d.text)
    else if m.dialogKind = "next" and n = 0
        choose(m.nextUp)
    end if
end sub

' Keep the native splash through first-frame composition. Wait for the user's
' sources before selecting a feature, with a bounded fallback on slow networks.
sub checkFirstFrame()
    if not m.startup then return
    if m.loadTime.totalMilliseconds() >= 4600
        revealHome()
        return
    end if
    if m.accountJob <> invalid or m.job <> invalid or m.infoJob <> invalid then return
    if m.feature = invalid
        if m.seriesJob <> invalid or m.movieJob <> invalid then return
    else
        if not settled(m.hero) or not settled(m.logo) or not settled(m.firstArt) then return
    end if
    revealHome()
end sub

function settled(art as dynamic) as boolean
    if art = invalid then return true
    return art.uri = "" or art.loadStatus = "ready" or art.loadStatus = "failed"
end function

sub revealHome()
    if not m.startup then return
    m.firstFrame.control = "stop"
    m.startup = false
    m.holdHome = m.feature <> invalid and m.firstRail <> invalid
    m.reveal.control = "start"
    if not m.signaled
        m.signaled = true
        m.top.signalBeacon("AppLaunchComplete")
    end if
end sub
