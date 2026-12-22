' Pass source/CaptionRules.brs, components/SeedPlayer.brs and this file to brs.
sub main()
    m.top = {active:true, failure:""}
    m.video = {position:410.0, state:"paused",globalCaptionMode:"Off"}
    m.captions = true
    m.nativeTrack = false
    m.useRokuStyle = false
    m.info = {vttUrl:"episode.vtt",captionUrl:"episode.srt"}
    m.captionTask = {}
    m.captionFailed = false
    m.captionFont = "Serif Fixed Width"
    m.captionColor = "White"
    m.captionSize = "Large"
    m.captionBackground = "50%"
    m.captionEffect = "Uniform"
    m.captionText = {font:{}}
    m.captionShadow = {font:{}}
    m.captionLayer = {}
    applyCaptions()
    if not m.video.suppressCaptions or not m.captionLoading then stop
    nl = Chr(10)
    sample = "06:48.820 --> 06:51.460" + nl + "First" + nl + "Second"
    m.cues = parseCaptions(sample)
    applyCaptions()
    if not m.customCaptions or not m.video.suppressCaptions or not m.captionLayer.visible then stop
    if m.captionText.text <> "First" + nl + "Second" or m.captionText.font.size <> 30 then stop
    m.video.position = 412.0
    renderCaption()
    if m.captionLayer.visible then stop
    m.video.position = 410.5
    renderCaption()
    if not m.captionLayer.visible then stop
    m.captions = false
    applyCaptions()
    if m.captionLayer.visible then stop
    m.captions = true
    applyCaptions()
    if not m.captionLayer.visible then stop
    m.cues = parseCaptions("00:01.000 --> 00:06.000" + nl + "A" + nl + nl + "00:02.000 --> 00:03.000" + nl + "B")
    applyCaptions()
    for each t in [1.0, 1.9, 2.0, 2.9, 3.0, 6.0, 3.5, 0.0, 2.1, 59.0]
        m.video.position = t
        renderCaption()
        if m.captionText.text <> captionAt(m.cues,t) then stop
    end for
    ' Simulate a two-hour track. Jump to each chapter without replaying
    ' missed callbacks, then deliver multiple clock updates inside one cue.
    m.cues = []
    for i = 0 to 2399
        m.cues.push({text:i.toStr(), startTime:i*3, endTime:i*3+2, latestEnd:i*3+2})
    end for
    applyCaptions()
    for i = 0 to 2399
        m.video.position = i*3 + 0.1
        renderCaption()
        if m.captionText.text <> i.toStr() then stop
        m.video.position = i*3 + 1.8
        renderCaption()
        if m.windowStart <> i*3 + 0.1 then stop
        m.video.position = i*3 + 2.2
        renderCaption()
        if m.captionLayer.visible then stop
    end for
    m.nativeTrack = true
    applyCaptions()
    if m.video.suppressCaptions or m.customCaptions then stop
    m.nativeTrack = false
    m.captionFailed = true
    m.cues = invalid
    applyCaptions()
    if m.video.suppressCaptions or m.captionLoading then stop
    m.captions = false
    applyCaptions()
    if not m.video.suppressCaptions or m.captionLayer.visible then stop
    print "Renderer checks passed."
end sub
