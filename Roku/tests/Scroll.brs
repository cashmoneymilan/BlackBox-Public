' Hardware test only. Time the actual key handler on two populated Home rows.
' Report timing, node reuse and correctness without printing any library data.
sub startCheck()
    m.stepNumber = 0
    m.probe = m.top.createChild("Timer")
    m.probe.duration = 0.12
    m.probe.repeat = true
    m.probe.observeField("fire","checkScroll")
    m.probe.control = "start"
end sub

sub checkScroll()
    if m.startup or m.seriesJob <> invalid or m.movieJob <> invalid or m.accountJob <> invalid or m.job <> invalid then return
    if m.stepNumber = 0
        if m.series.count()<18 or m.movies.count()<18
            print "BBTEST missing discovery data"
            m.probe.control = "stop"
            return
        end if
        navigate("down")
        for i = 0 to m.rails.count()-1
            if m.rails[m.rail].name="Worth a Look" then exit for
            navigate("down")
        end for
        m.stepNumber++
        return
    end if
    stepNo = m.stepNumber
    if stepNo = 44
        if m.tray.translation[0]<>0 or m.cursor<>7 or m.marker.translation[0]<>852 or m.marker.getChildCount()<>1
            print "BBTEST rapid reversal error"
        else
            print "BBTEST rapid reversal passed"
        end if
        m.intermediate = false
        m.tray.observeField("translation","observeSlide")
        navigate("right")
        m.stepNumber++
        return
    else if stepNo = 45
        m.tray.unobserveField("translation")
        if m.intermediate and m.tray.translation[0]=0 and m.cursor=8 and m.marker.translation[0]=852
            print "BBTEST animation passed"
        else
            print "BBTEST animation error"
        end if
        m.probe.control="stop"
        print "BBTEST scroll complete"
        return
    end if
    if stepNo = 33
        navigate("back")
        navigate("up")
        m.stepNumber++
        return
    else if stepNo > 33
        tabClock = CreateObject("roTimespan")
        tabClock.mark()
        onKeyEvent("right",true)
        elapsed = tabClock.totalMilliseconds()
        onKeyEvent("right",false)
        if m.zone<>"nav" or m.sectionIndex<>m.nav[(stepNo-32) mod 5] or not m.page.visible or m.pages.getChildCount()>5
            print "BBTEST tab error "+stepNo.toStr()
            m.probe.control = "stop"
            return
        end if
        print "BBTEST tab "+stepNo.toStr()+" ms "+elapsed.toStr()
        if stepNo=43
            ' Re-enter a cached tab and reverse direction before the
            ' transition finishes. The final frame should be centered.
            navigate("down")
            navigate("down")
            for j=0 to m.rails.count()-1
                if m.rails[m.rail].name="Worth a Look" then exit for
                navigate("down")
            end for
            for i=1 to 10
                navigate("right")
            end for
            for i=1 to 3
                navigate("left")
            end for
            m.probe.control = "stop"
            m.probe.duration = 0.5
            m.probe.control = "start"
        end if
        m.stepNumber++
        return
    end if
    key = "right"
    expected = stepNo
    railName = "Worth a Look"
    if stepNo = 15 or stepNo = 16 or stepNo = 31 or stepNo = 32
        key = "down"
        expected = 0
        railName = "Movies"
        if stepNo = 16 or stepNo = 32
            key = "up"
            railName = "Worth a Look"
            if stepNo=16 then expected = 14
        end if
    else if stepNo > 16
        key = "left"
        expected = 30-stepNo
    end if
    ' Keep the two iterator cursors independent even if the row stays put.
    before = []
    before.append(m.slots)
    clock = CreateObject("roTimespan")
    clock.mark()
    onKeyEvent(key,true)
    elapsed = clock.totalMilliseconds()
    onKeyEvent(key,false)
    kept = 0
    focused = 0
    for each item in m.slots
        if item.ring.visible
            if item.idx = expected
                focused = focused + 1
            else
                focused = focused - 100
            end if
        end if
        for each prev in before
            if item.group.isSameNode(prev.group)
                kept = kept+1
            end if
        end for
    end for
    if m.cursor <> expected or m.rails[m.rail].name <> railName or focused <> 1
        print "BBTEST focus error "+stepNo.toStr()
    end if
    print "BBTEST key "+stepNo.toStr()+" "+key+" ms "+elapsed.toStr()+" kept "+kept.toStr()+" of "+m.slots.count().toStr()
    m.stepNumber++
end sub

sub observeSlide(event as object)
    x = event.getData()[0]
    if x>0 and x<252 and m.marker.translation[0]=852 then m.intermediate = true
end sub
