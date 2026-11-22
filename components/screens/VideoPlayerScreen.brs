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
    m.reconnectTimer = m.top.findNode("reconnectTimer")
    if m.reconnectTimer <> invalid then m.reconnectTimer.observeField("fire", "onReconnectTimerFired")

    m.reconnectPending = false
    m.reconnectSessionId = 0
    m.liveReconnectAttempts = 0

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

    m.nextEpisodeOverlay = m.top.findNode("nextEpisodeOverlay")
    m.nextEpCountdownLabel = m.top.findNode("nextEpisodeCountdownLabel")
    m.nextEpTitleLabel = m.top.findNode("nextEpisodeTitleLabel")
    m.btnWatchNow = m.top.findNode("btnWatchNow")
    m.btnCancelNextEp = m.top.findNode("btnCancelNextEp")
    m.nextEpisodeTimer = m.top.findNode("nextEpisodeTimer")
    if m.nextEpisodeTimer <> invalid then m.nextEpisodeTimer.observeField("fire", "onNextEpisodeTimerFired")

    m.zappingOverlay = m.top.findNode("zappingOverlay")
    m.zappingNumberLabel = m.top.findNode("zappingNumberLabel")
    m.zappingNameLabel = m.top.findNode("zappingNameLabel")
    m.zappingEpgLabel = m.top.findNode("zappingEpgLabel")
    m.zappingStatusLabel = m.top.findNode("zappingStatusLabel")
    m.zappingHideTimer = m.top.findNode("zappingHideTimer")
    if m.zappingHideTimer <> invalid then m.zappingHideTimer.observeField("fire", "onZappingHideTimerFired")

    m.nextEpisodeOverlayVisible = false
    m.nextEpisodeDismissed = false
    m.nextEpisodeCountdown = 10
    m.nextEpisodeFocusIdx = 0
    m.autoPlayNextEpisode = true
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
    if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
    m.reconnectPending = false
    m.liveReconnectAttempts = 0
    m.resumeApplied = false
    m.playbackActive = true
    m.currentRequest = nextRequest
        m.videoLoadClock = PerfStart()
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
    ' Liberação limpa de recursos anteriores antes de iniciar novo stream
    m.rokuVideo.control = "stop"
    m.rokuVideo.content = invalid
    m.rokuVideo.content = content

    dt = CreateObject("roDateTime")
    nowSecs = dt.AsSeconds()
    if cand.isLive = true then
        m.liveSessionStartSecs = nowSecs
        ' m.liveReconnectAttempts is preserved across backoff retries and reset only after confirmed playback
        appInfo = CreateObject("roAppInfo")
        print "[LIVE][PLAY_START] streamId=" + SafeToString(req.id, "") + " format=" + content.streamFormat + " preview=" + m.top.previewMode.ToStr()
        print "[LIVE][SESSION_AGE] seconds=0"
        print "[LIVE][MEMORY] appVersion=" + appInfo.GetVersion()
    end if

    print "[PLAYER][SOURCE_SELECTED] format=" + content.streamFormat + " candidateIndex=" + index.ToStr() + " total=" + m.candidates.Count().ToStr() + " target=" + SanitizeUrl(cand.url)
    print "[JESSFLIX_LOG][PLAYBACK_REQUEST] session=" + SafeToInt(req.sessionId, 0).ToStr() + " PLAYBACK_TYPE=" + SafeToString(req.itemType, "") + " CONTAINER=" + content.streamFormat + " STREAM_ID=" + SafeToString(req.id, "")
    if m.top.previewMode then print "[JESSFLIX_LOG][PREVIEW_REQUEST] streamId=" + SafeToString(req.id, "")
    m.rokuVideo.control = "play"
    if not m.top.previewMode then m.rokuVideo.setFocus(true)

    m.openWatchdogTimer.control = "start"
    m.progressSaveTimer.control = "start"
end sub

sub onVideoStateChanged()
    if m.currentRequest = invalid then return
    if m.reconnectPending = true then return
    if m.top.visible = false or m.playbackActive = false then return
    state = m.rokuVideo.state
    isLiveItem = (m.currentRequest <> invalid and (m.currentRequest.itemType = "live" or m.currentRequest.contentType = "live"))
    if isLiveItem then
        dt = CreateObject("roDateTime")
        sessionAge = 0
        if m.liveSessionStartSecs > 0 then sessionAge = dt.AsSeconds() - m.liveSessionStartSecs
        print "[LIVE][PLAY_STATE] state=" + state + " sessionAge=" + sessionAge.ToStr() + "s"
    end if
    print "[PLAYER][STATE_CHANGE] state=" + state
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
            if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
            m.reconnectPending = false
            if m.liveReconnectAttempts > 0 then
                print "[LIVE][RECONNECT_RESULT] success=true session=" + SafeToInt(m.currentRequest.sessionId, 0).ToStr()
            end if
            m.liveReconnectAttempts = 0
        else if state = "error" or state = "finished" then
            m.openWatchdogTimer.control = "stop"
            if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
            m.reconnectPending = false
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
        if m.liveReconnectAttempts > 0 then
            print "[LIVE][RECONNECT_RESULT] success=true session=" + SafeToInt(m.currentRequest.sessionId, 0).ToStr()
        end if
        m.liveReconnectAttempts = 0
        if m.videoLoadClock <> invalid then
            print "[PERF][VIDEO_START] ms=" + m.videoLoadClock.TotalMilliseconds().ToStr()
            m.videoLoadClock = invalid
        end if
        if m.resumeApplied <> true then
            position = SafeToInt(m.currentRequest.initialPositionSecs, 0)
            dur = 0
            if m.rokuVideo <> invalid and m.rokuVideo.duration <> invalid then dur = SafeToInt(m.rokuVideo.duration, 0)
            if dur = 0 and m.currentRequest <> invalid and m.currentRequest.durationSecs <> invalid then
                dur = SafeToInt(m.currentRequest.durationSecs, 0)
            end if
            isValidResume = (position >= 10)
            if dur > 30 and position >= (dur - 15) then
                isValidResume = false
                print "[PLAYER][RESUME_NEAR_END_RESET] position=" + position.ToStr() + " duration=" + dur.ToStr() + " - reiniciando do início"
            end if
            if isValidResume and NormalizeMediaTypeKey(SafeToString(m.currentRequest.itemType, "live")) <> "live" then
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
    if m.reconnectPending = true then return
    errCode = m.rokuVideo.errorCode
    errMsg = SanitizePlaybackMessage(SafeToString(m.rokuVideo.errorMsg, "Falha de decodificação ou conexão."), m.currentRequest)
    isLive = (m.currentRequest.itemType = "live" or m.currentRequest.contentType = "live")
    if isLive then
        dt = CreateObject("roDateTime")
        sessionAge = 0
        if m.liveSessionStartSecs > 0 then sessionAge = dt.AsSeconds() - m.liveSessionStartSecs
        errCat = "NETWORK_OR_TIMEOUT"
        if errCode = -3 or errCode = -5 then errCat = "DECODER_FORMAT"
        print "[LIVE][PLAY_ERROR] code=" + errCode.ToStr() + " category=" + errCat
        print "[LIVE][ERROR_CODE] " + errCode.ToStr()
        print "[LIVE][ERROR_CATEGORY] " + errCat
        print "[LIVE][SESSION_AGE] " + sessionAge.ToStr() + "s"

        ' Tentativa de reconexão automática assíncrona com backoff real (até 3 tentativas: 1s, 2s, 4s)
        if m.liveReconnectAttempts < 3 and m.candidates.Count() > 0 then
            m.liveReconnectAttempts = m.liveReconnectAttempts + 1
            backoffDelays = [1, 2, 4]
            delaySecs = 1
            if m.liveReconnectAttempts <= backoffDelays.Count() then
                delaySecs = backoffDelays[m.liveReconnectAttempts - 1]
            end if
                        backoffSeconds = delaySecs
            print "[LIVE][RECONNECT_ATTEMPT] attempt=" + m.liveReconnectAttempts.ToStr() + "/3 delaySecs=" + backoffSeconds.ToStr()
            print "[LIVE][RECONNECT_SCHEDULED] attempt=" + m.liveReconnectAttempts.ToStr() + "/3 delaySecs=" + backoffSeconds.ToStr() + " session=" + SafeToInt(m.currentRequest.sessionId, 0).ToStr()
            m.rokuVideo.control = "stop"
            m.rokuVideo.content = invalid
            m.reconnectPending = true
            m.reconnectSessionId = SafeToInt(m.currentRequest.sessionId, 0)
            if not m.top.previewMode then
                m.osdOverlay.visible = true
                m.osdSubtitleLabel.text = "Sinal instável. Reconectando em " + delaySecs.ToStr() + "s (tentativa " + m.liveReconnectAttempts.ToStr() + "/3)..."
            end if
            if m.reconnectTimer <> invalid then
                m.reconnectTimer.duration = backoffSeconds
                m.reconnectTimer.control = "start"
            else
                startCandidateStream(m.candidateIndex)
            end if
            return
        end if
    end if

    if m.liveReconnectAttempts >= 3 then
        print "[LIVE][RECONNECT_RESULT] exhausted=true session=" + SafeToInt(m.currentRequest.sessionId, 0).ToStr()
    end if
    print "[PLAYER][ERROR] code=" + errCode.ToStr() + " candidateIndex=" + m.candidateIndex.ToStr() + " total=" + m.candidates.Count().ToStr()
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

sub onReconnectTimerFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=VideoPlayerScreen callback=onReconnectTimerFired"
    if not m.reconnectPending then return
    m.reconnectPending = false
    if m.currentRequest = invalid then return
    if SafeToInt(m.currentRequest.sessionId, 0) <> m.reconnectSessionId then
        print "[LIVE][RECONNECT_IGNORED] reason=session_mismatch"
        return
    end if
    if not m.top.visible or m.playbackActive = false then
        print "[LIVE][RECONNECT_IGNORED] reason=playback_inactive"
        return
    end if
    print "[LIVE][RECONNECT_DISPATCHED] attempt=" + m.liveReconnectAttempts.ToStr() + "/3 session=" + m.reconnectSessionId.ToStr()
    startCandidateStream(m.candidateIndex)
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
        checkNextEpisodeTrigger(posSecs)
    end if
end sub

sub checkNextEpisodeTrigger(posSecs as integer)
    if m.currentRequest = invalid then return
    if m.nextEpisodeOverlayVisible = true or m.nextEpisodeDismissed = true then return
    if m.autoPlayNextEpisode = false then return
    if m.currentRequest.nextEpisode = invalid then return
    dur = m.currentDurationSecs
    if dur <= 0 and m.rokuVideo <> invalid and m.rokuVideo.duration <> invalid then
        dur = int(m.rokuVideo.duration)
    end if
    if dur >= 120 and posSecs >= (dur - 35) then
        showNextEpisodePrompt()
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
        checkpointInterval = 10
        if m.lastSavedPosition > 0 and Abs(m.currentPositionSecs - m.lastSavedPosition) < checkpointInterval and m.lastSavedDuration = m.currentDurationSecs then
            return
        end if

        isCompleted = false
        completionRatio = (m.currentPositionSecs * 100) / m.currentDurationSecs
        remainingSecs = m.currentDurationSecs - m.currentPositionSecs
        if completionRatio >= 92 or (remainingSecs <= 60 and m.currentPositionSecs > 30) then
            isCompleted = true
        end if

        m.lastSavedPosition = m.currentPositionSecs
        m.lastSavedDuration = m.currentDurationSecs
        print "[JESSFLIX_LOG][PLAYBACK_PROGRESS_SAVE] session=" + SafeToInt(req.sessionId, 0).ToStr() + " position=" + m.currentPositionSecs.ToStr() + " duration=" + m.currentDurationSecs.ToStr() + " completed=" + isCompleted.ToStr()
        m.top.progressReport = {
            sessionId: req.sessionId,
            scopeKey: m.top.scopeKey,
            item: req,
            positionSecs: m.currentPositionSecs,
            durationSecs: m.currentDurationSecs,
            isCompleted: isCompleted
        }
    end if
end sub

sub stopAndCleanVideo()
    m.playbackActive = false
    if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
    m.reconnectPending = false
    m.openWatchdogTimer.control = "stop"
    m.progressSaveTimer.control = "stop"
    m.osdHideTimer.control = "stop"
    saveCurrentPlaybackProgress()
    if m.top.previewMode then print "[JESSFLIX_LOG][PREVIEW_STOPPED]"
    m.rokuVideo.control = "stop"
    m.rokuVideo.content = invalid
end sub

sub demoteToPreview()
    m.osdOverlay.visible = false
    m.errorOverlay.visible = false
    m.top.previewMode = true
    if m.rokuVideo <> invalid then
        m.rokuVideo.translation = [1120, 155]
        m.rokuVideo.width = 765
        m.rokuVideo.height = 420
        m.rokuVideo.enableUI = false
    end if
    if m.previewOverlay <> invalid then m.previewOverlay.visible = true
    print "[JESSFLIX_LOG][PREVIEW_DEMOTED] Video resized smoothly to preview window"
end sub

sub closePlayerSafely()
    if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
    m.reconnectPending = false
    reqType = ""
    if m.currentRequest <> invalid then reqType = SafeToString(m.currentRequest.itemType, SafeToString(m.currentRequest.contentType, ""))
    if reqType <> "live" then
        stopAndCleanVideo()
    else if not m.top.previewMode or m.errorOverlay.visible = true then
        stopAndCleanVideo()
    end if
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

        if m.nextEpisodeOverlayVisible = true then
        if key = "left" or key = "right" then
            m.nextEpisodeFocusIdx = 1 - m.nextEpisodeFocusIdx
            updateNextEpisodeFocus()
            return true
        else if key = "OK" or key = "play" then
            if m.nextEpisodeFocusIdx = 0 then
                m.nextEpisodeTimer.control = "stop"
                m.nextEpisodeOverlay.visible = false
                m.nextEpisodeOverlayVisible = false
                print "[NEXT_EPISODE][TRIGGERED] auto=false"
                triggerNextEpisode()
            else
                dismissNextEpisodePrompt()
            end if
            return true
        else if key = "back" then
            dismissNextEpisodePrompt()
            return true
        else if key = "up" or key = "down" then
            return true
        end if
    end if

    isLiveItem = (m.currentRequest <> invalid and (m.currentRequest.itemType = "live" or m.currentRequest.contentType = "live"))
    if not m.top.previewMode and isLiveItem and (key = "up" or key = "down") then
        if key = "up" then
            zapToChannel(m.channelIndex - 1)
        else
            zapToChannel(m.channelIndex + 1)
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


sub showNextEpisodePrompt()
    req = m.currentRequest
    if req = invalid or req.nextEpisode = invalid then return
    if m.autoPlayNextEpisode = false then return
    nextEp = req.nextEpisode
    sNum = SafeToInt(nextEp.seasonNumber, 1)
    eNum = SafeToInt(nextEp.episodeNum, 1)
    epTitle = SafeToString(nextEp.title, "Episódio " + eNum.ToStr())
    m.nextEpisodeCountdown = 10
    m.nextEpCountdownLabel.text = "Próximo episódio em " + m.nextEpisodeCountdown.ToStr() + "s..."
    m.nextEpTitleLabel.text = "S" + sNum.ToStr() + ":E" + eNum.ToStr() + " - " + epTitle
    m.nextEpisodeFocusIdx = 0
    updateNextEpisodeFocus()
    m.nextEpisodeOverlay.visible = true
    m.nextEpisodeOverlayVisible = true
    m.nextEpisodeTimer.control = "start"
    print "[NEXT_EPISODE][COUNTDOWN] seconds=10 epTitle=" + epTitle
end sub

sub updateNextEpisodeFocus()
    if m.btnWatchNow <> invalid then m.btnWatchNow.isFocused = (m.nextEpisodeFocusIdx = 0)
    if m.btnCancelNextEp <> invalid then m.btnCancelNextEp.isFocused = (m.nextEpisodeFocusIdx = 1)
end sub

sub onNextEpisodeTimerFired()
    if not m.nextEpisodeOverlayVisible then return
    m.nextEpisodeCountdown = m.nextEpisodeCountdown - 1
    if m.nextEpisodeCountdown > 0 then
        m.nextEpCountdownLabel.text = "Próximo episódio em " + m.nextEpisodeCountdown.ToStr() + "s..."
        print "[NEXT_EPISODE][COUNTDOWN] seconds=" + m.nextEpisodeCountdown.ToStr()
    else
        m.nextEpisodeTimer.control = "stop"
        m.nextEpisodeOverlay.visible = false
        m.nextEpisodeOverlayVisible = false
        print "[NEXT_EPISODE][TRIGGERED] auto=true"
        triggerNextEpisode()
    end if
end sub

sub triggerNextEpisode()
    req = m.currentRequest
    if req <> invalid and req.nextEpisode <> invalid then
        m.top.nextEpisodeRequest = { previousSessionId: req.sessionId, episode: req.nextEpisode, request: req }
    end if
end sub

sub dismissNextEpisodePrompt()
    if m.nextEpisodeTimer <> invalid then m.nextEpisodeTimer.control = "stop"
    if m.nextEpisodeOverlay <> invalid then m.nextEpisodeOverlay.visible = false
    m.nextEpisodeOverlayVisible = false
    m.nextEpisodeDismissed = true
    m.nextEpisodeDismissed = true
    print "[NEXT_EPISODE][DISMISSED]"
end sub

sub zapToChannel(targetIndex as integer)
    if m.channelList = invalid or m.channelList.Count() = 0 then return
    cnt = m.channelList.Count()
    if targetIndex < 0 then targetIndex = cnt - 1
    if targetIndex >= cnt then targetIndex = 0
    m.lastChannelIndex = m.channelIndex
    m.channelIndex = targetIndex
    newCh = m.channelList[targetIndex]
    if newCh = invalid then return

    chName = SafeToString(newCh.title, "Canal " + (targetIndex + 1).ToStr())
    chNum = (targetIndex + 1).ToStr()
    epgText = SafeToString(newCh.epgTitle, "Programação não informada")

    print "[ZAPPING][CHANNEL_CHANGED] index=" + targetIndex.ToStr() + " id=" + SafeToString(newCh.id, "") + " name=" + chName
    m.zappingNumberLabel.text = chNum
    m.zappingNameLabel.text = chName
    m.zappingEpgLabel.text = epgText
    m.zappingStatusLabel.text = "Sintonizando..."
    m.zappingOverlay.visible = true
    m.zappingHideTimer.control = "start"

    m.currentRequest = newCh
    m.candidates = normalizeCandidatesList(newCh.candidates, newCh.streamUrl, newCh.streamFormat, true)
    m.candidateIndex = 0
    if m.candidates.Count() > 0 then
        startCandidateStream(0)
    else
        m.zappingStatusLabel.text = "Canal indisponível"
    end if
end sub

sub onZappingHideTimerFired()
    if m.zappingOverlay <> invalid then m.zappingOverlay.visible = false
end sub
function ClassifyPlaybackError(errCode as integer, rawMsg as string, isLive as boolean) as string
    msgLower = LCase(rawMsg)
    if errCode = -1 or errCode = -2 or Instr(1, msgLower, "timeout") > 0 or Instr(1, msgLower, "timed out") > 0 then
        return "Tempo limite de resposta esgotado (Timeout). O servidor de streaming não respondeu dentro do prazo esperado. Verifique a estabilidade da sua internet."
    else if errCode = -3 or errCode = -5 or Instr(1, msgLower, "format") > 0 or Instr(1, msgLower, "codec") > 0 or Instr(1, msgLower, "unsupported") > 0 then
        return "Formato ou codec incompatível com este dispositivo Roku (código " + errCode.ToStr() + "). Recomenda-se transmissão em H.264/HEVC com áudio AAC."
    else if errCode = -4 or Instr(1, msgLower, "connect") > 0 or Instr(1, msgLower, "connection") > 0 or Instr(1, msgLower, "network") > 0 then
        return "Falha de conexão de rede ao contatar o servidor de mídia. Verifique se o servidor está acessível na sua rede local ou internet."
    else if Instr(1, msgLower, "404") > 0 or Instr(1, msgLower, "not found") > 0 or Instr(1, msgLower, "indisponível") > 0 or Instr(1, msgLower, "unavailable") > 0 then
        return "Conteúdo indisponível no servidor no momento. A fonte de transmissão pode ter sido removida ou estar temporariamente fora do ar."
    else if Instr(1, msgLower, "401") > 0 or Instr(1, msgLower, "403") > 0 or Instr(1, msgLower, "auth") > 0 or Instr(1, msgLower, "unauthorized") > 0 then
        return "Falha de autenticação junto ao provedor da lista. Verifique as credenciais da conta nas configurações."
    else if Instr(1, msgLower, "empty") > 0 or Instr(1, msgLower, "invalid response") > 0 or Instr(1, msgLower, "html") > 0 then
        return "Resposta inválida recebida do servidor de streaming. O fluxo retornado não corresponde a um stream de vídeo reconhecido."
    end if

    if isLive then
        return "Falha de reprodução na transmissão ao vivo (código " + errCode.ToStr() + "). O canal pode estar offline no servidor."
    end if
    return "Falha na reprodução do vídeo (código " + errCode.ToStr() + "): " + rawMsg
end function
