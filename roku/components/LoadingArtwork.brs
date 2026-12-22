sub init()
    m.image = m.top.findNode("image")
    m.skeleton = m.top.findNode("skeleton")
    m.pulse = m.top.findNode("pulse")
    m.reveal = m.top.findNode("reveal")
    m.image.observeField("loadStatus", "imageStatus")
    layoutImage()
end sub

sub layoutImage()
    if m.image = invalid then return
    for each layer in [m.image, m.top.findNode("base"), m.top.findNode("light")]
        layer.width = m.top.width
        layer.height = m.top.height
    end for
end sub

sub requestImage()
    m.reveal.control = "stop"
    m.pulse.control = "stop"
    m.image.opacity = 0
    m.skeleton.opacity = 1
    m.skeleton.visible = m.top.uri <> ""
    if m.skeleton.visible then m.pulse.control = "start"
    if m.image.uri = m.top.uri
        imageStatus()
    else
        m.image.uri = m.top.uri
    end if
end sub

sub imageStatus()
    if m.image.uri = "" then return
    if m.image.loadStatus = "ready"
        m.pulse.control = "stop"
        if m.reveal.state <> "running" then m.reveal.control = "start"
    else if m.image.loadStatus = "failed"
        if m.top.fallbackUrl <> "" and m.image.uri <> m.top.fallbackUrl
            m.image.uri = m.top.fallbackUrl
        else
            m.pulse.control = "stop"
            m.skeleton.visible = false
            m.image.opacity = 0
        end if
    end if
end sub
