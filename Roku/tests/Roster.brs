function fetchRoster(body as object, timeoutMs as integer) as dynamic
    m.attempts++
    return m.replies.shift()
end function

sub rosterDelay(ms as integer)
    m.delayMs+=ms
end sub

sub Main()
    m.delayMs=0
    m.replies=[invalid,{result:{_id:"owner"}}]
    m.attempts=0
    people=loadViewerRoster({type:"GetUser"})
    if m.attempts<>2 or people.count()<>1 or not people[0].owner then stop
    m.replies=[{error:{message:"expired"}}]
    m.attempts=0
    people=loadViewerRoster({})
    if people.count()<>0 or m.attempts<>1 then stop
    m.replies=[invalid,invalid,invalid,{result:{_id:"owner"}}]
    m.attempts=0
    people=loadViewerRoster({})
    if people.count()<>0 or m.attempts<>3 then stop
    if m.delayMs<>1550 then stop
    print "PASS bounded profile retries, second response and account errors"
end sub
