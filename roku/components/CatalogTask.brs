sub init()
    m.top.functionName = "executeTask"
end sub

sub executeTask()
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetPort(port)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.EnableEncodings(true)
    transfer.SetUrl(m.top.apiBase + "/api/catalog/v1/")
    transfer.AddHeader("Accept", "application/json")

    if m.top.authToken <> ""
        transfer.AddHeader("Authorization", "Token " + m.top.authToken)
    end if

    if not transfer.AsyncGetToString()
        m.top.errorMessage = "Catalog request could not start."
        return
    end if

    ' Separate public request: never send the profile token to the artwork host.
    m.top.libraryJson = ""
    library = CreateObject("roUrlTransfer")
    libraryPort = CreateObject("roMessagePort")
    library.SetPort(libraryPort)
    library.SetCertificatesFile("common:/certs/ca-bundle.crt")
    library.EnableEncodings(true)
    library.SetUrl("https://cearaworld.com/roku/library.json")
    library.AddHeader("Cache-Control", "no-cache")
    fetchingLibrary = library.AsyncGetToString()

    event = wait(15000, port)
    if event = invalid
        transfer.AsyncCancel()
        m.top.errorMessage = "Catalog request timed out."
        return
    end if
    if type(event) <> "roUrlEvent"
        m.top.errorMessage = "Catalog returned an invalid response event."
        return
    end if

    responseCode = event.GetResponseCode()
    payload = event.GetString()
    print "[Roku catalog] HTTP "; responseCode; " bytes="; Len(payload)
    if responseCode < 200 or responseCode >= 300
        m.top.errorMessage = "Catalog request failed (HTTP " + responseCode.ToStr() + ")."
        return
    end if

    if payload = invalid or payload = ""
        m.top.errorMessage = "Catalog request returned an empty response."
        return
    end if

    ' A missing or slow artwork feed must never block playback.
    if fetchingLibrary
        reply = wait(1800, libraryPort)
        if type(reply) = "roUrlEvent"
            if reply.GetResponseCode() = 200
                body = reply.GetString()
                if Len(body) < 524288 and Left(body, 1) = "{" then m.top.libraryJson = body
            end if
        else
            library.AsyncCancel()
        end if
    end if
    m.top.resultJson = payload
end sub
