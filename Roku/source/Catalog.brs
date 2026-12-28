function safeAddress(value as dynamic) as boolean
    if type(value) <> "String" and type(value) <> "roString" then return false
    return CreateObject("roRegex", "^https://[^/@\s?#]+([/?][^\s]*)?$", "i").isMatch(value)
end function

function catalogRows(data as dynamic) as object
    rows = []
    seen = {}
    seen.SetModeCaseSensitive()
    if type(data) <> "roAssociativeArray" then return rows
    if type(data.items) <> "roArray" then return rows
    for each entry in data.items
        if type(entry) = "roAssociativeArray" and safeAddress(entry.url)
            if type(entry.id) = "roString" or type(entry.id) = "String"
                if entry.id <> "" and not seen.DoesExist(entry.id) and Len(entry.id) <= 128
                    if entry.type = "movie" or entry.type = "series" or entry.type = "live"
                        if validLabel(entry.title)
                            if entry.type <> "series" or (validLabel(entry.series) and validNumber(entry.season) and validNumber(entry.episode))
                                seen[entry.id] = true
                                if not safeAddress(entry.poster) then entry.poster = ""
                                if not validLabel(entry.description) then entry.description = ""
                                entry.label = entry.title
                                if entry.type = "series"
                                    entry.label = entry.series + "   S" + entry.season.toStr() + " E" + entry.episode.toStr() + "   " + entry.title
                                end if
                                rows.push(entry)
                            end if
                        end if
                    end if
                end if
            end if
        end if
        if rows.count() >= 2000 then exit for
    end for
    return rows
end function

function validNumber(value as dynamic) as boolean
    return type(value) = "Integer" or type(value) = "roInt" or type(value) = "roInteger"
end function

function validLabel(value as dynamic) as boolean
    if type(value) <> "String" and type(value) <> "roString" then return false
    return value <> ""
end function

function following(rows as object, current as object) as dynamic
    if current.type <> "series" then return invalid
    best = invalid
    for each row in rows
        if row.type = "series" and row.series = current.series
            if row.season > current.season or (row.season = current.season and row.episode > current.episode)
                if best = invalid
                    best = row
                else if row.season < best.season or (row.season = best.season and row.episode < best.episode)
                    best = row
                end if
            end if
        end if
    end for
    return best
end function

' Match beginnings of words. The library supplies resume state, never a
' ranking boost. Preserve catalogue relevance within each match tier.
function rankedSearch(localRows as object, catalogue as object, query as string, unavailable=invalid as dynamic) as object
    splitWords=CreateObject("roRegex","[- .,:;_!?()'&/]+","")
    term=splitWords.replaceAll(lcase(query)," ").trim()
    if term="" then return []
    tiers=[[],[],[],[]]
    library={}
    library.setModeCaseSensitive()
    seen={}
    seen.setModeCaseSensitive()
    for each row in localRows
        library[row.id]=row
    end for
    for each group in [catalogue,localRows]
        for each row in group
            if not seen.doesExist(row.id)
                name=splitWords.replaceAll(lcase(row.label)," ").trim()
                rank=-1
                if name=term
                    rank=0
                else if left(name,len(term))=term
                    rank=1
                else if instr(1,name," "+term)>0
                    rank=2
                end if
                if rank>=0
                    seen[row.id]=true
                    item=row
                    saved=library[row.id]
                    if saved<>invalid
                        item={}
                        item.append(row)
                        if saved.cloud<>true
                            item=saved
                        else
                            item.bookmarked=saved.bookmarked
                            item.lastEpisode=saved.lastEpisode
                            if not safeAddress(item.poster) then item.poster=saved.poster
                        end if
                    end if
                    if unavailable<>invalid and unavailable[row.id]=true then rank=3
                    tiers[rank].push(item)
                end if
            end if
        end for
    end for
    results=[]
    for each tier in tiers
        results.append(tier)
    end for
    return results
end function

function shelfItems(rows as object, mode as string, search as string, state as object) as object
    if mode="Search" then return rankedSearch(rows,[],search)
    shown = []
    other = []
    for each row in rows
        key = row.id
        if mode = "Live"
            if row.type = "live" then shown.push(row)
        else if mode = "Library"
            if row.bookmarked = true or state.saved[key] = true or state.resumeAt[key] <> invalid or row.lastEpisode <> invalid then shown.push(row)
        else if mode = "For You"
            if state.hidden[key] <> true and row.type <> "live" and state.resumeAt[key] = invalid
                if row.type = "series" and row.series = state.favorite
                    shown.push(row)
                else
                    other.push(row)
                end if
            end if
        else if mode = "Pinned"
            if state.saved[key] = true and row.type = "live" then shown.push(row)
        else
            if state.resumeAt[key] <> invalid
                shown.push(row)
            else
                other.push(row)
            end if
        end if
    end for
    shown.append(other)
    return shown
end function

' Return a minimal update, preserving unrelated fields. A later remote
' change wins even when its playback offset is smaller (a deliberate rewind).
function cloudRating(change as object,remote as dynamic) as dynamic
    row=remote
    if row=invalid
        row={_id:change.id,type:change.kind,name:change.title,_ctime:change.at,_mtime:change.at,removed:true,temp:true,state:{}}
    else if watchTime(row.blackboxTasteAt)>watchTime(change.at)
        return invalid
    end if
    row["blackboxTaste"]=change.value
    row["blackboxTasteAt"]=change.at
    return row
end function

function cloudBookmark(change as object, remote as dynamic) as dynamic
    if remote<>invalid
        if validLabel(remote._mtime) and remote._mtime>change.at then return invalid
        row=remote
    else
        if not change.add then return invalid
        row={_id:change.id,type:change.kind,name:change.title,_ctime:change.at,state:{}}
        row["posterShape"]="poster"
    end if
    row.removed=not change.add
    row.temp=false
    row._mtime=change.at
    return row
end function

' A shared rewatch cannot rewind someone who is already further along.
' Deliberate seeks and rewatches in a solo session keep their usual semantics.
function advanceFeedViewer(state as object, row as object, rows as object, cursor as integer, total as float, stamp as string) as boolean
    if state.feedTimes=invalid then state.feedTimes={}
    if state.resumeAt[row.id]<>invalid and state.resumeAt[row.id]>cursor then return false
    if row.type="series"
        for each other in rows
            if other.type="series" and other.series=row.series and state.resumeAt[other.id]<>invalid
                if other.season>row.season or (other.season=row.season and other.episode>row.episode) then return false
            end if
        end for
    end if
    if unfinished(cursor,total)
        state.resumeAt[row.id]=cursor
        state.feedTimes[row.id]=stamp
    else
        state.resumeAt.delete(row.id)
        state.feedTimes.delete(row.id)
    end if
    return true
end function

function earlierViewing(update as object, prior as dynamic) as boolean
    if prior=invalid or not validLabel(prior.video) then return false
    if update.video=prior.video
        if prior.done=true then return true
        if prior.seconds=invalid then return false
        if prior.duration<>invalid and prior.duration>0 and prior.seconds>=prior.duration*0.95 then return true
        return update.seconds<prior.seconds
    end if
    if update.kind<>"series" then return false
    pattern=CreateObject("roRegex","^(.+):([0-9]+):([0-9]+)$","")
    a=pattern.match(update.video)
    b=pattern.match(prior.video)
    if a.count()<>4 or b.count()<>4 then return true
    if a[1]<>b[1] then return true
    if val(a[2])<>val(b[2]) then return val(a[2])<val(b[2])
    return val(a[3])<val(b[3])
end function

function keepViewerPosition(state as object, change as object) as boolean
    if state.pending<>invalid and earlierViewing(change,state.pending[change.id]) then return true
    if state.resumeAt<>invalid
        here=state.resumeAt[change.video]
        if here<>invalid and here>change.seconds then return true
    end if
    if type(state.places)="roArray"
        for each marker in state.places
            if marker.id=change.id then return earlierViewing(change,marker)
        end for
    end if
    return false
end function

sub rememberViewerPosition(state as object, change as object)
    places=[{id:change.id,video:change.video,seconds:int(change.seconds),duration:int(change.duration)}]
    if type(state.places)="roArray"
        for each marker in state.places
            if marker.id<>change.id then places.push(marker)
            if places.count()>=12 then exit for
        end for
    end if
    state.places=places
end sub

function priorPosition(remote as object) as dynamic
    if type(remote.state)<>"roAssociativeArray" then return invalid
    s=remote.state
    video=s.video_id
    if not validLabel(video) then video=remote._id
    resumeSeconds=0
    total=0
    if validNumber(s.timeOffset) then resumeSeconds=s.timeOffset/1000
    if validNumber(s.duration) then total=s.duration/1000
    done=false
    if resumeSeconds=0
        anchor=completedAnchor(s.watched,remote._id)
        if anchor<>"" and not validLabel(s.video_id) then video=anchor
        done=anchor<>"" or (validNumber(s.timesWatched) and s.timesWatched>0) or (validNumber(s.flaggedWatched) and s.flaggedWatched>0)
    end if
    if resumeSeconds=0 and not done then return invalid
    return {video:video,seconds:resumeSeconds,duration:total,done:done}
end function

function cloudProgress(change as object, remote as dynamic) as dynamic
    if remote <> invalid
        if watchTime(remote._mtime)>watchTime(change.at) then return invalid
        if change.shared=true and earlierViewing(change,priorPosition(remote)) then return invalid
        row = remote
    else
        row = {_id:change.id, type:change.kind, name:change.title, removed:true, temp:true, posterShape:"poster", _ctime:change.at}
    end if
    if row.state = invalid
        row.state = {timeWatched:0,overallTimeWatched:0,timesWatched:0,flaggedWatched:0,noNotif:false}
    end if
    ' Dot assignment lowercases new keys. Other clients require the exact
    ' mixed-case names, even when replacing an old lowercased record.
    row.state.delete("timeoffset")
    row.state.delete("lastwatched")
    row.state["timeOffset"] = change.seconds * 1000
    if change.marked=true or (change.duration>0 and change.seconds>=change.duration*0.95)
        row.state["timeOffset"]=0
        row.state["flaggedWatched"]=1
    end if
    row.state.duration = change.duration * 1000
    row.state.video_id = change.video
    row.state["lastWatched"] = change.at
    row._mtime = change.at
    return row
end function

function catalogTitle(item as object, category as string) as object
    info = []
    if validLabel(item.releaseInfo) then info.push(item.releaseInfo)
    if validLabel(item.runtime) then info.push(item.runtime)
    if type(item.genres) = "roArray"
        genres = []
        for each genre in item.genres
            if validLabel(genre) then genres.push(genre)
            if genres.count() = 3 then exit for
        end for
        if genres.count() > 0 then info.push(genres.join(" · "))
    end if
    if validLabel(item.imdbRating) then info.push("IMDb " + item.imdbRating)
    return {id:item.id,type:category,label:item.name,title:item.name,poster:item.poster,description:item.description,cloud:true,year:item.releaseInfo,background:item.background,logo:item.logo,meta:info.join("     ")}
end function

function seasonNumbers(items as object) as object
    numbers = []
    seen = {}
    for each item in items
        if validNumber(item.season) and seen[item.season.toStr()] = invalid
            numbers.push(item.season)
            seen[item.season.toStr()] = true
        end if
    end for
    numbers.sort()
    return numbers
end function

function episodesIn(items as object, number as integer) as object
    episodes = []
    for each item in items
        if item.season = number then episodes.push(item)
    end for
    episodes.sortBy("episode")
    return episodes
end function

function channelGroup(row as object) as string
    if validLabel(row.sport) then return row.sport
    label = lcase(row.label)
    for each pair in [["nfl","NFL"],["nba","Basketball"],["nhl","Hockey"],["tennis","Tennis"],["cricket","Cricket"],["willow","Cricket"],["soccer","Football"],["football","Football"],["fight","Fights"],["ufc","Fights"]]
        if instr(1,label,pair[0]) > 0 then return pair[1]
    end for
    return "Other"
end function

function shelfGroup(title as string, entries as object, wide = false as boolean) as object
    return {name:title,items:entries,wide:wide}
end function


' Normalize UTC timestamps from the Apple, Android and Roku writers before sorting.
function watchTime(value as dynamic) as string
    if not validLabel(value) or len(value)<19 then return ""
    fraction="000"
    if mid(value,20,1)="." then fraction=left(mid(value,21).split("Z")[0]+"000",3)
    return left(value,19)+"."+fraction
end function

function resumeEpisode(row as object) as string
    if row.type<>"series" then return ""
    if validNumber(row.season) and validNumber(row.episode) then return "S"+row.season.toStr()+" E"+row.episode.toStr()
    if not validLabel(row.lastEpisode) then return ""
    parts=row.lastEpisode.split(":")
    n=parts.count()
    if n<3 then return ""
    season=parts[n-2]
    episode=parts[n-1]
    digits=CreateObject("roRegex","^[0-9]+$","")
    if not digits.isMatch(season) or not digits.isMatch(episode) then return ""
    return "S"+season+" E"+episode
end function

function resumeSubtitle(row as object) as string
    ep=resumeEpisode(row)
    if validLabel(row.finishedVideo)
        if row.lastEpisode<>row.finishedVideo and ep<>"" then return "Up next · "+ep
        if ep<>"" then return "Watched · "+ep
        return "Watched"
    end if
    if validNumber(row.minutesLeft) and row.minutesLeft>0
        if ep<>"" then ep+=" · "
        ep+=row.minutesLeft.toStr()+" min left"
    end if
    return ep
end function

function nextFromVideos(videos as object, afterId as string, today as string) as dynamic
    anchor=invalid
    available=[]
    for each video in videos
        if validLabel(video.id) and validNumber(video.season) and validNumber(video.episode) and video.season>0
            if not validLabel(video.released) or watchTime(video.released)<=watchTime(today)
                item={id:video.id,season:video.season,episode:video.episode,type:"series",series:""}
                if video.id=afterId then anchor=item
                available.push(item)
            end if
        end if
    end for
    if anchor=invalid then return invalid
    return following(available,anchor)
end function

function completedAnchor(data as dynamic, id as string) as string
    if not validLabel(data) then return ""
    parts=CreateObject("roRegex","^(.+:[0-9]+:[0-9]+):[1-9][0-9]*:[A-Za-z0-9+/=_-]+$","").match(data)
    if parts.count()=2 and left(parts[1],len(id)+1)=id+":" then return parts[1]
    return ""
end function

function unfinished(seconds as float,duration as float) as boolean
    return seconds>0 and (duration<=0 or seconds<duration*0.95)
end function

sub setResume(row as object, state as object, video as string, seconds as float, duration as float, stamp as dynamic)
    row.updated=watchTime(stamp)
    row.lastEpisode=invalid
    row.finishedVideo=invalid
    row.noNext=false
    row.totalSeconds=int(duration)
    row.minutesLeft=invalid
    if unfinished(seconds,duration)
        row.lastEpisode=video
        state.resumeAt[video]=int(seconds)
        if duration>0
            row.minutesLeft=int((duration-seconds)/60)
            if row.minutesLeft<1 then row.minutesLeft=1
        end if
    else
        state.resumeAt.delete(video)
        if seconds>0 and row.type="series" and video<>row.id
            row.finishedVideo=video
            row.lastEpisode=video
        end if
    end if
end sub

function cloudRows(records as object,state as object) as object
    rows=[]
    seen={}
    for each item in records
        if validLabel(item._id) and validLabel(item.name) and (item.type="series" or item.type="movie")
            id=item._id
            row={id:id,title:item.name,label:item.name,type:item.type,poster:item.poster,description:"",cloud:true,bookmarked:item.removed<>true and item.temp<>true}
            seen[id]=true
            stamp=item._mtime
            video=id
            seconds=0
            duration=0
            if type(item.state)="roAssociativeArray"
                if not validLabel(stamp) then stamp=item.state.lastWatched
                if validLabel(item.state.video_id) then video=item.state.video_id
                if validNumber(item.state.timeOffset) then seconds=item.state.timeOffset/1000
                if validNumber(item.state.duration) then duration=item.state.duration/1000
                if seconds=0 and validNumber(item.state.timeOffset) and row.type="series"
                    anchor=completedAnchor(item.state.watched,id)
                    if anchor<>"" and not validLabel(item.state.video_id) then video=anchor
                    if anchor<>"" or (validNumber(item.state.timesWatched) and item.state.timesWatched>0) or (validNumber(item.state.flaggedWatched) and item.state.flaggedWatched>0)
                        if duration<=0 then duration=1
                        seconds=duration
                    end if
                end if
            end if
            pending=state.pending[id]
            if pending<>invalid and pending.shared=true and earlierViewing(pending,priorPosition(item)) then pending=invalid
            if pending<>invalid and watchTime(pending.at)>=watchTime(stamp)
                setResume(row,state,pending.video,pending.seconds,pending.duration,pending.at)
                if pending.marked=true and pending.kind="series"
                    row.lastEpisode=pending.video
                    row.finishedVideo=pending.video
                end if
            else
                setResume(row,state,video,seconds,duration,stamp)
            end if
            if row.bookmarked or validLabel(row.lastEpisode) then rows.push(row)
        end if
    end for
    ' A new title can still be waiting for its first cloud write.
    for each id in state.pending
        pending=state.pending[id]
        if seen[id]<>true and (pending.kind="series" or unfinished(pending.seconds,pending.duration))
            row={id:pending.id,title:pending.title,label:pending.title,type:pending.kind,description:"",cloud:true}
            setResume(row,state,pending.video,pending.seconds,pending.duration,pending.at)
            if pending.marked=true and pending.kind="series"
                row.lastEpisode=pending.video
                row.finishedVideo=pending.video
            end if
            rows.push(row)
        end if
    end for
    return rows
end function

function cardID(row as object) as string
    if validLabel(row.lastEpisode) then return row.lastEpisode
    return row.id
end function

function cardKey(row as object) as string
    if row.type="series" and row.cloud<>true and validLabel(row.series) then return "series:"+row.series
    return row.type+":"+row.id
end function

sub hideCard(state as object,row as object)
    if state.dismissed=invalid then state.dismissed={}
    stamp=""
    if validLabel(row.updated) then stamp=row.updated
    if row.cloud<>true and state.feedTimes<>invalid then stamp=watchTime(state.feedTimes[row.id])
    state.dismissed[cardKey(row)]=stamp
end sub

sub markCard(state as object,row as object,stamp as string)
    id=cardID(row)
    state.resumeAt.delete(id)
    if row.cloud<>true
        if state.feedTimes<>invalid then state.feedTimes.delete(id)
        return
    end if
    total=0
    if row.lastEpisode<>invalid and row.lastEpisode<>row.finishedVideo and row.finishedVideo=invalid and validNumber(row.totalSeconds) then total=row.totalSeconds
    change={id:row.id,video:id,kind:row.type,title:row.title,marked:true,seconds:total,duration:total,at:stamp}
    state.pending[row.id]=change
    row.updated=watchTime(stamp)
    row.minutesLeft=invalid
    row.noNext=false
    row.lastEpisode=invalid
    if row.type="series"
        row.finishedVideo=id
        row.lastEpisode=id
    end if
end sub

function recentRows(rows as object,state as object) as object
    candidates=[]
    for each row in rows
        if row.type<>"live" and (validLabel(row.lastEpisode) or (row.cloud<>true and state.resumeAt[row.id]<>invalid))
            stamp=""
            if validLabel(row.updated) then stamp=row.updated
            if row.cloud<>true and state.feedTimes<>invalid then stamp=watchTime(state.feedTimes[row.id])
            key=cardKey(row)
            candidates.push({entry:row,stamp:stamp,key:key})
        end if
    end for
    candidates.sortBy("stamp","r")
    seen={}
    seen.setModeCaseSensitive()
    recent=[]
    for each item in candidates
        if not seen.doesExist(item.key)
            seen[item.key]=true
            hidden=false
            if state.dismissed<>invalid and state.dismissed[item.key]<>invalid
                hidden=state.dismissed[item.key]>=item.stamp
            end if
            if not hidden and item.entry.noNext<>true then recent.push(item.entry)
            if recent.count()=12 then exit for
        end if
    end for
    return recent
end function

function preferredChannels(live as object,state as object) as object
    favorite=[]
    rest=[]
    for each row in live
        pinned=state.saved[row.id]=true
        include=false
        if state.homeMode="Pinned"
            include=pinned
        else if state.homeMode="Football"
            sport=lcase(channelGroup(row))
            include=sport="football" or sport="soccer" or sport="nfl"
        end if
        if include
            if pinned
                favorite.push(row)
            else
                rest.push(row)
            end if
        end if
    end for
    favorite.append(rest)
    return favorite
end function

function homeShelves(rows as object, series as object, movies as object, state as object) as object
    resume=recentRows(rows,state)
    watchlist=[]
    shows=[]
    seen={}
    ' Pending edits win until the profile's next successful library refresh.
    for each row in rows
        if row.type<>"live"
            saved=state.saved[row.id]=true or row.bookmarked=true
            if state.edits<>invalid and state.edits[row.id]<>invalid then saved=state.edits[row.id].add
            if saved
                watchlist.push(row)
                if row.type="series" and seen[row.id]<>true then shows.push(row)
                seen[row.id]=true
            end if
        end if
    end for
    if state.titles<>invalid
        for each id in state.titles
            extra=state.titles[id]
            if seen[id]<>true and state.saved[id]=true and type(extra)="roAssociativeArray"
                watchlist.push(extra)
                if extra.type="series" then shows.push(extra)
            end if
        end for
    end if
    rails=[]
    live=shelfItems(rows,"Live","",state)
    if state.homeMode="Football" or state.homeMode="Pinned"
        topLive=preferredChannels(live,state)
        if topLive.count()>0 then rails.push(shelfGroup(state.homeMode,topLive,true))
    end if
    if state.homeMode="Shows"
        if shows.count()>0
            rails.push(shelfGroup("Favourite shows",shows,true))
        else
            ' No favourites yet. Prioritise actual series progress without duplicating the rail.
            rest=[]
            for each recent in resume
                if recent.type="series"
                    shows.push(recent)
                else
                    rest.push(recent)
                end if
            end for
            if shows.count()>0 then rails.push(shelfGroup("Recent shows",shows,true))
            resume=rest
        end if
    end if
    if resume.count()>0 then rails.push(shelfGroup("Continue Watching",resume,true))
    picks=shelfItems(rows,"For You","",state)
    if picks.count()>0 then rails.push(shelfGroup("For You",picks))
    if series.count()>0 then rails.push(shelfGroup("Worth a Look",series))
    if movies.count()>0 then rails.push(shelfGroup("Movies",movies))
    if live.count()>0 then rails.push(shelfGroup("On Now",live,true))
    if watchlist.count()>0 and (state.homeMode<>"Shows" or watchlist.count()<>shows.count()) then rails.push(shelfGroup("Watchlist",watchlist))
    return rails
end function

function homeFeature(rails as object,series as object) as dynamic
    ' A full-width episode image and a football row can coexist.
    for each rail in rails
        if rail.name="Continue Watching" or rail.name="Favourite shows" or rail.name="Recent shows" then return rail.items[0]
    end for
    if series.count()>0 then return series[0]
    if rails.count()>0 then return rails[0].items[0]
    return invalid
end function

' Signed URLs can have opaque paths. Only inspect complete container extensions
' and never let a query parameter override the actual filename.
function mediaExtension(text as dynamic) as string
    if not validLabel(text) then return ""
    match = CreateObject("roRegex","[.](m3u8|mpd|mkv|webm|mp4|mov|m4v)([^a-z0-9]|$)","i").match(text)
    if match.count() < 2 then return ""
    ext = lcase(match[1])
    if ext = "m3u8" then return "hls"
    if ext = "mpd" then return "dash"
    if ext = "mkv" or ext = "webm" then return "mkv"
    return "mp4"
end function

function streamFormatFor(entry as object) as string
    if validLabel(entry.format)
        declared = lcase(entry.format)
        if declared = "mp4" or declared = "mkv" or declared = "hls" or declared = "dash" then return declared
    end if
    path = CreateObject("roRegex","[?#].*$","").replace(entry.url,"")
    part = CreateObject("roRegex","^.*/","").replace(path,"")
    container = mediaExtension(part)
    if container <> "" then return container
    if type(entry.behaviorHints) = "roAssociativeArray"
        container = mediaExtension(entry.behaviorHints.filename)
        if container <> "" then return container
    end if
    for each hint in [entry.description,entry.title,entry.name,entry.url]
        container = mediaExtension(hint)
        if container <> "" then return container
    end for
    return "mp4"
end function

' Keep private filenames and URLs out of picker labels. Codec tags are hints,
' not proof of audio. Confirm the format on the actual Video node.
function sourceHint(stream as object, fmt as string, preferEnglish as boolean) as object
    hint=""
    for each part in [stream.name,stream.title,stream.description]
        if validLabel(part) then hint+=" "+lcase(part)
    end for
    if type(stream.behaviorHints)="roAssociativeArray" and validLabel(stream.behaviorHints.filename)
        hint+=" "+lcase(stream.behaviorHints.filename)
    end if
    label=ucase(fmt)
    for each res in ["2160p","1080p","720p","480p","360p","4k"]
        if instr(1,hint,res)>0
            label=res+" · "+label
            exit for
        end if
    end for
    surround=CreateObject("roRegex","(5[.]1|7[.]1|6ch|8ch)","").isMatch(hint)
    english=CreateObject("roRegex","(^|[^a-z])(eng|english)([^a-z]|$)","").isMatch(hint)
    flag=instr(1,hint,"🇬🇧")>0 or instr(1,hint,"🇺🇸")>0
    other=CreateObject("roRegex","(^|[^a-z])(ita|italian|french|german|latino|russian|spanish)([^a-z]|$)","").isMatch(hint)
    audioHint=""
    if english then audioHint="English listed"
    if other and not english then audioHint="Other language listed"
    tier=5
    if instr(1,hint,"aac")>0 or instr(1,hint,"stereo")>0 or instr(1,hint,"2ch")>0
        tier=1
        if surround then tier=5
        if instr(1,hint,"aac")>0 then label+=" · AAC"
    else if CreateObject("roRegex","(ac-?3|ddp|dd5|dd[+]|dolby)","").isMatch(hint)
        tier=3
        if instr(1,hint,"1080p")>0 then tier=2
        label+=" · Dolby"
    else if CreateObject("roRegex","(dts|truehd|opus|flac)","").isMatch(hint) or surround
        tier=6
        if instr(1,hint,"dts")>0 then label+=" · DTS"
    else if instr(1,hint,".mp4")>0
        tier=4
    end if
    if preferEnglish
        if english and tier<>6
            if flag or tier<=3
                tier=0
            else
                tier=4
            end if
        else if other and not english
            tier=7
        end if
    end if
    video=""
    if instr(1,hint,"x265")>0 or instr(1,hint,"hevc")>0 then video="hevc"
    if instr(1,hint,"x264")>0 or instr(1,hint,"h264")>0 then video="avc"
    if surround then video+="/surround"
    return {tier:tier,label:label,audioHint:audioHint,traits:video}
end function

function playbackChoices(streams as object, limit=4 as integer, rankAudio=true as boolean, preferEnglish=false as boolean, prefs=invalid as dynamic) as object
    choices = []
    tiers=[[],[],[],[],[],[],[],[]]
    seen = {}
    seen.SetModeCaseSensitive()
    for each stream in streams
        if type(stream) = "roAssociativeArray" and safeAddress(stream.url)
            hints = stream.behaviorHints
            if hints = invalid or (type(hints) = "roAssociativeArray" and hints.proxyHeaders = invalid)
                if not seen.doesExist(stream.url)
                    seen[stream.url] = true
                    fmt=streamFormatFor(stream)
                    info=sourceHint(stream,fmt,preferEnglish)
                    if not rankAudio then info.tier=0
                    pick={url:stream.url,format:fmt,label:info.label,providerNumber:stream.providerNumber,audioHint:info.audioHint}
                    if rankAudio and prefs<>invalid and validLabel(stream.providerIdentity)
                        pick.scope=prefs.scope
                        pick.family=shortSourceID(prefs.digest,sourceFamily(stream,info))
                    end if
                    tiers[info.tier].push(pick)
                end if
            end if
        end if
    end for
    for each tier in tiers
        choices.append(tier)
    end for
    history=[]
    if rankAudio and prefs<>invalid then history=prefs.history
    return orderByPlayback(choices,history,limit)
end function

function languageFor(state as object, media as object, role as string) as string
    if media=invalid or media.type<>"series" or not validLabel(media.showId) then return ""
    if type(state.languages)<>"roArray" then return ""
    for each entry in state.languages
        if entry.show=media.showId and entry.role=role then return entry.locale
    end for
    return ""
end function

sub rememberLanguage(state as object, media as object, role as string, locale as dynamic)
    if media=invalid or media.type<>"series" or not validLabel(media.showId) then return
    if not validLabel(locale) or lcase(locale)="und" or len(locale)>16 then return
    picks=[{show:media.showId,role:role,locale:lcase(locale)}]
    if type(state.languages)="roArray"
        for each entry in state.languages
            if entry.show<>media.showId or entry.role<>role then picks.push(entry)
            if picks.count()>=16 then exit for
        end for
    end if
    state.languages=picks
end sub

function preferredTrack(tracks as dynamic, locale as string) as dynamic
    if locale="" or type(tracks)<>"roArray" then return invalid
    for each track in tracks
        if validLabel(track.language) and lcase(track.language)=locale and validLabel(track.track) then return track.track
    end for
    return invalid
end function

function usableAudio(fmt as dynamic, activeTrack as dynamic) as boolean
    if not validLabel(fmt) or fmt="unknown" then return validLabel(activeTrack)
    return lcase(fmt)<>"none"
end function

' Match a provider's release across episodes and fresh signed links. Only
' the short digest travels back to the player. Never retain private links.
function sourceFamily(stream as object,info as object) as string
    group=""
    hints=stream.behaviorHints
    if type(hints)="roAssociativeArray"
        if validLabel(hints.bingeGroup)
            group=left(hints.bingeGroup,256)
        else if validLabel(hints.filename)
            suffix=CreateObject("roRegex","-([a-z0-9]{2,30})[.](mkv|mp4|webm|m4v)$","i").match(hints.filename)
            if suffix.count()>1 then group=lcase(suffix[1])
        end if
    end if
    return formatJson([stream.providerIdentity,group,info.label,info.traits,info.audioHint])
end function

function shortSourceID(digest as object,value as string) as string
    bytes=CreateObject("roByteArray")
    bytes.fromAsciiString(value)
    return left(digest.process(bytes),16)
end function

function recentSources(history as dynamic,nowSec as integer) as object
    recent=[]
    if type(history)<>"roArray" then return recent
    for each hit in history
        if type(hit)="roAssociativeArray" and validNumber(hit.expiry)
            if hit.expiry>nowSec and hit.expiry-nowSec<=2592000 and validLabel(hit.scope) and validLabel(hit.family)
                recent.push(hit)
                if recent.count()>=12 then exit for
            end if
        end if
    end for
    return recent
end function

' Keep one winner per title. Other copies can be retried after a brief
' failure or picked immediately from Streams. A new success clears a miss.
function sourceOutcome(history as dynamic,pick as object,result as string,nowSec as integer) as object
    ttl=1800
    if result="silent" or result="switched" then ttl=86400
    if result="good" then ttl=2592000
    updated=[{scope:pick.scope,family:pick.family,good:result="good",expiry:nowSec+ttl}]
    for each hit in recentSources(history,nowSec)
        sameTitle=hit.scope=pick.scope
        if not sameTitle or (hit.family<>pick.family and (result<>"good" or hit.good<>true))
            updated.push(hit)
            if updated.count()>=12 then exit for
        end if
    end for
    return updated
end function

' Preserve the normal codec and language order within each bucket. Apply
' the menu limit last so a good copy below the first page stays reachable.
function orderByPlayback(choices as object,history as object,limit as integer) as object
    buckets=[[],[],[]]
    for each pick in choices
        bucket=1
        for each hit in history
            if pick.scope=hit.scope and pick.family=hit.family
                if hit.good=true
                    if buckets[0].count()=0 then bucket=0
                else
                    bucket=2
                end if
                exit for
            end if
        end for
        buckets[bucket].push(pick)
    end for
    ordered=[]
    for each group in buckets
        for each pick in group
            ordered.push(pick)
            if ordered.count()>=limit then return ordered
        end for
    end for
    return ordered
end function

function sustainedPlayback(status as string,advanced as float,fmt as dynamic,track as dynamic) as boolean
    if status<>"playing" or advanced<10 or advanced>21 then return false
    if not validLabel(fmt) or fmt="unknown" or not validLabel(track) then return false
    return usableAudio(fmt,track)
end function

function rankedSources(row as object,offers as object,english as boolean,history as dynamic) as object
    prefs=invalid
    if row.type<>"live"
        parent=row.id
        if row.type="series" then parent=row.showId
        if validLabel(parent)
            digest=CreateObject("roEVPDigest")
            if digest<>invalid and digest.setup("sha256")=0
                scope=shortSourceID(digest,row.type+"|"+parent)
                nowSec=CreateObject("roDateTime").asSeconds()
                prefs={scope:scope,digest:digest,history:recentSources(history,nowSec)}
            end if
        end if
    end if
    return playbackChoices(offers,24,row.type<>"live",english,prefs)
end function

' Accept map and array forms of the Stremio profile list. A name is never
' a storage key or a credential. Missing owners use the linked account ID.
function viewerRoster(user as dynamic) as object
    if type(user)<>"roAssociativeArray" or not validLabel(user._id) then return []
    rows=[]
    if type(user.premiumPrefs)="roAssociativeArray"
        raw=user.premiumPrefs.userProfiles
        if type(raw)="roAssociativeArray"
            for each id in raw
                if type(raw[id])="roAssociativeArray"
                    row=raw[id]
                    row._id=id
                    rows.push(row)
                end if
            end for
        else if type(raw)="roArray"
            rows=raw
        else if raw<>invalid
            return []
        end if
    end if
    result=[{id:user._id,name:"My Profile",owner:true,locked:false}]
    for each row in rows
        if type(row)="roAssociativeArray" and validLabel(row._id)
            who={id:row._id,name:"Profile",owner:false,locked:false}
            if validLabel(row.name) then who.name=row.name
            if row.hasPin=true or row.locked=true then who.locked=true
            if row._id=user._id
                who.owner=true
                result[0]=who
            else
                result.push(who)
            end if
        end if
    end for
    return result
end function

function recentViewerExit(timestamp as dynamic, nowSeconds as integer) as boolean
    if not validLabel(timestamp) then return false
    previous=CreateObject("roDateTime")
    previous.fromISO8601String(timestamp)
    elapsed=nowSeconds-previous.asSeconds()
    return elapsed>=0 and elapsed<900
end function

' Build an ordered list of distinct URLs. Do not send feed identifiers to
' the public fallback, including episode links or provider-specific IDs.
function publicArtId(row as object) as string
    if row.cloud<>true or (row.type<>"series" and row.type<>"movie") then return ""
    id=row.id
    if validLabel(row.showId) then id=row.showId
    if validLabel(id) and CreateObject("roRegex","^tt[0-9]{7,10}$","").isMatch(id) then return id
    return ""
end function

function artworkChoices(row as object, wide as boolean, first=invalid as dynamic) as object
    id=publicArtId(row)
    cover=invalid
    landscape=invalid
    if id<>""
        cover="https://images.metahub.space/poster/small/"+id+"/img"
        landscape="https://images.metahub.space/background/medium/"+id+"/img"
    end if
    choices=[first,row.poster,cover,row.background,landscape]
    if wide then choices=[first,row.background,landscape,row.poster,cover]
    if row.episode<>invalid then choices=[first,row.poster,row.background,landscape,cover]
    out=[]
    seen={}
    seen.setModeCaseSensitive()
    for each address in choices
        if safeAddress(address) and not seen.doesExist(address)
            seen[address]=true
            out.push(address)
        end if
    end for
    return out
end function

function backupPoster(reply as dynamic, id as string) as string
    if type(reply)<>"roAssociativeArray" or type(reply.d)<>"roArray" then return ""
    for each hit in reply.d
        if type(hit)="roAssociativeArray" and hit.id=id and type(hit.i)="roAssociativeArray"
            address=hit.i.imageUrl
            if safeAddress(address) and CreateObject("roRegex","^https://m\.media-amazon\.com/images/M/[^?# ]+$","").isMatch(address)
                return address.replace("._V1_.jpg","._V1_UX500_.jpg")
            end if
        end if
    end for
    return ""
end function

' Use only the public series and episode identifiers, never a provider URL.
function introRequest(row as object, duration as float) as dynamic
    if row.type<>"series" or row.cloud<>true or duration<120 or duration>=86400 then return invalid
    if not validNumber(row.season) or not validNumber(row.episode) then return invalid
    if row.season<1 or row.episode<1 or not validLabel(row.showId) then return invalid
    if not CreateObject("roRegex","^tt[0-9]{7,10}$","").isMatch(row.showId) then return invalid
    if row.id<>row.showId+":"+row.season.toStr()+":"+row.episode.toStr() then return invalid
    return {kind:"intro",show:row.showId,season:row.season,episode:row.episode,runtime:int(duration*1000)}
end function

function introAddress(req as object) as string
    return "https://api.theintrodb.org/v3/media?imdb_id="+req.show+"&season="+req.season.toStr()+"&episode="+req.episode.toStr()+"&duration_ms="+req.runtime.toStr()
end function

function introMarker(data as dynamic, req as object) as dynamic
    if type(data)<>"roAssociativeArray" or type(data.intro)<>"roArray" then return invalid
    if data.season<>req.season or data.episode<>req.episode then return invalid
    if data.imdb_id<>invalid and data.imdb_id<>req.show then return invalid
    for each entry in data.intro
        if type(entry)="roAssociativeArray" and validNumber(entry.end_ms)
            first=entry.start_ms
            ' The service omits the start for a cold open at time zero.
            if first=invalid then first=0
            if validNumber(first) and first>=0
                span=entry.end_ms-first
                if span>=2000 and span<=180000 and first<=600000 and entry.end_ms<=req.runtime*0.40
                    return {startAt:first/1000.0,stopAt:entry.end_ms/1000.0}
                end if
            end if
        end if
    end for
    return invalid
end function

function creditStart(data as dynamic, req as object) as dynamic
    if type(data)<>"roAssociativeArray" or type(data.credits)<>"roArray" then return invalid
    if data.season<>req.season or data.episode<>req.episode then return invalid
    if data.imdb_id<>invalid and data.imdb_id<>req.show then return invalid
    for each entry in data.credits
        if type(entry)="roAssociativeArray" and validNumber(entry.start_ms)
            if entry.start_ms>=req.runtime*0.5 and entry.start_ms<req.runtime then return entry.start_ms/1000.0
        end if
    end for
    return invalid
end function

function creditsAt(duration as float, marker as dynamic) as float
    if marker<>invalid and marker>=duration*0.5 and marker<duration then return marker
    return duration-30
end function

' Reading a target never seeks. Only a viewer selecting the button may use it.
function introTarget(session as dynamic, seconds as float, duration as float) as dynamic
    if session=invalid or not session.ready or seconds<0 then return invalid
    marker=session.marker
    if marker<>invalid
        if seconds>=marker.startAt and seconds<marker.stopAt-0.5 and marker.stopAt<duration then return marker.stopAt
    else if duration>600 and seconds<240
        ' Android TV offers a manual 85-second jump for an unmarked opening.
        return seconds+85
    end if
    return invalid
end function

function subtitleID(track as object) as string
    if validLabel(track.trackName) then return track.trackName
    if validLabel(track.track) then return track.track
    return ""
end function

function nextPlayable(rows as object, current as object, today as string) as dynamic
    if current.type<>"series" or not validNumber(current.episode) or not validNumber(current.season) then return invalid
    candidates=[]
    for each row in rows
        if row.type="series" and validNumber(row.episode) and validNumber(row.season) and row.id<>current.id
            if (current.cloud=true and row.cloud=true and validLabel(current.showId) and current.showId=row.showId) or (current.cloud<>true and row.cloud<>true)
                candidates.push(row)
            end if
        end if
    end for
    upcoming=following(candidates,current)
    if upcoming=invalid then return invalid
    if validLabel(upcoming.released) and watchTime(upcoming.released)>watchTime(today) then return invalid
    return upcoming
end function

function validPair(first as object,other as object,host as string,second as string) as boolean
    return validLabel(first.id) and validLabel(other.id) and first.id<>other.id and validLabel(host) and validLabel(second) and host<>second
end function

function sameCheckpoint(pending as dynamic,change as object) as boolean
    if pending=invalid then return false
    return pending.at=change.at and pending.video=change.video and pending.seconds=change.seconds and pending.duration=change.duration
end function

' Share one playback checkpoint only. Library edits, preferences, signed
' addresses, source history and credentials never travel with this object.
function recordPartnerProgress(other as object,change as object) as boolean
    if keepViewerPosition(other.state,change) then return false
    old=other.state.pending[change.id]
    if old<>invalid and watchTime(old.at)>watchTime(change.at) then return false
    if old<>invalid and old.video<>change.video then other.state.resumeAt.delete(old.video)
    copy={id:change.id,video:change.video,kind:change.kind,title:change.title,seconds:change.seconds,duration:change.duration,at:change.at}
    copy.shared=true
    rememberViewerPosition(other.state,copy)
    other.state.pending[copy.id]=copy
    other.writes[copy.id]=copy
    if unfinished(copy.seconds,copy.duration)
        other.state.resumeAt[copy.video]=copy.seconds
    else
        other.state.resumeAt.delete(copy.video)
    end if
    return true
end function

function confirmPartnerProgress(other as object,change as object) as boolean
    if not sameCheckpoint(other.writes[change.id],change) then return false
    other.writes.delete(change.id)
    if not sameCheckpoint(other.state.pending[change.id],change) then return false
    other.state.pending.delete(change.id)
    return true
end function
