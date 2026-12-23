sub main()
    entries = [{id:"missing"}, {id:"title-one"}, {id:"TitleOne"}]
    items = [{id:"titleone", artwork:{poster:"poster.jpg"}}]
    for i = 2 to 12
        entries.push({id:i.toStr()})
        items.push({id:i.toStr()})
    end for
    feed = {version:1,order:["title-one"],newMedia:entries}
    check(validLibraryFeed(feed), "accept live feed")
    check(not validLibraryFeed(invalid), "missing feed")
    check(not validLibraryFeed({version:1,order:[3],newMedia:entries}), "invalid order")
    check(not validLibraryFeed({version:1,order:["a"],newMedia:[{}]}), "invalid recent list")
    recent = newestTitles(items, entries)
    check(recent.count() = 10, "ten available titles")
    check(recent[0].id = "titleone" and recent[9].id = "10", "ignore absent and duplicate titles")
    m.posterMode = false
    m.artworkMap = {titleone:"pkg:/card.png"}
    m.detailArtwork = {titleone:"pkg:/detail.jpg"}
    m.liveCards = libraryImages({titleone:"aaaaaaaaaaaaaaaaaaaaaaaa.png",bad:"../card.png"},"png")
    m.liveDetails = libraryImages({titleone:"aaaaaaaaaaaaaaaaaaaaaaaa.jpg"},"jpg")
    check(m.liveCards.bad = invalid, "reject arbitrary paths")
    check(cardUrl(items[0]) = "https://cearaworld.com/roku/aaaaaaaaaaaaaaaaaaaaaaaa.png", "remote card")
    check(detailCover(items[0]) = "https://cearaworld.com/roku/aaaaaaaaaaaaaaaaaaaaaaaa.jpg", "remote detail")
    m.posterMode = true
    check(cardUrl(items[0]) = "poster.jpg", "poster mode")
    m.posterMode = false
    m.liveCards = libraryImages(invalid,"png")
    m.liveDetails = {}
    check(cardUrl(items[0]) = "pkg:/card.png" and detailCover(items[0]) = "pkg:/detail.jpg", "package fallback")
    check(cardUrl({id:"other",artwork:{poster:"other.jpg"}}) = "other.jpg", "new title fallback")
    print "Live library checks passed."
end sub

sub check(ok as Boolean, message as String)
    if not ok
        print "FAIL: ";message
        stop
    end if
end sub
