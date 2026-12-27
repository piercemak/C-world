sub init()
    m.top.functionName = "executeTask"
end sub

sub executeTask()
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetPort(port)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.EnableEncodings(true)
    transfer.SetUrl(m.top.apiBase + "/api/profiles/")
    transfer.AddHeader("Accept", "application/json")

    if m.top.authToken = ""
        m.top.errorMessage = "A CWorld auth token is required."
        return
    end if
    transfer.AddHeader("Authorization", "Token " + m.top.authToken)

    if not transfer.AsyncGetToString()
        m.top.errorMessage = "Profiles request could not start."
        return
    end if

    event = wait(15000, port)
    if event = invalid
        transfer.AsyncCancel()
        m.top.errorMessage = "Profiles request timed out."
        return
    end if
    if type(event) <> "roUrlEvent"
        m.top.errorMessage = "Profiles returned an invalid response event."
        return
    end if

    responseCode = event.GetResponseCode()
    m.top.responseCode = responseCode
    payload = event.GetString()
    if responseCode < 200 or responseCode >= 300
        m.top.errorMessage = "Profiles request failed (HTTP " + responseCode.ToStr() + ")."
        return
    end if

    if payload = invalid or payload = ""
        m.top.errorMessage = "Profiles request returned an empty response."
        return
    end if

    profiles = ParseJson(payload)
    if type(profiles) <> "roArray"
        m.top.errorMessage = "Invalid profile list."
        return
    end if
    for each profile in profiles
        if profile.avatar_url <> invalid
            profile.avatar_url = resolveAvatar(profile.avatar_url)
        end if
    end for
    m.top.resultJson = FormatJson(profiles)
end sub

' Browser uploads are inline images. Decode once on the task thread and pass
' only a short, content-specific URI to the profile picker and library.
function resolveAvatar(value as String) as String
    if LCase(Left(value, 5)) <> "data:" then return value
    comma = Instr(1, value, ",")
    if comma = 0 then return ""
    header = LCase(Left(value, comma - 1))
    if header = "data:image/jpeg;base64" or header = "data:image/jpg;base64"
        suffix = ".jpg"
    else if header = "data:image/png;base64"
        suffix = ".png"
    else if header = "data:image/webp;base64"
        suffix = ".webp"
    else
        return ""
    end if
    bytes = CreateObject("roByteArray")
    bytes.FromBase64String(Mid(value, comma + 1))
    if bytes.Count() = 0 then return ""
    digest = CreateObject("roEVPDigest")
    digest.Setup("sha256")
    file = "tmp:/avatar-" + digest.Process(bytes) + suffix
    if bytes.WriteFile(file) then return file
    return ""
end function
