sub init()
    m.chrome = m.top.findNode("chrome")
    m.tick = m.top.findNode("tick")
    m.hide = m.top.findNode("hide")
    m.tick.observeField("fire", "update")
    m.hide.observeField("fire", "hideControls")
    m.settings = CreateObject("roRegistrySection", "SeedSpacePlayer")
    m.autoSkip = m.settings.Read("autoSkip") <> "off"
    m.captionSize = preference("captionSize", "Large")
    m.captionFont = preference("captionFont", "Sans Serif Proportional")
    m.captionColor = preference("captionColor", "White")
    m.captionBackground = preference("captionBackground", "Off")
    m.captionEffect = preference("captionEffect", "Drop shadow (right)")
    ' Old saved native font/edge settings must not silently take over catalog tracks.
    m.useRokuStyle = preference("renderer", "catalog") = "roku"
    m.accent = preference("accent", "0xFFFFFFFF")
    m.progress = m.top.findNode("progress")
    m.elapsed = m.top.findNode("elapsed")
    m.duration = m.top.findNode("duration")
    m.thumb = m.top.findNode("thumb")
    m.progress.color = m.accent
    m.controls = {}
    for each name in ["back", "restart", "quality", "previous", "rewind", "toggle", "forward", "next", "captions", "audio", "auto", "more", "skipNow", "skipIntro", "retry"]
        button = m.top.findNode(name)
        m.controls[name] = button
        button.observeField("buttonSelected", "activateButton")
    end for
    m.timeline = m.top.findNode("timeline")
    m.hint = m.top.findNode("hint")
    m.status = m.top.findNode("status")
    m.waiting = m.top.findNode("waiting")
    m.skip = m.top.findNode("skip")
    m.introPrompt = m.top.findNode("introPrompt")
    m.introDismissed = false
    m.captionLayer = m.top.findNode("captionLayer")
    m.captionText = m.top.findNode("captionText")
    m.captionShadow = m.top.findNode("captionShadow")
    m.preview = invalid
    m.shown = true
    m.row = 3
    m.info = invalid
    m.outroCancelled = false
    m.advancing = false
    m.skipKind = ""
    m.captions = false
end sub
function preference(key as String, fallback as String) as String
    value = m.settings.Read(key)
    if value = "" then return fallback
    return value
end function
sub savePreference(key as String, value as String)
    m.settings.Write(key,value)
    m.settings.Flush()
end sub
sub bindVideo()
    if m.video <> invalid then m.video.unobserveFieldScoped("position")
    m.video = m.top.video
    if m.video = invalid then return
    m.video.observeFieldScoped("position", "renderCaption")
end sub
sub configure()
    m.lastPlayedTime = 0
    m.lastPlayedDuration = 0
    m.info = m.top.playbackInfo
    if m.info = invalid then return
    m.outroCancelled = false
    m.advancing = false
    m.skipKind = ""
    m.preview = invalid
    if m.info.reloading <> true then m.introDismissed = false
    m.introPrompt.visible = false
    m.top.findNode("introIn").control = "stop"
    resetCaptionTrack()
    m.nativeTrack = false
    m.captionBottom = invalid
    m.row = 3
    m.actions = transportActions(m.info)
    for each name in ["previous", "next", "quality"]
        m.controls[name].visible = false
    end for
    for i = 0 to m.actions.count()-1
        name = m.actions[i]
        m.controls[name].visible = true
        if name = "toggle" then m.index = i
    end for
    qualityLabel = "Auto"
    if m.info.quality <> "auto" then qualityLabel = m.info.qualities[m.info.quality]
    m.controls.quality.text = qualityLabel
    m.skip.visible = false
    m.top.findNode("sweep").width = 0
    m.top.failure = ""
    if m.captionMediaID <> m.info.mediaId
        m.captions = m.info.subtitlesDefaultEnabled = true
        m.captionMediaID = m.info.mediaId
    end if
    m.top.findNode("title").text = UCase(m.info.title)
    m.top.findNode("episode").text = m.info.episodeLabel
    applyCaptions()
    showControls()
end sub
sub activeChanged()
    if m.top.active
        m.savedCaptionMode = m.video.globalCaptionMode
        m.top.visible = true
        m.tick.control = "start"
        applyCaptions()
        showControls()
    else
        m.waiting.control = "stop"
        m.lastStatus = invalid
        m.status.visible = false
        m.tick.control = "stop"
        m.video.notificationInterval = 0.5
        m.hide.control = "stop"
        m.top.findNode("sweepAnimation").control = "stop"
        m.top.findNode("skipIn").control = "stop"
        m.top.visible = false
        resetCaptionTrack()
        if m.info <> invalid
            m.info.captionUrl = ""
            m.info.vttUrl = ""
        end if
        if m.video <> invalid and m.savedCaptionMode <> invalid
            m.video.globalCaptionMode = m.savedCaptionMode
        end if
    end if
end sub
sub applyCaptions()
    if m.video = invalid then return
    m.video.captionStyle = {"Text/Font":m.captionFont, "Text/Size":m.captionSize, "Text/Color":m.captionColor, "Text/Effect":m.captionEffect, "Background/Opacity":m.captionBackground, "Window/Opacity":"Off"}
    catalog = false
    if m.top.active and m.captions and m.info <> invalid
        catalog = not m.nativeTrack and not m.useRokuStyle and (m.info.captionUrl <> "" or m.info.vttUrl <> "")
        if catalog and m.captionTask = invalid and not m.captionFailed
            task = CreateObject("roSGNode","CaptionTask")
            task.url = m.info.captionUrl
            task.vttUrl = m.info.vttUrl
            m.captionTask = task
            task.observeFieldScoped("result","captionsLoaded")
            task.control = "run"
        end if
    end if
    m.customCaptions = catalog and m.cues <> invalid
    m.windowStart = invalid
    m.lastCaption = invalid
    m.video.notificationInterval = 0.5
    if m.customCaptions then m.video.notificationInterval = 0.1
    m.captionLoading = catalog and not m.captionFailed and not m.customCaptions
    ' Give the app exclusive ownership while the file loads and during playback.
    native = m.top.active and m.captions and not (m.customCaptions or m.captionLoading)
    m.video.suppressCaptions = not native
    if native
        m.video.globalCaptionMode = "On"
    else if m.top.active and m.savedCaptionMode <> invalid
        if m.video.globalCaptionMode <> m.savedCaptionMode then m.video.globalCaptionMode = m.savedCaptionMode
    end if
    if m.customCaptions
        size = 30
        if m.captionSize = "Medium" then size = 26
        if m.captionSize = "Small" then size = 22
        m.captionText.font.size = size
        m.captionShadow.font.size = size
        colors = {White:"0xFFFFFFFF",Yellow:"0xFFFF00FF",Cyan:"0x00FFFFFF"}
        m.captionText.color = colors[m.captionColor]
        renderCaption()
    else
        m.captionLayer.visible = false
    end if
end sub

sub resetCaptionTrack()
    if m.captionTask <> invalid then m.captionTask.unobserveFieldScoped("result")
    m.captionTask = invalid
    m.captionFailed = false
    m.captionLoading = false
    m.customCaptions = false
    m.cues = invalid
    m.captionLayer.visible = false
    m.lastCaption = invalid
end sub

sub captionsLoaded(event as Object)
    if m.captionTask = invalid or not m.top.active then return
    if not event.getRoSGNode().isSameNode(m.captionTask) then return
    consumeCaptionResult(event.getData())
end sub

sub consumeCaptionResult(result as Object)
    if result.cues.count() > 0
        m.captionFailed = false
        m.cues = result.cues
    else
        m.captionFailed = true
    end if
    applyCaptions()
end sub

sub renderCaption()
    if m.customCaptions <> true then return
    ' Read the current video clock rather than replaying queued timestamps.
    t = m.video.position
    text = ""
    if m.top.failure = "" and t <> invalid and m.video.state <> "finished"
        if m.windowStart <> invalid
            if t >= m.windowStart and t < m.windowEnd then return
        end if
        window = captionWindow(m.cues, t)
        m.windowStart = t
        m.windowEnd = window.untilTime
        text = window.text
    else
        m.windowStart = invalid
    end if
    if text = m.lastCaption then return
    m.lastCaption = text
    m.captionText.text = text
    m.captionShadow.text = text
    m.captionLayer.visible = text <> ""
end sub

sub showControls()
    if not m.top.active then return
    if not m.shown
        m.top.findNode("fadeOut").control = "stop"
        m.top.findNode("enterAlpha").keyValue = [m.chrome.opacity, 1]
        m.top.findNode("fadeIn").control = "start"
    end if
    m.shown = true
    m.hide.control = "stop"
    m.hide.control = "start"
    paintFocus()
end sub

sub hideControls()
    if m.video = invalid or m.preview <> invalid or m.top.failure <> "" then return
    if m.video.state <> "playing" or m.top.getScene().dialog <> invalid
        m.hide.control = "start"
        return
    end if
    m.shown = false
    m.top.findNode("fadeIn").control = "stop"
    m.top.findNode("exitAlpha").keyValue = [m.chrome.opacity, 0]
    m.top.findNode("fadeOut").control = "start"
    m.row = 3
    paintFocus()
end sub

sub paintFocus()
    if not m.top.active or m.info = invalid then return
    m.top.findNode("timelineFocus").visible = m.shown and m.row = 2
    m.thumb.visible = m.row = 2
    skipButton = m.controls.skipNow
    if m.skipKind = "intro"
        skipButton = m.controls.skipIntro
        m.introPrompt.translation = [1072,634]
        if m.shown then m.introPrompt.translation = [1072,536]
    end if
    target = m.top
    if m.top.failure <> ""
        target = m.controls.retry
    else if not m.shown
        if m.skipKind <> "" then target = skipButton
    else if m.row = 0
        target = m.controls.back
    else if m.row = 1
        target = skipButton
    else if m.row = 2
        target = m.timeline
    else
        target = m.controls[m.actions[m.index]]
    end if
    if m.top.getScene().dialog = invalid and not target.hasFocus() then target.setFocus(true)
    updateHint()
    if m.captionLayer = invalid then return
    bottom = 686
    inset = 32
    if m.skipKind <> "" then bottom = 624
    if m.shown then bottom = 592
    if m.shown and m.skipKind = "intro" then inset = 224
    if bottom <> m.captionBottom or inset <> m.captionInset
        m.captionBottom = bottom
        m.captionInset = inset
        m.captionLayer.translation = [inset,bottom-176]
        m.captionText.width = 1280-2*inset
        m.captionShadow.width = m.captionText.width
    end if
end sub

function captionStatus() as String
    if not m.captions then return "Subtitles off"
    if m.customCaptions then return "Subtitles · Catalyst style"
    if m.captionLoading then return "Subtitles · Loading"
    if m.captionFailed and not m.nativeTrack then return "Subtitles · Roku fallback"
    return "Subtitles · Roku"
end function

sub updateHint()
    text = ""
    if m.row = 2
        text = "Left / Right to seek  ·  OK to play or pause"
        if m.preview <> invalid then text = clockText(m.preview) + "   ·   OK to seek   ·   Back to cancel"
    else if m.row = 3
        name = m.actions[m.index]
        text = m.controls[name].text
        if name = "quality" then text = "Video quality  ·  " + text
        if name = "captions"
            text = captionStatus()
        end if
    end if
    if m.hint.text <> text then m.hint.text = text
end sub

sub activateButton(event as Object)
    if not m.top.active then return
    name = event.getRoSGNode().id
    if name <> "retry" and name <> "back" and (m.video.state = "stopped" or m.video.state = "none") then return
    if name = "retry"
        m.top.action = "retry"
        return
    else if name = "back"
        m.top.action = "close"
        return
    else if name = "skipNow" or name = "skipIntro"
        doSkip()
        return
    end if
    runAction(name)
    if m.top.active
        showControls()
        update()
    end if
end sub

function clockText(seconds as Float) as String
    s = Int(seconds)
    if s < 0 then s = 0
    hours = Int(s / 3600)
    minutes = Int((s mod 3600) / 60)
    rest = (s mod 60).ToStr()
    if Len(rest) = 1 then rest = "0" + rest
    result = minutes.ToStr() + ":" + rest
    if hours > 0
        if minutes < 10 then result = "0" + result
        result = hours.ToStr() + ":" + result
    end if
    return result
end function
sub update()
    if not m.top.active or m.video = invalid or m.info = invalid then return
    t = m.video.position
    d = m.video.duration
    if t = invalid then t = 0
    if d = invalid then d = 0
    if m.video.state = "playing" or m.video.state = "paused"
        if t > 0 then m.lastPlayedTime = t
        if d > 0 then m.lastPlayedDuration = d
    end if
    if m.shown
        shownTime = t
        if m.preview <> invalid then shownTime = m.preview
        if m.elapsedSecond <> Int(shownTime)
            m.elapsedSecond = Int(shownTime)
            m.elapsed.text = clockText(shownTime)
        end if
        if m.durationSecond <> Int(d)
            m.durationSecond = Int(d)
            m.duration.text = clockText(d)
        end if
        width = 0
        if d > 0 then width = 928 * clamp(shownTime / d, 0, 1)
        if m.lastWidth <> width
            m.lastWidth = width
            m.progress.width = width
            m.thumb.translation = [166 + width,592]
        end if
        icon = "play"
        if m.video.state = "playing" or m.video.state = "buffering" then icon = "pause"
        if icon <> m.controls.toggle.icon
            m.controls.toggle.icon = icon
            m.controls.toggle.text = "Play"
            if icon = "pause" then m.controls.toggle.text = "Pause"
        end if
        autoText = "Auto skip off"
        if m.autoSkip then autoText = "Auto skip on"
        if m.controls.auto.text <> autoText then m.controls.auto.text = autoText
        updateHint()
    end if
    statusText = ""
    if m.video.state = "buffering" then statusText = "Buffering…"
    if m.video.state = "none" or m.video.state = "stopped" then statusText = "Preparing playback…"
    failed = m.top.failure <> ""
    if failed then statusText = m.top.failure
    ' A task can finish while the video node is replacing its content.
    if m.captionLoading = true and m.captionTask <> invalid
        if m.captionTask.state = "stop"
            result = m.captionTask.result
            if result <> invalid
                consumeCaptionResult(result)
            else
                m.captionFailed = true
                applyCaptions()
            end if
        end if
    end if
    if m.customCaptions = true or m.captionLoading = true
        if not m.video.suppressCaptions then m.video.suppressCaptions = true
    end if
    if statusText <> m.lastStatus
        m.lastStatus = statusText
        m.status.visible = statusText <> ""
        m.top.findNode("statusText").text = statusText
        m.controls.retry.visible = failed
        m.top.findNode("waitLine").visible = not failed
        m.waiting.control = "stop"
        if failed
            m.preview = invalid
            m.skip.visible = false
            m.skipKind = ""
            m.introPrompt.visible = false
            m.captionLayer.visible = false
            m.windowStart = invalid
            m.lastCaption = invalid
            showControls()
        else if m.status.visible
            m.waiting.control = "start"
        end if
        paintFocus()
    end if
    if failed or m.preview <> invalid then return
    if m.video.state = "stopped" or m.video.state = "none" then return
    skip = playerSkipState(m.info,t,d,m.autoSkip,m.outroCancelled)
    if m.introDismissed = true and skip.kind = "intro" then skip.kind = ""
    changed = m.skipKind <> skip.kind
    m.skipKind = skip.kind
    if changed
        m.skip.visible = m.skipKind = "outro"
        m.introPrompt.visible = m.skipKind = "intro"
        m.top.findNode("introIn").control = "stop"
        if m.introPrompt.visible then m.top.findNode("introIn").control = "start"
        m.top.findNode("nextArtwork").visible = m.skipKind = "outro" and m.info.hasNext
        m.top.findNode("cancelLabel").visible = m.skipKind = "outro"
        m.top.findNode("sweepAnimation").control = "stop"
        m.top.findNode("sweep").width = 0
        if m.skip.visible
            m.top.findNode("skipIn").control = "stop"
            m.top.findNode("skipIn").control = "start"
        end if
        if m.skipKind <> ""
            if m.shown and m.row = 3 and m.actions[m.index] = "toggle" then m.row = 1
        else if m.row = 1
            m.row = 2
        end if
        paintFocus()
    end if
    if m.skipKind = "" then return
    if not m.autoSkip then m.top.findNode("sweep").width = 0
    if m.skipKind = "outro"
        if changed
            if m.info.hasNext
                m.top.findNode("skipTitle").translation = [120,10]
                m.top.findNode("skipTitle").text = m.info.nextTitle
                m.top.findNode("nextArtwork").uri = m.info.nextArtwork
            else
                m.top.findNode("skipTitle").translation = [18,10]
                m.top.findNode("skipTitle").text = "Credits"
                m.controls.skipNow.text = "Skip outro"
            end if
        end if
        if m.info.hasNext
            if not m.autoSkip
                m.controls.skipNow.text = "Next episode"
            else
                left = skip.countdown
                m.controls.skipNow.text = "Next in " + left.ToStr() + "s"
                targetWidth = 298 * skip.fraction
                m.top.findNode("sweepAnimation").control = "stop"
                if m.video.state = "playing"
                    m.top.findNode("sweepInterpolator").keyValue = [m.top.findNode("sweep").width,targetWidth]
                    m.top.findNode("sweepAnimation").control = "start"
                else
                    m.top.findNode("sweep").width = targetWidth
                end if
                if left = 0 and m.video.state = "playing" and not m.advancing
                    m.advancing = true
                    m.top.action = "next"
                end if
            end if
        end if
    end if
end sub
function clamp(value as Float, low as Float, high as Float) as Float
    if value < low then return low
    if value > high then return high
    return value
end function
sub manualSeek(position as Float)
    if playerMarker(m.info.introEnd)
        if position < m.video.position and position < m.info.introEnd then m.introDismissed = false
    end if
    m.video.seek = position
end sub

sub seekBy(delta as Float)
    if m.video.duration = invalid then return
    if m.video.duration <= 0 then return
    m.video.autoplayAfterSeek = m.video.state <> "paused"
    manualSeek(clamp(m.video.position+delta,0,m.video.duration-0.1))
    m.top.action = "save"
end sub
sub toggle()
    if m.video.state = "playing" or m.video.state = "buffering"
        m.video.control = "pause"
    else if m.video.state = "finished"
        m.introDismissed = false
        m.video.seek = 0
        m.video.control = "play"
    else
        m.video.control = "resume"
    end if
    m.top.action = "save"
end sub
sub doSkip()
    if m.skipKind = "intro"
        m.video.autoplayAfterSeek = m.video.state <> "paused"
        ' Position can report the old intro throughout a buffering seek.
        m.introDismissed = true
        m.skipKind = ""
        m.top.findNode("introIn").control = "stop"
        m.introPrompt.visible = false
        m.row = 3
        paintFocus()
        m.video.seek = m.info.introEnd
    else if m.skipKind = "outro"
        if m.info.hasNext
            m.advancing = true
            m.top.action = "next"
        else
            m.video.seek = m.video.duration - 0.1
        end if
    end if
end sub
sub runAction(name as String)
    if name = "toggle"
        toggle()
    else if name = "restart"
        m.outroCancelled = false
        m.video.autoplayAfterSeek = m.video.state <> "paused"
        m.introDismissed = false
        m.video.seek = 0
        if m.video.state = "finished" then m.video.control = "play"
    else if name = "rewind"
        seekBy(-15)
    else if name = "forward"
        seekBy(15)
    else if name = "previous"
        if m.info.hasPrevious then m.top.action = "previous"
    else if name = "next"
        if m.info.hasNext then m.top.action = "next"
    else if name = "auto"
        m.autoSkip = not m.autoSkip
        m.outroCancelled = false
        value = "off"
        if m.autoSkip then value = "on"
        savePreference("autoSkip",value)
    else
        openMenu(name)
    end if
end sub
sub finishPreview(commit as Boolean)
    position = m.preview
    m.preview = invalid
    if commit
        m.video.autoplayAfterSeek = m.resumeScrub
        manualSeek(position)
    else if m.resumeScrub
        m.video.control = "resume"
    end if
    m.row = 2
    showControls()
    update()
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press or not m.top.active then return false
    if key = "select" or key = "enter" then key = "OK"
    if m.preview <> invalid
        if key = "back"
            finishPreview(false)
        else if key = "OK" or key = "play"
            if key = "play" then m.resumeScrub = true
            finishPreview(true)
        else if key = "left" or key = "right" or key = "rev" or key = "fwd"
            delta = 15
            if key = "left" or key = "rev" then delta = -15
            m.preview = scrubTarget(m.preview, delta, m.video.duration)
            update()
        end if
        return true
    end if
    if key = "back"
        m.top.action = "close"
        return true
    end if
    if m.top.failure <> "" then return true
    if m.video.state = "stopped" or m.video.state = "none" then return true
    if key = "play"
        toggle()
    else if key = "rev" or key = "replay"
        seekBy(-15)
    else if key = "fwd"
        seekBy(15)
    else if key = "options"
        openMenu("more")
    else if not m.shown
        if key = "down" and m.skipKind = "outro"
            m.outroCancelled = true
        else if key = "left" or key = "right"
            m.row = 2
        end if
        showControls()
        update()
        return true
    else if key = "up"
        if m.row = 3
            m.row = 2
        else if m.row = 2 and m.skipKind <> ""
            m.row = 1
        else
            m.row = 0
        end if
    else if key = "down"
        if m.row = 0 and m.skipKind <> ""
            m.row = 1
        else if m.row < 2
            if m.row = 1 and m.skipKind = "outro" then m.outroCancelled = true
            m.row = 2
        else
            m.row = 3
        end if
    else if key = "left" or key = "right"
        delta = 1
        if key = "left" then delta = -1
        if m.row = 2 and m.video.duration > 0
            m.resumeScrub = m.video.state <> "paused"
            m.preview = scrubTarget(m.video.position, delta * 15, m.video.duration)
            if m.resumeScrub then m.video.control = "pause"
        else if m.row = 3
            m.index = Int(clamp(m.index + delta, 0, m.actions.count()-1))
        end if
    else if key = "OK"
        if m.row = 2 then toggle()
    else
        return false
    end if
    showControls()
    update()
    return true
end function

sub openMenu(kind as String)
    dialog = CreateObject("roSGNode", "Dialog")
    m.menuKind = kind
    m.menuValues = []
    labels = []
    if kind = "quality"
        dialog.title = "Video quality"
        for each value in ["auto", "saver", "original", "1080", "720", "480", "360"]
            title = m.info.qualities[value]
            if value = "auto" then title = "Auto"
            if title <> invalid
                if value = m.info.quality then title = "✓ " + title
                labels.push(title)
                m.menuValues.push(value)
            end if
        end for
    else if kind = "audio"
        dialog.title = "Audio track"
        for each track in m.video.availableAudioTracks
            title = track.Name
            if title = invalid or title = "" then title = track.Language
            if title = invalid or title = "" then title = "Audio"
            if track.Track = m.video.currentAudioTrack then title = "✓ " + title
            labels.Push(title)
            m.menuValues.Push(track.Track)
        end for
        if labels.Count() = 0 then dialog.message = "Audio tracks will appear once playback starts."
    else if kind = "captions"
        dialog.title = captionStatus()
        labels = ["Turn subtitles on", "Subtitle appearance"]
        if m.captions then labels[0] = "Turn subtitles off"
        if m.info.vttUrl <> "" or m.info.captionUrl <> ""
            labels.Push("English · Catalyst style")
            m.menuValues.Push("catalog")
        end if
        for each track in m.video.availableSubtitleTracks
            if track.TrackName <> m.info.captionUrl and track.TrackName <> m.info.vttUrl
                title = track.Description
                if title = invalid or title = "" then title = track.Language
                if title = invalid or title = "" then title = "Subtitle track"
                labels.Push(title)
                m.menuValues.Push(track.TrackName)
            end if
        end for
    else if kind = "appearance"
        dialog.title = "Subtitle appearance"
        labels = ["Size: " + m.captionSize, "Font: " + m.captionFont, "Color: " + m.captionColor, "Background: " + m.captionBackground, "Edge: " + m.captionEffect, "Restore defaults"]
    else if kind = "more"
        dialog.title = "Playback settings"
        labels = ["Mute / unmute", "Progress color", "Subtitle appearance", "Hide controls"]
        dialog.message = "Use your TV remote for volume. Back returns to media details."
    else if kind = "color"
        dialog.title = "Progress color"
        labels = ["White", "Blue", "Green", "Purple", "Red"]
        m.menuValues = ["0xFFFFFFFF","0x5BB8FFFF","0x60D0A0FF","0xB69CFFFF","0xF27782FF"]
    end if
    labels.Push("Done")
    dialog.buttons = labels
    dialog.observeField("buttonSelected", "menuSelected")
    m.dialog = dialog
    m.top.getScene().dialog = dialog
end sub
function cycle(value as String, choices as Object) as String
    for i = 0 to choices.Count()-1
        if choices[i] = value then return choices[(i+1) mod choices.Count()]
    end for
    return choices[0]
end function
sub menuSelected()
    i = m.dialog.buttonSelected
    done = i = m.dialog.buttons.Count()-1
    m.dialog.close = true
    if done
        showControls()
        return
    end if
    kind = m.menuKind
    showControls()
    if kind = "quality"
        if m.menuValues[i] <> m.info.quality then m.top.action = "quality:" + m.menuValues[i]
    else if kind = "audio"
        if i < m.menuValues.Count() then m.video.audioTrack = m.menuValues[i]
    else if kind = "captions"
        if i = 0
            m.captions = not m.captions
            applyCaptions()
        else if i = 1
            openMenu("appearance")
        else if i-2 < m.menuValues.Count()
            m.nativeTrack = m.menuValues[i-2] <> "catalog"
            if m.nativeTrack
                m.video.subtitleTrack = m.menuValues[i-2]
            else
                resetCaptionTrack()
                restoreCaptionStyle()
                if m.info.captionUrl <> "" then m.video.subtitleTrack = m.info.captionUrl
            end if
            m.captions = true
            applyCaptions()
        end if
    else if kind = "appearance"
        if i = 0 then m.captionSize = cycle(m.captionSize,["Small","Medium","Large"])
        if i = 1 then m.captionFont = cycle(m.captionFont,["Sans Serif Proportional","Serif Proportional","Sans Serif Fixed Width","Casual"])
        if i = 2 then m.captionColor = cycle(m.captionColor,["White","Yellow","Cyan"])
        if i = 3 then m.captionBackground = cycle(m.captionBackground,["Off","25%","50%","75%"])
        if i = 4 then m.captionEffect = cycle(m.captionEffect,["Drop shadow (right)","Uniform","Depressed","None"])
        if i = 5
            m.nativeTrack = false
            if m.captionFailed then resetCaptionTrack()
            restoreCaptionStyle()
        else
            if i = 1 or i = 3 or i = 4
                m.useRokuStyle = m.captionFont <> "Sans Serif Proportional" or m.captionBackground <> "Off" or m.captionEffect <> "Drop shadow (right)"
            end if
            saveCaptionStyle()
        end if
        applyCaptions()
        openMenu("appearance")
    else if kind = "color"
        m.accent = m.menuValues[i]
        savePreference("accent",m.accent)
        m.top.findNode("progress").color = m.accent
    else if kind = "more"
        if i = 0 then m.video.mute = not m.video.mute
        if i = 1 then openMenu("color")
        if i = 2 then openMenu("appearance")
        if i = 3 then hideControls()
    end if
    update()
end sub

sub restoreCaptionStyle()
    m.useRokuStyle = false
    m.captionSize = "Large"
    m.captionFont = "Sans Serif Proportional"
    m.captionColor = "White"
    m.captionBackground = "Off"
    m.captionEffect = "Drop shadow (right)"
    saveCaptionStyle()
end sub

sub saveCaptionStyle()
    renderer = "catalog"
    if m.useRokuStyle then renderer = "roku"
    savePreference("renderer",renderer)
    savePreference("captionSize",m.captionSize)
    savePreference("captionFont",m.captionFont)
    savePreference("captionColor",m.captionColor)
    savePreference("captionBackground",m.captionBackground)
    savePreference("captionEffect",m.captionEffect)
end sub

function stoppedClock() as Object
    return playerStoppedClock(m.video.position, m.video.duration, m.lastPlayedTime, m.lastPlayedDuration)
end function

sub playbackEnded()
    if m.info = invalid then return
    if m.autoSkip and not m.outroCancelled and m.info.hasNext and not m.advancing
        clock = stoppedClock()
        if playerEndedEarly(clock.position, clock.duration, m.info.outroStart)
            m.top.failure = "Playback stopped early. Retry this episode to continue."
            return
        end if
        m.advancing = true
        m.top.action = "next"
    else
        showControls()
    end if
end sub
