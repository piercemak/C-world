sub init()
    m.top.functionName = "loadCaptions"
end sub

sub loadCaptions()
    for each url in [m.top.vttUrl, m.top.url]
        if url <> ""
            cues = readTrack(url)
            if cues <> invalid
                if cues.count() > 0
                    m.top.result = {cues:cues}
                    return
                end if
            end if
        end if
    end for
    m.top.result = {cues:[]}
end sub

function readTrack(url as String) as Dynamic
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetPort(port)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.EnableEncodings(true)
    transfer.SetUrl(url)
    if not transfer.AsyncGetToString() then return invalid
    event = wait(5000, port)
    if event = invalid
        transfer.AsyncCancel()
        return invalid
    end if
    if type(event) <> "roUrlEvent" then return invalid
    if event.GetResponseCode() <> 200 then return invalid
    body = event.GetString()
    if body = invalid or Len(body) > 2097152 then return invalid
    return parseCaptions(body)
end function
