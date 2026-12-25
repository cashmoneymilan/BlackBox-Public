sub showProfiles()
    if m.job<>invalid then m.job.unobserveField("result")
    if m.infoJob<>invalid then m.infoJob.unobserveField("result")
    m.infoJob=invalid
    m.job=invalid
    m.debounce.control="stop"
    m.firstFrame.control="stop"
    m.startup=false
    resetAccount()
    m.browse.visible=false
    m.picking=true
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
        if kind="openViewer" then m.profileMessage="Couldn’t open this profile. Check your PIN and connection."
    else if kind="openViewer"
        if m.authorizingAdd=true
            m.authorizingAdd=false
            prompt("newViewer")
        else
            activateViewer(result.key)
            return
        end if
    else
        m.people=result.people
        if kind="profiles" and m.returnID<>""
            target=m.returnID
            m.returnID=""
            for index=0 to m.people.count()-1
                if m.people[index].id=target and not m.people[index].locked
                    m.person=index
                    if m.people[index].owner
                        activateViewer(m.household)
                    else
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
    words(m.picker,"Who’s watching?",96,260,1728,94,62,"Display","0xffffffff","center")
    if m.profileJob<>invalid
        words(m.picker,"Connecting…",96,456,1728,86,32,"Strong","0xb8bbc4ff","center")
        return
    end if
    if m.people.count()>0
        first=0
        if m.person>4 then first=m.person-4
        count=m.people.count()+1
        if count>5 then count=5
        for i=first to first+count-1
            x=960-count*150+(i-first)*300
            title="Add Profile"
            initial="+"
            tint="0x30343dff"
            if i<m.people.count()
                title=m.people[i].name
                initial=ucase(left(title,1))
                tint="0x3d8bffff"
            end if
            if i=m.person then capsule(m.picker,x+32,400,236,236,"Focus")
            avatar=picture(m.picker,"pkg:/images/Focus.png",x+40,408,220,220)
            avatar.blendColor=tint
            words(m.picker,initial,x+40,408,220,220,94,"Display","0xffffffff","center")
            words(m.picker,title,x,654,300,78,30,"Strong","0xffffffff","center",2)
        end for
    end if
    words(m.picker,m.profileMessage,96,794,1728,78,28,"Text","0xc2c4ccff","center")
end sub

function profileKey(key as string) as boolean
    if key="back" then return false
    if m.profileJob<>invalid then return true
    if key="left" and m.person>0 then m.person-=1
    if key="right" and m.person<m.people.count() then m.person+=1
    if key="OK"
        m.profileMessage=""
        m.authorizingAdd=false
        if m.people.count()=0
            profileRequest({kind:"profiles"})
        else if m.person=m.people.count()
            if m.household=""
                m.profileMessage="Choose My Profile and link Stremio in Settings first."
            else if m.people[0].locked
                m.authorizingAdd=true
                prompt("viewerPin")
            else
                prompt("newViewer")
            end if
        else if m.people[m.person].locked
            prompt("viewerPin")
        else if m.people[m.person].owner
            activateViewer(m.household)
            return true
        else
            profileRequest({kind:"openViewer",id:m.people[m.person].id,pin:""})
        end if
    end if
    drawProfiles()
    return true
end function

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
    m.registry.write("lastViewer",m.people[m.person].id)
    m.viewerKey=key
    loadProfile(m.person)
end sub
