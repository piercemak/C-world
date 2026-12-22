function captionSeconds(stamp as String) as Float
    parts = stamp.Replace(",", ".").Split(":")
    if parts.count() <> 2 and parts.count() <> 3 then return -1
    seconds = Val(parts.pop())
    seconds = seconds + 60 * Val(parts.pop())
    if parts.count() > 0 then seconds = seconds + 3600 * Val(parts.pop())
    return seconds
end function

function parseCaptions(body as String) as Object
    cues = []
    nl = Chr(10)
    timing = CreateObject("roRegex", "^([0-9:]+[.,][0-9]+)\s+-->\s+([0-9:]+[.,][0-9]+)", "")
    tags = CreateObject("roRegex", "<[^>]+>|\{\\[^}]*\}", "")
    cue = invalid
    for each raw in body.Replace(Chr(13),"").Split(nl)
        line = raw.Trim()
        if line = ""
            cue = invalid
        else if Instr(1,line,"-->") > 0
            cue = invalid
            times = timing.Match(line)
            if times.count() = 3
                a = captionSeconds(times[1])
                b = captionSeconds(times[2])
                if a >= 0 and b > a then cue = {startTime:a, endTime:b, text:""}
            end if
        else if cue <> invalid
            line = tags.ReplaceAll(line, "").Replace("&lt;","<").Replace("&gt;",">").Replace("&nbsp;"," ").Replace("&quot;",Chr(34)).Replace("&amp;","&").Trim()
            if line <> ""
                if cue.text = ""
                    cues.push(cue)
                else
                    cue.text = cue.text + nl
                end if
                cue.text = cue.text + line
            end if
        end if
    end for
    ' Usually in time order. Preserve file order for simultaneous lines.
    for i = 1 to cues.count()-1
        item = cues[i]
        j = i
        while j > 0
            if cues[j-1].startTime <= item.startTime then exit while
            cues[j] = cues[j-1]
            j = j-1
        end while
        cues[j] = item
    end for
    latest = 0
    for each item in cues
        if item.endTime > latest then latest = item.endTime
        item.latestEnd = latest
    end for
    return cues
end function

' Find the last started cue even after a seek, then collect overlapping dialogue.
function captionAt(cues as Object, t as Float) as String
    return captionWindow(cues,t).text
end function

' The displayed text stays valid until the next cue starts or an active cue
' ends. Keep only this window, even for an entire movie or after a long seek.
function captionWindow(cues as Object, t as Float) as Object
    lo = 0
    hi = cues.count()
    while lo < hi
        midIndex = Int((lo + hi) / 2)
        if cues[midIndex].startTime <= t
            lo = midIndex + 1
        else
            hi = midIndex
        end if
    end while
    text = ""
    boundary = 1.0e9
    if lo < cues.count() then boundary = cues[lo].startTime
    for i = lo - 1 to 0 step -1
        cue = cues[i]
        if cue.latestEnd <= t then exit for
        if t < cue.endTime and cue.endTime < boundary then boundary = cue.endTime
        if t < cue.endTime and text <> cue.text
            if text <> "" then text = Chr(10) + text
            text = cue.text + text
        end if
    end for
    return {text:text, untilTime:boundary}
end function
