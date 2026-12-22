sub init()
    m.poster = m.top.findNode("poster")
end sub
sub onContentChanged()
    c = m.top.itemContent
    if c = invalid then return
    m.top.findNode("label").text = c.title
    m.top.findNode("code").text = c.episodeCode
    m.top.findNode("meta").text = c.description
    m.poster.fallbackUrl = c.fallbackUrl
    m.poster.uri = c.HDPosterUrl
    m.top.findNode("progress").width = 260 * c.progressFraction
end sub
sub onFocusChanged()
    amount = m.top.focusPercent
    if not m.top.gridHasFocus then amount = 0
    m.top.findNode("focus").opacity = amount
    size = 1.0 + 0.025 * amount
    m.top.findNode("tile").scale = [size,size]
end sub
