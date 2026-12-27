' Keep a login scoped to the server that issued it. Never save the password or QR poll token.
function readSession(section as Object, apiBase as String) as String
    raw = section.Read("session")
    if raw = "" then return ""
    record = ParseJson(raw)
    if type(record) <> "roAssociativeArray" then return ""
    if record.apiBase <> apiBase then return ""
    if type(record.token) <> "String" and type(record.token) <> "roString" then return ""
    return record.token
end function

function storeSession(section as Object, apiBase as String, token as String) as Boolean
    if token = "" then return false
    if not section.Write("session", FormatJson({apiBase:apiBase, token:token})) then return false
    return section.Flush()
end function

function forgetSession(section as Object) as Boolean
    if section.Exists("session")
        if not section.Delete("session") then return false
    end if
    return section.Flush()
end function
