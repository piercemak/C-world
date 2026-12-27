sub main()
    reset = playerStoppedClock(0,0,145,1289)
    check(playerEndedEarly(reset.position,reset.duration,invalid), "lost playhead cannot advance before credits")
    normal = playerStoppedClock(0,invalid,1288,1289)
    check(not playerEndedEarly(normal.position,normal.duration,invalid), "normal completion with reset clock")
    check(playerStoppedClock(190,190,189,1289).duration = 1289, "retain full duration after truncation")
    check(playerStoppedClock(42,1289,189,1289).position = 42, "honor seek backwards")

    check(playerEndedEarly(119,1432,1334.72), "early finish after intro")
    check(playerEndedEarly(160,160,1334.72), "truncated stream before credits")
    check(not playerEndedEarly(1431,1432,1334.72), "normal end")
    check(playerEndedEarly(185,1432,invalid), "no credits marker")
    check(not playerEndedEarly(0,1432,invalid), "playhead reset at finish")

    info = {introStart:70,introEnd:145,outroStart:1300,hasNext:true}
    check(playerSkipState(info,0,1440,true,false).kind = "", "cold open does not show intro")
    check(playerSkipState(info,70,1440,true,false).kind = "intro", "intro begins at saved start")
    check(playerSkipState(info,145,1440,true,false).kind = "", "intro ends at saved end")
    check(playerSkipState(info,1300,1440,true,false).countdown = 5, "outro countdown begins at five")
    check(playerSkipState(info,1302.5,1440,true,false).countdown = 3, "fractional playback time countdown")
    check(playerSkipState(info,1305,1440,true,false).countdown = 0, "advance at five seconds")
    check(playerSkipState(info,1305,1440,false,false).countdown = -1, "auto-skip off prevents countdown")
    check(playerSkipState(info,1305,1440,true,true).kind = "", "keep watching cancels outro")
    check(playerSkipState(info,1200,1440,true,false).kind = "", "seeking before outro hides card")
    info.hasNext = false
    check(playerSkipState(info,1305,1440,true,false).countdown = -1, "last episode does not auto advance")
    info.introStart = invalid
    check(playerSkipState(info,0,1440,true,false).kind = "", "missing intro start never assumes zero")
    info.introStart = -1
    check(playerSkipState(info,0,1440,true,false).kind = "", "invalid negative intro ignored")
    check(playerSkipState(info,0,0,true,false).kind = "", "unknown duration safe")
    movie = transportActions({hasNext:false,hasPrevious:false})
    check(movie.count() = 8 and movie[2]="toggle", "film has no dead buttons")
    series = transportActions({hasNext:true,hasPrevious:true,qualities:{original:"4K","1080":"1080p"}})
    check(series.count() = 11 and series[1] = "quality" and series[4] = "toggle", "series quality and transport order")
    check(scrubTarget(5,-15,60)=0, "preview clamps at start")
    check(scrubTarget(59,15,60)<60, "preview stays within duration")
    check(scrubTarget(40,15,0)=0, "duration unknown")
    check(scrubTarget(scrubTarget(35,15,100),15,100)=65, "preview accumulates")
    print "All playback-rule checks passed."
end sub
sub check(ok as Boolean, message as String)
    if not ok
        print "FAIL: ";message
        stop
    end if
end sub
