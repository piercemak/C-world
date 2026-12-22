sub main()
    m.top = {findNode: function(id):return {}:end function}
    m.detailArtwork = {series:"series.jpg",film:"film.jpg"}
    m.artworkMap = {}
    m.apiBase = "https://example.test"
    m.catalogItems = [{id:"series",assetId:"series",type:"show",title:"Series",seasons:[{number:2,episodes:[{number:5,title:"Before"},{number:6,title:"Warrior"}]}]}, {id:"film",assetId:"film",type:"movie",title:"A movie"}]
    m.progressByKey = {
        older: {show_id:"series",season:2,episode:5,current_time:30,duration:240,updated_at:"2026-01-01"}
        latest: {show_id:"series",season:2,episode:6,current_time:40,duration:240,updated_at:"2026-01-03"}
        film: {show_id:"film",current_time:90,duration:3600,updated_at:"2026-01-02"}
    }
    buildContinueSelections()
    check(m.continueSelections.count() = 2, "one entry per title")
    check(m.continueSelections[0].label = "Warrior", "use the most recently watched episode title")
    check(m.continueSelections[1].label = "A movie", "preserve film title")
    check(resumeTitle("Series", {title:" "}) = "Series", "blank episode title")
    check(resumeTitle("Series", {}) = "Series", "missing episode title")
    check(profilePhoto({avatar_url:"/photo.jpg"}) = "https://example.test/photo.jpg", "relative avatar")
    check(profilePhoto({avatar_url:"tmp:/avatar.jpg"}) = "tmp:/avatar.jpg", "decoded avatar")
    print "Recent artwork checks passed."
end sub
sub check(ok as Boolean, message as String)
    if not ok
        print "FAIL: ";message
        stop
    end if
end sub
