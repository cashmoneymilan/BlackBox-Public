sub Main(args as dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)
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
