sub main()
    registry = { value:"", read:readKey, write:writeKey, delete:deleteKey, exists:hasKey, flush:flushKeys, commits:0 }
    check(readSession(registry,"server") = "", "first launch")
    check(storeSession(registry,"server","test-only"), "save")
    check(registry.commits = 1, "flush login")
    check(readSession(registry,"server") = "test-only", "restore")
    check(readSession(registry,"other") = "", "server isolation")
    check(forgetSession(registry), "sign out")
    check(registry.commits = 2 and readSession(registry,"server") = "", "persist removal")
    registry.value = FormatJson({apiBase:"server",token:123})
    check(readSession(registry,"server") = "", "reject invalid token")
    print "session checks complete"
end sub

function readKey(key)
    return m.value
end function
function writeKey(key, value)
    m.value = value
    return true
end function
function deleteKey(key)
    m.value = ""
    return true
end function
function hasKey(key)
    return m.value <> ""
end function
function flushKeys()
    m.commits = m.commits + 1
    return true
end function
sub check(ok, label)
    if not ok then print "FAIL " + label
end sub
