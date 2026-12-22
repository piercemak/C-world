sub main()
    m.image = {uri:"", loadStatus:"none"}
    m.skeleton = {}
    m.pulse = {}
    m.reveal = {state:"stopped"}
    m.top = {uri:"first", fallbackUrl:"cover"}
    requestImage()
    check(m.pulse.control="start" and m.image.opacity=0, "loading")
    m.image.loadStatus="failed"
    imageStatus()
    check(m.image.uri="cover", "request fallback")
    imageStatus()
    check(m.pulse.control="stop" and not m.skeleton.visible, "failed fallback stops pulse")
    m.top.uri="second"
    requestImage()
    m.image.loadStatus="ready"
    imageStatus()
    check(m.pulse.control="stop" and m.reveal.control="start", "fade in")
    m.top.uri=""
    requestImage()
    check(m.image.uri="" and not m.skeleton.visible, "recycled cell clears")
    print "Artwork transition checks passed."
end sub
sub check(ok as Boolean, message as String)
    if not ok
        print "FAIL: ";message
        stop
    end if
end sub
