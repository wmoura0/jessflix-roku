' short_epg is optional. Missing/invalid times never produce invented schedules.
function DecodeEpgText(value as dynamic) as string
    text = SafeToString(value, "")
    if text = "" then return ""
    if Len(text) mod 4 <> 0 then return text
    if not CreateObject("roRegex", "^[A-Za-z0-9+/]+={0,2}$", "").IsMatch(text) then return text
    bytes = CreateObject("roByteArray")
    bytes.FromBase64String(text)
    if not EpgValidUtf8(bytes) then return text
    decoded = bytes.ToAsciiString()
    if decoded = "" then return text
    for i = 0 to bytes.Count() - 1
        if bytes[i] < 32 and bytes[i] <> 10 and bytes[i] <> 13 then return text
    end for
    return decoded
end function

' Some providers send plain words that also match the base64 alphabet ("News").
' Reject binary/invalid UTF-8 rather than replacing a readable title with garbage.
function EpgValidUtf8(bytes as object) as boolean
    i = 0
    while i < bytes.Count()
        first = bytes[i]
        extra = 0
        if first >= 194 and first <= 223 then
            extra = 1
        else if first >= 224 and first <= 239 then
            extra = 2
        else if first >= 240 and first <= 244 then
            extra = 3
        else if first >= 128 then
            return false
        end if
        if i + extra >= bytes.Count() then return false
        for j = 1 to extra
            if bytes[i + j] < 128 or bytes[i + j] > 191 then return false
        end for
        if extra > 0 then
            second = bytes[i + 1]
            if first = 224 and second < 160 then return false
            if first = 237 and second >= 160 then return false
            if first = 240 and second < 144 then return false
            if first = 244 and second >= 144 then return false
        end if
        i = i + extra + 1
    end while
    return true
end function

function ParseEpgTimestamp(rawTs as dynamic, rawDateStr = invalid as dynamic) as integer
    ts = SafeToInt(rawTs, 0)
    if ts > 100000 then return ts
    s = SafeToString(rawDateStr, "").Trim()
    if Len(s) >= 16 then
        iso = s.Replace(" ", "T")
        dt = CreateObject("roDateTime")
        if dt <> invalid then
            dt.FromISO8601String(iso)
            parsedSecs = dt.AsSeconds()
            if parsedSecs > 100000 then return parsedSecs
        end if
    end if
    return 0
end function

function ParseShortEpg(json as object) as object
    result = []
    if type(json) <> "roAssociativeArray" then return result
    rawListings = json.epg_listings
    entries = []
    if type(rawListings) = "roArray" then
        entries = rawListings
    else if type(rawListings) = "roAssociativeArray" then
        for each k in rawListings
            if type(rawListings[k]) = "roAssociativeArray" then entries.Push(rawListings[k])
        end for
    else
        return result
    end if
    for each entry in entries
        if type(entry) = "roAssociativeArray" then
            startTs = ParseEpgTimestamp(entry.start_timestamp, entry.start)
            stopRaw = entry.stop_timestamp
            if stopRaw = invalid or SafeToInt(stopRaw, 0) <= 0 then stopRaw = entry.end_timestamp
            endStr = entry.end
            if endStr = invalid or SafeToString(endStr, "") = "" then endStr = entry.stop
            stopTs = ParseEpgTimestamp(stopRaw, endStr)
            result.Push({
                title: DecodeEpgText(entry.title),
                start: startTs,
                finish: stopTs
            })
        end if
    end for
    return result
end function

function EpgWindow(startTime as integer, endTime as integer) as string
    if startTime <= 0 or endTime <= startTime then return "Horário indisponível"
    startDate = CreateObject("roDateTime")
    endDate = CreateObject("roDateTime")
    startDate.FromSeconds(startTime)
    endDate.FromSeconds(endTime)
    startDate.ToLocalTime()
    endDate.ToLocalTime()
    return EpgHourMinute(startDate) + " – " + EpgHourMinute(endDate)
end function

function EpgPresentation(entries as object, nowSeconds as integer) as object
    current = invalid
    upcoming = invalid
    for each entry in entries
        if entry.start > 0 and entry.finish > entry.start then
            if entry.start <= nowSeconds and entry.finish > nowSeconds then current = entry
            if entry.start > nowSeconds then
                if upcoming = invalid then
                    upcoming = entry
                else if entry.start < upcoming.start then
                    upcoming = entry
                end if
            end if
        end if
    end for
    result = {currentTitle: "Programação não informada", nextTitle: "Próximo programa indisponível", timeText: "Horário indisponível", progress: -1.0}
    if current <> invalid then
        result.currentTitle = current.title
        result.timeText = EpgWindow(current.start, current.finish)
        result.progress = (nowSeconds - current.start) / (current.finish - current.start)
    end if
    if upcoming <> invalid then result.nextTitle = upcoming.title + " • " + EpgWindow(upcoming.start, upcoming.finish)
    return result
end function

function EpgHourMinute(date as object) as string
    return Right("0" + date.GetHours().ToStr(), 2) + ":" + Right("0" + date.GetMinutes().ToStr(), 2)
end function


function EpgHasCurrentOrUpcoming(entries as dynamic, nowSeconds as integer) as boolean
    if entries = invalid or type(entries) <> "roArray" or entries.Count() = 0 then return false
    for each entry in entries
        if type(entry) = "roAssociativeArray" then
            if SafeToInt(entry.finish, 0) > nowSeconds then return true
        end if
    end for
    return false
end function

function EpgPrimaryRoot() as string
    if m.epgCacheRoot <> invalid and m.epgCacheRoot <> "" then return m.epgCacheRoot
    m.epgCacheRoot = "cachefs:/"
    return m.epgCacheRoot
end function

function EpgBuildCachePath(channelId as string, rootOverride = "" as string) as string
    cleanId = SafeToString(channelId, "").Trim()
    if cleanId = "" then return ""
    re = CreateObject("roRegex", "[^a-zA-Z0-9_\-]", "")
    safeKey = re.ReplaceAll(cleanId, "_")
    root = rootOverride
    if root = "" then root = EpgPrimaryRoot()
    return root + "jf_epg_" + safeKey + ".json"
end function

function GetChannelEpgCached(channelId as string) as dynamic
    roots = [EpgPrimaryRoot()]
    if roots[0] = "cachefs:/" then roots.Push("tmp:/")
    dt = CreateObject("roDateTime")
    nowSecs = dt.AsSeconds()
    for each root in roots
        cachePath = EpgBuildCachePath(channelId, root)
        if cachePath <> "" then
            ba = CreateObject("roByteArray")
            if ba <> invalid and ba.ReadFile(cachePath) then
                raw = ba.ToAsciiString()
                if raw <> invalid and Len(raw) > 0 then
                    obj = ParseJson(raw)
                    if obj <> invalid and type(obj) = "roAssociativeArray" and type(obj.listings) = "roArray" then
                        age = nowSecs - SafeToInt(obj.cachedAt, 0)
                        if age >= -5 then
                            if age < 0 then age = 0
                            if obj.listings.Count() > 0 and age <= 900 and (EpgHasCurrentOrUpcoming(obj.listings, nowSecs) or age <= 120) then
                                return obj.listings
                            else if obj.listings.Count() = 0 and age <= 300 then
                                return obj.listings
                            end if
                        end if
                    end if
                end if
            end if
        end if
    end for
    return invalid
end function

sub SaveChannelEpgCache(channelId as string, listings as object)
    cachePath = EpgBuildCachePath(channelId)
    if cachePath = "" or listings = invalid then return
    dt = CreateObject("roDateTime")
    cacheObj = { cachedAt: dt.AsSeconds(), listings: listings }
    ba = CreateObject("roByteArray")
    if ba <> invalid then
        ba.FromAsciiString(FormatJson(cacheObj))
        if not ba.WriteFile(cachePath) and Left(cachePath, 9) = "cachefs:/" then
            m.epgCacheRoot = "tmp:/"
            fallbackPath = EpgBuildCachePath(channelId, "tmp:/")
            if fallbackPath <> "" then ba.WriteFile(fallbackPath)
        end if
    end if
end sub