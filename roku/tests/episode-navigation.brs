sub main()
    items = [{id:"extra1"},{id:"B"},{id:"a-b"},{id:"extra2"},{id:"AB"}]
    ordered = desktopOrder(items, ["a_b","B","ab","missing"])
    check(ordered.count() = 5, "keep catalog membership")
    check(ordered[0].id = "a-b" and ordered[1].id = "AB", "stable normalized ties")
    check(ordered[2].id = "B", "desktop reference order")
    check(ordered[3].id = "extra1" and ordered[4].id = "extra2", "unranked stay in server order")
    check(desktopOrder(items,invalid)[0].id = "extra1", "missing reference fallback")
    m.selectedItem = {type:"show",seasons:[{number:1,episodes:[{number:1,playbackRef:{season:1}},{number:3,playbackRef:{season:1}}]},{number:2,episodes:[{number:1,playbackRef:{season:2}}]}]}
    m.playbackRef = {season:1,episode:1}
    check(adjacentEpisode(-1)=invalid,"first episode has no previous")
    check(adjacentEpisode(1).number=3,"next uses catalog rather than inventing missing episode 2")
    m.playbackRef = {season:1,episode:3}
    check(adjacentEpisode(1).playbackRef.season=2,"next crosses season boundary")
    m.playbackRef = {season:2,episode:1}
    check(adjacentEpisode(-1).number=3,"previous crosses season boundary")
    check(adjacentEpisode(1)=invalid,"last episode has no next")
    m.selectedItem = {type:"movie"}
    check(adjacentEpisode(1)=invalid,"movie has no automatic next")
    for total = 1 to 100
        for page = 1 to total
            slots = pageWindow(page, total)
            check(slots.count() <= 7, "page rail fits TV")
            check(slots[0] = 1 and slots[slots.count()-1] = total, "endpoints")
            previous = 0
            found = false
            for each value in slots
                check(value > previous, "ordered page numbers")
                if value = page then found = true
                previous = value
            end for
            check(found, "current page visible")
        end for
    end for
    payload = {playbackType:"hls",url:"https://example.test/master.m3u8?token=abc",qualities:{"480":"480p",saver:"Data Saver"}}
    check(sessionUrl(payload,"480") = payload.url + "&quality=480","preserve signed session")
    check(sessionUrl(payload,"auto") = payload.url, "auto leaves master alone")
    check(sessionUrl(payload,"720") = payload.url, "missing quality falls back")
    payload.url = "https://example.test/master.m3u8"
    check(sessionUrl(payload,"saver") = payload.url + "?quality=saver", "first query param")
    payload.playbackType = "mp4"
    check(sessionUrl(payload,"480") = payload.url,"MP4 never modified")
    m.profileId = "one"
    m.progressSyncBusy = true
    m.progressQueue = []
    m.video = {duration:100,position:0}
    m.playbackRef = {mediaId:"sample",season:1,episode:1}
    for i = 1 to 80
        m.video.position = i
        requestProgressPost()
    end for
    check(m.progressQueue.Count() = 1 and m.progressQueue[0].current_time = 80, "coalesce pending saves")
    m.playbackRef.episode = 2
    m.progressOutro = 90
    m.video.position = 91
    requestProgressPost()
    check(m.progressQueue.Count() = 2 and m.progressQueue[1].current_time = 100, "keep episode boundaries and outro completion")
    print "All episode-navigation checks passed."
end sub
sub check(ok as Boolean, message as String)
    if not ok
        print "FAIL: ";message
        stop
    end if
end sub
