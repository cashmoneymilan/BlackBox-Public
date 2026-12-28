sub showProfiles()
    if m.job<>invalid then m.job.unobserveField("result")
    if m.infoJob<>invalid then m.infoJob.unobserveField("result")
    m.infoJob=invalid
    m.job=invalid
    m.debounce.control="stop"
    m.firstFrame.control="stop"
    m.startup=false
    resetAccount()
    clearPartner()
    m.pairHost=invalid
    m.pairButton=false
    m.authorizingAdd=false
    m.hostCredential=""
    m.pinIndex=invalid
    m.browse.visible=false
    m.picking=true
    m.editPicture=false
    if m.pictures=invalid then loadPictures()
    m.registry.write("lastViewer","")
    m.registry.flush()
    m.picker.visible=true
    m.person=0
    m.reopening=false
    m.people=[]
    m.profiles=[]
    m.rows=[]
    m.household=""
    m.profileMessage=""
    m.viewerKey=""
    m.profileJob=invalid
    if m.registry.exists("viewer0Auth") then m.household=m.registry.read("viewer0Auth")
    if m.household<>""
        profileRequest({kind:"profiles"})
    else
        m.people=[{name:"My Profile",id:"",owner:true,locked:false}]
        drawProfiles()
    end if
    if not m.signaled
        m.signaled=true
        m.top.signalBeacon("AppLaunchComplete")
    end if
end sub

sub profileRequest(request as object)
    request.token=m.household
    m.profileJob=CreateObject("roSGNode","AccountTask")
    m.profileJob.request=request
    m.profileJob.observeField("result","profileReply")
    m.profileJob.control="run"
    drawProfiles()
end sub

sub profileReply(event as object)
    if m.profileJob=invalid or not event.getRoSGNode().isSameNode(m.profileJob) then return
    m.reopening=false
    kind=m.profileJob.request.kind
    m.profileJob=invalid
    result=event.getData()
    if result.success<>true
        m.profileMessage="Couldn’t load profiles. Press OK to retry."
        if kind="createViewer"
            m.profileMessage="Couldn’t add a profile. Check your connection and profile limit."
            if result.created=true
                m.people=[]
                m.person=0
                m.profileMessage="Profile added. Press OK to reload profiles."
            end if
        end if
        if kind="openViewer"
            m.hostCredential=""
            m.authorizingAdd=false
            m.profileMessage="Couldn’t open this profile. Check your PIN and connection."
        end if
    else if kind="openViewer"
        if m.authorizingAdd=true
            m.authorizingAdd=false
            prompt("newViewer")
        else
            viewerReady(m.pinIndex,result.key)
            return
        end if
    else
        m.people=result.people
        syncRosterPictures()
        if kind="profiles" and m.returnID<>""
            target=m.returnID
            m.returnID=""
            for index=0 to m.people.count()-1
                if m.people[index].id=target and not m.people[index].locked
                    m.person=index
                    if m.people[index].owner
                        activateViewer(m.household)
                    else
                        m.pinIndex=index
                        m.reopening=true
                        profileRequest({kind:"openViewer",id:target,pin:""})
                    end if
                    return
                end if
            end for
        end if
        m.person=0
        m.profileMessage=""
    end if
    drawProfiles()
end sub

sub drawProfiles()
    clearGroup(m.picker)
    fillArea(m.picker,0,0,1920,1080,"0x101114ff")
    picture(m.picker,"pkg:/images/Word.png",92,56,180,40)
    if m.profileJob<>invalid and (m.returnID<>"" or (m.profileJob.request.kind="openViewer" and m.reopening=true))
        m.picker.visible=false
        return
    end if
    m.picker.visible=true
    if m.editPicture
        drawPictureChoices()
        return
    end if
    heading="Who’s watching?"
    if m.pairHost<>invalid then heading="Watch Together"
    words(m.picker,heading,96,260,1728,94,62,"Display","0xffffffff","center")
    if m.profileJob<>invalid
        words(m.picker,"Connecting…",96,456,1728,86,32,"Strong","0xb8bbc4ff","center")
        return
    end if
    if m.people.count()>0
        first=0
        count=m.people.count()+1
        if m.pairHost<>invalid then count=m.people.count()
        if count>5
            first=bounded(m.person-2,count-4)
            count=5
        end if
        for i=first to first+count-1
            x=960-count*150+(i-first)*300
            title="Add Profile"
            if i=m.person and not m.pairButton then capsule(m.picker,x+32,400,236,236,"Focus")
            if i<m.people.count()
                title=m.people[i].name
                style=pictureFor(m.people[i])
                if i=m.pairHost or (m.pairButton and i=m.person) then accentCircle(m.picker,x+32,400,236,viewerAccent(style))
                drawViewer(m.picker,m.people[i],style,x+40,408,220)
                if i=m.pairHost then title+="  ✓"
            else
                avatar=picture(m.picker,"pkg:/images/Focus.png",x+40,408,220,220)
                avatar.blendColor="0x30343dff"
                words(m.picker,"+",x+40,408,220,220,94,"Display","0xffffffff","center")
            end if
            words(m.picker,title,x,654,300,78,30,"Strong","0xffffffff","center",2)
        end for
    end if
    hint=m.profileMessage
    if m.pairHost<>invalid
        if hint="" then hint="OK to save progress for both     ·     Back to cancel"
        words(m.picker,m.people[m.pairHost].name+" + "+m.people[m.person].name,96,756,1728,72,32,"Strong","0xffffffff","center")
    else if m.person<m.people.count()
        if m.people.count()>1
            pill(m.picker,804,772,312,64,"Watch Together",m.pairButton,"Active")
            if m.pairButton and hint="" then hint="OK to choose a second viewer"
        end if
        if hint="" and not m.people[m.person].locked then hint="Press * to change picture"
    end if
    words(m.picker,hint,96,864,1728,78,28,"Text","0xc2c4ccff","center")
end sub

function profileKey(key as string) as boolean
    if m.editPicture then return pictureKey(key)
    if m.profileJob<>invalid then return true
    ' A cancelled PIN dialog never carries an earlier approval into another choice.
    m.hostCredential=""
    m.pinIndex=invalid
    m.authorizingAdd=false
    if key="back"
        if m.pairHost=invalid and not m.pairButton then return false
        if m.pairHost<>invalid then m.person=m.pairHost
        m.pairHost=invalid
        m.pairButton=false
        m.profileMessage=""
        drawProfiles()
        return true
    end if
    if m.pairButton
        if key="up" then m.pairButton=false
        if key="OK"
            m.pairHost=m.person
            m.person=(m.person+1) mod m.people.count()
            m.pairButton=false
        end if
        drawProfiles()
        return true
    end if
    if m.pairHost=invalid and m.person<m.people.count()
        if key="options" and not m.people[m.person].locked
            m.editPicture=true
            m.pictureIndex=positionOf(m.pictures,pictureFor(m.people[m.person]))
            if m.collections.count()>0 then beginGallery(m.people[m.person])
            m.profileMessage=""
            drawProfiles()
            return true
        end if
        if key="down" and m.people.count()>1 then m.pairButton=true
    end if
    if key="left" or key="right"
        stepBy=1
        if key="left" then stepBy=-1
        if m.pairHost<>invalid
            n=m.people.count()
            m.person=(m.person+stepBy+n) mod n
            if m.person=m.pairHost then m.person=(m.person+stepBy+n) mod n
        else
            m.person=bounded(m.person+stepBy,m.people.count()+1)
        end if
        if m.people.count()>0 then m.profileMessage=""
    end if
    if key="OK"
        m.profileMessage=""
        if m.people.count()=0
            profileRequest({kind:"profiles"})
        else if m.person=m.people.count()
            if m.household=""
                m.profileMessage="Choose My Profile and link Stremio in Settings first."
            else if m.people[0].locked
                m.authorizingAdd=true
                m.pinIndex=0
                prompt("viewerPin")
            else
                prompt("newViewer")
            end if
        else
            idx=m.person
            if m.pairHost<>invalid then idx=m.pairHost
            openViewerAt(idx)
            return true
        end if
    end if
    drawProfiles()
    return true
end function

sub openViewerAt(idx as integer)
    m.pinIndex=idx
    who=m.people[idx]
    if who.locked
        prompt("viewerPin")
    else if who.owner
        viewerReady(idx,m.household)
    else
        profileRequest({kind:"openViewer",id:who.id,pin:""})
    end if
end sub

sub viewerReady(idx as integer,credential as string)
    if m.pairHost=invalid
        activateViewer(credential)
        return
    end if
    if idx=m.pairHost
        m.hostCredential=credential
        openViewerAt(m.person)
        return
    end if
    host=m.hostCredential
    m.hostCredential=""
    first=m.people[m.pairHost]
    other=m.people[m.person]
    if idx<>m.person or not validPair(first,other,host,credential)
        m.profileMessage="Choose two different linked profiles."
        drawProfiles()
        return
    end if
    key=viewerStorageKey(other)
    m.partner={idx:m.person,key:key,token:credential,state:readViewerState(key),writes:{}}
    m.person=m.pairHost
    m.pairHost=invalid
    activateViewer(host)
end sub

sub activateViewer(key as string)
    m.profiles=[]
    for each who in m.people
        m.profiles.push(who.name)
    end for
    if not m.discoveryStarted
        m.discoveryStarted=true
        m.seriesJob=discover("series")
        m.movieJob=discover("movie")
    end if
    m.picking=false
    m.picker.visible=false
    m.browse.visible=true
    ' Only solo sessions can reopen automatically. Shared viewing requires a fresh choice.
    if m.partner=invalid then m.registry.write("lastViewer",m.people[m.person].id)
    m.viewerKey=key
    loadProfile(m.person)
end sub

' Only opaque viewer keys and picture IDs leave the device. The registry works offline.
sub loadPictures()
    m.collections=[]
    m.pictureQueue=[]
    m.pictureToken=""
    m.pictureJob=invalid
    m.pictures=["initial"]
    m.pictureDefaults={}
    m.homeDefaults={}
    m.portraitArt={}
    if validLabel(m.global.bbGallery)
        pack=ParseJson(m.global.bbGallery)
        if type(pack)="roAssociativeArray" and type(pack.choices)="roArray"
            m.portraitArt=pack.art
            if type(pack.collections)="roArray" then m.collections=pack.collections
            if validLabel(pack.feed) and validLabel(pack.access)
                if validLabel(pack.syncToken) and right(pack.feed,10)="/catalogue"
                    m.pictureToken=pack.syncToken
                    m.pictureAddress=left(pack.feed,len(pack.feed)-9)+"pictures"
                    m.pictureTimer=m.top.createChild("Timer")
                    m.pictureTimer.duration=30
                    m.pictureTimer.repeat=true
                    m.pictureTimer.observeField("fire","refreshPictures")
                    m.pictureTimer.control="start"
                end if
                m.galleryJob=CreateObject("roSGNode","AccountTask")
                m.galleryJob.request={kind:"gallery",address:pack.feed,access:pack.access}
                m.galleryJob.observeField("result","galleryReply")
                m.galleryJob.control="run"
            end if
            if type(pack.home)="roAssociativeArray" then m.homeDefaults=pack.home
            for each image in pack.choices
                if validLabel(image) then m.pictures.push("portrait-"+image)
            end for
            if type(pack.defaults)="roAssociativeArray" then m.pictureDefaults=pack.defaults
        end if
    end if
    m.pictures.append(["tone0","tone1","tone2"])
end sub

function pictureFor(who as object) as string
    k="picture-"+who.id
    choice=m.registry.read(k)
    if not validLabel(choice) and validLabel(m.pictureDefaults[who.name])
        choice="portrait-"+m.pictureDefaults[who.name]
        if positionOf(m.pictures,choice)>=0 and m.registry.write(k,choice) then m.registry.flush()
    end if
    if positionOf(m.pictures,choice)<0 then return "initial"
    return choice
end function

sub drawViewer(parent as object,who as object,style as string,x as integer,y as integer,size as integer)
    border=groupAt(parent,x,y)
    border.clippingRect=[0,0,size,size]
    mask=border.createChild("MaskGroup")
    mask.maskUri="pkg:/images/Focus.png"
    mask.maskSize=[size,size]
    if style="initial" then picture(mask,"pkg:/images/Blue.png",0,0,size,size)
    if left(style,9)="portrait-"
        art=m.portraitArt[mid(style,10)]
        r=art.frame
        w=int(size*r[2]+0.5)
        h=int(size*r[3]+0.5)
        if validLabel(art.file)
            uri="pkg:/portraits/"+art.file
        else
            uri=art.url
            picture(mask,"pkg:/images/Blue.png",0,0,size,size)
            words(mask,ucase(left(who.name,1)),0,0,size,size,int(size*0.42),"Display","0xffffffff","center")
        end if
        node=picture(mask,uri,int(size*r[0]),int(size*r[1]),w,h)
        node.loadWidth=w
        node.loadHeight=h
        return
    end if
    tile={tone0:0,tone1:1,tone2:2}
    if tile[style]<>invalid then picture(mask,"pkg:/images/Genre"+tile[style].toStr()+".png",0,0,size,size)
    fontSize=94
    if size=64 then fontSize=30
    words(mask,ucase(left(who.name,1)),0,0,size,size,fontSize,"Display","0xffffffff","center")
end sub

sub drawPictureChoices()
    if m.galleryPage<>invalid
        drawGallery()
        return
    end if
    who=m.people[m.person]
    words(m.picker,"Choose a picture",96,260,1728,94,62,"Display","0xffffffff","center")
    count=m.pictures.count()
    if count>5 then count=5
    first=bounded(m.pictureIndex-2,m.pictures.count()-count+1)
    for i=first to first+count-1
        x=960-count*150+(i-first)*300
        if i=m.pictureIndex then capsule(m.picker,x+32,400,236,236,"Focus")
        drawViewer(m.picker,who,m.pictures[i],x+40,408,220)
    end for
    words(m.picker,who.name,96,654,1728,78,30,"Strong","0xffffffff","center")
    words(m.picker,"OK to save     ·     Back to cancel",96,794,1728,78,28,"Text","0xc2c4ccff","center")
end sub

function pictureKey(key as string) as boolean
    if m.galleryPage<>invalid
        if not navigateGallery(key)
            drawProfiles()
            return true
        end if
        m.galleryPage=invalid
    end if
    if key="left" then m.pictureIndex=bounded(m.pictureIndex-1,m.pictures.count())
    if key="right" then m.pictureIndex=bounded(m.pictureIndex+1,m.pictures.count())
    if key="OK"
        who=m.people[m.person]
        chosen=m.pictures[m.pictureIndex]
        ok=m.registry.write("picture-"+who.id,chosen)
        if ok and canSyncPicture(who) then ok=m.registry.write("picture-edit-"+who.id,chosen)
        if not ok or not m.registry.flush()
            m.profileMessage="Couldn’t save the picture."
        else if canSyncPicture(who)
            enqueuePicture(who)
        end if
        m.editPicture=false
    else if key="back" or key="options"
        m.editPicture=false
    end if
    drawProfiles()
    return true
end function


function viewerAccent(style as string) as string
    shade="blue"
    if style="tone0" then shade="red"
    if style="tone1" then shade="gold"
    if style="tone2" then shade="slate"
    if left(style,9)="portrait-"
        entry=m.portraitArt[mid(style,10)]
        if entry<>invalid and validLabel(entry.accent) then shade=entry.accent
    end if
    palette={red:"0x8e2c2cff",gold:"0x8a6a1fff",slate:"0x3a3f55ff",teal:"0x1f6e6aff",blue:"0x3d8bffff"}
    if palette[shade]=invalid then return palette.blue
    return palette[shade]
end function

sub accentCircle(parent as object,x as integer,y as integer,size as integer,ink as string)
    ring=picture(parent,"pkg:/images/Focus.png",x,y,size,size)
    ring.blendColor=ink
end sub

' Remote extensions are additive. Never replace a bundled image, preference or access key.
function galleryURL(value as dynamic) as boolean
    if not validLabel(value) then return false
    return instr(1,value,"https://static.tvmaze.com/uploads/images/")=1
end function

sub galleryReply(event as object)
    result=event.getData()
    m.galleryJob=invalid
    if result.success<>true then return
    if type(result.data)<>"roAssociativeArray" then return
    mergeGallery(result.data)
    if m.picking and not m.editPicture then drawProfiles()
end sub

sub mergeGallery(pack as object)
    if type(pack.collections)<>"roArray" or type(pack.art)<>"roAssociativeArray" then return
    if pack.art.count()>512 then return
    for each incoming in pack.collections
        if not validLabel(incoming.id) or not validLabel(incoming.title) or not galleryURL(incoming.image) then return
        if type(incoming.cast)<>"roArray" then return
        shelf=invalid
        for each existing in m.collections
            if existing.id=incoming.id then shelf=existing
        end for
        if shelf=invalid then shelf={id:incoming.id,title:incoming.title,image:incoming.image,cast:[]}
        for each actor in incoming.cast
            if not validLabel(actor.name) or type(actor.looks)<>"roArray" then return
            person=invalid
            for each entry in shelf.cast
                if entry.name=actor.name then person=entry
            end for
            if person=invalid then person={name:actor.name,looks:[]}
            for each ref in actor.looks
                if not validLabel(ref) then return
                if m.portraitArt[ref]=invalid
                    sample=pack.art[ref]
                    if sample=invalid or not galleryURL(sample.url) or not validLabel(sample.label) then return
                    r=sample.frame
                    if type(r)<>"roArray" or r.count()<>4 then return
                    if r[0]>0 or r[1]>0 or r[2]>4 or r[3]>4 or r[0]+r[2]<0.999 or r[1]+r[3]<0.999 then return
                    m.portraitArt[ref]={url:sample.url,frame:r,label:sample.label,accent:sample.accent}
                    m.pictures.push("portrait-"+ref)
                    if person.looks.count()=0 then shelf.cast.push(person)
                    if shelf.cast.count()=1 and shelf.cast[0].looks.count()=0 then m.collections.push(shelf)
                    person.looks.push(ref)
                end if
            end for
        end for
    end for
end sub

sub beginGallery(who as object)
    ' This entry point is available only on unlocked profiles. Rank locally.
    state=readViewerState(viewerStorageKey(who))
    recent=[]
    if type(state.seenShows)="roArray" then recent.append(state.seenShows)
    for each video in state.resumeAt
        if state.resumeAt[video]>=60 then recent.push(video.tokenize(":")[0])
    end for
    m.shelves=[]
    m.suggested=[]
    chosen=m.pictures[m.pictureIndex]
    ranked=[]
    for each shelf in m.collections
        m.shelves.push(shelf)
        face=shelf.cast[0]
        priority=recent.count()+1
        idx=positionOf(recent,shelf.id)
        if idx>=0 then priority=idx
        for each actor in shelf.cast
            for each ref in actor.looks
                if chosen="portrait-"+ref
                    priority=-1
                    face=actor
                end if
            end for
        end for
        ranked.push({rank:priority,face:face})
    end for
    for score=-1 to recent.count()+1
        for each item in ranked
            if item.rank=score and m.suggested.count()<7 then m.suggested.push(item.face)
        end for
    end for
    m.shelves.push({title:"Initials",cast:[{name:"Initials",looks:["initial","tone0","tone1","tone2"]}]})
    m.galleryPage="picks"
    m.suggestion=0
    m.shelfIndex=0
    m.castIndex=0
end sub

function galleryStyle(ref as string) as string
    if m.portraitArt[ref]<>invalid then return "portrait-"+ref
    return ref
end function

sub galleryFace(actor as object,x as integer,y as integer,focused as boolean)
    style=galleryStyle(actor.looks[0])
    for each ref in actor.looks
        if galleryStyle(ref)=m.pictures[m.pictureIndex] then style=m.pictures[m.pictureIndex]
    end for
    if focused
        capsule(m.picker,x-12,y-12,244,244,"Focus")
        accentCircle(m.picker,x-5,y-5,230,"0x101114ff")
    end if
    drawViewer(m.picker,m.people[m.person],style,x,y,220)
    words(m.picker,actor.name,x-10,y+232,240,70,25,"Strong","0xffffffff","center",2)
end sub

sub drawGallery()
    page=m.galleryPage
    if page="picks" or page="titles"
        words(m.picker,"Choose a picture",96,126,1728,84,62,"Display")
        words(m.picker,"For you",96,234,1728,60,33,"Strong")
        for i=0 to m.suggested.count()-1
            galleryFace(m.suggested[i],96+i*252,318,page="picks" and i=m.suggestion)
        end for
        words(m.picker,"Browse by title",96,626,1728,60,33,"Strong")
        first=bounded(m.shelfIndex-3,m.shelves.count()-6)
        for i=first to first+6
            if i>=m.shelves.count() then exit for
            x=96+(i-first)*252
            shelf=m.shelves[i]
            tile=groupAt(m.picker,x,704)
            cut=tile.createChild("MaskGroup")
            cut.maskUri="pkg:/images/PosterMask.png"
            cut.maskSize=[220,310]
            fillArea(cut,0,0,220,310,"0x262931ff")
            words(cut,shelf.title,12,0,196,310,25,"Strong","0xffffffff","center",2)
            uri=shelf.image
            if validLabel(shelf.cover) then uri="pkg:/portraits/"+shelf.cover
            if validLabel(uri)
                art=picture(cut,uri,0,0,220,310,"scaleToZoom")
                art.loadWidth=220
                art.loadHeight=310
            end if
            if page="titles" and i=m.shelfIndex then picture(tile,"pkg:/images/PosterRing.png",-10,-10,240,330)
        end for
        if page="titles" then words(m.picker,m.shelves[m.shelfIndex].title,520,626,1304,60,28,"Text","0xc2c4ccff","right")
        return
    end if
    heading=m.shelves[m.shelfIndex].title
    row=m.shelves[m.shelfIndex].cast
    idx=m.castIndex
    hint="OK to see looks     ·     Back to titles"
    if page="looks"
        heading=m.galleryActor.name
        idx=m.lookIndex
        row=[]
        tones={initial:"Blue",tone0:"Red",tone1:"Gold",tone2:"Slate"}
        for each ref in m.galleryActor.looks
            label=tones[ref]
            if m.portraitArt[ref]<>invalid then label=m.portraitArt[ref].label
            row.push({name:label,looks:[ref]})
        end for
        hint="OK to save     ·     Back to cancel"
    end if
    words(m.picker,heading,96,260,1728,94,62,"Display","0xffffffff","center")
    n=row.count()
    if n>7 then n=7
    stepX=300
    if n>5 then stepX=252
    first=bounded(idx-3,row.count()-n+1)
    for i=first to first+n-1
        galleryFace(row[i],850+int((i-first-(n-1)/2)*stepX),408,i=idx)
    end for
    words(m.picker,hint,96,794,1728,78,28,"Text","0xc2c4ccff","center")
end sub

' Only a confirmed look (or leaving the gallery) reaches the registry handler.
function navigateGallery(key as string) as boolean
    page=m.galleryPage
    if key="options" then return true
    if key="back"
        if page="looks"
            m.galleryPage=m.previousGalleryPage
        else if page="cast"
            m.galleryPage="titles"
        else
            return true
        end if
        return false
    end if
    delta=0
    if key="left" then delta=-1
    if key="right" then delta=1
    if page="looks"
        m.lookIndex=bounded(m.lookIndex+delta,m.galleryActor.looks.count())
        if key="OK"
            style=galleryStyle(m.galleryActor.looks[m.lookIndex])
            m.pictureIndex=positionOf(m.pictures,style)
            return m.pictureIndex>=0
        end if
    else if page="titles"
        m.shelfIndex=bounded(m.shelfIndex+delta,m.shelves.count())
        if key="up" then m.galleryPage="picks"
        if key="OK"
            m.galleryPage="cast"
            m.castIndex=0
        end if
    else
        if page="picks"
            m.suggestion=bounded(m.suggestion+delta,m.suggested.count())
            if key="down" then m.galleryPage="titles"
            actor=m.suggested[m.suggestion]
        else
            row=m.shelves[m.shelfIndex].cast
            m.castIndex=bounded(m.castIndex+delta,row.count())
            actor=row[m.castIndex]
        end if
        if key="OK"
            m.previousGalleryPage=page
            m.galleryPage="looks"
            m.galleryActor=actor
            m.lookIndex=0
            for i=0 to actor.looks.count()-1
                if galleryStyle(actor.looks[i])=m.pictures[m.pictureIndex] then m.lookIndex=i
            end for
        end if
    end if
    return false
end function

function canSyncPicture(who as object) as boolean
    return validLabel(m.pictureToken) and validLabel(m.household) and validLabel(who.id) and not who.locked
end function

sub refreshPictures()
    if m.people=invalid or m.editPicture then return
    for each who in m.people
        if canSyncPicture(who) and (m.picking or validLabel(m.registry.read("picture-edit-"+who.id))) then enqueuePicture(who)
    end for
end sub

sub syncRosterPictures()
    for each who in m.people
        if canSyncPicture(who) then enqueuePicture(who)
    end for
end sub

sub enqueuePicture(who as object)
    if positionOf(m.pictureQueue,who.id)<0 then m.pictureQueue.push(who.id)
    nextPictureRequest()
end sub

function pictureRequestFor(who as object) as object
    id=who.id
    previous=m.registry.read("picture-rev-"+id)
    pending=m.registry.read("picture-edit-"+id)
    req={kind:"pictureSync",id:id,address:m.pictureAddress,access:m.pictureToken,revision:0,edit:pending,picture:""}
    if validLabel(previous) then req.revision=int(val(previous))
    style=pending
    if not validLabel(style) and not validLabel(previous)
        ' Only seed an empty server record. Never let an old default replace an existing choice.
        style=pictureFor(who)
        if style="initial" and not validLabel(m.registry.read("picture-"+id)) then style=""
    end if
    if validLabel(style)
        req.picture=style
        if left(style,9)="portrait-" then req.picture=mid(style,10)
    end if
    return req
end function

sub nextPictureRequest()
    if m.pictureJob<>invalid then return
    while m.pictureQueue.count()>0
        id=m.pictureQueue.shift()
        for each who in m.people
            if who.id=id and canSyncPicture(who)
                m.pictureJob=syncTask(pictureRequestFor(who),"pictureReply")
                m.pictureJob.control="run"
                return
            end if
        end for
    end while
end sub

function applyPictureReply(req as object, data as object) as boolean
    id=req.id
    if data.revision<1 or data.revision<req.revision or not validLabel(data.picture) then return false
    style=data.picture
    if style<>"initial" and style<>"tone0" and style<>"tone1" and style<>"tone2" then style="portrait-"+style
    if positionOf(m.pictures,style)<0 then return false
    changed=false
    ' If OK was pressed during the request, keep the newer local choice queued.
    pending=m.registry.read("picture-edit-"+id)
    if pending=req.edit
        if m.registry.read("picture-"+id)<>style
            if not m.registry.write("picture-"+id,style) then return false
            changed=true
        end if
        if validLabel(pending) then m.registry.write("picture-edit-"+id,"")
    end if
    if req.revision<>data.revision or validLabel(pending) or changed
        m.registry.write("picture-rev-"+id,data.revision.toStr())
        m.registry.flush()
    end if
    return changed
end function

sub pictureReply(event as object)
    if m.pictureJob=invalid or not event.getRoSGNode().isSameNode(m.pictureJob) then return
    req=m.pictureJob.request
    m.pictureJob=invalid
    result=event.getData()
    if result.success=true
        for each who in m.people
            if who.id=req.id and canSyncPicture(who)
                changed=applyPictureReply(req,result.data)
                if changed and m.picking and not m.editPicture and m.profileJob=invalid then drawProfiles()
            end if
        end for
    end if
    nextPictureRequest()
end sub
