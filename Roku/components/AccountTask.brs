sub init()
    m.top.functionName = "runRequest"
end sub

function fetchJSON(address as string, body = invalid as dynamic, timeoutMs=12000 as integer, reader="" as string) as dynamic
    if not safeAddress(address) then return invalid
    req = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    req.setMessagePort(port)
    req.SetCertificatesFile("common:/certs/ca-bundle.crt")
    req.InitClientCertificates()
    req.setUrl(address)
    if reader<>"" then req.addHeader("Authorization","Bearer "+reader)
    if instr(1,address,"https://api.theintrodb.org/")=1 then req.addHeader("User-Agent","BlackBox/2.0.1 (Roku)")
    if body <> invalid
        req.addHeader("Content-Type","application/json")
        ok = req.asyncPostFromString(formatJson(body))
    else
        ok = req.asyncGetToString()
    end if
    if not ok then return invalid
    event = wait(timeoutMs,port)
    if type(event) <> "roUrlEvent"
        req.asyncCancel()
        return invalid
    end if
    if event.getResponseCode() <> 200 then return invalid
    text = event.getString()
    if len(text) > 8000000 then return invalid
    prefix = left(text.trim(),1)
    if prefix <> "{" and prefix <> "[" then return invalid
    return parseJson(text)
end function

function api(method as string, body as object) as dynamic
    reply = fetchJSON("https://api.strem.io/api/" + method,body)
    if type(reply) <> "roAssociativeArray" then return invalid
    return reply.result
end function

function encode(value as string) as string
    return CreateObject("roUrlTransfer").escape(value)
end function

sub rosterDelay(ms as integer)
    sleep(ms)
end sub

function fetchRoster(body as object, timeoutMs as integer) as dynamic
    return fetchJSON("https://api.strem.io/api/getUser",body,timeoutMs)
end function

sub runRequest()
    req = m.top.request
    outcome = {success:false}
    if req.kind="pictureSync"
        digest=CreateObject("roEVPDigest")
        bytes=CreateObject("roByteArray")
        if digest<>invalid and digest.setup("sha256")=0 and left(req.address,8)="https://"
            bytes.fromAsciiString("picture/v1|"+req.access+"|"+req.id)
            payload={viewer:lcase(digest.process(bytes))}
            if validLabel(req.picture)
                payload.picture=req.picture
                payload.base=req.revision
            end if
            data=fetchJSON(req.address,payload,6500,req.access)
            if type(data)="roAssociativeArray" and data.revision<>invalid then outcome={success:true,data:data}
        end if
    else if req.kind="gallery"
        if left(req.address,8)="https://"
            data=fetchJSON(req.address,invalid,6500,req.access)
            if type(data)="roAssociativeArray" then outcome={success:true,data:data}
        end if
    else if req.kind="intro"
        response=fetchJSON(introAddress(req),invalid,4500)
        marker=introMarker(response,req)
        credits=creditStart(response,req)
        if marker<>invalid or credits<>invalid then outcome={success:true,marker:marker,credits:credits}
    else if req.kind="art"
        if validLabel(req.id) and CreateObject("roRegex","^tt[0-9]{7,10}$","").isMatch(req.id)
            reply=fetchJSON("https://v3.sg.media-imdb.com/suggestion/t/"+req.id+".json",invalid,4000)
            outcome.url=backupPoster(reply,req.id)
        end if
    else if req.kind="profiles" or req.kind="createViewer"
        ready=true
        if req.kind="createViewer"
            body={type:"CreateProfile",name:req.name}
            body["authKey"]=req.token
            body["cloneAddons"]=true
            body["canManageAddons"]=false
            ready=api("premiumPrefs/createProfile",body)<>invalid
        end if
        if ready
            body={type:"GetUser"}
            body["authKey"]=req.token
            ' Only the roster read may be retried. Never replay a profile change or PIN.
            people=loadViewerRoster(body)
            if people.count()>0
                outcome={success:true,people:people}
            else if req.kind="createViewer"
                outcome={success:false,created:true}
            end if
        end if
    else if req.kind="openViewer"
        body={type:"AuthenticateProfile",pin:req.pin}
        body["authKey"]=req.token
        body["profileId"]=req.id
        value=api("premiumPrefs/authenticateProfile",body)
        if value<>invalid and value.user<>invalid and value.user._id=req.id and validLabel(value.authKey)
            if value.authKey<>req.token or req.owner=true then outcome={success:true,key:value.authKey}
        end if
    else if req.kind = "link"
        data = fetchJSON("https://link.stremio.com/api/v2/create?type=Create")
        if data <> invalid and data.result <> invalid and validLabel(data.result.code)
            outcome = {success:true, code:data.result.code}
        end if
    else if req.kind = "poll"
        data = fetchJSON("https://link.stremio.com/api/v2/read?type=Read&code=" + encode(req.code))
        if data <> invalid and data.result <> invalid and validLabel(data.result.authKey)
            account = api("loginWithToken",{type:"LoginWithToken",token:data.result.authKey})
            if account <> invalid and validLabel(account.authKey) then outcome = {success:true,token:account.authKey}
        end if
    else if req.kind = "progress" or req.kind="bookmark" or req.kind="rating"
        update = req.change
        records = api("datastoreGet",{authKey:req.token,collection:"libraryItem",ids:[update.id],all:false})
        if type(records) = "roArray"
            existing = invalid
            for each record in records
                if record._id = update.id then existing = record
            end for
            if req.kind="rating"
                change=cloudRating(update,existing)
            else if req.kind="bookmark"
                change=cloudBookmark(update,existing)
            else
                change = cloudProgress(update,existing)
            end if
            if change = invalid
                outcome = {success:true}
            else
                saved = fetchJSON("https://api.strem.io/api/datastorePut",{authKey:req.token,collection:"libraryItem",changes:[change]})
                if saved <> invalid and saved.error = invalid and saved.doesExist("result") then outcome = {success:true}
            end if
        end if
    else if req.kind = "library"
        addons = api("addonCollectionGet",{type:"AddonCollectionGet",authKey:req.household,update:true})
        library = api("datastoreGet",{authKey:req.token,collection:"libraryItem",ids:[],all:true})
        if addons <> invalid and type(library) = "roArray"
            sources = []
            channels = []
            if type(addons.addons) = "roArray"
                for each addon in addons.addons
                    if safeAddress(addon.transportUrl) and right(addon.transportUrl,14) = "/manifest.json"
                        base = left(addon.transportUrl,len(addon.transportUrl)-14)
                        if addon.manifest <> invalid
                            ' Never use a signed base path or the provider's list position as identity.
                            host=CreateObject("roRegex","^https://([^/?#]+)","i").match(base)
                            identity=""
                            if host.count()>1 then identity=lcase(host[1])
                            if validLabel(addon.manifest.id) then identity+="|"+addon.manifest.id
                            provider={base:base,identity:identity}
                            if type(addon.manifest.resources) = "roArray"
                                for each resource in addon.manifest.resources
                                    if type(resource) = "roAssociativeArray"
                                        if resource.name = "stream" then sources.push(provider)
                                    else if resource = "stream"
                                        sources.push(provider)
                                    end if
                                end for
                            end if
                            if type(addon.manifest.catalogs) = "roArray" and channels.count() < 200
                                for each cat in addon.manifest.catalogs
                                    if cat.type = "tv" or cat.type = "channel"
                                        result = fetchJSON(base + "/catalog/" + cat.type + "/" + encode(cat.id) + ".json")
                                        if result <> invalid and type(result.metas) = "roArray"
                                            for each channel in result.metas
                                                if validLabel(channel.id) and validLabel(channel.name)
                                                    channels.push({id:channel.id,type:"live",title:channel.name,label:channel.name,poster:channel.poster,description:"",provider:base,streamType:cat.type,cloud:true})
                                                end if
                                                if channels.count() >= 200 then exit for
                                            end for
                                        end if
                                        exit for
                                    end if
                                end for
                            end if
                        end if
                    end if
                end for
            end if
            outcome = {success:true,library:library,sources:sources,channels:channels}
        end if
    else if req.kind = "search" or req.kind = "discover"
        items = []
        categories = ["series","movie"]
        suffix = ""
        if req.kind = "discover"
            categories = [req.category]
        else if validLabel(req.genre)
            suffix = "/genre=" + encode(req.genre)
        else
            suffix = "/search=" + encode(req.query)
        end if
        for each category in categories
            data = fetchJSON("https://v3-cinemeta.strem.io/catalog/" + category + "/top" + suffix + ".json")
            if data <> invalid and type(data.metas) = "roArray"
                for each item in data.metas
                    if validLabel(item.id) and validLabel(item.name)
                        items.push(catalogTitle(item,category))
                        if req.kind = "discover" and items.count() >= 24 then exit for
                    end if
                end for
            end if
        end for
        outcome = {success:true,items:items,category:req.category}
    else if req.kind = "info"
        data = fetchJSON("https://v3-cinemeta.strem.io/meta/" + req.category + "/" + encode(req.id) + ".json")
        if data <> invalid and data.meta <> invalid and validLabel(data.meta.name) and data.meta.id = req.id
            outcome = {success:true,info:catalogTitle(data.meta,req.category)}
        end if
    else if req.kind="upNext"
        data=fetchJSON("https://v3-cinemeta.strem.io/meta/series/"+encode(req.id)+".json",invalid,3500)
        if data<>invalid and data.meta<>invalid and type(data.meta.videos)="roArray"
            upcoming=nextFromVideos(data.meta.videos,req.video,CreateObject("roDateTime").toISOString())
            if upcoming<>invalid
                outcome={success:true,video:upcoming.id}
            else
                for each ep in data.meta.videos
                    if ep.id=req.video then outcome={success:true,noNext:true}
                end for
            end if
        end if
    else if req.kind = "episodes"
        data = fetchJSON("https://v3-cinemeta.strem.io/meta/series/" + encode(req.row.id) + ".json")
        if data <> invalid and data.meta <> invalid and type(data.meta.videos) = "roArray"
            items = []
            for each ep in data.meta.videos
                if validNumber(ep.season) and validNumber(ep.episode) and validLabel(ep.id)
                    if ep.season > 0
                        label = "S" + ep.season.toStr() + " E" + ep.episode.toStr()
                        if not validLabel(ep.title) then ep.title = ep.name
                        if validLabel(ep.title) then label = label + "   " + ep.title
                        summary = ep.description
                        if not validLabel(summary) then summary = ep.overview
                        items.push({id:ep.id, series:req.row.title, showId:req.row.id, type:"series",season:ep.season,episode:ep.episode,label:label,title:label,episodeName:ep.title,released:ep.released,poster:ep.thumbnail,description:summary,cloud:true})
                    end if
                end if
            end for
            outcome = {success:items.count()>0,items:items,info:catalogTitle(data.meta,"series")}
        end if
    else if req.kind = "resolve"
        row = req.row
        sources = req.sources
        category = row.type
        if row.type = "live"
            sources = [{base:row.provider,identity:""}]
            category = row.streamType
        end if
        offers=[]
        extraTime=invalid
        providerNumber=0
        for each provider in sources
            base=provider.base
            timeoutMs=12000
            if extraTime<>invalid
                timeoutMs=4000-extraTime.totalMilliseconds()
                if timeoutMs<100 then exit for
            end if
            data=fetchJSON(base+"/stream/"+category+"/"+encode(row.id)+".json",invalid,timeoutMs)
            if data<>invalid and type(data.streams)="roArray"
                providerNumber++
                for each offer in data.streams
                    if type(offer)="roAssociativeArray"
                        offer.providerNumber=providerNumber
                        offer.providerIdentity=provider.identity
                    end if
                end for
                offers.append(data.streams)
                if extraTime=invalid and playbackChoices(data.streams,1,false).count()>0
                    extraTime=CreateObject("roTimespan")
                    extraTime.mark()
                end if
            end if
        end for
        device=CreateObject("roDeviceInfo")
        english=left(lcase(device.getCurrentLocale()),2)="en"
        choices=rankedSources(row,offers,english,req.history)
        if choices.count()>0 then outcome={success:true,row:row,choices:choices}
    end if
    m.top.result = outcome
end sub
