sub init()
    m.top.functionName = "probePlayback"
end sub

sub probePlayback()
    request = m.top.request
    if request = invalid then return
    result = InspectPlaybackEndpoint(request.url)
    result.sessionId = request.sessionId
    print "[JESSFLIX_LOG][PLAYBACK_HTTP] HTTP_STATUS=" + result.httpStatus.ToStr() + " REDIRECT_COUNT=" + result.redirectCount.ToStr() + " CONTENT_TYPE=" + result.contentType + " CONTENT_LENGTH=" + result.contentLength + " RANGE=" + result.rangeSupport
    m.top.response = result
end sub
