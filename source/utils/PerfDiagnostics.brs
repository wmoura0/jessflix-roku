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
    reqHash = BuildM3uScopeKey("https://scope.local/" + SafeToString(request.scopeKey, "missing"))
    requestScope = "scope_" + Right(reqHash, 8)
    storeScope = "missing"
    storeRevision = -1
    if type(store) = "roAssociativeArray" then
        stHash = BuildM3uScopeKey("https://scope.local/" + SafeToString(store.scopeKey, "missing"))
        storeScope = "scope_" + Right(stHash, 8)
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
        usedBytes: -1,
        limitBytes: -1,
        usedKB: -1,
        availableKB: -1,
        limitKB: -1,
        usedMB: -1,
        availableMB: -1,
        limitMB: -1,
        usedPct: -1,
        model: "Roku"
    }
    try
        dev = CreateObject("roDeviceInfo")
        if dev <> invalid then
            snap.model = dev.GetModel()
        end if
    catch e
    end try

    mon = invalid
    try
        mon = CreateObject("roAppMemoryMonitor")
    catch e
        mon = invalid
    end try

    if mon <> invalid then
        try
            pctRaw = mon.GetMemoryLimitPercent()
            if pctRaw <> invalid then
                pct = Int(pctRaw)
                if pct < 0 then pct = 0
                if pct > 100 then pct = 100
                snap.available = true
                snap.usedPct = pct
                if pct >= 85 then
                    snap.level = "critical"
                else if pct >= 65 then
                    snap.level = "warning"
                else
                    snap.level = "normal"
                end if
            end if
        catch e
        end try

        ' Roku OS 12.5+ only: GetChannelAvailableMemory() returns KB
        try
            availKB = mon.GetChannelAvailableMemory()
            if availKB <> invalid and Int(availKB) >= 0 then
                snap.available = true
                snap.availableKB = Int(availKB)
                snap.availableMB = Int(snap.availableKB / 1024)
            end if
        catch e
        end try

        ' Roku OS 13.0+ only: GetChannelMemoryLimit() returns {channelMemoryLimit, ...} in KB
        try
            limInfo = mon.GetChannelMemoryLimit()
            if type(limInfo) = "roAssociativeArray" then
                limKB = -1
                if limInfo.channelMemoryLimit <> invalid then
                    limKB = Int(limInfo.channelMemoryLimit)
                else if limInfo.memoryLimit <> invalid then
                    limKB = Int(limInfo.memoryLimit)
                end if
                if limKB > 0 then
                    snap.limitKB = limKB
                    snap.limitMB = Int(limKB / 1024)
                    snap.limitBytes = limKB * 1024
                    if snap.availableKB >= 0 and snap.availableKB <= limKB then
                        snap.usedKB = limKB - snap.availableKB
                        snap.usedMB = Int(snap.usedKB / 1024)
                        snap.usedBytes = snap.usedKB * 1024
                    end if
                end if
            end if
        catch e
        end try
    end if
    return snap
end function

sub LogMemorySnapshot(stage as string, extra = "" as string)
    snap = SampleRokuMemory()
    extraStr = ""
    if extra <> "" then extraStr = " " + extra
    pctStr = "na"
    if snap.usedPct >= 0 then pctStr = snap.usedPct.ToStr() + "%"
    availStr = "na"
    if snap.availableKB >= 0 then availStr = snap.availableKB.ToStr() + "KB"
    usedStr = "na"
    if snap.usedKB >= 0 then usedStr = snap.usedKB.ToStr() + "KB"
    print "[PERF][MEMORY] stage=" + stage + " model=" + snap.model + " level=" + snap.level + " usedPct=" + pctStr + " avail=" + availStr + " used=" + usedStr + extraStr
end sub

function GetInstalledAppVersion(fallback = "3.2.3" as string) as string
    appInfo = CreateObject("roAppInfo")
    if appInfo <> invalid then
        rawVer = appInfo.GetVersion()
        if rawVer <> invalid then
            cleanVer = rawVer.Trim()
            if cleanVer <> "" and cleanVer <> "0.0.0" and cleanVer <> "0.0" then
                parts = cleanVer.Split(".")
                if parts.Count() >= 3 then
                    return parts[0] + "." + parts[1] + "." + parts[2]
                end if
                return cleanVer
            end if
        end if
    end if
    return fallback
end function
