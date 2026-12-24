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

function shelfItems(rows as object, mode as string, search as string, state as object) as object
    shown = []
    other = []
    for each row in rows
        key = row.id
        if mode = "Live"
            if row.type = "live" then shown.push(row)
        else if mode = "Library"
            if row.bookmarked = true or state.saved[key] = true or state.resumeAt[key] <> invalid or row.lastEpisode <> invalid then shown.push(row)
        else if mode = "Search"
            if instr(1, lcase(row.label), lcase(search)) > 0 then shown.push(row)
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
function cloudProgress(change as object, remote as dynamic) as dynamic
    if remote <> invalid
        if validLabel(remote._mtime) and remote._mtime > change.at then return invalid
        row = remote
    else
        row = {_id:change.id, type:change.kind, name:change.title, removed:true, temp:true, posterShape:"poster", _ctime:change.at}
    end if
    if row.state = invalid
        row.state = {timeWatched:0,overallTimeWatched:0,timesWatched:0,flaggedWatched:0,noNotif:false}
    end if
    row.state.timeOffset = change.seconds * 1000
    row.state.duration = change.duration * 1000
    row.state.video_id = change.video
    row.state.lastWatched = change.at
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
    return {id:item.id,type:category,label:item.name,title:item.name,poster:item.poster,description:item.description,cloud:true,background:item.background,logo:item.logo,meta:info.join("     ")}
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

function homeShelves(rows as object, series as object, movies as object, state as object) as object
    resume = []
    watchlist = []
    for each row in rows
        if row.type <> "live"
            if state.resumeAt[row.id] <> invalid or validLabel(row.lastEpisode) then resume.push(row)
            if state.saved[row.id] = true or row.bookmarked = true then watchlist.push(row)
        end if
    end for
    rails = []
    if resume.count() > 0 then rails.push(shelfGroup("Continue Watching",resume,true))
    picks = shelfItems(rows,"For You","",state)
    if picks.count() > 0 then rails.push(shelfGroup("For You",picks))
    if series.count() > 0 then rails.push(shelfGroup("Worth a Look",series))
    if movies.count() > 0 then rails.push(shelfGroup("Movies",movies))
    live = shelfItems(rows,"Live","",state)
    if live.count() > 0 then rails.push(shelfGroup("On Now",live,true))
    if watchlist.count() > 0 then rails.push(shelfGroup("Watchlist",watchlist))
    return rails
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

' Keep only ephemeral playback fields. Preserve the source's preference order
' and cap startup attempts so a bad provider cannot create an endless loop.
function playbackChoices(streams as object) as object
    choices = []
    seen = {}
    seen.SetModeCaseSensitive()
    for each stream in streams
        if type(stream) = "roAssociativeArray" and safeAddress(stream.url)
            hints = stream.behaviorHints
            if hints = invalid or (type(hints) = "roAssociativeArray" and hints.proxyHeaders = invalid)
                if not seen.doesExist(stream.url)
                    seen[stream.url] = true
                    choices.push({url:stream.url,format:streamFormatFor(stream)})
                    if choices.count() >= 4 then exit for
                end if
            end if
        end if
    end for
    return choices
end function
