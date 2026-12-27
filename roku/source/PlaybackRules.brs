function playerClamp(value as Float, low as Float, high as Float) as Float
    if value < low then return low
    if value > high then return high
    return value
end function
function playerMarker(value as Dynamic) as Boolean
    return value <> invalid and (type(value) = "roInt" or type(value) = "Integer" or type(value) = "roFloat" or type(value) = "Float" or type(value) = "Double" or type(value) = "roDouble")
end function
function playerSkipState(info as Object, t as Float, d as Float, autoSkip as Boolean, cancelled as Boolean) as Object
    result = {kind:"", countdown:-1, fraction:0.0}
    if d <= 0 then return result
    if playerMarker(info.introStart) and playerMarker(info.introEnd)
        if info.introStart >= 0 and info.introEnd > info.introStart and info.introEnd < d and t >= info.introStart and t < info.introEnd - 0.25 then result.kind = "intro"
    end if
    if playerMarker(info.outroStart)
        if info.outroStart > 0 and info.outroStart < d and t >= info.outroStart and t < d - 0.25 and not cancelled
            result.kind = "outro"
            if autoSkip and info.hasNext
                deadline = playerClamp(info.outroStart + 5,0,d)
                result.countdown = Int(playerClamp(-Int(-(deadline-t)),0,5))
                result.fraction = playerClamp((t-info.outroStart)/(deadline-info.outroStart),0,1)
            end if
        end if
    end if
    return result
end function

' Follow the same left-to-right order as the visible controls.
function transportActions(info as Object) as Object
    actions = ["restart"]
    if info.qualities <> invalid
        if info.qualities.original <> invalid and info.qualities["1080"] <> invalid then actions.push("quality")
    end if
    if info.hasPrevious then actions.push("previous")
    actions.append(["rewind", "toggle", "forward"])
    if info.hasNext then actions.push("next")
    actions.append(["captions", "audio", "auto", "more"])
    return actions
end function

function scrubTarget(position as Float, delta as Float, duration as Float) as Float
    if duration <= 0 then return 0.0
    return playerClamp(position + delta, 0, duration - 0.1)
end function

' A stream can finish on a failed segment or seek. A positive playhead well
' before the credits is not a reason to start the next episode.
function playerEndedEarly(position as Dynamic, duration as Dynamic, outro as Dynamic) as Boolean
    if not playerMarker(position) then return false
    if position <= 0 then return false
    if playerMarker(outro)
        if outro > 0 then return position + 5 < outro
    end if
    if not playerMarker(duration) then return false
    return duration > 30 and position + 15 < duration
end function

' Some streams lose their playhead and duration on the final state change.
function playerStoppedClock(position as Dynamic, duration as Dynamic, lastTime as Dynamic, lastDuration as Dynamic) as Object
    t = 0.0
    d = 0.0
    if playerMarker(lastTime) then t = lastTime
    if playerMarker(lastDuration) then d = lastDuration
    if playerMarker(position)
        if position > 0 then t = position
    end if
    if playerMarker(duration)
        if duration > d then d = duration
    end if
    return {position:t, duration:d}
end function
