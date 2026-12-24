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
        m.query = "Archer"
        searchNow()
    else if m.stepNumber = 5
        if m.accountJob <> invalid then return
        navigate("down")
        for i=0 to m.shown.count()-1
            if m.shown[i].id="tt1486217" and m.zone="rows"
                m.cursor=i
                navigate("OK")
                exit for
            end if
        end for
    else if m.stepNumber = 6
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
