' Exercise the actual event handler with a small in-memory player.
sub main()
    scene = {dialog:invalid}
    node = {hasFocus:function():return true:end function,visible:true,text:"Pause",control:"stop"}
    m.top = {
        active:true, failure:"", action:"", scene:scene, stub:node,
        getScene:function():return m.scene:end function,
        findNode:function(id):return m.stub:end function
    }
    m.video = {
        duration:120.0,position:48.0,state:"playing",seek:-1.0,
        hasField:function(id):return false:end function
    }
    m.info = {hasNext:false,hasPrevious:false}
    m.actions = transportActions(m.info)
    m.controls = {}
    for each name in m.actions
        m.controls[name] = node
    end for
    m.timeline = node
    m.hint = node
    m.hide = node
    m.thumb = node
    m.progress = node
    m.duration = node
    m.elapsed = node
    m.status = node
    m.waiting = node
    m.skipKind = ""
    m.lastStatus = ""
    m.captions = false
    m.autoSkip = true
    m.outroCancelled = false
    m.row = 3
    m.index = 2
    m.shown = true
    check(not onKeyEvent("right",false), "ignore release")
    onKeyEvent("right",true)
    check(m.actions[m.index] = "forward", "right of play")
    onKeyEvent("right",true)
    check(m.actions[m.index] = "captions", "skip disabled next")
    onKeyEvent("up",true)
    check(m.row=2,"timeline")
    onKeyEvent("right",true)
    onKeyEvent("right",true)
    check(m.video.seek < 0 and m.preview=78, "preview without network seek")
    onKeyEvent("back",true)
    check(m.video.seek < 0 and m.preview=invalid and m.video.control="resume","cancel preview")
    m.video.state = "paused"
    onKeyEvent("left",true)
    onKeyEvent("OK",true)
    check(m.video.seek=33 and not m.video.autoplayAfterSeek,"seek once and keep paused")
    onKeyEvent("back",true)
    check(m.top.action="close","back exits after preview")
    m.row = 3
    m.controls.retry = node
    m.info.introStart = 20
    m.info.introEnd = 60
    m.skip = {visible:false}
    m.introPrompt = {visible:false}
    m.controls.skipIntro = node
    m.captionLayer = {}
    m.captionText = {}
    m.captionShadow = {}
    m.index = 2
    update()
    check(m.introPrompt.visible and not m.skip.visible and m.row = 1,"compact intro focused")
    check(m.captionBottom = 592 and m.captionInset = 224,"controls and intro clearance")
    doSkip()
    check(m.captionText.width = 1216 and m.captionLayer.translation[0] = 32,"centered caption width")
    check(m.video.seek = 60 and not m.introPrompt.visible and m.row = 3, "dismiss before seek")
    m.video.state = "buffering"
    update()
    check(not m.introPrompt.visible and m.skipKind = "", "ignore stale intro position")
    m.video.state = "playing"
    m.video.position = 61
    update()
    manualSeek(40)
    m.video.position = 40
    update()
    check(m.introPrompt.visible, "rearm after rewind")
    m.shown = false
    paintFocus()
    check(m.captionBottom = 624, "prompt caption clearance")
    m.top.hasFocus = node.hasFocus
    doSkip()
    check(m.captionBottom = 686 and not m.introPrompt.visible, "normal caption clearance")
    m.video.position = 80
    oldWidth = m.progress.width
    update()
    check(m.progress.width = oldWidth, "hidden timeline is idle")
    m.shown = true
    update()
    check(m.progress.width > oldWidth, "visible timeline catches up")
    print "All transport checks passed."
end sub

sub check(ok as Boolean, message as String)
    if not ok
        print "FAIL: ";message
        stop
    end if
end sub
