' Runs in AccountTask, away from SceneGraph rendering. Keep startup bounded.
function loadViewerRoster(body as object) as object
    for each timeoutMs in [3000,4000,5000]
        reply=fetchRoster(body,timeoutMs)
        if type(reply)="roAssociativeArray"
            if reply.error<>invalid then return []
            people=viewerRoster(reply.result)
            if people.count()>0 then return people
        end if
        if timeoutMs=3000 then rosterDelay(350)
        if timeoutMs=4000 then rosterDelay(850)
    end for
    return []
end function
