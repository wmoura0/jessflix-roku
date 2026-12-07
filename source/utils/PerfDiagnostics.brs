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

' Scope keys may contain a normalized username. Log only opaque fingerprints.
sub CatalogStoreStaleTrace(reason as string, request as object, store as dynamic)
    requestScope = BuildM3uScopeKey("https://scope.invalid/" + SafeToString(request.scopeKey, "missing"))
    storeScope = "missing"
    storeRevision = -1
    if type(store) = "roAssociativeArray" then
        storeScope = BuildM3uScopeKey("https://scope.invalid/" + SafeToString(store.scopeKey, "missing"))
        storeRevision = SafeToInt(store.revision, -1)
    end if
    kind = "unknown"
    for each allowed in ["live", "movies", "series", "favorites"]
        if request.kind = allowed then kind = allowed
    end for
    category = SafeToString(request.categoryId, "all")
    if category <> "all" and category <> "favorites" then
        if Len(category) > 20 or not CreateObject("roRegex", "^[0-9]+$", "").IsMatch(category) then category = "opaque"
    end if
    mode = "unknown"
    for each allowed in ["build", "page", "personal", "search"]
        if request.mode = allowed then mode = allowed
    end for
    print "[JESSFLIX_LOG][CATALOG_STORE_STALE] reason=" + reason + " requestRevision=" + SafeToInt(request.revision, -1).ToStr() + " storeRevision=" + storeRevision.ToStr() + " requestScope=" + requestScope + " storeScope=" + storeScope + " mode=" + mode + " kind=" + kind + " category=" + category + " requestId=" + SafeToInt(request.requestId, 0).ToStr()
end sub
sub LogPerfMetric(metricName as string, durationMs as dynamic, extra = "" as string)
    msStr = "0"
    if durationMs <> invalid then msStr = durationMs.ToStr()
    extraStr = ""
    if extra <> "" then extraStr = " " + extra
    print "[PERF][" + metricName + "] ms=" + msStr + extraStr
end sub

function SampleRokuMemory() as object
    snap = {
        available: false,
        level: "unknown",
        usedBytes: 0,
        limitBytes: 0,
        usedMB: 0,
        limitMB: 0,
        usedPct: 0,
        model: "Roku"
    }
    dev = CreateObject("roDeviceInfo")
    if dev <> invalid then
        snap.model = dev.GetModel()
    end if
    mon = CreateObject("roAppMemoryMonitor")
    if mon <> invalid then
        snap.available = true
        usedB = mon.GetChannelMemoryUsage()
        limB = mon.GetMemoryLimitPercent()
        snap.usedBytes = usedB
        snap.usedMB = Int(usedB / 1048576)
        pct = Int(limB)
        if pct < 0 then pct = 0
        if pct > 100 then pct = 100
        snap.usedPct = pct
        if pct >= 85 then
            snap.level = "critical"
        else if pct >= 65 then
            snap.level = "warning"
        else
            snap.level = "normal"
        end if
    end if
    return snap
end function

sub LogMemorySnapshot(stage as string, extra = "" as string)
    snap = SampleRokuMemory()
    extraStr = ""
    if extra <> "" then extraStr = " " + extra
    print "[PERF][MEMORY] stage=" + stage + " model=" + snap.model + " level=" + snap.level + " usedMB=" + snap.usedMB.ToStr() + " usedPct=" + snap.usedPct.ToStr() + "%" + extraStr
end sub
