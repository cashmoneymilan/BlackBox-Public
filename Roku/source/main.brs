sub Main(args as dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)
    ' roAppManager is available on the main thread, never in Scene.init().
    ' Pass only the exit time into the scene. A missing timestamp means ask.
    exitedAt = ""
    try
        manager = CreateObject("roAppManager")
        if manager <> invalid
            previous = manager.getLastExitInfo()
            if previous <> invalid and previous.timestamp <> invalid then exitedAt = previous.timestamp
        end if
    catch err
        exitedAt = ""
    end try
    ' Only the main thread reads the optional package gallery. No file access in Scene.init().
    gallery = ""
    try
        path = "pkg:/portraits/index.json"
        if CreateObject("roFileSystem").exists(path) then gallery = ReadAsciiFile(path)
    catch err
        gallery = ""
    end try
    screen.getGlobalNode().addFields({bbExitTime:exitedAt,bbGallery:gallery})
    scene = screen.CreateScene("MainScene")
    input = CreateObject("roInput")
    input.SetMessagePort(port)
    input.enableTransportEvents()
    screen.Show()
    if args <> invalid and args.contentId <> invalid then scene.link = args.contentId
    while true
        event = wait(0, port)
        if type(event) = "roSGScreenEvent"
            if event.IsScreenClosed() then return
        else if type(event) = "roInputEvent"
            if event.IsInput()
                info = event.GetInfo()
                if info.type="transport"
                    response = scene.callFunc("handleTransport",info)
                    if response=invalid then response={status:"unhandled"}
                    response.id = info.id
                    input.eventResponse(response)
                else if info.contentId<>invalid
                    scene.link = info.contentId
                end if
            end if
        end if
    end while
end sub
