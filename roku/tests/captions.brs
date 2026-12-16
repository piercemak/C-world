sub main()
    nl = Chr(10)
    data = "WEBVTT" + nl + nl + "00:02.500 --> 00:03.000 align:start" + nl + "B" + nl + nl + "2" + nl + "00:00:01,200 --> 00:00:04,000" + Chr(13) + nl + "<i>A</i>" + nl + "C"
    cues = parseCaptions(data)
    if cues.count() <> 2 then stop
    if captionAt(cues,0) <> "" then stop
    if captionAt(cues,2.5) <> "A" + nl + "C" + nl + "B" then stop
    if captionAt(cues,4) <> "" then stop
    if captionAt(cues,3) <> "A" + nl + "C" then stop
    if parseCaptions("invalid").count() <> 0 then stop
    print "Caption tests passed."
end sub
