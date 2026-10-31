function HeaderValue(headers as dynamic, name as string) as string
    if type(headers) <> "roAssociativeArray" then return ""
    for each key in headers
        if LCase(key) = LCase(name) then return SafeToString(headers[key], "")
    end for
    return ""
end function

function DiagnosticContentType(raw as string) as string
    value = LCase(raw)
    for each known in ["video/mp4", "video/mp2t", "video/x-matroska", "application/vnd.apple.mpegurl", "application/x-mpegurl", "text/html", "application/json", "application/octet-stream"]
        if Instr(1, value, known) = 1 then return known
    end for
    if value = "" then return "unknown"
    return "other"
end function

function ResolveStreamRedirect(base as string, location as string) as string
    location = location.Trim()
    if Left(LCase(location), 7) = "http://" or Left(LCase(location), 8) = "https://" then return location
    schemeEnd = Instr(1, base, "://")
    if schemeEnd = 0 then return ""
    if Left(location, 2) = "//" then return Left(base, schemeEnd) + location
    if Instr(1, location, ":") > 0 and Instr(1, location, "/") = 0 then return ""
    pathEnd = Len(base) + 1
    for each delimiter in ["?", "#"]
        index = Instr(1, base, delimiter)
        if index > 0 and index < pathEnd then pathEnd = index
    end for
    cleanBase = Left(base, pathEnd - 1)
    hostEnd = Instr(schemeEnd + 3, cleanBase, "/")
    origin = cleanBase
    basePath = "/"
    if hostEnd > 0 then
        origin = Left(cleanBase, hostEnd - 1)
        basePath = Mid(cleanBase, hostEnd)
    end if
    if location = "" then return base
    if Left(location, 1) = "?" then return origin + basePath + location
    if Left(location, 1) = "#" then return base
    target = location
    if Left(target, 1) <> "/" then
        slash = Len(basePath)
        while slash > 1
            if Mid(basePath, slash, 1) = "/" then exit while
            slash = slash - 1
        end while
        target = Left(basePath, slash) + location
    end if
    suffix = ""
    for each delimiter in ["?", "#"]
        index = Instr(1, target, delimiter)
        if index > 0 then
            suffix = Mid(target, index) + suffix
            target = Left(target, index - 1)
        end if
    end for
    parts = []
    for each part in target.Split("/")
        if part = ".." then
            if parts.Count() > 0 then parts.Pop()
        else if part <> "." and part <> "" then
            parts.Push(part)
        end if
    end for
    normalized = "/" + parts.Join("/")
    if Right(target, 1) = "/" and normalized <> "/" then normalized = normalized + "/"
    return origin + normalized + suffix
end function

' Diagnostic HEAD only, after native failure. Never GET/download a media body.
function InspectPlaybackEndpoint(url as string, timeoutMs = 2500 as integer) as object
    timer = PerfStart()
    result = {httpStatus: 0, redirectCount: 0, contentType: "unknown", rangeSupport: "unknown", contentLength: "unknown", headUnsupported: false}
    current = url
    for hop = 0 to 3
        remaining = timeoutMs
        if timer <> invalid then remaining = timeoutMs - timer.TotalMilliseconds()
        if remaining <= 0 then exit for
        response = PlaybackHeadRequest(current, remaining)
        result.httpStatus = response.httpStatus
        result.contentType = DiagnosticContentType(response.contentType)
        if response.acceptRanges = "bytes" then result.rangeSupport = "bytes"
        if CreateObject("roRegex", "^[0-9]{1,16}$", "").IsMatch(response.contentLength) then result.contentLength = response.contentLength
        if response.httpStatus = 405 or response.httpStatus = 501 then result.headUnsupported = true
        if response.httpStatus = 301 or response.httpStatus = 302 or response.httpStatus = 303 or response.httpStatus = 307 or response.httpStatus = 308 then
            if response.location = "" or hop = 3 then exit for
            current = ResolveStreamRedirect(current, response.location)
            if current = "" then exit for
            result.redirectCount = result.redirectCount + 1
        else
            exit for
        end if
    end for
    return result
end function

function PlaybackHeadRequest(url as string, timeoutMs as integer) as object
    result = {httpStatus: 0, contentType: "", acceptRanges: "", contentLength: "", location: ""}
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetMessagePort(port)
    transfer.SetUrl(url)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.InitClientCertificates()
    transfer.AddHeader("User-Agent", PlaybackUserAgent())
    if not transfer.AsyncHead() then return result
    event = wait(timeoutMs, port)
    if event = invalid then
        transfer.AsyncCancel()
        return result
    end if
    if type(event) <> "roUrlEvent" then return result
    result.httpStatus = event.GetResponseCode()
    headers = event.GetResponseHeaders()
    result.contentType = HeaderValue(headers, "content-type")
    result.location = HeaderValue(headers, "location")
    result.acceptRanges = HeaderValue(headers, "accept-ranges")
    result.contentLength = HeaderValue(headers, "content-length")
    return result
end function
