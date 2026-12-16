sub init()
    m.face = m.top.findNode("face")
    m.base = m.top.findNode("base")
    m.light = m.top.findNode("highlight")
    m.icon = m.top.findNode("glyph")
    m.label = m.top.findNode("textLabel")
    m.motion = m.top.findNode("focusMotion")
    m.press = m.top.findNode("pressMotion")
    m.top.observeField("focusedChild", "focusChanged")
    update()
    focusChanged()
end sub

sub update()
    if m.face = invalid then return
    w = m.top.width
    if m.top.minWidth > w then w = m.top.minWidth
    h = m.top.height
    m.face.scaleRotateCenter = [w/2, h/2]
    shape = "pill"
    if w = h then shape = "disc"
    if m.top.compact then shape = "panel"
    for each surface in [m.base, m.light]
        surface.uri = "pkg:/images/ui/controls/" + shape + ".png"
        surface.width = w
        surface.height = h
    end for
    m.base.opacity = 0.14
    if m.top.compact
        m.base.blendColor = "0x101218FF"
        m.base.opacity = 0.84
        rim = m.top.findNode("rim")
        rim.width = w
        rim.height = h
        rim.visible = true
        m.label.font.size = 16
    end if
    m.label.translation = [8,0]
    m.label.width = w - 16
    m.label.height = h
    m.label.text = m.top.text
    m.label.visible = m.top.icon = ""
    m.icon.visible = not m.label.visible
    if m.icon.visible
        m.icon.translation = [(w-28)/2,(h-28)/2]
        m.icon.uri = "pkg:/images/ui/controls/" + m.top.icon + ".png"
    end if
end sub

sub focusChanged()
    m.press.control = "stop"
    m.motion.control = "stop"
    size = 1.0
    alpha = 0.0
    ink = "0xFFFFFFFF"
    if m.top.hasFocus()
        size = 1.04
        alpha = 1.0
        ink = "0x101114FF"
    end if
    if m.top.compact and m.top.hasFocus()
        alpha = 0.19
        ink = "0xFFFFFFFF"
    end if
    m.icon.blendColor = ink
    m.label.color = ink
    m.top.findNode("grow").keyValue = [m.face.scale, [size,size]]
    m.top.findNode("fade").keyValue = [m.light.opacity,alpha]
    m.motion.control = "start"
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press or (key <> "OK" and key <> "select" and key <> "enter") then return false
    m.motion.control = "stop"
    m.light.opacity = 1
    m.press.control = "stop"
    m.press.control = "start"
    m.top.buttonSelected = true
    return true
end function
