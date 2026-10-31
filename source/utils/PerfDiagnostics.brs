function PerfStart() as dynamic
    timer = CreateObject("roTimespan")
    if timer <> invalid then timer.Mark()
    return timer
end function

sub PerfEnd(eventName as string, timer as dynamic)
    if timer <> invalid then print "[JESSFLIX_LOG][" + eventName + "] ms=" + timer.TotalMilliseconds().ToStr()
end sub

sub LogNavKey(viewName as string, key as string)
    if key <> "up" and key <> "down" and key <> "left" and key <> "right" and key <> "back" and key <> "OK" and key <> "play" then return
    if m.navKeyClock = invalid then m.navKeyClock = PerfStart()
    if key = "back" or key = "OK" then
        print "[JESSFLIX_LOG][NAV_KEY] view=" + viewName + " key=" + key
    else if m.navKeyClock <> invalid then
        if m.navKeyClock.TotalMilliseconds() >= 1000 then
            print "[JESSFLIX_LOG][NAV_KEY] view=" + viewName + " key=" + key
            m.navKeyClock.Mark()
        end if
    end if
end sub

sub LogFocusChanged(viewName as string, itemId as string)
    if m.focusLogClock = invalid then
        m.focusLogClock = PerfStart()
    else if m.focusLogClock.TotalMilliseconds() < 1000 then
        return
    end if
    print "[JESSFLIX_LOG][FOCUS_CHANGED] view=" + viewName + " streamId=" + itemId
    if m.focusLogClock <> invalid then m.focusLogClock.Mark()
end sub
