sub init()
    m.top.functionName = "fetch"
end sub

sub fetch()
    items = []
    if safeAddress(m.top.address)
        transfer = CreateObject("roUrlTransfer")
        port = CreateObject("roMessagePort")
        transfer.SetMessagePort(port)
        transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
        transfer.InitClientCertificates()
        transfer.SetUrl(m.top.address)
        if transfer.AsyncGetToString()
            event = wait(15000,port)
            if type(event) = "roUrlEvent"
                if event.GetResponseCode() = 200
                    body = event.GetString()
                    if len(body) <= 4000000 then items = catalogRows(ParseJson(body))
                end if
            else
                transfer.AsyncCancel()
            end if
        end if
    end if
    m.top.result = {items:items}
end sub
