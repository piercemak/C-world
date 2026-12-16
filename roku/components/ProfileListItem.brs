sub init()
    m.portrait = m.top.findNode("portrait")
    m.ring = m.top.findNode("ring")
    paint()
end sub

sub onContentChanged()
    content = m.top.itemContent
    if content = invalid then return
    m.top.findNode("initial").text = UCase(Left(content.title, 1))
    m.top.findNode("label").text = content.title
    m.top.findNode("photo").uri = content.HDPosterUrl
end sub

sub paint()
    amount = m.top.focusPercent
    if not m.top.gridHasFocus then amount = 0
    size = 0.96 + 0.09 * amount
    m.portrait.scale = [size,size]
    m.portrait.opacity = 0.64 + 0.36 * amount
    m.ring.opacity = 0.12 + 0.88 * amount
end sub
