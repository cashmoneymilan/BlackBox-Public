' Hardware-only smoke test, injected by the debug packager. No account changes or playback.
sub startCheck()
    m.stepNumber = 0
    m.probe = m.top.createChild("Timer")
    m.probe.duration = 1
    m.probe.repeat = true
    m.probe.observeField("fire","checkNavigation")
    m.probe.control = "start"
end sub

sub checkNavigation()
    if m.stepNumber = 0
        if m.seriesJob <> invalid or m.movieJob <> invalid or m.accountJob <> invalid then return
        if m.rails.count()=0 then return
        navigate("down")
        navigate("right")
        navigate("down")
    else if m.stepNumber = 1
        navigate("back")
        navigate("up")
        navigate("right")
        navigate("down")
    else if m.stepNumber = 2
        navigate("back")
        navigate("right")
        navigate("down")
    else if m.stepNumber = 3
        navigate("back")
        navigate("right")
        navigate("down")
    else if m.stepNumber = 4
        navigate("back")
        navigate("right")
        navigate("down")
        if m.zone <> "keys" then return
        onKeyEvent("right",true)
    else if m.stepNumber = 5
        onKeyEvent("right",false)
        m.afterHold=m.letter
    else if m.stepNumber = 6
        if m.afterHold<2 or m.afterHold<>m.letter or m.zone<>"keys"
            m.probe.control="stop"
            print "Runtime check failed key repeat"
            return
        end if
        navigate("down")
        navigate("OK")
        if m.query<>mid(m.alphabet,m.letter+1,1)
            m.probe.control="stop"
            print "Runtime check failed grid input"
            return
        end if
        onKeyEvent("backspace",true)
        onKeyEvent("backspace",false)
        for i=1 to 6
            key="Lit_"+mid("Archer",i,1)
            onKeyEvent(key,true)
            onKeyEvent(key,false)
        end for
        if m.query<>"Archer"
            print "Runtime check failed external input"
            m.probe.control="stop"
            return
        end if
        searchNow()
    else if m.stepNumber = 7
        if m.accountJob <> invalid then return
        navigate("play")
        for i=0 to m.shown.count()-1
            if m.shown[i].id="tt1486217" and m.zone="rows"
                m.cursor=i
                navigate("OK")
                exit for
            end if
        end for
    else if m.stepNumber = 8
        if m.accountJob <> invalid then return
        m.probe.control = "stop"
        if m.seasonRows = invalid
            print "Runtime check failed to open Archer"
            return
        end if
        navigate("down")
        for i=1 to m.seasons.count()
            if m.seasons[m.seasonIndex] = 10 then exit for
            if m.seasons[m.seasonIndex] < 10
                navigate("right")
            else
                navigate("left")
            end if
        end for
        navigate("down")
        for i=1 to m.shown.count()
            if m.shown[m.cursor].episode = 4 then exit for
            if m.shown[m.cursor].episode < 4
                navigate("right")
            else
                navigate("left")
            end if
        end for
        if m.zone="episodes" and m.shown[m.cursor].id="tt1486217:10:4" and m.shown[m.cursor].episodeName="Dining with the Zarglorp"
            print "Runtime check passed Archer S10 E4"
        else
            print "Runtime check failed episode selection"
        end if
    end if
    print "Runtime check "+m.stepNumber.toStr()+" "+m.zone
    m.stepNumber++
end sub
