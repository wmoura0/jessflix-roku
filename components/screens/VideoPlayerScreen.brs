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
    m.previewActionLabel = m.top.findNode("previewActionLabel")
    m.previewFocusBorders = [
        m.top.findNode("previewFocusTop"),
        m.top.findNode("previewFocusBottom"),
        m.top.findNode("previewFocusLeft"),
        m.top.findNode("previewFocusRight")
    ]
    m.osdOverlay = m.top.findNode("osdOverlay")
    m.osdFocusCatcher = m.top.findNode("osdFocusCatcher")
    m.osdTitleLabel = m.top.findNode("osdTitleLabel")
    m.osdSubtitleLabel = m.top.findNode("osdSubtitleLabel")
    m.osdEpisodesHint = m.top.findNode("osdEpisodesHint")
    m.osdTimeLabel = m.top.findNode("osdTimeLabel")
    m.osdBadgeBg = m.top.findNode("osdBadgeBg")
    m.osdBadgeLabel = m.top.findNode("osdBadgeLabel")
    m.osdClockLabel = m.top.findNode("osdClockLabel")
    m.osdDateLabel = m.top.findNode("osdDateLabel")
    m.osdProgressTrack = m.top.findNode("osdProgressTrack")
    m.osdProgressFill = m.top.findNode("osdProgressFill")
    m.osdProgressDot = m.top.findNode("osdProgressDot")
    m.osdElapsedLabel = m.top.findNode("osdElapsedLabel")
    m.osdRemainingLabel = m.top.findNode("osdRemainingLabel")
    m.osdBtnBack = m.top.findNode("osdBtnBack")
    m.osdBtnBackBorder = m.top.findNode("osdBtnBackBorder")
    m.osdBtnBackLabel = m.top.findNode("osdBtnBackLabel")
    m.ctrlBtnPrev = m.top.findNode("ctrlBtnPrev")
    m.ctrlBtnPrevBorder = m.top.findNode("ctrlBtnPrevBorder")
    m.ctrlBtnRew = m.top.findNode("ctrlBtnRew")
    m.ctrlBtnRewBorder = m.top.findNode("ctrlBtnRewBorder")
    m.ctrlBtnPlay = m.top.findNode("ctrlBtnPlay")
    m.ctrlBtnPlayBorder = m.top.findNode("ctrlBtnPlayBorder")
    m.ctrlBtnPlayIcon = m.top.findNode("ctrlBtnPlayIcon")
    m.ctrlBtnFwd = m.top.findNode("ctrlBtnFwd")
    m.ctrlBtnFwdBorder = m.top.findNode("ctrlBtnFwdBorder")
    m.ctrlBtnNext = m.top.findNode("ctrlBtnNext")
    m.ctrlBtnNextBorder = m.top.findNode("ctrlBtnNextBorder")
    m.ctrlBtnEpisodes = m.top.findNode("ctrlBtnEpisodes")
    m.ctrlBtnEpisodesBorder = m.top.findNode("ctrlBtnEpisodesBorder")
    m.osdFocusedZone = "transport"
    m.osdControlIndex = 2
    m.osdVisibleButtons = [0, 1, 2, 3, 4, 5]
    m.lastValidPlayIcon = "⏸"
    m.backZoneConfirmed = false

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
    m.playbackActive = false
    m.liveSessionStartSecs = 0
    m.liveStageClock = invalid
    m.liveAuthContext = invalid

    m.currentRequest = invalid
    m.channelList = []
    m.channelIndex = 0
    m.lastChannelIndex = 0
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

    m.postPlaySeekTimer = m.top.findNode("postPlaySeekTimer")
    if m.postPlaySeekTimer <> invalid then m.postPlaySeekTimer.observeField("fire", "onPostPlaySeekTimerFired")

    m.episodeDrawerOverlay = m.top.findNode("episodeDrawerOverlay")
    m.episodeDrawerFocusCatcher = m.top.findNode("episodeDrawerFocusCatcher")
    m.epDrawerTitle = m.top.findNode("epDrawerTitle")
    m.epDrawerFooterLabel = m.top.findNode("epDrawerFooterLabel")
    m.drawerSeasonSlots = [
        m.top.findNode("drawerSeason0"),
        m.top.findNode("drawerSeason1"),
        m.top.findNode("drawerSeason2"),
        m.top.findNode("drawerSeason3"),
        m.top.findNode("drawerSeason4"),
        m.top.findNode("drawerSeason5"),
        m.top.findNode("drawerSeason6")
    ]
    m.drawerEpSlots = [
        m.top.findNode("drawerEp0"),
        m.top.findNode("drawerEp1"),
        m.top.findNode("drawerEp2"),
        m.top.findNode("drawerEp3"),
        m.top.findNode("drawerEp4")
    ]

    m.nextEpisodeOverlayVisible = false
    m.nextEpisodeDismissed = false
    m.nextEpisodeCountdown = 10
    m.nextEpisodeFocusIdx = 0
    m.autoPlayNextEpisode = true
    m.episodeDrawerOpen = false
    m.drawerFocusZone = "episodes"
    m.drawerSeasonIdx = 0
    m.drawerSeasonOffset = 0
    m.drawerEpIdx = 0
    m.drawerEpOffset = 0
    m.drawerSeasons = []
    m.drawerEpisodesBySeason = {}
    m.drawerProgressMap = {}
    m.episodeTransitionInFlight = false
    m.nextEpTriggeredForSession = false
    m.failedUrls = {}
    m.pendingSeekPos = 0
    m.seekApplied = false
    m.postSeekRetries = 0
    m.userSeekPending = false
    m.userSeekTargetPos = -1
    m.userSeekOriginPos = 0
    m.userSeekDelta = 0
    m.userSeekRetries = 0
    m.userSeekKeepPaused = false
    m.userSeekQueuedForBuffering = false
    m.userSeekStateBefore = ""
    m.lastKnownPos = 0
    m.lastKnownDur = 0
end sub

function liveStageElapsedMs() as integer
    if m.liveStageClock <> invalid then return m.liveStageClock.TotalMilliseconds()
    if m.videoLoadClock <> invalid then return m.videoLoadClock.TotalMilliseconds()
    return 0
end function

function getLiveFormatCachePath(useTmp = false as boolean) as string
    if useTmp then return "tmp:/jf_live_fmt_v1.json"
    return "cachefs:/jf_live_fmt_v1.json"
end function

sub ensureLiveFormatMemoryLoaded()
    if type(m.liveFormatMem) = "roAssociativeArray" then return
    m.liveFormatMem = {}
    fs = CreateObject("roFileSystem")
    if fs = invalid then return
    for each p in [getLiveFormatCachePath(false), getLiveFormatCachePath(true)]
        if fs.Exists(p) then
            raw = ReadAsciiFile(p)
            if raw <> invalid and Len(raw) > 2 then
                parsed = ParseJson(raw)
                if type(parsed) = "roAssociativeArray" then
                    m.liveFormatMem = parsed
                    return
                end if
            end if
        end if
    end for
end sub

function getMemorizedLiveFormat(streamId as string) as string
    sid = SafeToString(streamId, "").Trim()
    if sid = "" then return ""
    ensureLiveFormatMemoryLoaded()
    entry = m.liveFormatMem[sid]
    if type(entry) <> "roAssociativeArray" then return ""
    nowSecs = CreateObject("roDateTime").AsSeconds()
    age = nowSecs - SafeToInt(entry.ts, 0)
    if age < 0 or age > 86400 then
        m.liveFormatMem.Delete(sid)
        return ""
    end if
    fmt = LCase(SafeToString(entry.fmt, ""))
    if fmt = "hls" or fmt = "ts" then return fmt
    return ""
end function

sub saveMemorizedLiveFormat(streamId as string, fmt as string)
    sid = SafeToString(streamId, "").Trim()
    cleanFmt = LCase(SafeToString(fmt, "").Trim())
    if sid = "" or (cleanFmt <> "hls" and cleanFmt <> "ts") then return
    ensureLiveFormatMemoryLoaded()
    nowSecs = CreateObject("roDateTime").AsSeconds()
    prev = m.liveFormatMem[sid]
    if type(prev) = "roAssociativeArray" and LCase(SafeToString(prev.fmt, "")) = cleanFmt and (nowSecs - SafeToInt(prev.ts, 0)) < 3600 then
        return
    end if
    m.liveFormatMem[sid] = { fmt: cleanFmt, ts: nowSecs }
    ' Limita a 256 canais memorizados
    if m.liveFormatMem.Count() > 256 then
        oldestKey = ""
        oldestTs = nowSecs + 1
        for each k in m.liveFormatMem
            e = m.liveFormatMem[k]
            if type(e) = "roAssociativeArray" and SafeToInt(e.ts, 0) < oldestTs then
                oldestTs = SafeToInt(e.ts, 0)
                oldestKey = k
            end if
        end for
        if oldestKey <> "" then m.liveFormatMem.Delete(oldestKey)
    end if
    payload = FormatJson(m.liveFormatMem)
    if not WriteAsciiFile(getLiveFormatCachePath(false), payload) then
        WriteAsciiFile(getLiveFormatCachePath(true), payload)
    end if
end sub

function prioritizeMemorizedLiveCandidates(candidates as object, streamId as string) as object
    m.liveFormatSource = "default"
    if type(candidates) <> "roArray" or candidates.Count() <= 1 then return candidates
    memFmt = getMemorizedLiveFormat(streamId)
    if memFmt = "" then return candidates
    preferred = []
    others = []
    for each cand in candidates
        if type(cand) = "roAssociativeArray" and LCase(SafeToString(cand.streamFormat, "")) = memFmt then
            preferred.Push(cand)
        else
            others.Push(cand)
        end if
    end for
    if preferred.Count() = 0 then return candidates
    m.liveFormatSource = "memorized"
    for each o in others
        preferred.Push(o)
    end for
    return preferred
end function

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
    closeEpisodeDrawer(false)
    stopAndCleanVideo() ' Save using the previous request, never the newly assigned field.
    if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
    if m.postPlaySeekTimer <> invalid then m.postPlaySeekTimer.control = "stop"
    if m.nextEpisodeTimer <> invalid then m.nextEpisodeTimer.control = "stop"
    if m.nextEpisodeOverlay <> invalid then m.nextEpisodeOverlay.visible = false
    m.reconnectPending = false
    m.liveReconnectAttempts = 0
    m.resumeApplied = false
    m.playbackActive = true
    m.currentRequest = nextRequest
    m.videoLoadClock = PerfStart()
    m.liveStageClock = PerfStart()
    m.liveOkOffsetMs = SafeToInt(nextRequest.okOffsetMs, 0)
    m.firstFrameLogged = false
    if nextRequest.liveAuthContext <> invalid then m.liveAuthContext = nextRequest.liveAuthContext
    req = m.currentRequest
    m.lastSavedPosition = -1
    m.lastSavedDuration = -1
    m.currentPositionSecs = 0
    m.currentDurationSecs = 0
    m.lastKnownPos = 0
    m.lastKnownDur = SafeToInt(req.durationSecs, 0)
    m.pendingSeekPos = SafeToInt(req.initialPositionSecs, 0)
    m.seekApplied = (m.pendingSeekPos < 10)
    m.postSeekRetries = 0
    m.userSeekPending = false
    m.userSeekTargetPos = -1
    m.userSeekOriginPos = 0
    m.userSeekDelta = 0
    m.userSeekRetries = 0
    m.userSeekKeepPaused = false
    m.userSeekQueuedForBuffering = false
    m.userSeekStateBefore = ""
    m.failedUrls = {}
    m.nextEpisodeOverlayVisible = false
    m.nextEpisodeDismissed = false
    m.nextEpTriggeredForSession = false
    m.episodeTransitionInFlight = false

    title = SafeToString(req.title, "Reproduzindo no JessFlix")
    itemType = NormalizeMediaTypeKey(SafeToString(req.itemType, SafeToString(req.contentType, "movie")))
    isLive = (itemType = "live")

    m.osdTitleLabel.text = title
    if m.previewChannelLabel<>invalid then m.previewChannelLabel.text=title
    if m.osdBadgeLabel <> invalid then
        if isLive then
            m.osdBadgeLabel.text = "AO VIVO"
        else if itemType = "series" and req.episode <> invalid then
            sNumBadge = SafeToInt(req.episode.seasonNumber, 1)
            eNumBadge = SafeToInt(req.episode.episodeNum, 1)
            m.osdBadgeLabel.text = "S" + Right("0" + sNumBadge.ToStr(), 2) + "E" + Right("0" + eNumBadge.ToStr(), 2)
        else
            m.osdBadgeLabel.text = "FILME"
        end if
    end if
    if isLive and m.top.previewMode then
        m.top.previewStatus = {id: SafeToString(req.id, ""), state: "buffering", title: title}
        updatePreviewOverlayText("buffering")
    end if
    m.osdSubtitleLabel.text = "Conectando ao stream..."
    m.osdFocusedZone = "transport"
    m.osdControlIndex = 2
    updateOsdControlsLayout()
    ' Posiciona foco inicial sempre no botao Play (btnId=2) para filmes (idx=1), series (idx=2) e live (idx=0)
    resetOsdFocusToPlay()
    updateOsdFocusVisual()
    updateTimeLabel()

    m.errorOverlay.visible = false
    m.osdOverlay.visible = not m.top.previewMode

    m.candidates = normalizeCandidatesList(req.candidates, req.streamUrl, req.streamFormat, isLive)
    if isLive then m.candidates = prioritizeMemorizedLiveCandidates(m.candidates, SafeToString(req.id, ""))
    m.candidateIndex = findNextValidCandidateIndex(0)

    if isLive then
        cFmts = []
        for each cItem in m.candidates
            if type(cItem) = "roAssociativeArray" then cFmts.Push(SafeToString(cItem.streamFormat, "hls"))
        end for
        print "[LIVE_TRACE] stage=candidates streamId=" + SafeToString(req.id, "") + " count=" + m.candidates.Count().ToStr() + " formats=" + cFmts.Join(",") + " formatSource=" + SafeToString(m.liveFormatSource, "default") + " ms=" + liveStageElapsedMs().ToStr()
    end if

    if m.candidates.Count() = 0 or m.candidateIndex < 0 then
        showMissingUrlError()
        return
    end if

    startCandidateStream(m.candidateIndex)
end sub

function findNextValidCandidateIndex(startIdx as integer) as integer
    if m.candidates = invalid or m.candidates.Count() = 0 then return -1
    idx = startIdx
    if idx < 0 then idx = 0
    while idx < m.candidates.Count()
        cand = m.candidates[idx]
        if cand <> invalid and SafeToString(cand.url, "") <> "" then
            if m.failedUrls = invalid or m.failedUrls[cand.url] <> true then
                return idx
            end if
        end if
        idx = idx + 1
    end while
    return -1
end function

sub showMissingUrlError()
    if m.top.previewMode then
        reqTitle = ""
        if m.currentRequest <> invalid then reqTitle = SafeToString(m.currentRequest.title, "")
        m.top.previewStatus = {id: SafeToString(m.currentRequest.id, ""), state: "error", title: reqTitle}
        updatePreviewOverlayText("error")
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

    initialPos = m.pendingSeekPos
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
    if not m.top.previewMode then restorePlayerFocus()

    if m.openWatchdogTimer <> invalid then
        m.openWatchdogTimer.control = "stop"
        hasNextCand = (findNextValidCandidateIndex(index + 1) >= 0)
        if m.top.previewMode then
            if hasNextCand and content.live then
                m.openWatchdogTimer.duration = 5
            else if hasNextCand then
                m.openWatchdogTimer.duration = 9
            else
                m.openWatchdogTimer.duration = 12
            end if
        else
            if hasNextCand then m.openWatchdogTimer.duration = 14 else m.openWatchdogTimer.duration = 25
        end if
        m.openWatchdogTimer.control = "start"
    end if
    if cand.isLive = true then
        print "[LIVE_TRACE] stage=start_candidate streamId=" + SafeToString(req.id, "") + " fmt=" + content.streamFormat + " idx=" + index.ToStr() + "/" + m.candidates.Count().ToStr() + " preview=" + m.top.previewMode.ToStr() + " ms=" + liveStageElapsedMs().ToStr()
    end if
    if m.progressSaveTimer <> invalid then
        m.progressSaveTimer.control = "stop"
        m.progressSaveTimer.control = "start"
    end if
end sub

sub onVideoStateChanged()
    if m.currentRequest = invalid then return
    if m.reconnectPending = true then return
    if m.top.visible = false or m.playbackActive <> true then return
    state = m.rokuVideo.state
    isLiveItem = (m.currentRequest <> invalid and (m.currentRequest.itemType = "live" or m.currentRequest.contentType = "live"))
    if isLiveItem then
        dt = CreateObject("roDateTime")
        sessionAge = 0
        if SafeToInt(m.liveSessionStartSecs, 0) > 0 then sessionAge = dt.AsSeconds() - SafeToInt(m.liveSessionStartSecs, 0)
        if sessionAge < 0 then sessionAge = 0
        print "[LIVE][PLAY_STATE] state=" + state + " sessionAge=" + sessionAge.ToStr() + "s"
        if state = "buffering" or state = "playing" or state = "error" then
            curFmt = ""
            if m.candidateIndex >= 0 and m.candidateIndex < m.candidates.Count() then curFmt = SafeToString(m.candidates[m.candidateIndex].streamFormat, "")
            print "[LIVE_TRACE] stage=" + state + " streamId=" + SafeToString(m.currentRequest.id, "") + " fmt=" + curFmt + " preview=" + m.top.previewMode.ToStr() + " ms=" + liveStageElapsedMs().ToStr()
            if state = "playing" and m.firstFrameLogged <> true then
                m.firstFrameLogged = true
                saveMemorizedLiveFormat(SafeToString(m.currentRequest.id, ""), curFmt)
                ttffMs = SafeToInt(m.liveOkOffsetMs, 0) + liveStageElapsedMs()
                chTitleSafe = SanitizeCategoryDisplayName(SafeToString(m.currentRequest.title, "Canal"), "Canal")
                print "[LIVE_TRACE] TIME_TO_FIRST_FRAME_MS=" + ttffMs.ToStr() + " streamId=" + SafeToString(m.currentRequest.id, "") + " fmt=" + curFmt + " formatSource=" + SafeToString(m.liveFormatSource, "default") + " preview=" + m.top.previewMode.ToStr() + " title=" + chTitleSafe
            end if
        end if
    end if
    print "[PLAYER][STATE_CHANGE] state=" + state
    print "[JESSFLIX_LOG][VIDEO_STATE] playbackGeneration=" + SafeToInt(m.currentRequest.sessionId, 0).ToStr() + " navigationGeneration=" + SafeToInt(m.currentRequest.navigationGeneration, 0).ToStr() + " state=" + state
    if m.top.previewMode then
        req = m.currentRequest
        if req <> invalid then m.top.previewStatus = {id: SafeToString(req.id, ""), state: state, title: SafeToString(req.title, "")}
        updatePreviewOverlayText(state)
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
        m.top.lastErrorSummary = ""
        if m.videoLoadClock <> invalid then
            loadMs = m.videoLoadClock.TotalMilliseconds()
            print "[PERF][VIDEO_START] ms=" + loadMs.ToStr()
            m.videoLoadClock = invalid
        end if
        if m.resumeApplied <> true then
            position = m.pendingSeekPos
            if position <= 0 then position = SafeToInt(m.currentRequest.initialPositionSecs, 0)
            dur = 0
            if m.rokuVideo <> invalid and m.rokuVideo.duration <> invalid then dur = SafeToInt(m.rokuVideo.duration, 0)
            if dur = 0 and m.lastKnownDur > 0 then dur = m.lastKnownDur
            if dur = 0 and m.currentRequest <> invalid and m.currentRequest.durationSecs <> invalid then
                dur = SafeToInt(m.currentRequest.durationSecs, 0)
            end if
            isValidResume = (position >= 10)
            if dur > 30 and position >= (dur - 15) then
                isValidResume = false
                m.pendingSeekPos = 0
                m.seekApplied = true
                print "[PLAYER][RESUME_NEAR_END_RESET] position=" + position.ToStr() + " duration=" + dur.ToStr() + " - reiniciando do início"
            end if
            if isValidResume and NormalizeMediaTypeKey(SafeToString(m.currentRequest.itemType, "live")) <> "live" then
                actualVideoPos = 0
                if m.rokuVideo <> invalid and m.rokuVideo.position <> invalid then actualVideoPos = SafeToInt(m.rokuVideo.position, 0)
                if actualVideoPos < (position - 5) then
                    m.rokuVideo.seek = position
                    m.pendingSeekPos = position
                    if m.postPlaySeekTimer <> invalid then m.postPlaySeekTimer.control = "start"
                else
                    m.seekApplied = true
                end if
                print "[JESSFLIX_LOG][PLAYBACK_RESUME] position=" + position.ToStr()
            else
                m.seekApplied = true
            end if
            m.resumeApplied = true
        end if
        if m.userSeekPending = true and m.userSeekQueuedForBuffering = true then
            m.userSeekQueuedForBuffering = false
            actualNow = 0
            if m.rokuVideo <> invalid and m.rokuVideo.position <> invalid then actualNow = int(m.rokuVideo.position)
            m.rokuVideo.seek = m.userSeekTargetPos
            if m.postPlaySeekTimer <> invalid then
                m.postPlaySeekTimer.control = "stop"
                m.postPlaySeekTimer.control = "start"
            end if
            print "[SEEK_TRACE] action=applied_after_buffering delta=" + m.userSeekDelta.ToStr() + " from=" + m.userSeekOriginPos.ToStr() + " target=" + m.userSeekTargetPos.ToStr() + " stateBefore=buffering stateAfter=playing realPos=" + actualNow.ToStr() + " retry=" + m.userSeekRetries.ToStr()
        else if m.userSeekPending = true and m.userSeekKeepPaused = true then
            m.rokuVideo.control = "pause"
        end if
        if m.episodeDrawerOpen then
            m.osdOverlay.visible = false
        else
            updateOsdPlayIcon()
            if isLiveItem then
                m.osdSubtitleLabel.text = "Ao vivo • [▲▼] Trocar Canal • [Voltar] Sair"
            else
                m.osdSubtitleLabel.text = SafeToString(m.currentRequest.subtitle, "Reproduzindo no JessFlix")
            end if
            m.osdHideTimer.control = "stop"
            m.osdHideTimer.duration = 5
            m.osdHideTimer.control = "start"
        end if
    else if state = "paused" then
        if not m.episodeDrawerOpen then
            m.osdOverlay.visible = true
            m.osdSubtitleLabel.text = "Pausado"
        end if
        updateOsdPlayIcon()
        saveCurrentPlaybackProgress(true)
    else if state = "finished" then
        if m.currentDurationSecs > 0 then
            m.currentPositionSecs = m.currentDurationSecs
            m.lastKnownPos = m.currentDurationSecs
        end if
        saveCurrentPlaybackProgress(true)

        req = m.currentRequest
        if req <> invalid and req.nextEpisode <> invalid and m.nextEpisodeDismissed <> true and m.autoPlayNextEpisode <> false then
            triggerNextEpisode()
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
        if SafeToInt(m.liveSessionStartSecs, 0) > 0 then sessionAge = dt.AsSeconds() - SafeToInt(m.liveSessionStartSecs, 0)
        if sessionAge < 0 then sessionAge = 0
        errCat = "NETWORK_OR_TIMEOUT"
        if errCode = -3 or errCode = -5 then errCat = "DECODER_FORMAT"
        print "[LIVE][PLAY_ERROR] code=" + errCode.ToStr() + " category=" + errCat
        print "[LIVE][ERROR_CODE] " + errCode.ToStr()
        print "[LIVE][ERROR_CATEGORY] " + errCat
        print "[LIVE][SESSION_AGE] " + sessionAge.ToStr() + "s"

        ' Em erro de formato/codec (-3/-5) ou se nunca iniciou e existe candidato alternativo (.m3u8/.ts),
        ' avanca imediatamente para o proximo formato sem prender o usuario em 3 tentativas no mesmo URL morto.
        hasAltCandidate = (findNextValidCandidateIndex(m.candidateIndex + 1) >= 0)
        skipBackoffToAlt = (hasAltCandidate and (errCode = -3 or errCode = -5 or m.hasStartedPlaying <> true))

        ' Tentativa de reconexão automática assíncrona com backoff real (até 3 tentativas: 1s, 2s, 4s em tela cheia)
        if not m.top.previewMode and not skipBackoffToAlt and m.liveReconnectAttempts < 3 and m.candidates.Count() > 0 then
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
                m.reconnectTimer.control = "stop"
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
    if m.candidateIndex >= 0 and m.candidateIndex < m.candidates.Count() then
        failedCand = m.candidates[m.candidateIndex]
        if failedCand <> invalid and SafeToString(failedCand.url, "") <> "" then
            if m.failedUrls = invalid then m.failedUrls = {}
            m.failedUrls[failedCand.url] = true
        end if
        if not m.top.previewMode then
            m.top.diagnosticRequest = {sessionId: m.currentRequest.sessionId, url: m.candidates[m.candidateIndex].url}
        end if
    end if

    nextCandIdx = findNextValidCandidateIndex(m.candidateIndex + 1)
    if nextCandIdx >= 0 then
        m.candidateIndex = nextCandIdx
        if not m.top.previewMode then
            m.osdOverlay.visible = true
            m.osdSubtitleLabel.text = "Tentando formato alternativo (" + (m.candidateIndex + 1).ToStr() + "/" + m.candidates.Count().ToStr() + ")..."
        end if
        startCandidateStream(m.candidateIndex)
        return
    end if

    if m.top.previewMode then
        m.rokuVideo.control = "stop"
        m.errorOverlay.visible = false
        m.top.previewStatus = {id: SafeToString(m.currentRequest.id, ""), state: "error", title: SafeToString(m.currentRequest.title, "")}
        updatePreviewOverlayText("error")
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
    m.top.lastErrorSummary = fmt + " (cód. " + errCode.ToStr() + "): " + Left(SanitizeErrorMessage(errMsg), 96)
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
    if not m.top.visible or m.playbackActive <> true then
        print "[LIVE][RECONNECT_IGNORED] reason=playback_inactive"
        return
    end if
    print "[LIVE][RECONNECT_DISPATCHED] attempt=" + m.liveReconnectAttempts.ToStr() + "/3 session=" + m.reconnectSessionId.ToStr()
    startCandidateStream(m.candidateIndex)
end sub

sub onOpenWatchdogFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=VideoPlayerScreen callback=onOpenWatchdogFired"
    if m.top.visible = false or m.playbackActive <> true then return
    if not m.hasStartedPlaying and m.rokuVideo.state <> "playing" then
        handlePlaybackError()
    end if
end sub

sub restoreOsdPlaybackSubtitle()
    if m.osdSubtitleLabel = invalid or m.currentRequest = invalid then return
    if m.rokuVideo <> invalid and LCase(SafeToString(m.rokuVideo.state, "")) = "paused" then
        m.osdSubtitleLabel.text = "Pausado"
        return
    end if
    normT = NormalizeMediaTypeKey(SafeToString(m.currentRequest.itemType, SafeToString(m.currentRequest.contentType, "movie")))
    if normT = "live" then
        m.osdSubtitleLabel.text = "Ao vivo • [▲▼] Trocar Canal • [Voltar] Sair"
    else
        m.osdSubtitleLabel.text = SafeToString(m.currentRequest.subtitle, "Reproduzindo no JessFlix")
    end if
end sub

sub onVideoPositionChanged()
    if m.top.visible = false or m.playbackActive <> true then return
    posSecs = int(m.rokuVideo.position)
    if posSecs >= 0 then
        if m.userSeekPending = true and m.userSeekQueuedForBuffering <> true then
            if Abs(posSecs - m.userSeekTargetPos) <= 3 then
                curSt = LCase(SafeToString(m.rokuVideo.state, ""))
                print "[SEEK_TRACE] action=confirmed delta=" + m.userSeekDelta.ToStr() + " from=" + m.userSeekOriginPos.ToStr() + " target=" + m.userSeekTargetPos.ToStr() + " stateBefore=" + m.userSeekStateBefore + " stateAfter=" + curSt + " realPos=" + posSecs.ToStr() + " retry=" + m.userSeekRetries.ToStr()
                keepPaused = (m.userSeekKeepPaused = true)
                m.userSeekPending = false
                m.userSeekQueuedForBuffering = false
                m.userSeekKeepPaused = false
                if m.postPlaySeekTimer <> invalid then m.postPlaySeekTimer.control = "stop"
                if keepPaused and curSt = "playing" then m.rokuVideo.control = "pause"
                restoreOsdPlaybackSubtitle()
            end if
        end if
        if posSecs > 0 or m.currentPositionSecs = 0 then
            m.currentPositionSecs = posSecs
            if m.seekApplied and posSecs > m.lastKnownPos then m.lastKnownPos = posSecs
            if m.pendingSeekPos >= 10 and posSecs >= (m.pendingSeekPos - 5) then
                m.seekApplied = true
                if posSecs > m.lastKnownPos then m.lastKnownPos = posSecs
            end if
            updateTimeLabel()
            if posSecs > 0 then checkNextEpisodeTrigger(posSecs)
        end if
    end if
end sub

sub onPostPlaySeekTimerFired()
    if m.top.visible = false or m.playbackActive <> true or m.top.previewMode then return
    if m.rokuVideo = invalid then return
    curSt = LCase(SafeToString(m.rokuVideo.state, ""))
    if m.userSeekPending = true and m.userSeekQueuedForBuffering <> true then
        actualNow = 0
        if m.rokuVideo.position <> invalid then actualNow = int(m.rokuVideo.position)
        if Abs(actualNow - m.userSeekTargetPos) <= 3 then
            print "[SEEK_TRACE] action=confirmed_timer delta=" + m.userSeekDelta.ToStr() + " from=" + m.userSeekOriginPos.ToStr() + " target=" + m.userSeekTargetPos.ToStr() + " stateBefore=" + m.userSeekStateBefore + " stateAfter=" + curSt + " realPos=" + actualNow.ToStr() + " retry=" + m.userSeekRetries.ToStr()
            keepPaused = (m.userSeekKeepPaused = true)
            m.userSeekPending = false
            m.userSeekKeepPaused = false
            m.currentPositionSecs = actualNow
            if keepPaused and curSt = "playing" then m.rokuVideo.control = "pause"
            updateTimeLabel()
            restoreOsdPlaybackSubtitle()
        else if m.userSeekRetries < 2 and (curSt = "playing" or curSt = "paused") then
            m.userSeekRetries = m.userSeekRetries + 1
            m.rokuVideo.seek = m.userSeekTargetPos
            if m.postPlaySeekTimer <> invalid then
                m.postPlaySeekTimer.control = "stop"
                m.postPlaySeekTimer.control = "start"
            end if
            print "[SEEK_TRACE] action=retry delta=" + m.userSeekDelta.ToStr() + " from=" + m.userSeekOriginPos.ToStr() + " target=" + m.userSeekTargetPos.ToStr() + " stateBefore=" + m.userSeekStateBefore + " stateAfter=" + curSt + " realPos=" + actualNow.ToStr() + " retry=" + m.userSeekRetries.ToStr()
        else
            print "[SEEK_TRACE] action=failed_restored delta=" + m.userSeekDelta.ToStr() + " from=" + m.userSeekOriginPos.ToStr() + " target=" + m.userSeekTargetPos.ToStr() + " stateBefore=" + m.userSeekStateBefore + " stateAfter=" + curSt + " realPos=" + actualNow.ToStr() + " retry=" + m.userSeekRetries.ToStr()
            m.userSeekPending = false
            m.userSeekKeepPaused = false
            m.currentPositionSecs = actualNow
            updateTimeLabel()
            restoreOsdPlaybackSubtitle()
        end if
        return
    end if
    if m.pendingSeekPos < 10 then return
    if curSt <> "playing" then return
    actualNow = int(m.rokuVideo.position)
    if actualNow < (m.pendingSeekPos - 8) and m.postSeekRetries < 2 then
        m.postSeekRetries = m.postSeekRetries + 1
        m.rokuVideo.seek = m.pendingSeekPos
        if m.postPlaySeekTimer <> invalid then m.postPlaySeekTimer.control = "start"
    else
        m.seekApplied = true
    end if
end sub

sub checkNextEpisodeTrigger(posSecs as integer)
    if m.currentRequest = invalid then return
    if m.episodeDrawerOpen = true or m.episodeTransitionInFlight = true or m.nextEpTriggeredForSession = true then return
    if m.nextEpisodeOverlayVisible = true or m.nextEpisodeDismissed = true then return
    if m.autoPlayNextEpisode = false then return
    if m.currentRequest.nextEpisode = invalid then return
    dur = m.currentDurationSecs
    if dur <= 0 and m.rokuVideo <> invalid and m.rokuVideo.duration <> invalid then
        dur = int(m.rokuVideo.duration)
    end if
    if dur <= 0 then dur = m.lastKnownDur
    if dur >= 120 and posSecs >= 60 and posSecs >= (dur - 35) then
        showNextEpisodePrompt()
    end if
end sub

sub onVideoDurationChanged()
    if m.top.visible = false or m.playbackActive = false then return
    durSecs = int(m.rokuVideo.duration)
    if durSecs > 0 then
        m.currentDurationSecs = durSecs
        m.lastKnownDur = durSecs
        updateTimeLabel()
    end if
end sub

sub updateTimeLabel()
    req = m.currentRequest
    normT = "movie"
    if req <> invalid then normT = NormalizeMediaTypeKey(SafeToString(req.itemType, "movie"))
    if normT = "live" then
        m.osdTimeLabel.text = "AO VIVO • " + FormatDurationSeconds(m.currentPositionSecs)
        if m.osdElapsedLabel <> invalid then m.osdElapsedLabel.text = FormatDurationSeconds(m.currentPositionSecs)
        if m.osdRemainingLabel <> invalid then m.osdRemainingLabel.text = "AO VIVO"
        if m.osdProgressFill <> invalid then m.osdProgressFill.width = 1776
        if m.osdProgressDot <> invalid then m.osdProgressDot.translation = [1840, 818]
    else
        m.osdTimeLabel.text = FormatDurationSeconds(m.currentPositionSecs) + " / " + FormatDurationSeconds(m.currentDurationSecs)
        if m.osdElapsedLabel <> invalid then m.osdElapsedLabel.text = FormatDurationSeconds(m.currentPositionSecs)
        remSecs = 0
        if m.currentDurationSecs > m.currentPositionSecs then remSecs = m.currentDurationSecs - m.currentPositionSecs
        if m.osdRemainingLabel <> invalid then
            if m.currentDurationSecs > 0 then
                m.osdRemainingLabel.text = FormatDurationSeconds(remSecs)
            else
                m.osdRemainingLabel.text = "--:--"
            end if
        end if
        ratio = 0.0
        if m.currentDurationSecs > 0 then ratio = m.currentPositionSecs / m.currentDurationSecs
        if ratio < 0.0 then ratio = 0.0
        if ratio > 1.0 then ratio = 1.0
        fillW = Int(1776 * ratio)
        if m.osdProgressFill <> invalid then m.osdProgressFill.width = fillW
        if m.osdProgressDot <> invalid then m.osdProgressDot.translation = [64 + fillW, 818]
    end if
    dtNow = CreateObject("roDateTime")
    dtNow.ToLocalTime()
    hhStr = Right("0" + dtNow.GetHours().ToStr(), 2)
    mmStr = Right("0" + dtNow.GetMinutes().ToStr(), 2)
    ddStr = Right("0" + dtNow.GetDayOfMonth().ToStr(), 2)
    moStr = Right("0" + dtNow.GetMonth().ToStr(), 2)
    yyStr = dtNow.GetYear().ToStr()
    if m.osdClockLabel <> invalid then m.osdClockLabel.text = hhStr + ":" + mmStr
    if m.osdDateLabel <> invalid then m.osdDateLabel.text = ddStr + "/" + moStr + "/" + yyStr
end sub

sub updateOsdControlsLayout()
    req = m.currentRequest
    normT = "movie"
    if req <> invalid then normT = NormalizeMediaTypeKey(SafeToString(req.itemType, SafeToString(req.contentType, "movie")))
    isLive = (normT = "live")
    isSeries = (normT = "series")
    if isLive then
        m.osdVisibleButtons = [2]
        m.osdControlIndex = 0
    else if isSeries then
        m.osdVisibleButtons = [0, 1, 2, 3, 4, 5]
        if m.osdControlIndex < 0 or m.osdControlIndex >= m.osdVisibleButtons.Count() then m.osdControlIndex = 2
    else
        m.osdVisibleButtons = [1, 2, 3]
        if m.osdControlIndex < 0 or m.osdControlIndex >= m.osdVisibleButtons.Count() then m.osdControlIndex = 1
    end if

    if m.ctrlBtnPrev <> invalid then m.ctrlBtnPrev.visible = isSeries
    if m.ctrlBtnNext <> invalid then m.ctrlBtnNext.visible = isSeries
    if m.ctrlBtnEpisodes <> invalid then m.ctrlBtnEpisodes.visible = isSeries
    if m.ctrlBtnRew <> invalid then m.ctrlBtnRew.visible = (not isLive)
    if m.ctrlBtnFwd <> invalid then m.ctrlBtnFwd.visible = (not isLive)
    if m.ctrlBtnPlay <> invalid then m.ctrlBtnPlay.visible = true

    if isLive then
        if m.ctrlBtnPlay <> invalid then m.ctrlBtnPlay.translation = [896, 882]
        if m.osdEpisodesHint <> invalid then m.osdEpisodesHint.text = "[▲▼] Trocar Canal   •   [OK] Pausar/Retomar   •   [Voltar] Sair"
    else if isSeries then
        if m.ctrlBtnPlay <> invalid then m.ctrlBtnPlay.translation = [800, 882]
        if m.ctrlBtnRew <> invalid then m.ctrlBtnRew.translation = [652, 892]
        if m.ctrlBtnFwd <> invalid then m.ctrlBtnFwd.translation = [940, 892]
        if m.osdEpisodesHint <> invalid then m.osdEpisodesHint.text = "[Setas] Mover foco   •   [OK] Ativar controle   •   [Episódios] Temporadas e episódios"
    else
        if m.ctrlBtnRew <> invalid then m.ctrlBtnRew.translation = [740, 892]
        if m.ctrlBtnPlay <> invalid then m.ctrlBtnPlay.translation = [896, 882]
        if m.ctrlBtnFwd <> invalid then m.ctrlBtnFwd.translation = [1044, 892]
        if m.osdEpisodesHint <> invalid then m.osdEpisodesHint.text = "[Setas] Mover foco   •   [OK] Ativar controle   •   [*] Áudio e Legendas"
    end if
    updateOsdPlayIcon()
    updateOsdFocusVisual()
end sub

sub updateOsdPlayIcon()
    if m.ctrlBtnPlayIcon = invalid then return
    if m.lastValidPlayIcon = invalid or m.lastValidPlayIcon = "" then m.lastValidPlayIcon = "⏸"
    curState = ""
    if m.rokuVideo <> invalid then curState = LCase(SafeToString(m.rokuVideo.state, ""))
    if curState = "paused" then
        m.lastValidPlayIcon = "▶"
        m.ctrlBtnPlayIcon.text = "▶"
    else if curState = "playing" then
        m.lastValidPlayIcon = "⏸"
        m.ctrlBtnPlayIcon.text = "⏸"
    else
        ' Em buffering/outros estados, preserva o ultimo icone valido sem piscar
        m.ctrlBtnPlayIcon.text = m.lastValidPlayIcon
    end if
end sub

sub updateOsdFocusVisual()
    focusedBtnId = -1
    if m.osdFocusedZone = "transport" and m.osdVisibleButtons <> invalid and m.osdControlIndex >= 0 and m.osdControlIndex < m.osdVisibleButtons.Count() then
        focusedBtnId = m.osdVisibleButtons[m.osdControlIndex]
    end if
    if m.osdBtnBackBorder <> invalid then
        if m.osdFocusedZone = "back" then
            if m.backZoneConfirmed = true then
                m.osdBtnBackBorder.fillColor = "0xFFB300FF"
            else
                m.osdBtnBackBorder.fillColor = "0x2EE08EFF"
            end if
        else
            m.osdBtnBackBorder.fillColor = "0x524B84FF"
        end if
    end if
    if m.osdBtnBackLabel <> invalid then
        if m.osdFocusedZone = "back" and m.backZoneConfirmed = true then
            m.osdBtnBackLabel.text = "OK p/ SAIR"
        else
            m.osdBtnBackLabel.text = "←  VOLTAR"
        end if
    end if
    if m.ctrlBtnPrevBorder <> invalid then
        if focusedBtnId = 0 then m.ctrlBtnPrevBorder.fillColor = "0x2EE08EFF" else m.ctrlBtnPrevBorder.fillColor = "0x00000000"
    end if
    if m.ctrlBtnRewBorder <> invalid then
        if focusedBtnId = 1 then m.ctrlBtnRewBorder.fillColor = "0x2EE08EFF" else m.ctrlBtnRewBorder.fillColor = "0x00000000"
    end if
    if m.ctrlBtnPlayBorder <> invalid then
        if focusedBtnId = 2 then m.ctrlBtnPlayBorder.fillColor = "0xFFFFFFFF" else m.ctrlBtnPlayBorder.fillColor = "0x5248A8AA"
    end if
    if m.ctrlBtnFwdBorder <> invalid then
        if focusedBtnId = 3 then m.ctrlBtnFwdBorder.fillColor = "0x2EE08EFF" else m.ctrlBtnFwdBorder.fillColor = "0x00000000"
    end if
    if m.ctrlBtnNextBorder <> invalid then
        if focusedBtnId = 4 then m.ctrlBtnNextBorder.fillColor = "0x2EE08EFF" else m.ctrlBtnNextBorder.fillColor = "0x00000000"
    end if
    if m.ctrlBtnEpisodesBorder <> invalid then
        if focusedBtnId = 5 then m.ctrlBtnEpisodesBorder.fillColor = "0x2EE08EFF" else m.ctrlBtnEpisodesBorder.fillColor = "0x00000000"
    end if
end sub

sub resetOsdFocusToPlay()
    m.osdFocusedZone = "transport"
    m.backZoneConfirmed = false
    if m.osdVisibleButtons <> invalid then
        for i = 0 to m.osdVisibleButtons.Count() - 1
            if m.osdVisibleButtons[i] = 2 then
                m.osdControlIndex = i
                exit for
            end if
        end for
    end if
end sub

' Decisao de timer do OSD (P0-1):
' - navMode=true (acordar/navegar no OSD): 10s para permitir chegar a Episodios (3x right + OK) sem sumir no meio.
' - navMode=false (inicio/retomada passiva): 5s para liberar a tela rapidamente durante reproducao normal.
sub showOsdOverlay(resetFocus = false as boolean, navMode = false as boolean)
    if m.top.previewMode then return
    if resetFocus then
        resetOsdFocusToPlay()
    end if
    updateOsdControlsLayout()
    updateTimeLabel()
    m.osdOverlay.visible = true
    if m.osdHideTimer <> invalid then
        m.osdHideTimer.control = "stop"
        if navMode then
            m.osdHideTimer.duration = 10
        else
            m.osdHideTimer.duration = 5
        end if
        m.osdHideTimer.control = "start"
    end if
end sub

sub triggerPrevEpisode()
    req = m.currentRequest
    if req = invalid or req.prevEpisode = invalid then
        showOsdOverlay(false)
        if m.osdSubtitleLabel <> invalid then m.osdSubtitleLabel.text = "Você já está no primeiro episódio."
        return
    end if
    if m.episodeTransitionInFlight = true then return
    m.episodeTransitionInFlight = true
    closeEpisodeDrawer(false)
    saveCurrentPlaybackProgress(true)
    m.top.prevEpisodeRequest = { previousSessionId: req.sessionId, episode: req.prevEpisode, request: req }
end sub

sub seekRelativeSeconds(deltaSecs as integer)
    if m.rokuVideo = invalid or m.currentRequest = invalid then return
    normT = NormalizeMediaTypeKey(SafeToString(m.currentRequest.itemType, "movie"))
    if normT = "live" then return

    curState = LCase(SafeToString(m.rokuVideo.state, ""))
    realPos = m.currentPositionSecs
    if m.rokuVideo.position <> invalid and int(m.rokuVideo.position) >= 0 then realPos = int(m.rokuVideo.position)

    if curState = "finished" or curState = "error" or curState = "stopped" or curState = "none" or curState = "" then
        print "[SEEK_TRACE] action=ignored delta=" + deltaSecs.ToStr() + " from=" + realPos.ToStr() + " target=-1 stateBefore=" + curState + " stateAfter=" + curState + " realPos=" + realPos.ToStr() + " retry=0"
        return
    end if

    basePos = realPos
    if m.userSeekPending = true and m.userSeekTargetPos >= 0 then basePos = m.userSeekTargetPos
    targetPos = basePos + deltaSecs
    if targetPos < 0 then targetPos = 0
    if m.currentDurationSecs > 5 and targetPos >= m.currentDurationSecs then targetPos = m.currentDurationSecs - 5
    if targetPos < 0 then targetPos = 0

    ' Apenas um seek pendente por vez: novo comando substitui o anterior sem acumular timers.
    m.userSeekPending = true
    m.userSeekOriginPos = basePos
    m.userSeekTargetPos = targetPos
    m.userSeekDelta = deltaSecs
    m.userSeekRetries = 0
    m.userSeekStateBefore = curState

    verb = "Avançando"
    if deltaSecs < 0 then verb = "Retrocedendo"

    if curState = "buffering" then
        m.userSeekQueuedForBuffering = true
        m.userSeekKeepPaused = false
        if m.osdSubtitleLabel <> invalid then m.osdSubtitleLabel.text = verb + " para " + FormatDurationSeconds(targetPos) + " (aguardando buffer)..."
        print "[SEEK_TRACE] action=queued_buffering delta=" + deltaSecs.ToStr() + " from=" + basePos.ToStr() + " target=" + targetPos.ToStr() + " stateBefore=buffering stateAfter=buffering realPos=" + realPos.ToStr() + " retry=0"
        showOsdOverlay(false, true)
        return
    end if

    m.userSeekQueuedForBuffering = false
    m.userSeekKeepPaused = (curState = "paused")
    ' Nao sobrescreve m.currentPositionSecs antes da confirmacao real (tolerancia +-3s).
    m.rokuVideo.seek = targetPos
    if m.osdSubtitleLabel <> invalid then m.osdSubtitleLabel.text = verb + " para " + FormatDurationSeconds(targetPos) + "..."
    if m.postPlaySeekTimer <> invalid then
        m.postPlaySeekTimer.control = "stop"
        m.postPlaySeekTimer.control = "start"
    end if
    stateAfter = LCase(SafeToString(m.rokuVideo.state, ""))
    actName = "sent_playing"
    if m.userSeekKeepPaused then actName = "sent_paused"
    print "[SEEK_TRACE] action=" + actName + " delta=" + deltaSecs.ToStr() + " from=" + basePos.ToStr() + " target=" + targetPos.ToStr() + " stateBefore=" + curState + " stateAfter=" + stateAfter + " realPos=" + realPos.ToStr() + " retry=0"
    showOsdOverlay(false, true)
end sub

sub togglePlayPauseAction()
    if m.rokuVideo = invalid then return
    curState = LCase(SafeToString(m.rokuVideo.state, ""))
    if curState = "paused" then
        m.userSeekKeepPaused = false
        m.rokuVideo.control = "resume"
        print "[PLAYER_TRACE] action=toggle stateBefore=paused command=resume"
    else if curState = "playing" then
        m.rokuVideo.control = "pause"
        print "[PLAYER_TRACE] action=toggle stateBefore=playing command=pause"
    else if curState = "buffering" then
        print "[PLAYER_TRACE] toggle ignorado durante buffering stateBefore=buffering"
        showOsdOverlay(false, true)
        return
    else
        print "[PLAYER_TRACE] toggle ignorado stateBefore=" + curState
        return
    end if
    showOsdOverlay(false, true)
end sub

sub executeFocusedOsdAction()
    ' Mapa de zonas do OSD (P0-5):
    ' - "transport": botoes 0..5 (Anterior, -30s, Play/Pause, +30s, Proximo, Episodios)
    ' - "back": botao Voltar no topo; exige 2x OK na zona "back" (1o OK arma confirmacao visual)
    '   para impedir que um up acidental + OK feche o player sem querer. Tecla fisica Back fecha direto.
    if m.osdFocusedZone = "back" then
        if m.backZoneConfirmed <> true then
            m.backZoneConfirmed = true
            updateOsdFocusVisual()
            print "[PLAYER_TRACE] action=back_zone_armed zone=back"
            showOsdOverlay(false, true)
            return
        end if
        m.backZoneConfirmed = false
        print "[PLAYER_TRACE] action=back_zone_confirmed_exit zone=back"
        closePlayerSafely()
        return
    end if
    m.backZoneConfirmed = false
    if m.osdVisibleButtons = invalid or m.osdControlIndex < 0 or m.osdControlIndex >= m.osdVisibleButtons.Count() then return
    btnId = m.osdVisibleButtons[m.osdControlIndex]
    print "[PLAYER_TRACE] action=execute_osd zone=transport idx=" + m.osdControlIndex.ToStr() + " btnId=" + btnId.ToStr()
    if btnId = 0 then
        triggerPrevEpisode()
    else if btnId = 1 then
        seekRelativeSeconds(-30)
    else if btnId = 2 then
        togglePlayPauseAction()
    else if btnId = 3 then
        seekRelativeSeconds(30)
    else if btnId = 4 then
        triggerNextEpisode()
    else if btnId = 5 then
        openEpisodeDrawer()
    end if
end sub

sub onOsdHideTimerFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=VideoPlayerScreen callback=onOsdHideTimerFired"
    if m.playbackActive = false or not m.top.visible then return
    if m.rokuVideo.state = "playing" then
        m.backZoneConfirmed = false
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

sub saveCurrentPlaybackProgress(forceFinal = false as boolean)
    req = m.currentRequest
    if req = invalid then return
    itemType = NormalizeMediaTypeKey(SafeToString(req.itemType, SafeToString(req.contentType, "movie")))
    if itemType = "live" then return

    effPos = m.currentPositionSecs
    if effPos <= 0 and m.rokuVideo <> invalid and m.rokuVideo.position <> invalid then effPos = int(m.rokuVideo.position)
    if effPos <= 0 then effPos = m.lastKnownPos
    effDur = m.currentDurationSecs
    if effDur <= 0 and m.rokuVideo <> invalid and m.rokuVideo.duration <> invalid then effDur = int(m.rokuVideo.duration)
    if effDur <= 0 then effDur = m.lastKnownDur
    if effDur <= 0 then effDur = SafeToInt(req.durationSecs, 0)

    if effDur > 0 and effPos >= 10 then
        isCompleted = IsPlaybackCompleted(effPos, effDur)
        checkpointInterval = 10
        if not forceFinal and not isCompleted and m.lastSavedPosition > 0 and Abs(effPos - m.lastSavedPosition) < checkpointInterval and m.lastSavedDuration = effDur then
            return
        end if

        m.lastSavedPosition = effPos
        m.lastSavedDuration = effDur
        print "[JESSFLIX_LOG][PLAYBACK_PROGRESS_SAVE] session=" + SafeToInt(req.sessionId, 0).ToStr() + " position=" + effPos.ToStr() + " duration=" + effDur.ToStr() + " completed=" + isCompleted.ToStr()
        m.top.progressReport = {
            sessionId: req.sessionId,
            scopeKey: m.top.scopeKey,
            item: req,
            positionSecs: effPos,
            durationSecs: effDur,
            isCompleted: isCompleted,
            forceSave: forceFinal
        }
    end if
end sub

sub stopAndCleanVideo()
    wasActive = (m.playbackActive = true or (m.rokuVideo <> invalid and m.rokuVideo.content <> invalid))
    m.playbackActive = false
    m.userSeekPending = false
    m.userSeekQueuedForBuffering = false
    m.userSeekKeepPaused = false
    closeEpisodeDrawer(false)
    if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
    if m.postPlaySeekTimer <> invalid then m.postPlaySeekTimer.control = "stop"
    if m.nextEpisodeTimer <> invalid then m.nextEpisodeTimer.control = "stop"
    if m.nextEpisodeOverlay <> invalid then m.nextEpisodeOverlay.visible = false
    m.nextEpisodeOverlayVisible = false
    m.reconnectPending = false
    m.openWatchdogTimer.control = "stop"
    m.progressSaveTimer.control = "stop"
    m.osdHideTimer.control = "stop"
    if m.zappingHideTimer <> invalid then m.zappingHideTimer.control = "stop"
    saveCurrentPlaybackProgress(true)
    if m.top.previewMode and wasActive then
        print "[JESSFLIX_LOG][PREVIEW_STOPPED]"
        if m.currentRequest <> invalid then m.top.previewStatus = {id: SafeToString(m.currentRequest.id, ""), state: "stopped", title: SafeToString(m.currentRequest.title, "")}
        updatePreviewOverlayText("stopped")
    end if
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
    if m.currentRequest <> invalid then
        curTitle = SafeToString(m.currentRequest.title, "")
        if m.previewChannelLabel <> invalid then m.previewChannelLabel.text = curTitle
        st = "stopped"
        if m.playbackActive = true and m.rokuVideo <> invalid and m.rokuVideo.content <> invalid then st = SafeToString(m.rokuVideo.state, "playing")
        m.top.previewStatus = {id: SafeToString(m.currentRequest.id, ""), state: st, title: curTitle}
        updatePreviewOverlayText(st)
    end if
    print "[JESSFLIX_LOG][PREVIEW_DEMOTED] Video resized smoothly to preview window"
end sub

sub closePlayerSafely()
    if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
    m.reconnectPending = false
    reqType = ""
    if m.currentRequest <> invalid then reqType = SafeToString(m.currentRequest.itemType, SafeToString(m.currentRequest.contentType, ""))
    if reqType <> "live" then
        stopAndCleanVideo()
    else if (not m.top.previewMode and m.top.keepPreviewOnLiveBack <> true) or m.errorOverlay.visible = true then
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
    traceBtnId = -1
    if m.osdFocusedZone = "transport" and m.osdVisibleButtons <> invalid and m.osdControlIndex >= 0 and m.osdControlIndex < m.osdVisibleButtons.Count() then
        traceBtnId = m.osdVisibleButtons[m.osdControlIndex]
    end if
    traceState = ""
    if m.rokuVideo <> invalid then traceState = SafeToString(m.rokuVideo.state, "")
    traceOsdVis = (m.osdOverlay <> invalid and m.osdOverlay.visible = true)
    print "[PLAYER_TRACE] key=" + key + " osdVisible=" + traceOsdVis.ToStr() + " zone=" + SafeToString(m.osdFocusedZone, "transport") + " idx=" + m.osdControlIndex.ToStr() + " btnId=" + traceBtnId.ToStr() + " state=" + traceState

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
                m.failedUrls = {}
                m.candidateIndex = findNextValidCandidateIndex(0)
                if m.candidateIndex < 0 then m.candidateIndex = 0
                startCandidateStream(m.candidateIndex)
            else
                closePlayerSafely()
            end if
            return true
        end if
        return true
    end if

    if m.episodeDrawerOpen = true then
        return onEpisodeDrawerKey(key)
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
    isSeriesItem = (m.currentRequest <> invalid and NormalizeMediaTypeKey(SafeToString(m.currentRequest.itemType, SafeToString(m.currentRequest.contentType, "movie"))) = "series")
    if not m.top.previewMode and isLiveItem and (key = "up" or key = "down") then
        if m.channelList <> invalid and m.channelList.Count() > 1 then
            if key = "up" then
                zapToChannel(m.channelIndex - 1)
            else
                zapToChannel(m.channelIndex + 1)
            end if
        else
            zapDir = 1
            if key = "up" then zapDir = -1
            if m.zappingOverlay <> invalid then
                if m.zappingNameLabel <> invalid then m.zappingNameLabel.text = SafeToString(m.currentRequest.title, "TV ao vivo")
                if m.zappingStatusLabel <> invalid then m.zappingStatusLabel.text = "Trocando canal..."
                m.zappingOverlay.visible = true
                if m.zappingHideTimer <> invalid then
                    m.zappingHideTimer.control = "stop"
                    m.zappingHideTimer.control = "start"
                end if
            end if
            m.top.zapRequest = {
                direction: zapDir,
                sessionId: SafeToInt(m.currentRequest.sessionId, 0),
                currentId: SafeToString(m.currentRequest.id, ""),
                categoryId: SafeToString(m.currentRequest.categoryId, "")
            }
        end if
        return true
    end if

    if m.top.previewMode = true then return false

    if key = "back" then
        closePlayerSafely()
        return true
    end if

    if key = "play" or key = "pause" then
        togglePlayPauseAction()
        return true
    else if key = "fastforward" then
        seekRelativeSeconds(30)
        return true
    else if key = "rewind" then
        seekRelativeSeconds(-30)
        return true
    else if key = "options" then
        return false
    end if

    ' P0-1: Se controles estao ocultos, NUNCA resetar foco para Play:
    ' - OK acorda o OSD mantendo foco anterior sem executar acao nesse primeiro OK.
    ' - left/right acordam o OSD e ja movem o foco uma posicao na direcao apertada.
    ' - up/down acordam o OSD mantendo a zona anterior.
    if not m.osdOverlay.visible then
        if key = "OK" then
            showOsdOverlay(false, true)
            return true
        else if key = "left" then
            showOsdOverlay(false, true)
            if m.osdFocusedZone = "transport" and m.osdVisibleButtons <> invalid and m.osdVisibleButtons.Count() > 0 then
                if m.osdControlIndex > 0 then m.osdControlIndex = m.osdControlIndex - 1
                updateOsdFocusVisual()
            end if
            return true
        else if key = "right" then
            showOsdOverlay(false, true)
            if m.osdFocusedZone = "transport" and m.osdVisibleButtons <> invalid and m.osdVisibleButtons.Count() > 0 then
                if m.osdControlIndex + 1 < m.osdVisibleButtons.Count() then m.osdControlIndex = m.osdControlIndex + 1
                updateOsdFocusVisual()
            end if
            return true
        else if key = "up" or key = "down" then
            showOsdOverlay(false, true)
            return true
        end if
        return false
    end if

    ' Controles visiveis: direcionais SOMENTE movimentam foco (NUNCA executam acoes); apenas OK executa.
    if key = "left" then
        if m.osdFocusedZone = "transport" and m.osdVisibleButtons <> invalid and m.osdVisibleButtons.Count() > 0 then
            if m.osdControlIndex > 0 then m.osdControlIndex = m.osdControlIndex - 1
            updateOsdFocusVisual()
        end if
        showOsdOverlay(false, true)
        return true
    else if key = "right" then
        if m.osdFocusedZone = "transport" and m.osdVisibleButtons <> invalid and m.osdVisibleButtons.Count() > 0 then
            if m.osdControlIndex + 1 < m.osdVisibleButtons.Count() then m.osdControlIndex = m.osdControlIndex + 1
            updateOsdFocusVisual()
        end if
        showOsdOverlay(false, true)
        return true
    else if key = "up" then
        if m.osdFocusedZone = "transport" then
            m.osdFocusedZone = "back"
            m.backZoneConfirmed = false
            updateOsdFocusVisual()
        end if
        showOsdOverlay(false, true)
        return true
    else if key = "down" then
        if m.osdFocusedZone = "back" then
            m.osdFocusedZone = "transport"
            m.backZoneConfirmed = false
            updateOsdFocusVisual()
        end if
        showOsdOverlay(false, true)
        return true
    else if key = "OK" then
        executeFocusedOsdAction()
        return true
    end if

    return true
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
        m.rokuVideo.enableUI = false
        ' Na promocao preview->tela cheia durante buffering, reinicia o watchdog com tempo de tela cheia sem reiniciar o stream
        if m.playbackActive = true and m.hasStartedPlaying <> true and m.openWatchdogTimer <> invalid then
            m.openWatchdogTimer.control = "stop"
            hasNextProm = (findNextValidCandidateIndex(m.candidateIndex + 1) >= 0)
            if hasNextProm then m.openWatchdogTimer.duration = 14 else m.openWatchdogTimer.duration = 25
            m.openWatchdogTimer.control = "start"
        end if
        restorePlayerFocus()
    end if
    onPreviewFocusChanged()
end sub

sub onPreviewFocusChanged()
    showBorder = (m.top.previewMode = true and m.top.previewFocused = true)
    if m.previewFocusBorders <> invalid then
        for each b in m.previewFocusBorders
            if b <> invalid then b.visible = showBorder
        end for
    end if
    curSt = "playing"
    if m.playbackActive <> true or m.rokuVideo = invalid or m.rokuVideo.content = invalid then curSt = "stopped"
    if m.rokuVideo <> invalid and m.rokuVideo.state = "error" then curSt = "error"
    updatePreviewOverlayText(curSt)
end sub

sub updatePreviewOverlayText(stateStr as string)
    if m.previewActionLabel = invalid then return
    if stateStr = "error" then
        m.previewActionLabel.text = "Prévia indisponível • OK no canal para tentar novamente"
        m.previewActionLabel.color = "0xFFB300FF"
    else if stateStr = "stopped" then
        m.previewActionLabel.text = "Prévia encerrada • Selecione um canal na lista"
        m.previewActionLabel.color = "0xCFCFD9FF"
    else if m.top.previewFocused = true then
        m.previewActionLabel.text = "▶ OK: Abrir este canal em tela cheia   •   ◀ Voltar para lista"
        m.previewActionLabel.color = "0xFFFFFFFF"
    else
        m.previewActionLabel.text = "▶ Play ou ▶ → OK: Abrir prévia em tela cheia"
        m.previewActionLabel.color = "0xFFFFFFFF"
    end if
end sub

sub onChannelListChanged()
    if type(m.top.channelList) = "roArray" then
        m.channelList = m.top.channelList
    else
        m.channelList = []
    end if
end sub

sub onChannelIndexChanged()
    idx = SafeToInt(m.top.channelIndex, 0)
    if idx < 0 then idx = 0
    if m.channelList <> invalid and m.channelList.Count() > 0 and idx >= m.channelList.Count() then idx = m.channelList.Count() - 1
    m.channelIndex = idx
end sub

sub stopPlayback()
    stopAndCleanVideo()
end sub

sub restorePlayerFocus()
    if m.top.previewMode = true then return
    if m.errorOverlay.visible then
        if m.errorFocusCatcher <> invalid then
            m.errorFocusCatcher.setFocus(true)
        else
            m.top.setFocus(true)
        end if
    else if m.episodeDrawerOpen and m.episodeDrawerFocusCatcher <> invalid then
        m.episodeDrawerFocusCatcher.setFocus(true)
    else if m.osdFocusCatcher <> invalid then
        ' P0-2 (Fase 0: P2+H1 confirmada no telnet 8085): manter foco real no osdFocusCatcher
        ' em tela cheia (OSD visivel ou escondido) impede que <Video> consuma OK/setas nativamente
        ' mesmo com enableUI="false", garantindo que todas as teclas cheguem ao onKeyEvent.
        m.osdFocusCatcher.setFocus(true)
    else
        m.top.setFocus(true)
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
    if req = invalid or req.nextEpisode = invalid then return
    if m.episodeTransitionInFlight = true or m.nextEpTriggeredForSession = true then return
    m.episodeTransitionInFlight = true
    m.nextEpTriggeredForSession = true
    closeEpisodeDrawer(false)
    saveCurrentPlaybackProgress(true)
    m.top.nextEpisodeRequest = { previousSessionId: req.sessionId, episode: req.nextEpisode, request: req }
end sub

sub onSeriesEpisodesDataChanged()
    info = m.top.seriesEpisodesData
    if info = invalid or type(info) <> "roAssociativeArray" then
        m.drawerSeasons = []
        m.drawerEpisodesBySeason = {}
    else
        if info.seasons <> invalid and type(info.seasons) = "roArray" then
            m.drawerSeasons = info.seasons
        else
            m.drawerSeasons = []
        end if
        if info.episodesBySeason <> invalid and type(info.episodesBySeason) = "roAssociativeArray" then
            m.drawerEpisodesBySeason = info.episodesBySeason
        else
            m.drawerEpisodesBySeason = {}
        end if
    end if
    if m.episodeDrawerOpen then
        syncDrawerToCurrentEpisode()
        renderEpisodeDrawer()
    end if
end sub

sub onSeriesProgressMapChanged()
    pMap = m.top.seriesProgressMap
    if pMap <> invalid and type(pMap) = "roAssociativeArray" then
        m.drawerProgressMap = pMap
    else
        m.drawerProgressMap = {}
    end if
    if m.episodeDrawerOpen then renderEpisodeDrawer()
end sub

sub syncDrawerToCurrentEpisode()
    if m.drawerSeasons = invalid or m.drawerSeasons.Count() = 0 then
        m.drawerSeasonIdx = 0
        m.drawerSeasonOffset = 0
        m.drawerEpIdx = 0
        m.drawerEpOffset = 0
        return
    end if
    curEpId = ""
    curSeason = 1
    curEpNum = 1
    if m.currentRequest <> invalid then
        curEpId = SafeToString(m.currentRequest.id, "")
        if m.currentRequest.episode <> invalid then
            curSeason = SafeToInt(m.currentRequest.episode.seasonNumber, 1)
            curEpNum = SafeToInt(m.currentRequest.episode.episodeNum, 1)
        end if
    end if
    foundS = -1
    foundE = -1
    for sIdx = 0 to m.drawerSeasons.Count() - 1
        sKey = SafeToInt(m.drawerSeasons[sIdx].seasonNumber, 1).ToStr()
        eps = m.drawerEpisodesBySeason[sKey]
        if eps <> invalid and type(eps) = "roArray" then
            for eIdx = 0 to eps.Count() - 1
                ep = eps[eIdx]
                if curEpId <> "" and SafeToString(ep.id, "") = curEpId then
                    foundS = sIdx
                    foundE = eIdx
                    exit for
                end if
                if SafeToInt(ep.seasonNumber, 0) = curSeason and SafeToInt(ep.episodeNum, 0) = curEpNum and foundS < 0 then
                    foundS = sIdx
                    foundE = eIdx
                end if
            end for
        end if
        if foundS >= 0 and foundE >= 0 then exit for
    end for
    if foundS < 0 then foundS = 0
    if foundE < 0 then foundE = 0
    m.drawerSeasonIdx = foundS
    m.drawerEpIdx = foundE
    m.drawerSeasonOffset = Int(foundS / 7) * 7
    m.drawerEpOffset = Int(foundE / 5) * 5
end sub

sub openEpisodeDrawer()
    if m.currentRequest = invalid or m.top.previewMode then return
    itemType = NormalizeMediaTypeKey(SafeToString(m.currentRequest.itemType, SafeToString(m.currentRequest.contentType, "movie")))
    if itemType <> "series" then return
    if m.episodeDrawerOverlay = invalid then return
    m.episodeDrawerOpen = true
    m.drawerFocusZone = "episodes"
    m.osdOverlay.visible = false
    if m.osdHideTimer <> invalid then m.osdHideTimer.control = "stop"
    if m.nextEpisodeOverlayVisible then dismissNextEpisodePrompt()

    if m.drawerSeasons = invalid or m.drawerSeasons.Count() = 0 then
        info = m.top.seriesEpisodesData
        if info <> invalid and info.seasons <> invalid then
            onSeriesEpisodesDataChanged()
        else if m.currentRequest.parentItem <> invalid and m.currentRequest.parentItem.seasons <> invalid and m.currentRequest.parentItem.episodesBySeason <> invalid then
            m.top.seriesEpisodesData = m.currentRequest.parentItem
        else
            m.top.episodeListNeeded = {
                seriesId: SafeToString(m.currentRequest.seriesId, ""),
                sessionId: SafeToInt(m.currentRequest.sessionId, 0)
            }
        end if
    end if
    syncDrawerToCurrentEpisode()
    renderEpisodeDrawer()
    m.episodeDrawerOverlay.visible = true
    if m.episodeDrawerFocusCatcher <> invalid then m.episodeDrawerFocusCatcher.setFocus(true)
end sub

sub closeEpisodeDrawer(restoreFocusFlag = true as boolean)
    wasOpen = (m.episodeDrawerOpen = true)
    m.episodeDrawerOpen = false
    if m.episodeDrawerOverlay <> invalid then m.episodeDrawerOverlay.visible = false
    if m.drawerEpSlots <> invalid then
        for each epSlot in m.drawerEpSlots
            if epSlot <> invalid then
                epSlot.fallbackIconUri = ""
                epSlot.iconUri = ""
            end if
        end for
    end if
    if wasOpen and restoreFocusFlag then
        restorePlayerFocus()
    end if
end sub

sub renderEpisodeDrawer()
    if not m.episodeDrawerOpen then return
    seriesTitle = ""
    curEpId = ""
    seriesCover = ""
    if m.currentRequest <> invalid then
        seriesTitle = SafeToString(m.currentRequest.seriesTitle, SafeToString(m.currentRequest.title, "Episódios"))
        curEpId = SafeToString(m.currentRequest.id, "")
        seriesCover = SafeToString(m.currentRequest.iconUrl, "")
    end if
    if m.top.seriesEpisodesData <> invalid and SafeToString(m.top.seriesEpisodesData.cover, "") <> "" then
        seriesCover = SafeToString(m.top.seriesEpisodesData.cover, seriesCover)
    end if
    if m.epDrawerTitle <> invalid then m.epDrawerTitle.text = "Episódios"

    totalSeasons = m.drawerSeasons.Count()
    if m.drawerSeasonIdx >= totalSeasons then m.drawerSeasonIdx = totalSeasons - 1
    if m.drawerSeasonIdx < 0 then m.drawerSeasonIdx = 0
    if m.drawerSeasonIdx < m.drawerSeasonOffset then m.drawerSeasonOffset = m.drawerSeasonIdx
    if m.drawerSeasonIdx >= m.drawerSeasonOffset + 7 then m.drawerSeasonOffset = m.drawerSeasonIdx - 6
    if m.drawerSeasonOffset < 0 then m.drawerSeasonOffset = 0

    for i = 0 to 6
        sSlot = m.drawerSeasonSlots[i]
        if sSlot <> invalid then
            sIdx = m.drawerSeasonOffset + i
            if sIdx < totalSeasons then
                sObj = m.drawerSeasons[sIdx]
                sNumVal = SafeToInt(sObj.seasonNumber, sIdx + 1)
                epCntVal = SafeToInt(sObj.episodeCount, 0)
                if epCntVal <= 0 and m.drawerEpisodesBySeason <> invalid then
                    sEpsArr = m.drawerEpisodesBySeason[sNumVal.ToStr()]
                    if type(sEpsArr) = "roArray" then epCntVal = sEpsArr.Count()
                end if
                sSlot.visible = true
                sSlot.titleText = "TP " + sNumVal.ToStr()
                sSlot.badgeText = epCntVal.ToStr()
                sSlot.isSelected = (sIdx = m.drawerSeasonIdx)
                sSlot.isFocused = (m.drawerFocusZone = "seasons" and sIdx = m.drawerSeasonIdx)
            else
                sSlot.visible = false
                sSlot.isFocused = false
                sSlot.isSelected = false
            end if
        end if
    end for

    activeEps = []
    seasonCover = ""
    if totalSeasons > 0 and m.drawerSeasonIdx < totalSeasons then
        curSeasonObj = m.drawerSeasons[m.drawerSeasonIdx]
        seasonCover = SafeToString(curSeasonObj.cover, "")
        sKey = SafeToInt(curSeasonObj.seasonNumber, 1).ToStr()
        if m.drawerEpisodesBySeason <> invalid and m.drawerEpisodesBySeason.DoesExist(sKey) then
            activeEps = m.drawerEpisodesBySeason[sKey]
        end if
    end if
    totalEps = activeEps.Count()
    if m.drawerEpIdx >= totalEps then m.drawerEpIdx = totalEps - 1
    if m.drawerEpIdx < 0 then m.drawerEpIdx = 0
    if m.drawerEpIdx < m.drawerEpOffset then m.drawerEpOffset = m.drawerEpIdx
    if m.drawerEpIdx >= m.drawerEpOffset + 5 then m.drawerEpOffset = m.drawerEpIdx - 4
    if m.drawerEpOffset < 0 then m.drawerEpOffset = 0

    for i = 0 to 4
        epSlot = m.drawerEpSlots[i]
        if epSlot <> invalid then
            eIdx = m.drawerEpOffset + i
            if eIdx < totalEps then
                epObj = activeEps[eIdx]
                epId = SafeToString(epObj.id, "")
                epSlot.visible = true
                thumbChain = ResolveEpisodeThumbnailChain(epObj, seasonCover, seriesCover)
                epSlot.fallbackIconUri = thumbChain.fallback
                epSlot.iconUri = thumbChain.primary
                epSlot.itemNumber = "E" + SafeToInt(epObj.episodeNum, 1).ToStr()
                epSlot.titleText = SafeToString(epObj.title, "Episódio")
                epDur = SafeToInt(epObj.durationSecs, 0)
                epSt = invalid
                if m.drawerProgressMap <> invalid and epId <> "" then epSt = m.drawerProgressMap[epId]
                subTxt = "T" + SafeToInt(epObj.seasonNumber, 1).ToStr() + " • E" + SafeToInt(epObj.episodeNum, 1).ToStr()
                if epDur > 0 then subTxt = subTxt + " • " + FormatDurationSeconds(epDur)
                isNowPlaying = (curEpId <> "" and epId = curEpId)
                isDone = (epSt <> invalid and epSt.completed = true)
                savedPos = 0
                if epSt <> invalid then savedPos = SafeToInt(epSt.positionSecs, 0)
                if isNowPlaying then
                    epSlot.badgeText = "EP " + Right("0" + SafeToInt(epObj.episodeNum, 1).ToStr(), 2)
                    epSlot.isSelected = true
                    epSlot.isCompleted = false
                    subTxt = "Assistindo agora"
                    if epDur > 0 and m.currentPositionSecs >= 10 then
                        epSlot.progressRatio = (m.currentPositionSecs / epDur)
                    else
                        epSlot.progressRatio = 0.04
                    end if
                else if isDone then
                    epSlot.badgeText = "EP " + Right("0" + SafeToInt(epObj.episodeNum, 1).ToStr(), 2)
                    epSlot.isSelected = false
                    epSlot.isCompleted = true
                    subTxt = "Assistido"
                    epSlot.progressRatio = 1.0
                else if savedPos >= 10 then
                    epSlot.badgeText = "EP " + Right("0" + SafeToInt(epObj.episodeNum, 1).ToStr(), 2)
                    epSlot.isSelected = false
                    epSlot.isCompleted = false
                    subTxt = subTxt + " • Em " + FormatDurationSeconds(savedPos)
                    if epDur > 0 then epSlot.progressRatio = (savedPos / epDur) else epSlot.progressRatio = 0.05
                else
                    epSlot.badgeText = "EP " + Right("0" + SafeToInt(epObj.episodeNum, 1).ToStr(), 2)
                    epSlot.isSelected = false
                    epSlot.isCompleted = false
                    epSlot.progressRatio = -1.0
                end if
                epSlot.subtitleText = subTxt
                epSlot.isFocused = (m.drawerFocusZone = "episodes" and eIdx = m.drawerEpIdx)
            else
                epSlot.visible = false
                epSlot.fallbackIconUri = ""
                epSlot.iconUri = ""
                epSlot.progressRatio = -1.0
                epSlot.isCompleted = false
                epSlot.isSelected = false
                epSlot.isFocused = false
            end if
        end if
    end for

    if m.epDrawerFooterLabel <> invalid then
        if totalSeasons = 0 then
            m.epDrawerFooterLabel.text = "Carregando lista de temporadas e episódios..."
        else if totalEps = 0 then
            m.epDrawerFooterLabel.text = "Nenhum episódio disponível nesta temporada."
        else
            m.epDrawerFooterLabel.text = "Episódio " + (m.drawerEpIdx + 1).ToStr() + " de " + totalEps.ToStr() + " • [Voltar] Fechar sem pausar"
        end if
    end if
end sub

function onEpisodeDrawerKey(key as string) as boolean
    if key = "back" or key = "options" then
        closeEpisodeDrawer(true)
        return true
    end if

    totalSeasons = m.drawerSeasons.Count()
    activeEps = []
    if totalSeasons > 0 and m.drawerSeasonIdx >= 0 and m.drawerSeasonIdx < totalSeasons then
        sKey = SafeToInt(m.drawerSeasons[m.drawerSeasonIdx].seasonNumber, 1).ToStr()
        if m.drawerEpisodesBySeason <> invalid and m.drawerEpisodesBySeason.DoesExist(sKey) then
            activeEps = m.drawerEpisodesBySeason[sKey]
        end if
    end if
    totalEps = activeEps.Count()

    if m.drawerFocusZone = "seasons" then
        if key = "up" and m.drawerSeasonIdx > 0 then
            m.drawerSeasonIdx = m.drawerSeasonIdx - 1
            m.drawerEpIdx = 0
            m.drawerEpOffset = 0
            renderEpisodeDrawer()
        else if key = "down" and (m.drawerSeasonIdx + 1) < totalSeasons then
            m.drawerSeasonIdx = m.drawerSeasonIdx + 1
            m.drawerEpIdx = 0
            m.drawerEpOffset = 0
            renderEpisodeDrawer()
        else if (key = "right" or key = "OK") and totalEps > 0 then
            m.drawerFocusZone = "episodes"
            renderEpisodeDrawer()
        end if
        return true
    end if

    if key = "left" then
        if totalSeasons > 0 then
            m.drawerFocusZone = "seasons"
            renderEpisodeDrawer()
        end if
        return true
    else if key = "up" and m.drawerEpIdx > 0 then
        m.drawerEpIdx = m.drawerEpIdx - 1
        renderEpisodeDrawer()
        return true
    else if key = "down" and (m.drawerEpIdx + 1) < totalEps then
        m.drawerEpIdx = m.drawerEpIdx + 1
        renderEpisodeDrawer()
        return true
    else if key = "OK" or key = "play" then
        confirmDrawerEpisodeSelection()
        return true
    end if
    return true
end function

sub confirmDrawerEpisodeSelection()
    if m.currentRequest = invalid or m.episodeTransitionInFlight = true then return
    totalSeasons = m.drawerSeasons.Count()
    if m.drawerSeasonIdx < 0 or m.drawerSeasonIdx >= totalSeasons then return
    sNum = SafeToInt(m.drawerSeasons[m.drawerSeasonIdx].seasonNumber, 1)
    eps = m.drawerEpisodesBySeason[sNum.ToStr()]
    if eps = invalid or m.drawerEpIdx < 0 or m.drawerEpIdx >= eps.Count() then return
    chosenEp = eps[m.drawerEpIdx]
    if chosenEp = invalid then return
    if SafeToString(chosenEp.id, "") = SafeToString(m.currentRequest.id, "") then
        closeEpisodeDrawer(true)
        return
    end if
    m.episodeTransitionInFlight = true
    saveCurrentPlaybackProgress(true)
    reqSnapshot = m.currentRequest
    closeEpisodeDrawer(false)
    m.top.episodeSwitchRequest = {
        previousSessionId: reqSnapshot.sessionId,
        request: reqSnapshot,
        episode: chosenEp,
        seasonNumber: sNum
    }
end sub

sub dismissNextEpisodePrompt()
    if m.nextEpisodeTimer <> invalid then m.nextEpisodeTimer.control = "stop"
    if m.nextEpisodeOverlay <> invalid then m.nextEpisodeOverlay.visible = false
    m.nextEpisodeOverlayVisible = false
    m.nextEpisodeDismissed = true
    print "[NEXT_EPISODE][DISMISSED]"
end sub

sub zapToChannel(targetIndex as integer)
    if m.channelList = invalid or m.channelList.Count() = 0 then return
    cnt = m.channelList.Count()
    if targetIndex < 0 then targetIndex = cnt - 1
    if targetIndex >= cnt then targetIndex = 0
    m.lastChannelIndex = SafeToInt(m.channelIndex, 0)
    m.channelIndex = targetIndex
    rawCh = m.channelList[targetIndex]
    if rawCh = invalid then return

    prevSessionId = 0
    prevNavGen = 0
    prevScope = m.top.scopeKey
    if m.currentRequest <> invalid then
        prevSessionId = SafeToInt(m.currentRequest.sessionId, 0)
        prevNavGen = SafeToInt(m.currentRequest.navigationGeneration, 0)
        if SafeToString(m.currentRequest.scopeKey, "") <> "" then prevScope = SafeToString(m.currentRequest.scopeKey, prevScope)
    end if
    newCh = {}
    for each k in rawCh
        newCh[k] = rawCh[k]
    end for
    newCh.itemType = "live"
    newCh.contentType = "live"
    newCh.sessionId = prevSessionId
    newCh.navigationGeneration = prevNavGen
    newCh.scopeKey = prevScope

    chName = SafeToString(newCh.title, "Canal " + (targetIndex + 1).ToStr())
    chNum = (targetIndex + 1).ToStr()
    epgText = SafeToString(newCh.epgTitle, "Programação ao vivo")

    print "[ZAPPING][CHANNEL_CHANGED] index=" + targetIndex.ToStr() + " id=" + SafeToString(newCh.id, "") + " name=" + chName
    m.zappingNumberLabel.text = chNum
    m.zappingNameLabel.text = chName
    m.zappingEpgLabel.text = epgText
    m.zappingStatusLabel.text = "Sintonizando..."
    m.zappingOverlay.visible = true
    m.zappingHideTimer.control = "stop"
    m.zappingHideTimer.control = "start"

    m.openWatchdogTimer.control = "stop"
    m.progressSaveTimer.control = "stop"
    if m.reconnectTimer <> invalid then m.reconnectTimer.control = "stop"
    m.reconnectPending = false
    m.liveReconnectAttempts = 0
    m.hasStartedPlaying = false
    m.failedUrls = {}
    m.videoLoadClock = PerfStart()
    m.liveStageClock = PerfStart()
    m.liveOkOffsetMs = 0
    m.firstFrameLogged = false
    m.currentRequest = newCh
    m.osdTitleLabel.text = chName
    if m.previewChannelLabel <> invalid then m.previewChannelLabel.text = chName
    m.top.previewStatus = {id: SafeToString(newCh.id, ""), state: "buffering", title: chName}

    zapCandidates = newCh.candidates
    if (zapCandidates = invalid or type(zapCandidates) <> "roArray" or zapCandidates.Count() = 0) and m.liveAuthContext <> invalid then
        zStreamId = SafeToInt(newCh.streamId, SafeToInt(newCh.id, 0))
        if zStreamId > 0 then
            zapCandidates = BuildRokuLiveStreamCandidates(SafeToString(m.liveAuthContext.serverUrl, ""), SafeToString(m.liveAuthContext.username, ""), SafeToString(m.liveAuthContext.password, ""), zStreamId, SafeToString(newCh.directSource, ""), m.liveAuthContext.allowedOutputFormats)
        end if
    end if
    print "[LIVE_TRACE] stage=zap_direct index=" + targetIndex.ToStr() + " streamId=" + SafeToString(newCh.id, "") + " total=" + cnt.ToStr() + " ms=0"
    m.candidates = normalizeCandidatesList(zapCandidates, newCh.streamUrl, newCh.streamFormat, true)
    m.candidates = prioritizeMemorizedLiveCandidates(m.candidates, SafeToString(newCh.id, ""))
    m.candidateIndex = findNextValidCandidateIndex(0)
    if m.candidateIndex >= 0 then
        startCandidateStream(m.candidateIndex)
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
