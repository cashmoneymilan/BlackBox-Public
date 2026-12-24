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
