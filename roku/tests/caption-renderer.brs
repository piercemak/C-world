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
