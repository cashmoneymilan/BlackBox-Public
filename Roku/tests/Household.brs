' Hardware-only check. Never add a profile, enter a PIN, start media or log personal data.
sub startCheck()
    m.probe=m.top.createChild("Timer")
    m.probe.duration=1
    m.probe.repeat=true
    m.probe.observeField("fire","checkHousehold")
    m.probe.control="start"
    m.probeTicks=0
    m.pickerChecked=false
end sub

sub checkHousehold()
    m.probeTicks++
    if m.probeTicks>45
        m.probe.control="stop"
        print "BBTEST profile timeout"
        return
    end if
    if m.picking
        if m.profileJob<>invalid or m.probeTicks<12 then return
        if m.people.count()<>1 or not m.people[0].owner or m.people[0].locked or m.household="" or m.person<>0
            m.probe.control="stop"
            print "BBTEST needs a single linked unlocked owner"
            return
        end if
        onKeyEvent("right",true)
        onKeyEvent("right",false)
        if m.person<>1
            m.probe.control="stop"
            print "BBTEST focus error"
            return
        end if
        onKeyEvent("left",true)
        onKeyEvent("left",false)
        if m.person<>0
            m.probe.control="stop"
            print "BBTEST return focus error"
            return
        end if
        m.pickerChecked=true
        onKeyEvent("OK",true)
        onKeyEvent("OK",false)
        return
    end if
    if m.startup or m.accountJob<>invalid or m.job<>invalid then return
    m.probe.control="stop"
    if m.zone<>"hero" or m.action<>0 or m.picker.visible or not m.browse.visible or m.registry.read("lastViewer")<>m.people[m.person].id
        print "BBTEST home focus error"
    else if m.pickerChecked
        print "BBTEST linked profile and home focus passed"
    else
        print "BBTEST quick return and home focus passed"
    end if
end sub
