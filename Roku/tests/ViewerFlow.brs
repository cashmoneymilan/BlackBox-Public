' Run the real picker and navigation on a lightweight in-memory scene.
sub prompt(kind as string)
    m.prompted=kind
end sub

function viewerStorageKey(who as object) as string
    return "viewer-"+who.id
end function

function readViewerState(key as string) as object
    return {pending:{},resumeAt:{}}
end function

sub loadProfile(idx as integer)
    m.active=idx
end sub

sub persist()
    m.storedMode=m.state.homeMode
end sub

sub discardTabs()
    m.discarded=true
end sub

function syncTask(request as object,callback as string) as object
    return {
        request:request
        callback:callback
        unobserveField:sub(field)
            m.detached=true
        end sub
        isSameNode:function(node)
            return m.callback=node.callback and m.request.token=node.request.token
        end function
    }
end function

function reply(job as object,success as boolean) as object
    return {
        job:job
        ok:success
        getData:function()
            return {success:m.ok}
        end function
        getRoSGNode:function()
            return m.job
        end function
    }
end function

sub setupViewers()
    m.registry={
        read:function(k)
            return m[k]
        end function
        write:function(k,value)
            m[k]=value
            return true
        end function
        flush:function()
            return true
        end function
    }
    m.registry.write("lastViewer","")
    m.picker=testNode("Group")
    m.browse={}
    m.fonts={}
    m.people=[{id:"one",name:"One",owner:true,locked:false},{id:"two",name:"Two",owner:false,locked:true}]
    m.person=0
    m.picking=true
    m.pairButton=false
    m.profileMessage=""
    m.household="first-session"
    m.discoveryStarted=true
    m.global={bbGallery:""}
    loadPictures()
end sub

sub Main()
    setupViewers()
    drawProfiles()
    profileKey("down")
    if not m.pairButton then stop
    profileKey("OK")
    if m.pairHost<>0 or m.person<>1 then stop
    profileKey("right")
    if m.person<>1 then stop
    profileKey("OK")
    if m.prompted<>"viewerPin" or m.pinIndex<>1 or m.partner<>invalid or not m.picking then stop
    profileKey("back")
    if m.pairHost<>invalid or m.hostCredential<>"" or m.person<>0 then stop
    profileKey("down")
    profileKey("OK")
    profileKey("OK")
    viewerReady(1,"second-session")
    if m.active<>0 or m.partner.idx<>1 or m.viewerKey<>m.household or m.partner.token<>"second-session" then stop
    if m.registry.read("lastViewer")<>"" or m.picking then stop
    ' Observe two independently addressed requests without a network or account.
    m.key="viewer-one"
    m.token=m.viewerKey
    m.state={pending:{},edits:{},homeMode:"Football"}
    check={id:"tt0373732",title:"The Boondocks",kind:"series",video:"tt0373732:1:2",seconds:64,duration:1276,at:"2026-12-27T20:00:00Z"}
    m.state.pending[check.id]=check
    if not recordPartnerProgress(m.partner,check) then stop
    persistPartner()
    sendProgress()
    sendPartnerProgress()
    if m.syncJob.request.token<>"first-session" or m.partnerJob.request.token<>"second-session" then stop
    if m.partnerJob.request.change.video<>check.video or m.syncJob.request.change.seconds<>64 then stop
    partnerSent(reply(m.partnerJob,false))
    progressSent(reply(m.syncJob,true))
    if m.state.pending.count()<>0 or m.partner.writes.count()<>1 then stop
    if parseJson(m.registry.read("viewer-two")).pending[check.id].seconds<>64 then stop
    sendPartnerProgress()
    partnerSent(reply(m.partnerJob,true))
    if m.partner.writes.count()<>0 or parseJson(m.registry.read("viewer-two")).pending.count()<>0 then stop
    clearPartner()
    if m.partner<>invalid then stop
    m.picking=true
    m.person=1
    profileKey("down")
    profileKey("OK")
    profileKey("OK")
    if m.pinIndex<>1 or m.partner<>invalid then stop
    viewerReady(1,"second-session")
    if m.active<>1 or m.partner.idx<>0 or m.viewerKey<>"second-session" or m.partner.token<>m.household then stop
    clearPartner()
    m.picking=true
    m.person=0
    profileKey("options")
    profileKey("right")
    profileKey("OK")
    if pictureFor(m.people[0])<>"tone0" or viewerAccent("tone0")=viewerAccent("initial") then stop
    profileKey("OK")
    if m.active<>0 or m.registry.read("lastViewer")<>"one" or m.partner<>invalid then stop
    m.state={homeMode:"Continue"}
    m.picking=true
    m.cards=testNode("Group")
    m.chrome=testNode("Group")
    m.profiles=["One","Two"]
    m.profileIndex=0
    m.zone="settings"
    m.state.address=""
    m.controls=4
    settingsAction()
    if m.state.autoNext<>false or m.state.skipIntros<>invalid then stop
    drawSettings()
    m.controls=5
    settingsAction()
    if m.state.skipIntros<>false or m.state.autoNext<>false then stop
    settingsAction()
    if not m.state.skipIntros or m.state.autoNext<>false then stop
    m.controls=6
    settingsAction()
    if not m.discarded or m.storedMode<>"Football" then stop
    settingsAction()
    if m.storedMode<>"Shows" then stop
    setupViewers()
    m.global.bbGallery=formatJson({choices:["spy","suit"],art:{spy:{file:"spy.jpg",label:"Turtleneck",frame:[0,0,1,1]},suit:{file:"suit.jpg",label:"Suit",frame:[0,0,1,1]}},collections:[{id:"tt1486217",title:"Archer",cover:"cast.jpg",cast:[{name:"Sterling Archer",looks:["spy","suit"]}]}]})
    loadPictures()
    profileKey("options")
    profileKey("down")
    profileKey("OK")
    profileKey("OK")
    profileKey("right")
    profileKey("back")
    if m.galleryPage<>"cast" or pictureFor(m.people[0])<>"initial" then stop
    profileKey("OK")
    profileKey("right")
    profileKey("OK")
    if m.editPicture or pictureFor(m.people[0])<>"portrait-suit" or pictureFor(m.people[1])<>"initial" then stop
    url="https://static.tvmaze.com/uploads/images/original_untouched/124/311408.jpg"
    feed={art:{hunter1:{url:url,label:"Moonlight",frame:[0,0,1,1]}},collections:[{id:"tt2098220",title:"Hunter × Hunter",image:url,cast:[{name:"Killua",looks:["hunter1"]}]}]}
    mergeGallery(feed)
    mergeGallery(feed)
    if m.collections.count()<>2 or m.pictures.count()<>7 then stop
    profileKey("options")
    if m.suggested.count()<>2 then stop
    profileKey("right")
    profileKey("OK")
    profileKey("OK")
    if pictureFor(m.people[0])<>"portrait-hunter1" then stop
    m.pictureToken="test"
    m.pictureAddress="https://example.invalid/api/pictures"
    owner=m.people[0]
    if canSyncPicture(m.people[1]) or not canSyncPicture(owner) then stop
    seed=pictureRequestFor(owner)
    if seed.picture<>"hunter1" or seed.revision<>0 then stop
    if not applyPictureReply(seed,{picture:"spy",revision:2}) or pictureFor(owner)<>"portrait-spy" then stop
    fetch=pictureRequestFor(owner)
    if fetch.revision<>2 or fetch.picture<>"" then stop
    profileKey("options")
    profileKey("OK")
    profileKey("right")
    profileKey("OK")
    if m.pictureJob.request.picture<>"suit" or m.pictureJob.request.revision<>2 then stop
    if applyPictureReply(fetch,{picture:"hunter1",revision:3}) or pictureFor(owner)<>"portrait-suit" then stop
    retry=pictureRequestFor(owner)
    if retry.picture<>"suit" or retry.revision<>3 then stop
    if applyPictureReply(retry,{picture:"suit",revision:4}) then stop
    if pictureRequestFor(owner).picture<>"" then stop
    if not applyPictureReply(pictureRequestFor(owner),{picture:"initial",revision:5}) or pictureFor(owner)<>"initial" then stop
    if pictureFor(m.people[1])<>"initial" then stop
    print "PASS cloud choice, pending edit, revision, reset and PIN isolation"
    print "PASS profile picker, PIN, cancellation, both viewer orders, solo return, themes and Home"
end sub
