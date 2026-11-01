' =============================================================================
' VideoPlayerScreen.brs — Controlador do Player Nativo Roku (<Video>)
' Gerencia estados (buffering, playing, paused, finished, error), retomada de
' posição inicial, salvamento periódico a cada 15s e limpeza completa ao sair.
' NUNCA substitui streams reais por vídeos demonstrativos silenciosamente.
' =============================================================================
sub init()
    m.rokuVideo = m.top.findNode("rokuVideo")
    m.previewOverlay=m.top.findNode("previewOverlay")
    m.previewChannelLabel=m.top.findNode("previewChannelLabel")
    m.osdOverlay = m.top.findNode("osdOverlay")
    m.osdTitleLabel = m.top.findNode("osdTitleLabel")
    m.osdSubtitleLabel = m.top.findNode("osdSubtitleLabel")
    m.osdTimeLabel = m.top.findNode("osdTimeLabel")

    m.errorOverlay = m.top.findNode("errorOverlay")
    m.errorFocusCatcher = m.top.findNode("errorFocusCatcher")
    m.errorHeaderLabel = m.top.findNode("errorHeaderLabel")
    m.errorMessageLabel = m.top.findNode("errorMessageLabel")
    m.btnRetryStream = m.top.findNode("btnRetryStream")
    m.btnExitPlayer = m.top.findNode("btnExitPlayer")

    m.osdHideTimer = m.top.findNode("osdHideTimer")
    m.progressSaveTimer = m.top.findNode("progressSaveTimer")
    m.openWatchdogTimer = m.top.findNode("openWatchdogTimer")

    m.rokuVideo.observeField("state", "onVideoStateChanged")
    m.rokuVideo.observeField("position", "onVideoPositionChanged")
    m.rokuVideo.observeField("duration", "onVideoDurationChanged")

    m.osdHideTimer.observeField("fire", "onOsdHideTimerFired")
    m.progressSaveTimer.observeField("fire", "onPeriodicSaveTimerFired")
    m.openWatchdogTimer.observeField("fire", "onOpenWatchdogFired")

    m.currentRequest = invalid
    m.lastSavedPosition = -1
    m.lastSavedDuration = -1
    agent = CreateObject("roHttpAgent")
    if agent <> invalid then
        agent.SetCertificatesFile("common:/certs/ca-bundle.crt")
        agent.InitClientCertificates()
        m.rokuVideo.setHttpAgent(agent)
    end if
    m.candidates = []
    m.candidateIndex = 0
    m.currentPositionSecs = 0
    m.currentDurationSecs = 0
    m.hasStartedPlaying = false
    m.errorFocusIndex = 0
end sub

function normalizeRokuStreamFormat(rawFmt as string, streamUrl as string, isLive as boolean) as string
    fLower = LCase(SafeToString(rawFmt, ""))
    uLower = LCase(SafeToString(streamUrl, ""))

    if fLower = "hls" or fLower = "m3u8" then return "hls"
    if fLower = "mkv" then return "mkv"
    if fLower = "ts" then return "ts"
    if fLower = "mp4" or fLower = "m4v" or fLower = "mov" or fLower = "avi" then return "mp4"

    if Instr(1, uLower, ".m3u8") > 0 then return "hls"
    if Instr(1, uLower, ".mkv") > 0 then return "mkv"
    if Instr(1, uLower, ".mp4") > 0 or Instr(1, uLower, ".m4v") > 0 then return "mp4"
    if Instr(1, uLower, ".ts") > 0 then return "ts"

    if isLive then return "hls"
    return "mp4"
end function

sub onPlaybackRequestChanged()
    nextRequest = m.top.playbackRequest
    if nextRequest = invalid then return
    stopAndCleanVideo() ' Save using the previous request, never the newly assigned field.
    m.resumeApplied = false
    m.playbackActive = true
    m.currentRequest = nextRequest
    req = m.currentRequest
    m.lastSavedPosition = -1
    m.lastSavedDuration = -1
    m.currentPositionSecs = 0
    m.currentDurationSecs = 0

    title = SafeToString(req.title, "Reproduzindo no JessFlix")
    itemType = NormalizeMediaTypeKey(SafeToString(req.itemType, SafeToString(req.contentType, "movie")))
    isLive = (itemType = "live")

    m.osdTitleLabel.text = title
    if m.previewChannelLabel<>invalid then m.previewChannelLabel.text=title
    m.osdSubtitleLabel.text = "Conectando ao stream..."
    if isLive then
        m.osdTimeLabel.text = "AO VIVO"
    else
        m.osdTimeLabel.text = "00:00 / --:--"
    end if

    m.errorOverlay.visible = false
    m.osdOverlay.visible = not m.top.previewMode

    m.candidates = normalizeCandidatesList(req.candidates, req.streamUrl, req.streamFormat, isLive)
    m.candidateIndex = 0

    if m.candidates.Count() = 0 then
        showMissingUrlError()
        return
    end if

    startCandidateStream(m.candidateIndex)
end sub

sub showMissingUrlError()
    if m.top.previewMode then
        m.top.previewStatus = {id: SafeToString(m.currentRequest.id, ""), state: "error"}
        return
    end if
    m.rokuVideo.control = "stop"
    m.errorOverlay.visible = true
    m.errorFocusIndex = 1
    updateErrorModalFocus()
    m.errorHeaderLabel.text = "Endereço de stream indisponível"
    m.errorMessageLabel.text = "Este item não possui uma URL HTTP/HTTPS válida configurada na lista atual. Verifique sua lista M3U ou selecione outro conteúdo."
    if m.errorFocusCatcher <> invalid then
        m.errorFocusCatcher.setFocus(true)
    else
        m.top.setFocus(true)
    end if
end sub

function normalizeCandidatesList(rawCandidates as dynamic, fallbackUrl as dynamic, fallbackFormat as dynamic, isLive as boolean) as object
    normalized = []
    if rawCandidates <> invalid and type(rawCandidates) = "roArray" then
        for each item in rawCandidates
            if type(item) = "roAssociativeArray" and item.url <> invalid and item.url <> "" then
                cUrl = SafeToString(item.url, "")
                cLive = (item.isLive = true or isLive)
                cFmt = normalizeRokuStreamFormat(SafeToString(item.streamFormat, ""), cUrl, cLive)
                normalized.Push({
                    url: cUrl,
                    streamFormat: cFmt,
                    isLive: cLive
                })
            else if (type(item) = "roString" or type(item) = "String") and item <> "" then
                cFmt2 = normalizeRokuStreamFormat("", item, isLive)
                normalized.Push({
                    url: item,
                    streamFormat: cFmt2,
                    isLive: isLive
                })
            end if
        end for
    end if

    if normalized.Count() = 0 then
        sUrl = SafeToString(fallbackUrl, "")
        if sUrl <> "" then
            fmt = normalizeRokuStreamFormat(SafeToString(fallbackFormat, ""), sUrl, isLive)
            normalized = BuildM3uPlaybackCandidates(sUrl, fmt, isLive)
        end if
    end if

    return normalized
end function

sub startCandidateStream(index as integer)
    if index < 0 or index >= m.candidates.Count() then
        showMissingUrlError()
        return
    end if

    cand = m.candidates[index]
    req = m.currentRequest

    content = CreateObject("roSGNode", "ContentNode")
    content.url = cand.url
    content.title = SafeToString(req.title, "JessFlix")
    content.streamFormat = normalizeRokuStreamFormat(SafeToString(cand.streamFormat, "hls"), cand.url, (cand.isLive = true))
    content.live = (cand.isLive = true)

    ' Define User-Agent compatível para servidores de streaming M3U/IPTV
    content.HttpHeaders = ["User-Agent: " + PlaybackUserAgent(SafeToString(req.itemType, "movie"))]
    content.HttpCertificatesFile = "common:/certs/ca-bundle.crt"
    content.HttpSendClientCertificates = true

    initialPos = SafeToInt(req.initialPositionSecs, 0)
    if not content.live and initialPos >= 10 then
        content.PlayStart = initialPos
        m.osdSubtitleLabel.text = "Retomando em " + FormatDurationSeconds(initialPos) + " (" + UCase(content.streamFormat) + ")..."
    else
        m.osdSubtitleLabel.text = "Iniciando transmissão (" + UCase(content.streamFormat) + ")..."
    end if

    m.hasStartedPlaying = false
    m.rokuVideo.content = content
    print "[JESSFLIX_LOG][PLAYBACK_REQUEST] session=" + SafeToInt(req.sessionId, 0).ToStr() + " PLAYBACK_TYPE=" + SafeToString(req.itemType, "") + " CONTAINER=" + content.streamFormat + " STREAM_ID=" + SafeToString(req.id, "")
    if m.top.previewMode then print "[JESSFLIX_LOG][PREVIEW_REQUEST] streamId=" + SafeToString(req.id, "")
    m.rokuVideo.control = "play"
    if not m.top.previewMode then m.rokuVideo.setFocus(true)

    m.openWatchdogTimer.control = "start"
    m.progressSaveTimer.control = "start"
end sub

sub onVideoStateChanged()
    if m.currentRequest = invalid then return
    if m.top.visible = false or m.playbackActive = false then return
    state = m.rokuVideo.state
    print "[JESSFLIX_LOG][VIDEO_STATE] playbackGeneration=" + SafeToInt(m.currentRequest.sessionId, 0).ToStr() + " navigationGeneration=" + SafeToInt(m.currentRequest.navigationGeneration, 0).ToStr() + " state=" + state
    if m.top.previewMode then
        req = m.currentRequest
        if req <> invalid then m.top.previewStatus = {id: SafeToString(req.id, ""), state: state}
        m.osdOverlay.visible = false
        m.errorOverlay.visible = false
        if state = "playing" then
            print "[JESSFLIX_LOG][PREVIEW_STARTED]"
            m.hasStartedPlaying = true
            m.openWatchdogTimer.control = "stop"
        else if state = "error" or state = "finished" then
            m.openWatchdogTimer.control = "stop"
            m.rokuVideo.control = "stop"
            if state = "error" then handlePlaybackError()
        end if
        return
    end if
    if state = "buffering" then
        m.osdOverlay.visible = true
        m.osdSubtitleLabel.text = "Carregando buffer de vídeo..."
    else if state = "playing" then
        print "[JESSFLIX_LOG][PLAYBACK_STARTED] session=" + SafeToInt(m.currentRequest.sessionId, 0).ToStr()
        m.hasStartedPlaying = true
        m.openWatchdogTimer.control = "stop"
        if m.resumeApplied <> true then
            position = SafeToInt(m.currentRequest.initialPositionSecs, 0)
            if position >= 10 and NormalizeMediaTypeKey(SafeToString(m.currentRequest.itemType, "live")) <> "live" then
                m.rokuVideo.seek = position
                print "[JESSFLIX_LOG][PLAYBACK_RESUME] position=" + position.ToStr()
            end if
            m.resumeApplied = true
        end if
        m.osdSubtitleLabel.text = "Reproduzindo • [Setas/Play] Controles • [Voltar] Sair"
        m.osdHideTimer.control = "start"
    else if state = "paused" then
        m.osdOverlay.visible = true
        m.osdSubtitleLabel.text = "Pausado"
        saveCurrentPlaybackProgress()
    else if state = "finished" then
        if m.currentDurationSecs > 0 then
            m.currentPositionSecs = m.currentDurationSecs
        end if
        saveCurrentPlaybackProgress()

        req = m.currentRequest
        if req <> invalid and req.nextEpisode <> invalid then
            m.top.nextEpisodeRequest = {previousSessionId: req.sessionId, episode: req.nextEpisode, request: req}
        else
            closePlayerSafely()
        end if
    else if state = "error" then
        m.openWatchdogTimer.control = "stop"
        handlePlaybackError()
    end if
end sub

sub handlePlaybackError()
    if m.currentRequest = invalid then return
    errCode = m.rokuVideo.errorCode
    errMsg = SanitizePlaybackMessage(SafeToString(m.rokuVideo.errorMsg, "Falha de decodificação ou conexão."), m.currentRequest)
    print "[JESSFLIX_LOG][PLAYBACK_ERROR] PLAYBACK_ERROR_CODE=" + errCode.ToStr() + " PLAYBACK_ERROR_MESSAGE=" + errMsg
    if m.top.previewMode then
        m.rokuVideo.control = "stop"
        m.errorOverlay.visible = false
        m.top.previewStatus = {id: SafeToString(m.currentRequest.id, ""), state: "error"}
        return
    end if
    if m.candidateIndex >= 0 and m.candidateIndex < m.candidates.Count() then
        m.top.diagnosticRequest = {sessionId: m.currentRequest.sessionId, url: m.candidates[m.candidateIndex].url}
    end if

    if m.candidateIndex + 1 < m.candidates.Count() then
        m.candidateIndex = m.candidateIndex + 1
        m.osdOverlay.visible = true
        m.osdSubtitleLabel.text = "Tentando formato alternativo (" + (m.candidateIndex + 1).ToStr() + "/" + m.candidates.Count().ToStr() + ")..."
        startCandidateStream(m.candidateIndex)
        return
    end if

    m.rokuVideo.control = "stop"
    m.errorOverlay.visible = true
    m.errorFocusIndex = 0
    updateErrorModalFocus()

    fmt = "STREAM"
    if m.candidateIndex >= 0 and m.candidateIndex < m.candidates.Count() then
        cand = m.candidates[m.candidateIndex]
        fmt = UCase(SafeToString(cand.streamFormat, "STREAM"))
    end if
    m.errorHeaderLabel.text = "Não foi possível reproduzir esta transmissão"
    m.errorMessageLabel.text = "O reprodutor nativo da Roku TV reportou falha ao abrir o fluxo (" + fmt + ", código " + errCode.ToStr() + "): " + errMsg + Chr(10) + Chr(10) + "Verifique se o canal/filme está online no servidor da sua lista ou se o codec é compatível com o hardware da TV (H.264/HEVC + AAC)."
    if m.errorFocusCatcher <> invalid then
        m.errorFocusCatcher.setFocus(true)
    else
        m.top.setFocus(true)
    end if
end sub

sub onOpenWatchdogFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=VideoPlayerScreen callback=onOpenWatchdogFired"
    if m.top.visible = false or m.playbackActive = false then return
    if not m.hasStartedPlaying and m.rokuVideo.state <> "playing" then
        handlePlaybackError()
    end if
end sub

sub onVideoPositionChanged()
    if m.top.visible = false or m.playbackActive = false then return
    posSecs = int(m.rokuVideo.position)
    if posSecs > 0 then
        m.currentPositionSecs = posSecs
        updateTimeLabel()
    end if
end sub

sub onVideoDurationChanged()
    if m.top.visible = false or m.playbackActive = false then return
    durSecs = int(m.rokuVideo.duration)
    if durSecs > 0 then
        m.currentDurationSecs = durSecs
        updateTimeLabel()
    end if
end sub

sub updateTimeLabel()
    req = m.currentRequest
    normT = "movie"
    if req <> invalid then normT = NormalizeMediaTypeKey(SafeToString(req.itemType, "movie"))
    if normT = "live" then
        m.osdTimeLabel.text = "AO VIVO • " + FormatDurationSeconds(m.currentPositionSecs)
    else
        m.osdTimeLabel.text = FormatDurationSeconds(m.currentPositionSecs) + " / " + FormatDurationSeconds(m.currentDurationSecs)
    end if
end sub

sub onOsdHideTimerFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=VideoPlayerScreen callback=onOsdHideTimerFired"
    if m.playbackActive = false or not m.top.visible then return
    if m.rokuVideo.state = "playing" then
        m.osdOverlay.visible = false
    end if
end sub

sub onPeriodicSaveTimerFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=VideoPlayerScreen callback=onPeriodicSaveTimerFired"
    if m.top.visible = false or m.playbackActive = false then return
    if m.rokuVideo.state = "playing" then
        saveCurrentPlaybackProgress()
    end if
end sub

sub saveCurrentPlaybackProgress()
    req = m.currentRequest
    if req = invalid then return
    itemType = NormalizeMediaTypeKey(SafeToString(req.itemType, SafeToString(req.contentType, "movie")))
    if itemType = "live" then return

    if m.currentDurationSecs > 0 and m.currentPositionSecs >= 10 then
        if m.lastSavedPosition = m.currentPositionSecs and m.lastSavedDuration = m.currentDurationSecs then return
        m.lastSavedPosition = m.currentPositionSecs
        m.lastSavedDuration = m.currentDurationSecs
        print "[JESSFLIX_LOG][PLAYBACK_PROGRESS_SAVE] session=" + SafeToInt(req.sessionId, 0).ToStr() + " position=" + m.currentPositionSecs.ToStr() + " duration=" + m.currentDurationSecs.ToStr()
        m.top.progressReport = {
            sessionId: req.sessionId,
            scopeKey: m.top.scopeKey,
            item: req,
            positionSecs: m.currentPositionSecs,
            durationSecs: m.currentDurationSecs
        }
    end if
end sub

sub stopAndCleanVideo()
    m.playbackActive = false
    m.openWatchdogTimer.control = "stop"
    m.progressSaveTimer.control = "stop"
    m.osdHideTimer.control = "stop"
    saveCurrentPlaybackProgress()
    if m.top.previewMode then print "[JESSFLIX_LOG][PREVIEW_STOPPED]"
    m.rokuVideo.control = "stop"
    m.rokuVideo.content = invalid
end sub

sub closePlayerSafely()
    stopAndCleanVideo()
    if m.currentRequest <> invalid then m.top.closedSessionId = SafeToInt(m.currentRequest.sessionId, 0)
    m.top.playerClosed = true
end sub

sub updateErrorModalFocus()
    m.btnRetryStream.isFocused = (m.errorFocusIndex = 0)
    m.btnExitPlayer.isFocused = (m.errorFocusIndex = 1)
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    LogNavKey("player", key)

    if m.errorOverlay.visible then
        if key = "left" then
            m.errorFocusIndex = 0
            updateErrorModalFocus()
            return true
        else if key = "right" then
            m.errorFocusIndex = 1
            updateErrorModalFocus()
            return true
        else if key = "back" then
            closePlayerSafely()
            return true
        else if key = "OK" or key = "play" then
            if m.errorFocusIndex = 0 and m.candidates.Count() > 0 then
                m.errorOverlay.visible = false
                m.candidateIndex = 0
                startCandidateStream(0)
            else
                closePlayerSafely()
            end if
            return true
        end if
        return true
    end if

    if key = "back" then
        closePlayerSafely()
        return true
    else if key = "OK" or key = "up" or key = "down" then
        m.osdOverlay.visible = true
        m.osdHideTimer.control = "start"
        return false
    end if

    return false
end function

' A single Video node is resized; promotion never creates a second decoder.
sub onPreviewModeChanged()
    if m.rokuVideo = invalid then return
    m.osdOverlay.visible = false
    m.errorOverlay.visible = false
    if m.previewOverlay<>invalid then m.previewOverlay.visible=m.top.previewMode
    if m.top.previewMode then
        m.rokuVideo.translation = [1120, 155]
        m.rokuVideo.width = 765
        m.rokuVideo.height = 420
        m.rokuVideo.enableUI = false
    else
        m.rokuVideo.translation = [0, 0]
        m.rokuVideo.width = 1920
        m.rokuVideo.height = 1080
        m.rokuVideo.enableUI = true
    end if
end sub

sub stopPlayback()
    stopAndCleanVideo()
end sub

sub restorePlayerFocus()
    if m.errorOverlay.visible then
        m.errorFocusCatcher.setFocus(true)
    else
        m.rokuVideo.setFocus(true)
    end if
end sub

sub onProbeResultChanged()
    result = m.top.probeResult
    if result = invalid or m.currentRequest = invalid then return
    if SafeToInt(result.sessionId, -1) <> SafeToInt(m.currentRequest.sessionId, 0) then return
    if not m.top.visible then return
    if m.errorOverlay.visible then
        m.errorMessageLabel.text = m.errorMessageLabel.text + Chr(10) + "Diagnóstico HEAD: HTTP " + result.httpStatus.ToStr() + " • " + result.contentType + " • redirecionamentos " + result.redirectCount.ToStr()
    end if
end sub
