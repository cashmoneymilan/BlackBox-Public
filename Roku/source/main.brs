sub Main(args as dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)
    scene = screen.CreateScene("MainScene")
    input = CreateObject("roInput")
    input.SetMessagePort(port)
    screen.Show()
    if args <> invalid and args.contentId <> invalid then scene.link = args.contentId
    while true
        event = wait(0, port)
        if type(event) = "roSGScreenEvent"
            if event.IsScreenClosed() then return
        else if type(event) = "roInputEvent"
            if event.IsInput()
                info = event.GetInfo()
                if info.contentId <> invalid then scene.link = info.contentId
            end if
        end if
    end while
end sub
