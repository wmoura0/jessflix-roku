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

' Log only numeric provider category IDs or known synthetic selectors, never names/URLs.
sub CategoryTrace(eventName as string, kind as string, category as string, count = -1 as integer, requestId = 0 as integer)
    safeKind = "unknown"
    for each allowed in ["live", "movies", "series", "favorites"]
        if kind = allowed then safeKind = kind
    end for
    safeCategory = "opaque"
    if category = "all" or category = "favorites" then safeCategory = category
    if Len(category) <= 20 and Len(category) > 0 then
        numeric = CreateObject("roRegex", "^[0-9]+$", "")
        if numeric.IsMatch(category) then safeCategory = category
    end if
    print "[JESSFLIX_LOG][" + eventName + "] section=" + safeKind + " category=" + safeCategory + " count=" + count.ToStr() + " requestId=" + requestId.ToStr()
end sub
