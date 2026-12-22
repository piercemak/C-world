sub init()
    m.poster = m.top.findNode("poster")
    m.card = m.top.findNode("card")
    m.rim = m.top.findNode("rim")
    m.lift = m.top.findNode("lift")
    m.shine = m.top.findNode("shine")
end sub
sub onContentChanged()
    if m.top.itemContent <> invalid
        c = m.top.itemContent
        m.top.findNode("recent").visible = c.isRecent
        m.poster.fallbackUrl = ""
        m.poster.loadDisplayMode = "scaleToFill"
        m.top.findNode("title").text = c.title
        m.top.findNode("title").visible = c.posterMode and not c.isRecent
        if c.isRecent
            m.poster.loadDisplayMode = "scaleToZoom"
            m.poster.width = 238
            m.poster.height = 134
            m.poster.translation = [0,14]
            m.poster.fallbackUrl = c.fallbackUrl
            m.top.findNode("progress").width = 238 * c.progressFraction
            m.top.findNode("recentTitle").text = c.title
            meta = c.description
            if meta = "Movie" then meta = meta + "  ·  " + Int(c.progressFraction * 100).toStr() + "% watched"
            m.top.findNode("recentMeta").text = meta
        else if c.posterMode
            m.poster.width = 132
            m.poster.height = 190
            m.poster.translation = [53,0]
        else
            m.poster.width = 238
            m.poster.height = 238
            m.poster.translation = [0,0]
        end if
        m.poster.uri = c.HDPosterUrl
        asset = "tile"
        if c.posterMode then asset = "poster"
        if c.isRecent then asset = "episode"
        m.rim.uri = "pkg:/images/ui/controls/" + asset + "-rim.png"
        for each layer in [m.shine, m.rim]
            layer.translation = m.poster.translation
            layer.width = m.poster.width
            layer.height = m.poster.height
        end for
        if c.isRecent then m.rim.height = 202
    end if
end sub
sub onFocusChanged()
    amount = m.top.focusPercent
    size = 1 + 0.044 * amount
    m.lift.control = "stop"
    m.top.findNode("zoom").keyValue = [m.card.scale, [size,size]]
    m.top.findNode("gloss").keyValue = [m.shine.opacity, 0.52 * amount]
    m.top.findNode("edge").keyValue = [m.rim.opacity, amount]
    m.lift.control = "start"
end sub
