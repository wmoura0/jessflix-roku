' =============================================================================
' MainScene.brs — Controlador principal da cena, pilha de navegação entre telas,
' inicialização automática direto no catálogo, recepção LAN via InputListenerTask,
' substituição atômica de lista M3U/Xtream e integração assíncrona com Tasks.
' Nenhum acesso a roRegistrySection, roFileSystem ou roUrlTransfer ocorre na
' Render Thread.
' =============================================================================
sub init()
    m.bootTimer = PerfStart()
    print "[BOOT] MainScene initialized"
    print "[HOME][BOOT_START] Iniciando boot do JessFlix Roku v" + GetInstalledAppVersion("3.2.3")
    m.figmaSidebar=m.top.findNode("globalSidebar")
    m.globalHeader=m.top.findNode("globalHeader")
    m.figmaSidebar.observeField("selectedIndex","onGlobalSidebarSelected")
    m.figmaSidebar.observeField("dismiss","onGlobalSidebarDismissed")
    m.figmaSidebar.observeField("backRequested","onGlobalSidebarBack")
    m.top.backgroundURI = ""
    m.top.backgroundColor = "0x030304FF"

    ' Referências às Telas
    m.splashScreen = m.top.findNode("splashScreen")
    if m.splashScreen <> invalid then print "[BOOT] Splash created"
    m.diagnosticOverlay = m.top.findNode("diagnosticOverlay")
    m.homeScreen = m.top.findNode("homeScreen")
    if m.homeScreen <> invalid then print "[BOOT] Home created"
    m.sectionScreen = m.top.findNode("sectionScreen")
    m.loginScreen = m.top.findNode("loginScreen")
    m.detailScreen = m.top.findNode("detailScreen")
    m.searchScreen = m.top.findNode("searchScreen")
    m.settingsScreen = m.top.findNode("settingsScreen")
    m.categoryManager = m.top.findNode("categoryManager")
    m.categoryManager.observeField("navigateBack", "onScreenNavigateBack")
    m.categoryManager.observeField("visibilityAction", "onCategoryVisibilityChanged")
    m.videoPlayerScreen = m.top.findNode("videoPlayerScreen")
    m.exitModalGroup = m.top.findNode("exitModalGroup")
    m.exitModalFocusCatcher = m.top.findNode("exitModalFocusCatcher")

    ' Referências às Tasks Assíncronas (Background Threads)
    m.storageTask = m.top.findNode("storageTask")
    if m.storageTask <> invalid then print "[BOOT] StorageTask created"
    m.startupWatchdog = m.top.findNode("startupWatchdog")
    if m.startupWatchdog <> invalid then m.startupWatchdog.observeField("fire", "onStartupWatchdogFired")
    m.startupState = "INITIALIZING"
    m.xtreamTask = m.top.findNode("xtreamTask")
    m.m3uTask = m.top.findNode("m3uTask")
    m.inputTask = m.top.findNode("inputTask")
    m.cloudSyncTask = m.top.findNode("cloudSyncTask")
    m.cloudSyncRetryTimer = m.top.findNode("cloudSyncRetryTimer")
    m.cloudSyncBusy = false
    m.cloudSyncRequestCounter = 0
    m.cloudSyncActiveToken = 0
    m.cloudSyncBackoffSecs = 30
    m.cloudSyncPendingOp = invalid
    m.cloudSyncState = {
        enabled: false,
        isPaired: false,
        maskedCode: "",
        lastSyncAtMs: 0.0#,
        lastSyncStatus: "unconfigured",
        lastErrorMessage: "",
        pendingCount: 0
    }
    if m.cloudSyncTask <> invalid then m.cloudSyncTask.observeField("response", "onCloudSyncResponse")
    if m.cloudSyncRetryTimer <> invalid then m.cloudSyncRetryTimer.observeField("fire", "onCloudSyncRetryTimerFired")
    m.playbackProbe = m.top.findNode("playbackProbe")
    m.playbackProbe.observeField("response", "onPlaybackProbeResponse")
    m.playbackProbe.observeField("state", "processPlaybackProbe")
    m.probeBusy = false
    m.pendingProbe = invalid
    m.videoPlayerScreen.observeField("diagnosticRequest", "onPlaybackDiagnosticRequest")
    m.catalogTask = m.top.findNode("catalogTask")
    m.catalogWatchdog = m.top.findNode("catalogWatchdog")
    m.catalogWatchdog.observeField("fire", "onCatalogDeadline")
    m.catalogTask.observeField("response", "onCatalogResponse")
    m.catalogTask.observeField("state", "onCatalogStateChanged")
    m.diskCatalogs = []
    m.diskFailures = {}
    m.catalogQueue = []
    m.catalogBusy = false
    m.catalogRevision = 0
    m.catalogDirty = false
    m.catalogRequestCounter = 0
    m.homeRevision = 0
    m.homeProjectionRevision = 0
    m.homeProjectionSnapshot = invalid
    m.homeSeeds = {}
    m.pendingSectionPage = invalid
    m.appliedHomeRevision = -1
    m.hiddenCategories = {live: {}, movies: {}, series: {}}
    m.navigationEpoch = 0
    m.navigationGeneration = 0
    m.activePlaybackSession = 0
    m.liveZapCategoryId = ""
    m.liveZapCurrentId = ""
    m.activeDetailId = 0
    m.navTransitionBusy = false
    m.xtreamWatchdog = m.top.findNode("xtreamWatchdog")
    m.xtreamWatchdog.observeField("fire", "onXtreamWatchdogFired")
    m.categoryLoadWatchdog = m.top.findNode("categoryLoadWatchdog")
    if m.categoryLoadWatchdog <> invalid then m.categoryLoadWatchdog.observeField("fire", "onCategoryLoadWatchdogFired")
    m.searchIndexTimer = m.top.findNode("searchIndexTimer")
    if m.searchIndexTimer <> invalid then m.searchIndexTimer.observeField("fire", "onSearchIndexTimerFired")

    ' Elementos do Modal de Saída
    m.btnExitCancel = m.top.findNode("btnExitCancel")
    m.btnExitConfirm = m.top.findNode("btnExitConfirm")
    m.exitCancelBorder = m.top.findNode("exitCancelBorder")
    m.exitCancelBg = m.top.findNode("exitCancelBg")
    m.exitCancelLabel = m.top.findNode("exitCancelLabel")
    m.exitConfirmBorder = m.top.findNode("exitConfirmBorder")
    m.exitConfirmBg = m.top.findNode("exitConfirmBg")
    m.exitConfirmLabel = m.top.findNode("exitConfirmLabel")

    ' Estado da Sessão, Fonte Ativa e Substituição Atômica em Memória
    m.bootstrapState = "RESTORING_CREDENTIALS"
    m.syncOutcomes = {}
    print "[JESSFLIX_LOG][BOOT_START]"
    m.activeSourceMode = "none"
    m.activeM3uUrl = ""
    m.activeM3uName = "Minha Lista M3U"
    m.pendingM3uUrl = ""
    m.pendingM3uName = "Minha Lista M3U"
    m.pendingLaunchProvision = invalid

    m.isDemoMode = false
    m.isCatalogLoading = false
    m.catalogErrorMessage = ""

    m.scopeKey = "unconfigured_scope"
    m.currentAccount = {
        isAuthenticated: false,
        isAuthorized: false,
        username: "",
        serverUrl: "",
        password: "",
        status: "Nenhuma lista configurada",
        scopeKey: "unconfigured_scope"
    }
    m.rememberPending = true
    m.pendingServerUrl = ""
    m.pendingUsername = ""
    m.pendingPassword = ""

    m.favoritesList = []
    m.favoriteAttempted = {}
    m.searchIndexes = []
    m.searchIndexFailures = {}
    m.searchIndexScope = ""
    m.catalogTaskLiveRev = -1
    m.lastLiveSearchHints = []
    m.searchSchedulerIdleLogged = false
    m.continueWatchingList = []
    m.deletedProgressKeys = {}
    m.currentSeriesInfo = invalid
    m.catalogDiagnostics = {}
    m.categoryCounts = {live: {}, movies: {}, series: {}}
    m.catalogUncategorized = {movies: 0, series: 0}
    m.fullCatalogQueued = {movies: false, series: false}
    m.fullCatalogRetries = {movies: 0, series: 0}
    m.fullCatalogCancelCount = {movies: 0, series: 0}
    m.fullCatalogNextAllowedSecs = {movies: 0, series: 0}
    m.enqueueFullCatalogBg = false
    m.savedPlaylists = []
    m.deviceInfoSummary = {
        modelName: "Roku TV",
        osVersion: "12.0",
        localIp: ""
    }
    m.storageBootstrapped = false
    m.splashFinished = false
    m.startupTransitionDone = false

    m.liveCategories = []
    m.vodCategories = []
    m.seriesCategories = []
    m.liveStreams = []
    m.vodStreams = []
    m.seriesList = []
    m.m3uChannels = []
    m.m3uCategories = []
    m.lastHttpStatus = "Aguardando conexão"
    m.requestCounter = 100
    m.activeXtreamToken = 0
    m.activeM3uToken = 0

    ' Fila Determinística de Requisições Xtream (Single-Task Safe)
    m.xtreamQueue = []
    m.storageQueue = []
    m.isStorageTaskBusy = false
    m.storageRequestCounter = 0
    m.activeStorageToken = 0
    m.isXtreamTaskBusy = false
    m.activeXtreamOp = invalid
    m.xtreamPipelineActive = false
    m.xtreamCategoryCache = {}
    m.xtreamCategoryCacheOrder = []

    m.currentSectionKey = "live"
    m.currentSectionTitle = "TV ao vivo"

    ' Pilha de navegação de telas
    m.navStack = []
    m.activeView = "splash"
    m.isExitModalOpen = false
    m.exitFocusIndex = 0

    ' Observadores de Eventos das Telas
    m.splashScreen.observeField("splashCompleted", "onSplashCompleted")
    m.diagnosticOverlay.observeField("actionSelected", "onDiagnosticActionSelected")
    m.homeScreen.observeField("selectedAction", "onHomeActionSelected")
        m.homeScreen.observeField("favoriteAction", "onHomeFavoriteToggled")
    m.homeScreen.observeField("removeContinueWatching", "onHomeRemoveContinueWatching")

    m.sectionScreen.observeField("selectedItem", "onSectionItemSelected")
    m.sectionScreen.observeField("pageRequest", "onSectionPageRequest")
    m.sectionScreen.observeField("globalSidebarRequest","onGlobalSidebarRequested")
    m.homeScreen.observeField("globalSidebarRequest","onGlobalSidebarRequested")
    m.searchScreen.observeField("globalSidebarRequest","onGlobalSidebarRequested")
    m.settingsScreen.observeField("globalSidebarRequest","onGlobalSidebarRequested")
    m.sectionScreen.observeField("liveFocusRequest", "onLiveFocusRequest")
    m.sectionScreen.observeField("expandPreviewRequest", "onLiveExpandPreviewRequested")
    m.sectionScreen.observeField("previewFocused", "onSectionPreviewFocusChanged")
    m.videoPlayerScreen.observeField("previewStatus", "onLivePreviewStatus")
    m.videoPlayerScreen.observeField("liveFormatMemOut", "onLiveFormatMemSaved")
    m.sectionScreen.observeField("favoriteAction", "onFavoriteToggled")
    m.sectionScreen.observeField("categorySelected", "onSectionCategorySelected")
    m.sectionScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.loginScreen.observeField("loginAction", "onLoginActionTriggered")
    m.loginScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.detailScreen.observeField("playAction", "onDetailPlayTriggered")
    m.detailScreen.observeField("favoriteChanged", "onDetailFavoriteChanged")
    m.detailScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.searchScreen.observeField("selectedResult", "onSearchResultSelected")
    m.searchScreen.observeField("searchRequest", "onSearchPageRequest")
    m.searchScreen.observeField("activeFilterType", "onSearchFilterChanged")
    m.searchScreen.observeField("favoriteAction", "onSearchFavoriteToggled")
    m.searchScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.settingsScreen.observeField("settingsAction", "onSettingsActionTriggered")
    m.settingsScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.videoPlayerScreen.observeField("progressReport", "onPlayerProgressReported")
    m.videoPlayerScreen.observeField("playerClosed", "onPlayerClosed")
    m.videoPlayerScreen.observeField("nextEpisodeRequest", "onNextEpisodeRequested")
    m.videoPlayerScreen.observeField("prevEpisodeRequest", "onPrevEpisodeRequested")
    m.videoPlayerScreen.observeField("episodeSwitchRequest", "onEpisodeSwitchRequested")
    m.videoPlayerScreen.observeField("episodeListNeeded", "onPlayerEpisodeListNeeded")
    m.videoPlayerScreen.observeField("zapRequest", "onPlayerZapRequested")

    ' Observadores das Tasks Assíncronas
    m.storageTask.observeField("response", "onStorageTaskResponse")
    m.storageTask.observeField("state", "onStorageTaskStateChanged")
    m.xtreamTask.observeField("response", "onXtreamTaskResponse")
    m.xtreamTask.observeField("state", "onXtreamTaskStateChanged")
    m.epgTask = m.top.findNode("epgTask")
    m.epgBusy = false
    m.epgTokenCounter = 50000
    m.epgActiveToken = 0
    m.epgActiveReq = invalid
    m.epgPendingReq = invalid
    m.epgMemCache = {}
    m.epgMemOrder = []
    if m.epgTask <> invalid then
        m.epgTask.observeField("response", "onEpgTaskResponse")
        m.epgTask.observeField("state", "onEpgTaskStateChanged")
    end if
    m.m3uTask.observeField("response", "onM3uTaskResponse")
    m.inputTask.observeField("receivedPayload", "onExternalInputReceived")

    ' Inicia escuta passiva de provisionamento LAN (ECP /input porta 8060)
    m.inputTask.control = "RUN"

    ' Inicia carregamento assíncrono do estado persistido via StorageTask
    bootstrapSavedState()
end sub

function hasUsableCatalogOrSource() as boolean
    if m.activeSourceMode = "m3u" and m.activeM3uUrl <> "" then return true
    if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true then return true
    if m.liveStreams.Count() > 0 or m.vodStreams.Count() > 0 or m.seriesList.Count() > 0 then return true
    return false
end function

sub dispatchStorageAction(payload as object)
    if m.storageTask = invalid or payload = invalid then return
    m.storageQueue.Push(payload)
    processNextStorageQueueItem()
end sub

sub processNextStorageQueueItem()
    if m.storageQueue = invalid then return
    if m.isStorageTaskBusy = true or UCase(m.storageTask.state) = "RUN" then return
    if m.storageQueue.Count() = 0 then return
    payload = m.storageQueue.Shift()
    m.storageRequestCounter = m.storageRequestCounter + 1
    m.activeStorageToken = m.storageRequestCounter
    payload.requestToken = m.activeStorageToken
    m.isStorageTaskBusy = true
    m.storageTask.requestPayload = payload
    m.storageTask.control = "RUN"
end sub

sub onStorageTaskStateChanged()
    processNextStorageQueueItem()
end sub

sub bootstrapSavedState()
    print "[BOOT] Bootstrap requested"
    refreshHomeDynamicData()
    if m.startupWatchdog <> invalid then
        m.startupWatchdog.control = "stop"
        m.startupWatchdog.control = "start"
    end if
    dispatchStorageAction({
        op: "bootstrap",
        scopeKey: m.scopeKey
    })
end sub

sub onStartupWatchdogFired()
    elapsed = -1
    if m.bootTimer <> invalid then elapsed = m.bootTimer.TotalMilliseconds()
    print "[BOOT][ERROR] Startup watchdog fired after " + elapsed.ToStr() + "ms - StorageTask response timed out"
    m.startupState = "RECOVERABLE_ERROR"
    if m.isStorageTaskBusy = true then
        m.isStorageTaskBusy = false
        m.storageRequestCounter = SafeToInt(m.storageRequestCounter, 0) + 1
        m.activeStorageToken = m.storageRequestCounter
        if m.storageTask <> invalid then m.storageTask.control = "STOP"
        processNextStorageQueueItem()
    end if
    if not m.storageBootstrapped then
        m.storageBootstrapped = true
        m.activeSourceMode = "none"
        m.currentAccount.isAuthenticated = false
        m.isAdultContentUnlocked = false
        if m.splashScreen <> invalid then
            m.splashScreen.splashCompleted = true
        end if
        m.splashFinished = true
        tryCompleteStartupTransition()
        if m.diagnosticOverlay <> invalid then
            m.diagnosticOverlay.lastEventText = "Watchdog de inicialização acionado: timeout de resposta local."
        end if
        print "[BOOT][RECOVERY] Transição forçada para Home em modo recuperável após timeout."
    end if
end sub

' Suporte a parâmetros de inicialização via ECP (/launch/dev?m3u_url=... ou server_url=...)
sub onLaunchArgsChanged()
    args = m.top.launchArgs
    if args = invalid or type(args) <> "roAssociativeArray" then return

    m3uUrl = SafeToString(args.m3u_url, SafeToString(args.m3uUrl, ""))
    m3uName = SafeToString(args.m3u_name, SafeToString(args.m3uName, "Lista JessFlix"))
    srvUrl = SafeToString(args.server_url, SafeToString(args.serverUrl, ""))
    usrName = SafeToString(args.username, "")
    usrPass = SafeToString(args.password, "")
    modeStr = LCase(SafeToString(args.mode, ""))

    payload = invalid
    if m3uUrl <> "" then
        payload = {
            sourceType: "m3u",
            m3uUrl: m3uUrl,
            m3uName: m3uName
        }
    else if srvUrl <> "" and usrName <> "" and usrPass <> "" then
        if modeStr = "m3u_get" or modeStr = "get_php" then
            payload = {
                sourceType: "m3u",
                m3uUrl: BuildXtreamGetPhpM3uUrl(srvUrl, usrName, usrPass),
                m3uName: m3uName
            }
        else
            payload = {
                sourceType: "xtream",
                serverUrl: srvUrl,
                username: usrName,
                password: usrPass
            }
        end if
    end if

    if payload <> invalid then
        if m.startupTransitionDone then
            applyExternalProvisionPayload(payload)
        else
            m.pendingLaunchProvision = payload
        end if
    end if
end sub

' Recebe transferência ao vivo pela rede local via InputListenerTask (porta 8060 /input)
sub onExternalInputReceived()
    payload = m.inputTask.receivedPayload
    if payload = invalid or type(payload) <> "roAssociativeArray" then return

    if m.startupTransitionDone then
        applyExternalProvisionPayload(payload)
    else
        m.pendingLaunchProvision = payload
    end if
end sub

sub applyExternalProvisionPayload(payload as object)
    if payload = invalid then return
    srcType = SafeToString(payload.sourceType, "")

    if srcType = "m3u" then
        rawUrl = SafeToString(payload.m3uUrl, "")
        pName = SafeToString(payload.m3uName, "Lista JessFlix")
        if rawUrl <> "" then
            if m.activeView = "login" then
                m.loginScreen.m3uName = pName
                m.loginScreen.m3uUrl = rawUrl
            end if
            startM3uLoad(pName, rawUrl)
        end if
    else if srcType = "xtream" then
        srv = SafeToString(payload.serverUrl, "")
        usr = SafeToString(payload.username, "")
        pwd = SafeToString(payload.password, "")
        if srv <> "" and usr <> "" and pwd <> "" then
            startXtreamAuthValidation(srv, usr, pwd, true)
        end if
    end if
end sub

' Combina de forma não-destrutiva o registro de progresso do disco (raso) com os objetos em memória (ricos),
' respeitando recência (updatedAt), tombstones de exclusão (deletedKeys) e isolamento por scopeKey.
function MergeContinueWatchingLists(memoryList as dynamic, diskList as dynamic, deletedKeys = invalid as dynamic, activeScopeKey = "" as string) as object
    memArr = []
    if memoryList <> invalid and type(memoryList) = "roArray" then memArr = memoryList
    diskArr = []
    if diskList <> invalid and type(diskList) = "roArray" then diskArr = diskList

    memMap = {}
    memOrder = []
    for each memItem in memArr
        if type(memItem) = "roAssociativeArray" and IsValidContinueWatchingEntry(memItem) then
            itemScope = SafeToString(memItem.scopeKey, "")
            if activeScopeKey = "" or itemScope = "" or itemScope = activeScopeKey then
                cKey = BuildCanonicalProgressKey(memItem)
                if cKey = "" then cKey = NormalizeMediaTypeKey(SafeToString(memItem.itemType, "movie")) + ":" + SafeToString(memItem.id, "")
                isDeleted = (deletedKeys <> invalid and type(deletedKeys) = "roAssociativeArray" and deletedKeys.DoesExist(cKey) and deletedKeys[cKey] = true)
                if cKey <> "" and not isDeleted then
                    if not memMap.DoesExist(cKey) then memOrder.Push(cKey)
                    memMap[cKey] = memItem
                end if
            end if
        end if
    end for

    diskMap = {}
    diskOrder = []
    for each diskItem in diskArr
        if type(diskItem) = "roAssociativeArray" and IsValidContinueWatchingEntry(diskItem) then
            itemScope = SafeToString(diskItem.scopeKey, "")
            if activeScopeKey = "" or itemScope = "" or itemScope = activeScopeKey then
                cKey = BuildCanonicalProgressKey(diskItem)
                if cKey = "" then cKey = NormalizeMediaTypeKey(SafeToString(diskItem.itemType, "movie")) + ":" + SafeToString(diskItem.id, "")
                isDeleted = (deletedKeys <> invalid and type(deletedKeys) = "roAssociativeArray" and deletedKeys.DoesExist(cKey) and deletedKeys[cKey] = true)
                if cKey <> "" and not isDeleted then
                    if not diskMap.DoesExist(cKey) then diskOrder.Push(cKey)
                    diskMap[cKey] = diskItem
                end if
            end if
        end if
    end for

    merged = []
    seenKeys = {}
    allKeys = []
    for each k in memOrder
        if not seenKeys.DoesExist(k) then
            seenKeys[k] = true
            allKeys.Push(k)
        end if
    end for
    for each k in diskOrder
        if not seenKeys.DoesExist(k) then
            seenKeys[k] = true
            allKeys.Push(k)
        end if
    end for

    for each cKey in allKeys
        hasMem = memMap.DoesExist(cKey)
        hasDisk = diskMap.DoesExist(cKey)
        if hasMem and hasDisk then
            matchedMem = memMap[cKey]
            diskItem = diskMap[cKey]
            memUpdated = SafeToInt(matchedMem.updatedAt, 0)
            diskUpdated = SafeToInt(diskItem.updatedAt, 0)
            itemOut = {}
            for each k in matchedMem
                itemOut[k] = matchedMem[k]
            end for
            for each k in diskItem
                diskVal = diskItem[k]
                if diskVal <> invalid then
                    isDynamicField = (k = "positionSecs" or k = "durationSecs" or k = "progressRatio" or k = "percentage" or k = "updatedAt" or k = "episodeId" or k = "resumeEpisodeId" or k = "seasonNumber" or k = "episodeNumber" or k = "episodeTitle" or k = "episode" or k = "subtitle" or k = "badge" or k = "isNextEpisodeReady" or k = "lastCompletedEpisodeId" or k = "seriesId" or k = "id")
                    if isDynamicField then
                        if diskUpdated > memUpdated then
                            itemOut[k] = diskVal
                        end if
                    else if itemOut[k] = invalid or SafeToString(itemOut[k], "") = "" then
                        itemOut[k] = diskVal
                    end if
                end if
            end for
            dSeriesId = SafeToString(diskItem.seriesId, "")
            if dSeriesId <> "" and SafeToString(itemOut.seriesId, "") = "" then itemOut.seriesId = dSeriesId
            if activeScopeKey <> "" and SafeToString(itemOut.scopeKey, "") = "" then itemOut.scopeKey = activeScopeKey
            merged.Push(itemOut)
        else if hasMem then
            memOnly = memMap[cKey]
            if activeScopeKey <> "" and SafeToString(memOnly.scopeKey, "") = "" then memOnly.scopeKey = activeScopeKey
            merged.Push(memOnly)
        else if hasDisk then
            diskOnly = diskMap[cKey]
            if activeScopeKey <> "" and SafeToString(diskOnly.scopeKey, "") = "" then diskOnly.scopeKey = activeScopeKey
            merged.Push(diskOnly)
        end if
    end for

    if merged.Count() > 1 then
        merged.SortBy("updatedAt", "r")
    end if
    if merged.Count() > 10 then
        capped = []
        for i = 0 to 9
            capped.Push(merged[i])
        end for
        return capped
    end if
    return merged
end function

sub onStorageTaskResponse()
    print "[JESSFLIX_LOG][STORAGE_RESPONSE] generation=" + SafeToInt(m.navigationEpoch, 0).ToStr() + " view=" + SafeToString(m.activeView, "unknown")
    resp = m.storageTask.response
    if resp = invalid or type(resp) <> "roAssociativeArray" then return
    if m.activeStorageToken <> invalid then
        if m.isStorageTaskBusy <> true then return
        if SafeToInt(resp.requestToken, 0) <> m.activeStorageToken then return
    end if
    m.isStorageTaskBusy = false

    op = SafeToString(resp.op, "")
    if op <> "bootstrap" and op <> "save_credentials" and op <> "load_scope" and op <> "activate_m3u_scope" and op <> "clear_credentials" and resp.scopeKey <> invalid then
        if SafeToString(resp.scopeKey, "") <> m.scopeKey then
            processNextStorageQueueItem()
            return
        end if
    end if
    effectiveScopeKey = m.scopeKey
    if resp.scopeKey <> invalid and SafeToString(resp.scopeKey, "") <> "" then
        effectiveScopeKey = SafeToString(resp.scopeKey, m.scopeKey)
        if effectiveScopeKey <> m.scopeKey then
            m.deletedProgressKeys = {}
        end if
    end if
    if resp.favorites <> invalid and type(resp.favorites) = "roArray" then
        m.favoritesList = resp.favorites
    end if
    if resp.continueWatching <> invalid and type(resp.continueWatching) = "roArray" then
        if op = "bootstrap" or op = "load_scope" or op = "activate_m3u_scope" or op = "clear_credentials" then
            m.continueWatchingList = MergeContinueWatchingLists([], resp.continueWatching, m.deletedProgressKeys, effectiveScopeKey)
        else
            m.continueWatchingList = MergeContinueWatchingLists(m.continueWatchingList, resp.continueWatching, m.deletedProgressKeys, effectiveScopeKey)
        end if
    end if
    if resp.playlists <> invalid and type(resp.playlists) = "roArray" then
        m.savedPlaylists = resp.playlists
        if m.savedPlaylists.Count() > 0 then
            if m.loginScreen.m3uUrl = "" then
                m.loginScreen.m3uUrl = SafeToString(m.savedPlaylists[0].url, "")
            end if
            if SafeToString(m.savedPlaylists[0].name, "") <> "" then
                m.loginScreen.m3uName = SafeToString(m.savedPlaylists[0].name, "Minha Lista M3U")
            end if
        end if
    end if
    if resp.deviceInfo <> invalid and type(resp.deviceInfo) = "roAssociativeArray" then
        m.deviceInfoSummary = resp.deviceInfo
        m.loginScreen.localIpAddress = SafeToString(m.deviceInfoSummary.localIp, "")
    end if

    if resp.hiddenCategories <> invalid then
        m.hiddenCategories = resp.hiddenCategories
        m.homeProjectionSnapshot = invalid
        m.homeSeeds = {}
        m.searchIndexState = invalid
        m.searchIndexFailures = {}
        ' Keep the last committed projection until its replacement is ready.
        markCatalogDirty()
    end if
    if resp.cloudSyncState <> invalid and type(resp.cloudSyncState) = "roAssociativeArray" then
        prevDispCode = SafeToString(m.cloudSyncState.pairingCodeDisplay, "")
        m.cloudSyncState = resp.cloudSyncState
        if prevDispCode <> "" and m.cloudSyncState.isPaired = true then
            m.cloudSyncState.pairingCodeDisplay = prevDispCode
        end if
        syncInMemoryPersistenceToScreens()
    end if
    if op = "toggle_favorite" or op = "save_progress" or op = "delete_progress" or op = "manual_reset_progress" or op = "apply_cloud_sync" then queuePersonalProjection()
    if op = "bootstrap" then
        if type(res.liveFormatMem) = "roAssociativeArray" and m.videoPlayerScreen <> invalid then
            m.videoPlayerScreen.liveFormatMemIn = res.liveFormatMem
        end if
        if m.startupWatchdog <> invalid then m.startupWatchdog.control = "stop"
        if m.xtreamWatchdog <> invalid then m.xtreamWatchdog.control = "stop"
        elapsedBootstrap = -1
        if m.bootTimer <> invalid then elapsedBootstrap = m.bootTimer.TotalMilliseconds()
        print "[BOOT] Bootstrap response received durationMs=" + elapsedBootstrap.ToStr()
        m.storageBootstrapped = true
        if resp.credentials <> invalid and resp.credentials.hasCredentials = true then
            m.startupState = "LOCAL_DATA_READY"
        else
            m.startupState = "AUTH_REQUIRED"
        end if
        if m.diagnosticOverlay <> invalid then
            m.diagnosticOverlay.registryStatus = "OK"
        end if
        if resp.scopeKey <> invalid and resp.scopeKey <> "" then
            m.scopeKey = SafeToString(resp.scopeKey, m.scopeKey)
        end if

        print "[JESSFLIX_LOG][CREDENTIALS_RESTORED] present=" + (resp.credentials <> invalid and resp.credentials.hasCredentials = true).ToStr()
        restoredMode = SafeToString(resp.activeSourceMode, "none")
        restoredM3uUrl = SafeToString(resp.activeM3uUrl, "")
        restoredM3uName = SafeToString(resp.activeM3uName, "Minha Lista M3U")

        creds = resp.credentials
        if creds <> invalid and creds.hasCredentials = true then
            if m.diagnosticOverlay <> invalid then
                m.diagnosticOverlay.credsStatus = "ENCONTRADAS"
            end if
            m.currentAccount = {
                isAuthenticated: false,
                isAuthorized: false,
                serverUrl: SafeToString(creds.serverUrl, ""),
                username: SafeToString(creds.username, ""),
                password: SafeToString(creds.password, ""),
                status: "Credenciais restauradas; aguardando autenticação",
                expirationDateFormatted: "Ativo",
                maxConnections: 1,
                scopeKey: SafeToString(creds.scopeKey, m.scopeKey)
            }
            m.loginScreen.serverUrl = m.currentAccount.serverUrl
            m.loginScreen.username = m.currentAccount.username
            m.loginScreen.password = m.currentAccount.password
        else
            if m.diagnosticOverlay <> invalid then
                m.diagnosticOverlay.credsStatus = "AUSENTES"
            end if
        end if

        if creds <> invalid and creds.hasCredentials = true then
            m.activeSourceMode = "xtream"
            m.pendingServerUrl = m.currentAccount.serverUrl
            m.pendingUsername = m.currentAccount.username
            m.pendingPassword = m.currentAccount.password
            m.scopeKey = SafeToString(m.currentAccount.scopeKey, m.scopeKey)
        else if restoredMode = "m3u" and restoredM3uUrl <> "" then
            m.activeSourceMode = "m3u"
            m.activeM3uUrl = restoredM3uUrl
            m.activeM3uName = restoredM3uName
            m.scopeKey = BuildM3uScopeKey(restoredM3uUrl)
            m.loginScreen.m3uUrl = restoredM3uUrl
            m.loginScreen.m3uName = restoredM3uName
        else
            m.activeSourceMode = "none"
        end if

        syncInMemoryPersistenceToScreens()
        processCatalogQueue()
        refreshHomeDynamicData()
        if m.startupTransitionDone then
            retryActiveCatalogLoad()
        else
            if m.splashScreen <> invalid then
                m.splashScreen.splashCompleted = true
            end if
            tryCompleteStartupTransition()
        end if
        if m.cloudSyncState.isPaired = true and m.scopeKey <> "unconfigured_scope" then
            triggerCloudSync("sync_now", false)
        end if
    else if op = "save_credentials" then
        print "[JESSFLIX_LOG][CREDENTIALS_SAVE_SUCCESS] Credenciais persistidas fisicamente no Flash Registry"
        if resp.scopeKey <> invalid and resp.scopeKey <> "" then
            m.scopeKey = SafeToString(resp.scopeKey, m.scopeKey)
        end if
        syncInMemoryPersistenceToScreens()
        processCatalogQueue()
        refreshHomeDynamicData()
        if m.cloudSyncState.isPaired = true and m.scopeKey <> "unconfigured_scope" then
            triggerCloudSync("sync_now", false)
        end if
    else if op = "load_scope" or op = "activate_m3u_scope" or op = "clear_credentials" then
        if resp.scopeKey <> invalid and resp.scopeKey <> "" then
            m.scopeKey = SafeToString(resp.scopeKey, m.scopeKey)
        end if
        syncInMemoryPersistenceToScreens()
        processCatalogQueue()
        refreshHomeDynamicData()
        if op <> "clear_credentials" and m.cloudSyncState.isPaired = true and m.scopeKey <> "unconfigured_scope" then
            triggerCloudSync("sync_now", false)
        end if
    else if op = "toggle_favorite" or op = "save_progress" or op = "delete_progress" or op = "manual_reset_progress" or op = "apply_cloud_sync" then
        if op = "save_progress" and resp.isSuccess <> true then
            print "[JESSFLIX_LOG][PLAYBACK_PROGRESS_SAVE_FAILED]"
            m.settingsScreen.statusMessage = "Não foi possível gravar progresso no Registry."
        end if
        if op = "delete_progress" and resp.isSuccess <> true then
            print "[JESSFLIX_LOG][PLAYBACK_PROGRESS_DELETE_FAILED]"
            m.settingsScreen.statusMessage = "Não foi possível remover progresso do Registry."
        end if
        if op = "toggle_favorite" and resp.isSuccess <> true then
            print "[JESSFLIX_LOG][FAVORITES_SAVE_FAILED] Registry write/flush failed"
            m.settingsScreen.statusMessage = "Não foi possível salvar favorito: espaço do Registry indisponível."
            if m.diagnosticOverlay <> invalid then m.diagnosticOverlay.lastEventText = "Falha ao persistir favorito no Registry."
        end if
        syncInMemoryPersistenceToScreens()
        processCatalogQueue()
        refreshHomeDynamicData()
    else if op = "save_category_visibility" then
        processCatalogQueue()
        refreshHomeDynamicData()
        publishCategoryManager()
        if resp.isSuccess <> true then m.categoryManager.statusMessage = "Falha ao salvar preferências no Registry."
    else if op = "clear_temp_cache" then
        m.diskCatalogs = []
        m.diskFailures = {}
        resetSearchIndexerState()
        scheduleSearchIndexTick()
        m.homeProjectionSnapshot = invalid
        m.homeSeeds = {}
        m.pendingSectionPage = invalid
        m.lastSectionRequestKey = ""
        markCatalogDirty()
        processCatalogQueue()
        removed = SafeToInt(resp.removedCount, 0)
        m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
        m.settingsScreen.statusMessage = "Cache temporário limpo (" + removed.ToStr() + " arquivo(s) removido(s)). Lista, credenciais e favoritos preservados!"
    end if
    processNextStorageQueueItem()
end sub

sub onSplashCompleted()
    print "[BOOT] Splash completed"
    print "[HOME][FIRST_FRAME] Primeiro quadro exibido apos splash"
    if m.splashScreen.splashCompleted = true then
        m.splashFinished = true
        tryCompleteStartupTransition()
    end if
end sub

' REGRA DE OURO: Abre SEMPRE direto no catálogo (HomeScreen) — nunca em LoginScreen!
sub tryCompleteStartupTransition()
    if m.startupTransitionDone then return
    if not m.splashFinished then return
    if not m.storageBootstrapped then return

    m.startupTransitionDone = true
    m.startupState = "HOME_READY"
    m.navStack = []

    ' Se recebeu parâmetros via ECP /launch/dev na abertura, dispara o carregamento imediatamente na Home
    if m.pendingLaunchProvision <> invalid then
        prov = m.pendingLaunchProvision
        m.pendingLaunchProvision = invalid
        navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
        applyExternalProvisionPayload(prov)
        return
    end if

    if m.activeSourceMode = "m3u" and m.activeM3uUrl <> "" then
        m.isCatalogLoading = true
        m.catalogErrorMessage = ""
        m.loginScreen.hasActiveCatalog = true
        navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
        if m.diagnosticOverlay <> invalid then
            m.diagnosticOverlay.homeStatus = "ABERTA"
            m.diagnosticOverlay.serverStatus = "CARREGANDO M3U"
            m.diagnosticOverlay.lastEventText = "Home aberta! Carregando lista M3U em segundo plano..."
        end if
        print "[JESSFLIX_LOG][HOME_SCREEN_READY] Home aberta diretamente com fonte M3U. Iniciando sincronização em segundo plano."
        startM3uLoad(m.activeM3uName, m.activeM3uUrl)
    else if m.activeSourceMode = "xtream" and m.currentAccount.serverUrl <> "" then
        m.isCatalogLoading = true
        m.catalogErrorMessage = ""
        m.loginScreen.hasActiveCatalog = true
        navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
        if m.diagnosticOverlay <> invalid then
            m.diagnosticOverlay.homeStatus = "ABERTA"
            m.diagnosticOverlay.serverStatus = "CONECTANDO"
            m.diagnosticOverlay.lastEventText = "Home aberta! Autenticando com servidor Xtream em segundo plano..."
        end if
        print "[JESSFLIX_LOG][HOME_SCREEN_READY] Home aberta diretamente com conta Xtream. Iniciando autenticação e catálogo em segundo plano."
        triggerXtreamRequest("auth", "all", 0, true)
    else
        m.isCatalogLoading = false
        m.catalogErrorMessage = ""
        m.loginScreen.hasActiveCatalog = false
        navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
        if m.diagnosticOverlay <> invalid then
            m.diagnosticOverlay.homeStatus = "ABERTA"
            m.diagnosticOverlay.serverStatus = "SEM FONTE"
            m.diagnosticOverlay.lastEventText = "Home aberta! Nenhuma conta configurada ainda."
        end if
        print "[JESSFLIX_LOG][HOME_SCREEN_READY] Home aberta diretamente (nenhuma fonte configurada)."
    end if
end sub

sub syncInMemoryPersistenceToScreens()
    m.sectionScreen.scopeKey = m.scopeKey
    m.sectionScreen.favoriteItems = m.favoritesList
    m.homeScreen.favoriteItems = m.favoritesList

    m.detailScreen.scopeKey = m.scopeKey
    m.detailScreen.favoriteItems = m.favoritesList
    m.detailScreen.continueWatchingItems = m.continueWatchingList
    m.detailScreen.cloudSyncState = m.cloudSyncState

    m.videoPlayerScreen.scopeKey = m.scopeKey
    m.loginScreen.hasActiveCatalog = hasUsableCatalogOrSource()
    m.settingsScreen.cloudSyncState = m.cloudSyncState

    if m.activeView = "settings" then
        m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
    end if
end sub

function buildCategoryLookupMap(catArray as dynamic) as object
    lookup = {}
    if catArray <> invalid and type(catArray) = "roArray" then
        for each c in catArray
            if type(c) = "roAssociativeArray" then
                cId = SafeToString(c.categoryId, SafeToString(c.id, ""))
                cName = SafeToString(c.categoryName, SafeToString(c.name, ""))
                if cId <> "" then lookup[cId] = cName
            end if
        end for
    end if
    return lookup
end function

sub ensureCatalogViews()
    if m.catalogViews <> invalid then return
    m.catalogViews = {
        counts: {live: 0, movies: 0, series: 0}, rawCounts: {live: 0, movies: 0, series: 0},
        categories: {live: [], movies: [], series: []}, manageCategories: {live: [], movies: [], series: []},
        recentMovies: [], recentSeries: [], continueWatching: [], favoritesCount: 0, historyCount: 0
    }
end sub

function resolveFullCatalogCount(kind as string) as integer
    normKind = kind
    if normKind = "vod" then normKind = "movies"
    if type(m.categoryCounts) = "roAssociativeArray" and type(m.categoryCounts[normKind]) = "roAssociativeArray" then
        allCount = SafeToInt(m.categoryCounts[normKind]["all"], 0)
        if allCount > 0 then return allCount
    end if
    if type(m.diskCatalogs) = "roArray" then
        for each manifest in m.diskCatalogs
            if type(manifest) = "roAssociativeArray" and manifest.kind = normKind and SafeToString(manifest.categoryId, "") = "all" then
                avail = SafeToInt(manifest.totalAvailable, SafeToInt(manifest.count, 0))
                if avail > 0 then return avail
            end if
        end for
    end if
    if normKind = "live" then
        if m.liveStreams.Count() > 0 then return m.liveStreams.Count()
        if m.catalogViews.counts.live > 0 then return m.catalogViews.counts.live
    else if normKind = "movies" then
        if m.vodStreams.Count() > 0 then return m.vodStreams.Count()
        if m.activeSourceMode <> "xtream" and m.catalogViews.counts.movies > 0 then return m.catalogViews.counts.movies
    else if normKind = "series" then
        if m.seriesList.Count() > 0 then return m.seriesList.Count()
        if m.activeSourceMode <> "xtream" and m.catalogViews.counts.series > 0 then return m.catalogViews.counts.series
    end if
    if m.activeSourceMode = "xtream" then return -1
    return 0
end function

function buildHomeAccountSnapshot() as object
    displayPlName = m.activeM3uName
    if m.isCatalogLoading and m.activeSourceMode = "none" and m.pendingM3uName <> "" then
        displayPlName = m.pendingM3uName
    end if
    return {
        catalogOnDemand: m.activeSourceMode = "xtream" and type(m.diskCatalogs) = "roArray",
        bootstrapState: m.bootstrapState,
        activeSourceMode: m.activeSourceMode,
        isDemoMode: false,
        isLoading: m.isCatalogLoading,
        errorMessage: m.catalogErrorMessage,
        playlistName: displayPlName,
        playlistUrl: SanitizeUrl(m.activeM3uUrl),
        isAuthenticated: (m.currentAccount.isAuthenticated = true),
        username: SafeToString(m.currentAccount.username, ""),
        expirationDateFormatted: SafeToString(m.currentAccount.expirationDateFormatted, ""),
        serverUrl: SanitizeUrl(SafeToString(m.currentAccount.serverUrl, "")),
        liveCount: resolveFullCatalogCount("live"),
        vodCount: resolveFullCatalogCount("movies"),
        seriesCount: resolveFullCatalogCount("series"),
        favoritesCount: m.favoritesList.Count(),
        scopeKey: m.scopeKey
    }
end function

sub updateBootstrapState()
    if not m.storageBootstrapped then
        m.bootstrapState = "RESTORING_CREDENTIALS"
        return
    end if
    count = m.catalogViews.counts.live + m.catalogViews.counts.movies + m.catalogViews.counts.series
    failed = false
    if m.syncOutcomes <> invalid then
        for each key in m.syncOutcomes
            if m.syncOutcomes[key] = false then failed = true
        end for
    end if
    if m.isCatalogLoading then
        if count > 0 then
            m.bootstrapState = "PARTIAL_READY"
        else if m.activeXtreamOp <> invalid then
            reqType = m.activeXtreamOp.reqType
            if reqType = "auth" then
                m.bootstrapState = "AUTHENTICATING"
            else if Instr(1, reqType, "_categories") > 0 then
                m.bootstrapState = "SYNCING_CATEGORIES"
            else
                m.bootstrapState = "SYNCING_CATALOG"
            end if
        end if
    else if count > 0 or (type(m.diskCatalogs) = "roArray" and (CatalogCategoryCount(m.vodCategories) > 0 or CatalogCategoryCount(m.seriesCategories) > 0)) then
        m.bootstrapState = "READY"
        if failed then m.bootstrapState = "PARTIAL_READY"
        print "[JESSFLIX_LOG][CATALOG_READY] state=" + m.bootstrapState + " liveCategories=" + CatalogCategoryCount(m.liveCategories).ToStr() + " liveItems=" + m.liveStreams.Count().ToStr() + " vodCategories=" + CatalogCategoryCount(m.vodCategories).ToStr() + " vodItems=" + m.vodStreams.Count().ToStr() + " seriesCategories=" + CatalogCategoryCount(m.seriesCategories).ToStr() + " seriesItems=" + m.seriesList.Count().ToStr()
    else
        m.bootstrapState = "ERROR"
    end if
end sub

sub refreshHomeDynamicData()
    timer = PerfStart()
    ensureCatalogViews()
    updateBootstrapState()
    if m.activeView <> "home" then return
    m.homeScreen.accountInfo = buildHomeAccountSnapshot()
    if m.appliedHomeRevision <> m.homeRevision then
        moviesComplete = false
        seriesComplete = false
        if type(m.catalogViews.totalAvailable) = "roAssociativeArray" then
            moviesComplete = SafeToInt(m.catalogViews.totalAvailable.movies, -1) >= 0
            seriesComplete = SafeToInt(m.catalogViews.totalAvailable.series, -1) >= 0
        end if
        rMovs = []
        if type(m.catalogViews.recentMovies) = "roArray" then rMovs = m.catalogViews.recentMovies
        rSers = []
        if type(m.catalogViews.recentSeries) = "roArray" then rSers = m.catalogViews.recentSeries
        cws = []
        if type(m.catalogViews.continueWatching) = "roArray" then cws = m.catalogViews.continueWatching

        releasesList = []
        seenRelKeys = CreateObject("roAssociativeArray")
        seenRelKeys.SetModeCaseSensitive()
        maxLen = rMovs.Count()
        if rSers.Count() > maxLen then maxLen = rSers.Count()
        for idx = 0 to maxLen - 1
            for each srcItem in [rMovs[idx], rSers[idx]]
                if srcItem <> invalid and releasesList.Count() < 7 then
                    rKey = NormalizeMediaTypeKey(SafeToString(srcItem.itemType, "movie")) + ":" + SafeToString(srcItem.id, "")
                    if seenRelKeys[rKey] <> true then
                        seenRelKeys[rKey] = true
                        releasesList.Push(srcItem)
                    end if
                end if
            end for
        end for

        mostWatchedList = []
        seenMwKeys = CreateObject("roAssociativeArray")
        seenMwKeys.SetModeCaseSensitive()
        for each pool in [rMovs, rSers, m.liveStreams]
            if type(pool) = "roArray" then
                for pIdx = pool.Count() - 1 to 0 step -1
                    if mostWatchedList.Count() >= 7 then exit for
                    cand = pool[pIdx]
                    if cand <> invalid and not IsAdultMediaItem(cand, {}) then
                        mwKey = NormalizeMediaTypeKey(SafeToString(cand.itemType, "movie")) + ":" + SafeToString(cand.id, "")
                        if seenMwKeys[mwKey] <> true and seenRelKeys[mwKey] <> true then
                            seenMwKeys[mwKey] = true
                            mostWatchedList.Push(cand)
                        end if
                    end if
                end for
            end if
        end for
        if mostWatchedList.Count() = 0 then
            for each fallbackRel in releasesList
                if mostWatchedList.Count() < 7 then mostWatchedList.Push(fallbackRel)
            end for
        end if

        favPreviewList = []
        if type(m.favoritesList) = "roArray" then
            for each fCand in m.favoritesList
                if favPreviewList.Count() >= 7 then exit for
                if fCand <> invalid and not IsAdultMediaItem(fCand, {}) then favPreviewList.Push(fCand)
            end for
        end if

        heroList = []
        seenHero = CreateObject("roAssociativeArray")
        seenHero.SetModeCaseSensitive()
        for each hPool in [releasesList, cws, rMovs, rSers]
            if type(hPool) = "roArray" then
                for each hItem in hPool
                    if heroList.Count() >= 8 then exit for
                    if hItem <> invalid then
                        hKey = NormalizeMediaTypeKey(SafeToString(hItem.itemType, "movie")) + ":" + SafeToString(hItem.id, "")
                        if seenHero[hKey] <> true then
                            seenHero[hKey] = true
                            heroList.Push(hItem)
                        end if
                    end if
                end for
            end if
        end for

        futebolCat = DetectFutebolCategory(m.liveCategories)
        m.homeScreen.favoriteItems = m.favoritesList
        m.homeScreen.homeModel = {
            homeProjectionRevision: SafeToInt(m.homeProjectionRevision, 0),
            moviesComplete: moviesComplete, seriesComplete: seriesComplete,
            recentMovies: rMovs, recentSeries: rSers,
            continueWatching: cws, releases: releasesList,
            mostWatched: mostWatchedList, favorites: favPreviewList,
            heroItems: heroList, futebolCategory: futebolCat,
            onDemand: m.activeSourceMode = "xtream"
        }
        m.appliedHomeRevision = m.homeRevision
        print "[JESSFLIX_LOG][HOME_PUBLISHED] revision=" + m.homeRevision.ToStr()
        print "[HOME][MOVIES_READY] Novos Filmes carregados (" + m.catalogViews.recentMovies.Count().ToStr() + " itens)"
        print "[HOME][SERIES_READY] Novas Series carregadas (" + m.catalogViews.recentSeries.Count().ToStr() + " itens)"
        print "[HOME][POSTERS_READY] Posters da Home prontos para renderizacao"
        if (m.catalogViews.recentMovies.Count() > 0 or m.catalogViews.recentSeries.Count() > 0) and m.firstCardsMetricLogged <> true and m.bootTimer <> invalid then
            m.firstCardsMetricLogged = true
            cardsMs = m.bootTimer.TotalMilliseconds()
            print "[PERF][FIRST_CARDS] ms=" + cardsMs.ToStr() + " count=" + (m.catalogViews.recentMovies.Count() + m.catalogViews.recentSeries.Count()).ToStr()
        end if
    end if
    PerfEnd("PERF_HOME_RENDER", timer)
end sub

function nextXtreamToken() as integer
    m.requestCounter = m.requestCounter + 1
    m.activeXtreamToken = m.requestCounter
    return m.activeXtreamToken
end function

function nextM3uToken() as integer
    m.requestCounter = m.requestCounter + 1
    m.activeM3uToken = m.requestCounter
    return m.activeM3uToken
end function

' =============================================================================
' GERENCIADOR DE PILHA DE NAVEGAÇÃO ENTRE TELAS
' =============================================================================
sub hideAllScreens(keepVideoVisible = false as boolean)
    for each screen in [m.splashScreen, m.diagnosticOverlay, m.homeScreen, m.sectionScreen, m.loginScreen, m.detailScreen, m.searchScreen, m.settingsScreen, m.categoryManager]
        if screen <> invalid then screen.visible = false
    end for
    if not keepVideoVisible and m.videoPlayerScreen <> invalid then m.videoPlayerScreen.visible = false
end sub

sub navigateToView(viewName as string, pushCurrent = true as boolean)
    if m.navTransitionBusy = true then return
    destination = navigationNode(viewName)
    if destination = invalid then
        print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=navigation_destination"
        viewName = "home"
        if m.homeScreen = invalid then return
    end if
    if viewName<>"home" and viewName<>"player" and viewName<>"section" then prioritizeInteractiveCategory(SafeToString(m.currentSectionKey,""), "")
    m.navTransitionBusy = true
    m.navOrigin = m.activeView
    if m.navigationEpoch = invalid then m.navigationEpoch = 0
    m.navigationEpoch = m.navigationEpoch + 1
    m.navigationGeneration = m.navigationEpoch
    navCheckpoint("NAV_BEGIN", viewName)
    print "[JESSFLIX_LOG][NAV_TRANSITION] from=" + m.activeView + " to=" + viewName + " epoch=" + m.navigationEpoch.ToStr()
    if m.activeView = "section" and m.sectionScreen <> invalid then
        m.sectionScreen.callFunc("suspendPreview")
        stopCategoryLoadWatchdog()
    end if
    if m.activeView = "detail" and m.detailScreen <> invalid then
        m.detailScreen.callFunc("suspendDetails")
        if viewName <> "player" then
            m.currentSeriesInfo = invalid
            m.detailScreen.callFunc("releaseDetails")
        end if
    end if
    if m.activeView = "search" and m.searchScreen <> invalid then m.searchScreen.callFunc("suspendSearch")
    if pushCurrent and m.activeView <> "splash" and m.activeView <> viewName then
        if m.navStack.Count() >= 16 then m.navStack.Shift()
        m.navStack.Push(m.activeView)
    end if

    keepVideoVisible = (viewName = "player" and m.videoPlayerScreen <> invalid and m.videoPlayerScreen.visible = true)
    if (m.videoPlayerScreen.previewMode = true or m.activeView = "player") and viewName <> "player" then
        isReturningToLive = (viewName = "section" and m.currentSectionKey = "live")
        if isReturningToLive then
            keepVideoVisible = true
            m.videoPlayerScreen.callFunc("demoteToPreview")
            m.videoPlayerScreen.visible = true
            m.videoPlayerScreen.previewFocused = (m.sectionScreen <> invalid and m.sectionScreen.previewFocused = true)
        else
            m.videoPlayerScreen.keepPreviewOnLiveBack = false
            m.videoPlayerScreen.previewFocused = false
            m.videoPlayerScreen.callFunc("stopPlayback")
            m.videoPlayerScreen.previewMode = false
        end if
    end if
    hideAllScreens(keepVideoVisible)
    navCheckpoint("SCREEN_HIDE_COMPLETE", viewName)
    m.activeView = viewName
    updateFigmaChrome()
    navCheckpoint("STATE_UPDATED", viewName)
    navCheckpoint("SCREEN_SHOW_BEGIN", viewName)
    navCheckpoint("FOCUS_RESTORE_BEGIN", viewName)

    if viewName = "home" then
        print "[BOOT] Home visible"
        print "[JESSFLIX_LOG][HOME_SEED_RESUMED]"
        if m.activeSourceMode = "xtream" then
            seedDiskHome("movies", m.vodCategories)
            seedDiskHome("series", m.seriesCategories)
            processNextXtreamQueueItem()
        end if
        refreshHomeDynamicData()
        m.homeScreen.visible = true
        m.homeScreen.callFunc("restoreFocus")
        print "[BOOT] Home interactive"
        if m.bootTimer <> invalid and m.startupMetricLogged <> true then
            m.startupMetricLogged = true
            bootMs = m.bootTimer.TotalMilliseconds()
            print "[PERF][APP_STARTUP] ms=" + bootMs.ToStr()
            print "[PERF][HOME_NAVIGABLE] ms=" + bootMs.ToStr()
        end if
    else if viewName = "section" then
        if m.currentSectionKey = "live" and m.videoPlayerScreen.previewMode = true then
            m.videoPlayerScreen.visible = true
            if m.videoPlayerScreen.previewStatus <> invalid then m.sectionScreen.previewStatus = m.videoPlayerScreen.previewStatus
        end if
        m.sectionScreen.scopeKey = m.scopeKey
        m.sectionScreen.favoriteItems = m.favoritesList
        m.sectionScreen.navigationGeneration = m.navigationEpoch
        m.sectionScreen.catalogGeneration = SafeToInt(m.catalogGeneration, 0)
        m.sectionScreen.visible = true
        m.sectionScreen.callFunc("restoreFocus")
        onSectionPageRequest()
    else if viewName = "login" then
        m.loginScreen.hasActiveCatalog = hasUsableCatalogOrSource()
        m.loginScreen.localIpAddress = SafeToString(m.deviceInfoSummary.localIp, "")
        if m.currentAccount.serverUrl <> "" then
            m.loginScreen.serverUrl = m.currentAccount.serverUrl
            m.loginScreen.username = m.currentAccount.username
            m.loginScreen.password = m.currentAccount.password
        end if
        if m.activeM3uUrl <> "" then
            m.loginScreen.m3uUrl = m.activeM3uUrl
            m.loginScreen.m3uName = m.activeM3uName
        else if m.savedPlaylists.Count() > 0 and m.loginScreen.m3uUrl = "" then
            m.loginScreen.m3uUrl = SafeToString(m.savedPlaylists[0].url, "")
            if SafeToString(m.savedPlaylists[0].name, "") <> "" then
                m.loginScreen.m3uName = SafeToString(m.savedPlaylists[0].name, "Minha Lista M3U")
            end if
        end if
        m.loginScreen.visible = true
        m.loginScreen.setFocus(true)
    else if viewName = "detail" then
        m.detailScreen.scopeKey = m.scopeKey
        m.detailScreen.favoriteItems = m.favoritesList
        m.detailScreen.continueWatchingItems = m.continueWatchingList
        m.detailScreen.visible = true
        m.detailScreen.callFunc("restoreFocus")
    else if viewName = "search" then
        m.searchScreen.visible = true
        m.searchScreen.callFunc("restoreSearchLeafFocus")
        m.searchScreen.callFunc("requestSearchPage")
    else if viewName = "settings" then
        m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
        m.settingsScreen.visible = true
        m.settingsScreen.callFunc("restoreFocus")
    else if viewName = "player" then
        m.videoPlayerScreen.scopeKey = m.scopeKey
        m.videoPlayerScreen.visible = true
        m.videoPlayerScreen.callFunc("restorePlayerFocus")
    else if viewName = "diagnostic" then
        m.diagnosticOverlay.visible = true
        m.diagnosticOverlay.setFocus(true)
    else if viewName = "category_manager" then
        publishCategoryManager()
        m.categoryManager.visible = true
        m.categoryManager.callFunc("restoreFocus")
    end if
    navCheckpoint("FOCUS_RESTORE_COMPLETE", viewName)
    navCheckpoint("NAV_COMPLETE", viewName)
    print "[JESSFLIX_LOG][FOCUS_RESTORE] view=" + viewName
    m.navTransitionBusy = false
    if viewName <> "player" then
        processNextXtreamQueueItem()
        scheduleSearchIndexTick()
    end if
end sub

sub onScreenNavigateBack(event = invalid as dynamic)
    if event <> invalid then
        source = event.GetRoSGNode()
        expected = navigationNode(m.activeView)
        if source = invalid or expected = invalid then return
        if source.visible <> true or source.id <> expected.id then
            print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=nav_back"
            return
        end if
    end if
    print "[JESSFLIX_LOG][NAV_BACK_REQUEST] view=" + m.activeView
    if type(m.navStack) <> "roArray" then m.navStack = []
    if m.activeView = "home" then return
    if m.activeView="section" or m.activeView="search" or m.activeView="settings" then
        m.navStack=[]
        navigateToView("home",false)
        return
    end if
    while m.navStack.Count() > 0
        previous = m.navStack.Pop()
        if previous <> m.activeView and navigationNode(previous) <> invalid then
            navigateToView(previous, false)
            return
        end if
    end while
    navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
end sub

sub onDiagnosticActionSelected()
    act = m.diagnosticOverlay.actionSelected
    if act = "open_home_offline" or act = "close_diagnostic" then
        m.navStack = []
        navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
    else if act = "open_settings" then
        navigateToView("settings", true)
    end if
end sub

sub onPlayerProgressReported()
    rep = m.videoPlayerScreen.progressReport
    if rep = invalid or type(rep) <> "roAssociativeArray" then return

    if SafeToInt(rep.sessionId, -1) <> m.activePlaybackSession or SafeToString(rep.scopeKey, "") <> m.scopeKey then
        print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=progress"
        return
    end if
    signature = rep.sessionId.ToStr() + ":" + SafeToInt(rep.positionSecs, 0).ToStr() + ":" + SafeToInt(rep.durationSecs, 0).ToStr()
    if rep.forceSave <> true and m.lastProgressSignature <> invalid and m.lastProgressSignature = signature then return
    m.lastProgressSignature = signature
    posSecs = SafeToInt(rep.positionSecs, 0)
    durSecs = SafeToInt(rep.durationSecs, 0)
    mediaItem = rep.item
    if mediaItem = invalid or durSecs <= 0 or posSecs < 10 then return

    mediaItem.scopeKey = m.scopeKey
    canonKey = BuildCanonicalProgressKey(mediaItem)
    if canonKey <> "" and m.deletedProgressKeys <> invalid and m.deletedProgressKeys.DoesExist(canonKey) then
        m.deletedProgressKeys.Delete(canonKey)
    end if

    extraOpts = { completed: (rep.isCompleted = true), syncSource: "local" }
    m.continueWatchingList = UpsertItemInProgressList(m.continueWatchingList, mediaItem, posSecs, durSecs, extraOpts)
    m.catalogViews.continueWatching = m.continueWatchingList
    m.homeScreen.continueWatchingItems = m.continueWatchingList
    m.homeRevision = m.homeRevision + 1
    refreshHomeDynamicData()
    m.detailScreen.continueWatchingItems = m.continueWatchingList
    if m.activeView = "player" and not m.videoPlayerScreen.previewMode and NormalizeMediaTypeKey(SafeToString(mediaItem.itemType, "movie")) = "series" then
        m.videoPlayerScreen.seriesProgressMap = buildSeriesProgressMap(SafeToString(mediaItem.seriesId, ""))
    end if
    queuePersonalProjection()

    dispatchStorageAction({
        op: "save_progress",
        scopeKey: m.scopeKey,
        item: mediaItem,
        positionSecs: posSecs,
        durationSecs: durSecs,
        extraOpts: extraOpts
    })
    if m.cloudSyncState <> invalid and m.cloudSyncState.isPaired = true then
        triggerCloudSync("sync_push", (rep.forceSave = true or rep.isCompleted = true))
    end if
end sub

sub onPlayerClosed()
    if m.activeView <> "player" then
        print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=player_closed"
        return
    end if
    if m.videoPlayerScreen.closedSessionId <> m.activePlaybackSession then return
    onPlayerProgressReported()
    request = m.videoPlayerScreen.playbackRequest
    if request <> invalid then
        if NormalizeMediaTypeKey(SafeToString(request.itemType, "")) = "series" then
            targetSeriesId = SafeToString(request.seriesId, SafeToString(request.id, ""))
            promotedEpId = ""
            if type(m.continueWatchingList) = "roArray" then
                for each cwEntry in m.continueWatchingList
                    if type(cwEntry) = "roAssociativeArray" and NormalizeMediaTypeKey(SafeToString(cwEntry.itemType, "")) = "series" then
                        cwSeriesId = SafeToString(cwEntry.seriesId, SafeToString(cwEntry.id, ""))
                        if cwSeriesId = targetSeriesId then
                            promotedEpId = SafeToString(cwEntry.resumeEpisodeId, SafeToString(cwEntry.episodeId, ""))
                            exit for
                        end if
                    end if
                end for
            end if
            m.detailScreen.resumeEpisodeId = promotedEpId
        end if
    end if
    m.detailScreen.continueWatchingItems = m.continueWatchingList
    m.catalogViews.continueWatching = m.continueWatchingList
    m.homeScreen.continueWatchingItems = m.continueWatchingList
    m.homeRevision = m.homeRevision + 1
    queuePersonalProjection()
    refreshHomeDynamicData()
    if m.cloudSyncState <> invalid and m.cloudSyncState.isPaired = true then
        triggerCloudSync("sync_now", true)
    end if
    onScreenNavigateBack()
end sub

' =============================================================================
' AÇÕES DA TELA INICIAL (HOMESCREEN) E CATÁLOGO DE SEÇÕES
' =============================================================================
sub onHomeActionSelected()
    action = m.homeScreen.selectedAction
    if action = invalid then return

    aType = SafeToString(action.type, "")
    sec = SafeToString(action.section, "")

    if aType = "retry_catalog" then
        retryActiveCatalogLoad()
        return
    end if

    if aType = "open_section" then
        if sec = "login" then
            navigateToView("login", true)
        else if sec = "search" then
            navigateToView("search", true)
        else if sec = "settings" then
            navigateToView("settings", true)
        else
            openCatalogSection(sec, SafeToString(action.title, "Catálogo"), SafeToString(action.categoryId, ""))
        end if
    else if aType = "open_item"  then
        itemObj = action.item
        if itemObj <> invalid then
            openMediaItem(itemObj)
        end if
    end if
end sub

sub retryActiveCatalogLoad()
    if m.activeSourceMode = "m3u" and m.activeM3uUrl <> "" then
        startM3uLoad(m.activeM3uName, m.activeM3uUrl)
    else if m.activeSourceMode = "xtream" and m.currentAccount.serverUrl <> "" then
        m.isCatalogLoading = true
        m.catalogErrorMessage = ""
        refreshHomeDynamicData()
        refreshOpenSectionIfVisible()
        triggerXtreamRequest("auth", "all", 0, true)
    else if m.pendingM3uUrl <> "" then
        startM3uLoad(m.pendingM3uName, m.pendingM3uUrl)
    else
        navigateToView("settings", true)
    end if
end sub

function buildSectionPayload(secKey as string, secTitle as string, overrideCategoryId = "" as string) as object
    ensureCatalogViews()
    if secKey = "playlists" then secKey = "favorites"
    categories = []
    if secKey = "favorites" then
        categories = [{id: "all", name: "Todos"}, {id: "Canais", name: "Canais"}, {id: "Filmes", name: "Filmes"}, {id: "Séries", name: "Séries"}]
        total = m.catalogViews.favoritesCount
        rawCount = total
    else
        categories = m.catalogViews.categories[secKey]
        if categories = invalid then categories = []
        if m.activeSourceMode="xtream" and (secKey="movies" or secKey="series") then
            sourceCats=m.vodCategories
            if secKey="series" then sourceCats=m.seriesCategories
            categories=[]
            hasUncat = false
            for each category in CatalogVisibleCategories(sourceCats)
                id=SafeToString(category.categoryId,SafeToString(category.id,""))
                if id = "0" then hasUncat = true
                if not CategoryIsHidden(m.hiddenCategories,secKey,id) then categories.Push(category)
            end for
            uncatCount = 0
            if type(m.catalogUncategorized) = "roAssociativeArray" then uncatCount = SafeToInt(m.catalogUncategorized[secKey], 0)
            if uncatCount > 0 and not hasUncat and not CategoryIsHidden(m.hiddenCategories, secKey, "0") then
                categories.Push({id: "0", categoryId: "0", name: "Sem categoria", categoryName: "Sem categoria"})
            end if
        end if
        total = SafeToInt(m.catalogViews.counts[secKey], 0)
        rawCount = SafeToInt(m.catalogViews.rawCounts[secKey], 0)
    end if
    defaultCategory = "all"
    if m.activeSourceMode = "xtream" and (secKey = "movies" or secKey = "series") then
        hasGlobalAll = false
        if type(m.diskCatalogs) = "roArray" then
            for each entry in m.diskCatalogs
                if entry.kind = secKey and entry.categoryId = "all" then hasGlobalAll = true
            end for
        end if
        if not hasGlobalAll then
            for each category in categories
                id = SafeToString(category.id, "all")
                if id <> "all" and id <> "favorites" then
                    defaultCategory = id
                    exit for
                end if
            end for
        end if
    end if
    if overrideCategoryId <> "" and overrideCategoryId <> "all" then
        defaultCategory = overrideCategoryId
    end if
    subtitle = total.ToStr() + " disponíveis • " + rawCount.ToStr() + " recebidos da fonte"
    if m.activeSourceMode = "xtream" and (secKey = "movies" or secKey = "series") then
        if type(m.catalogDiagnostics) = "roAssociativeArray" and m.catalogDiagnostics[secKey] <> invalid then
            dInfo = m.catalogDiagnostics[secKey]
            subtitle = SafeToInt(dInfo.processedCount, 0).ToStr() + " de " + SafeToInt(dInfo.serverRawCount, 0).ToStr() + " recebidos da API"
        else
            subtitle = "Catálogo completo sob demanda"
        end if
    end if
    secCountsMap = {}
    if type(m.categoryCounts) = "roAssociativeArray" and type(m.categoryCounts[secKey]) = "roAssociativeArray" then
        secCountsMap = m.categoryCounts[secKey]
    end if
    targetMediaType = ""
    if secKey = "movies" then targetMediaType = "movie"
    if secKey = "series" then targetMediaType = "series"
    if secKey = "live" then targetMediaType = "live"
    cwCnt = 0
    if type(m.continueWatchingList) = "roArray" then
        for each cwIt in m.continueWatchingList
            cwT = NormalizeMediaTypeKey(SafeToString(cwIt.itemType, SafeToString(cwIt.contentType, "movie")))
            if targetMediaType = "" or cwT = targetMediaType then cwCnt = cwCnt + 1
        end for
    end if
    favCnt = 0
    if type(m.favoritesList) = "roArray" then
        for each favIt in m.favoritesList
            favT = NormalizeMediaTypeKey(SafeToString(favIt.itemType, SafeToString(favIt.contentType, "live")))
            if targetMediaType = "" or favT = targetMediaType then favCnt = favCnt + 1
        end for
    end if
    return {
        defaultCategoryId: defaultCategory,
        scopeKey: m.scopeKey, section: secKey, title: secTitle, categories: categories,
        categoryCounts: secCountsMap,
        continueCount: cwCnt,
        favoritesCount: favCnt,
        items: [], paged: true, totalCount: total,
        isLoading: m.isCatalogLoading, errorMessage: m.catalogErrorMessage,
        subtitle: subtitle
    }
end function

sub openCatalogSection(secKey as string, secTitle as string, initialCategoryId = "" as string)
    if secKey = "live" then
        preemptBackgroundTasksForLive("open_live_section")
        if m.catalogActiveOperation <> invalid and m.catalogActiveOperation.mode = "build" then
            m.catalogTask.control = "STOP"
            m.catalogTaskLiveRev = -1
            m.catalogTask.request = invalid
            m.catalogBusy = false
            m.catalogActiveOperation = invalid
            if m.catalogWatchdog <> invalid then m.catalogWatchdog.control = "stop"
        end if
        print "[LIVE_TRACE] stage=open_section liveCount=" + m.liveStreams.Count().ToStr()
    end if
    m.currentSectionKey = secKey
    m.currentSectionTitle = secTitle
    m.sectionScreen.scopeKey = m.scopeKey
    m.sectionScreen.favoriteItems = m.favoritesList
    m.homeScreen.favoriteItems = m.favoritesList
    m.sectionScreen.sectionData = buildSectionPayload(secKey, secTitle, initialCategoryId)
    navigateToView("section", true)
    onSectionPageRequest()
end sub

sub refreshOpenSectionIfVisible()
    if m.activeView = "section" then
        m.sectionScreen.scopeKey = m.scopeKey
        m.sectionScreen.navigationGeneration = m.navigationEpoch
        m.sectionScreen.catalogGeneration = SafeToInt(m.catalogGeneration, 0)
        m.sectionScreen.favoriteItems = m.favoritesList
        payload = buildSectionPayload(m.currentSectionKey, m.currentSectionTitle)
        prevData = m.sectionScreen.sectionData
        if m.activeSourceMode = "xtream" and (m.currentSectionKey = "movies" or m.currentSectionKey = "series") and prevData <> invalid then
            prevSig = FormatJson({section: prevData.section, scopeKey: prevData.scopeKey, categories: prevData.categories, isLoading: prevData.isLoading, errorMessage: prevData.errorMessage, defaultCategoryId: prevData.defaultCategoryId})
            nextSig = FormatJson({section: payload.section, scopeKey: payload.scopeKey, categories: payload.categories, isLoading: payload.isLoading, errorMessage: payload.errorMessage, defaultCategoryId: payload.defaultCategoryId})
            if prevSig <> nextSig then m.sectionScreen.sectionData = payload
        else
            if FormatJson(prevData) <> FormatJson(payload) then m.sectionScreen.sectionData = payload
        end if
    end if
end sub

' =============================================================================
' ABERTURA DE ITEM DE MÍDIA (CANAL AO VIVO, FILME OU SÉRIE)
' =============================================================================
sub onSectionItemSelected()
    item = m.sectionScreen.selectedItem
    if item = invalid then return
    if m.activeView <> "section" then return
    if m.currentSectionKey = "live" then
        m.liveOkClock = PerfStart()
        print "[LIVE_TRACE] stage=ok_pressed streamId=" + SafeToString(item.id, "") + " title=" + SanitizeCategoryDisplayName(SafeToString(item.title, "Canal"), "Canal")
        existing = m.videoPlayerScreen.playbackRequest
        same = false
        if m.videoPlayerScreen.previewMode and existing <> invalid then same = (SafeToString(existing.id, "") = SafeToString(item.id, ""))
        status = m.videoPlayerScreen.previewStatus
        if status <> invalid then
            if SafeToString(status.id, "") = SafeToString(item.id, "") and (status.state = "error" or status.state = "stopped") then same = false
        end if
        if same then
            expandMs = 0
            if m.liveOkClock <> invalid then expandMs = m.liveOkClock.TotalMilliseconds()
            print "[LIVE_TRACE] TIME_TO_FIRST_FRAME_MS=" + expandMs.ToStr() + " streamId=" + SafeToString(item.id, "") + " mode=expand_preview title=" + SanitizeCategoryDisplayName(SafeToString(item.title, "Canal"), "Canal")
            m.liveOkClock = invalid
        end if
        openMediaItem(item, not same)
    else
        openMediaItem(item)
    end if
end sub

sub preemptBackgroundTasksForLive(reason as string)
    if m.activeXtreamOp <> invalid then
        if m.activeXtreamOp.fullCatalogBg = true or m.activeXtreamOp.searchIndex = true or m.activeXtreamOp.homeSeed = true then
            ' Se a previa ja esta em reproducao (playing), nao interrompe um sync/parse em disco ja em andamento
            if reason = "open_live_section" and m.videoPlayerScreen <> invalid and m.videoPlayerScreen.previewMode = true then
                pSt = m.videoPlayerScreen.previewStatus
                if type(pSt) = "roAssociativeArray" and SafeToString(pSt.state, "") = "playing" then return
            end if
            m.xtreamTask.cancelRequested = true
            print "[QUEUE_TRACE] stage=preempt_for_live reason=" + reason + " cancelledType=" + SafeToString(m.activeXtreamOp.reqType, "") + " cat=" + SafeToString(m.activeXtreamOp.catId, "")
        end if
    end if
end sub

sub cacheEpgInMemory(streamIdStr as string, epgList as object)
    if streamIdStr = "" or epgList = invalid then return
    if m.epgMemCache = invalid then m.epgMemCache = {}
    if m.epgMemOrder = invalid then m.epgMemOrder = []
    nowSecs = CreateObject("roDateTime").AsSeconds()
    m.epgMemCache[streamIdStr] = { epg: epgList, cachedAt: nowSecs }
    for i = 0 to m.epgMemOrder.Count() - 1
        if m.epgMemOrder[i] = streamIdStr then
            m.epgMemOrder.Delete(i)
            exit for
        end if
    end for
    m.epgMemOrder.Push(streamIdStr)
    while m.epgMemOrder.Count() > 64
        evictId = m.epgMemOrder.Shift()
        if evictId <> invalid then m.epgMemCache.Delete(evictId)
    end while
end sub

function readEpgFromMemory(streamIdStr as string) as dynamic
    if streamIdStr = "" or m.epgMemCache = invalid then return invalid
    entry = m.epgMemCache[streamIdStr]
    if entry = invalid or type(entry) <> "roAssociativeArray" then return invalid
    nowSecs = CreateObject("roDateTime").AsSeconds()
    age = nowSecs - SafeToInt(entry.cachedAt, 0)
    if age < -5 then return invalid
    if age < 0 then age = 0
    if type(entry.epg) = "roArray" then
        if entry.epg.Count() > 0 and age <= 900 and (EpgHasCurrentOrUpcoming(entry.epg, nowSecs) or age <= 120) then
            return entry.epg
        else if entry.epg.Count() = 0 and age <= 300 then
            return entry.epg
        end if
    end if
    return invalid
end function

sub dispatchDedicatedEpgRequest(streamId as integer)
    if streamId <= 0 or m.epgTask = invalid then return
    if m.currentAccount.serverUrl = "" or m.currentAccount.username = "" or m.currentAccount.password = "" then return
    m.epgPendingReq = { streamId: streamId, navEpoch: m.navigationEpoch, clock: PerfStart() }
    if m.epgBusy or UCase(SafeToString(m.epgTask.state, "DONE")) = "RUN" then
        if m.epgActiveReq <> invalid and SafeToInt(m.epgActiveReq.streamId, 0) = streamId then
            m.epgPendingReq = invalid
            return
        end if
        m.epgTask.cancelRequested = true
        print "[EPG_TRACE] stage=cancel_stale oldStream=" + SafeToString(m.epgActiveReq.streamId, "0") + " newStream=" + streamId.ToStr()
        return
    end if
    startNextDedicatedEpgRequest()
end sub

sub startNextDedicatedEpgRequest()
    if m.epgTask = invalid or m.epgPendingReq = invalid then return
    if m.epgBusy or UCase(SafeToString(m.epgTask.state, "DONE")) = "RUN" then return
    req = m.epgPendingReq
    m.epgPendingReq = invalid
    if m.activeView <> "section" or m.currentSectionKey <> "live" or req.navEpoch <> m.navigationEpoch then return
    m.epgTokenCounter = SafeToInt(m.epgTokenCounter, 50000) + 1
    m.epgActiveToken = m.epgTokenCounter
    m.epgActiveReq = req
    m.epgBusy = true
    m.epgTask.cancelRequested = false
    m.epgTask.requestToken = m.epgActiveToken
    m.epgTask.requestType = "short_epg"
    m.epgTask.serverUrl = m.currentAccount.serverUrl
    m.epgTask.username = m.currentAccount.username
    m.epgTask.password = m.currentAccount.password
    m.epgTask.categoryId = "all"
    m.epgTask.targetId = req.streamId
    m.epgTask.timeoutMs = 6000
    m.epgTask.forceRefresh = false
    print "[EPG_TRACE] stage=dispatch_dedicated streamId=" + req.streamId.ToStr() + " token=" + m.epgActiveToken.ToStr()
    m.epgTask.control = "RUN"
end sub

sub onEpgTaskStateChanged()
    if m.epgTask = invalid then return
    st = UCase(SafeToString(m.epgTask.state, ""))
    if st = "STOP" and m.epgBusy = true and m.epgTask.response = invalid then
        m.epgBusy = false
        m.epgActiveReq = invalid
    end if
    if st <> "RUN" then startNextDedicatedEpgRequest()
end sub

sub onEpgTaskResponse()
    if m.epgTask = invalid then return
    resp = m.epgTask.response
    if resp = invalid then return
    m.epgTask.response = invalid
    m.epgBusy = false
    activeReq = m.epgActiveReq
    m.epgActiveReq = invalid
    if activeReq = invalid or SafeToInt(resp.requestToken, 0) <> m.epgActiveToken then
        startNextDedicatedEpgRequest()
        return
    end if
    sIdStr = SafeToInt(resp.targetId, activeReq.streamId).ToStr()
    elapsedMs = 0
    if activeReq.clock <> invalid then elapsedMs = activeReq.clock.TotalMilliseconds()
    if resp.isSuccess = true and type(resp.epg) = "roArray" then
        cacheEpgInMemory(sIdStr, resp.epg)
        srcLabel = "network"
        if resp.fromCache = true then srcLabel = "disk_cache"
        print "[EPG_TRACE] stage=ready source=" + srcLabel + " streamId=" + sIdStr + " listings=" + resp.epg.Count().ToStr() + " ms=" + elapsedMs.ToStr()
        if m.activeView = "section" and m.currentSectionKey = "live" and activeReq.navEpoch = m.navigationEpoch then
            print "[JESSFLIX_LOG][EPG_READY]"
            m.sectionScreen.epgData = {id: sIdStr, epg: resp.epg}
        end if
    else
        print "[EPG_TRACE] stage=failed streamId=" + sIdStr + " cancelled=" + (resp.errorStatus = "cancelled").ToStr() + " ms=" + elapsedMs.ToStr()
        if resp.errorStatus <> "cancelled" and m.activeView = "section" and m.currentSectionKey = "live" and activeReq.navEpoch = m.navigationEpoch then
            m.sectionScreen.epgData = {id: sIdStr, epg: []}
        end if
    end if
    startNextDedicatedEpgRequest()
end sub

sub onLiveFocusRequest()
    request = m.sectionScreen.liveFocusRequest
    if request = invalid or m.activeView <> "section" or m.currentSectionKey <> "live" then return
    item = request.item
    if item = invalid then return
    if m.activeSourceMode <> "xtream" or not m.currentAccount.isAuthenticated then return
    streamId = SafeToInt(item.streamId, SafeToInt(item.id, 0))
    if streamId <= 0 then return
    sIdStr = streamId.ToStr()
    memHit = readEpgFromMemory(sIdStr)
    if memHit <> invalid then
        print "[EPG_TRACE] stage=mem_cache_hit streamId=" + sIdStr + " listings=" + memHit.Count().ToStr() + " ms=0"
        print "[EPG_TRACE] stage=ready source=cache streamId=" + sIdStr + " listings=" + memHit.Count().ToStr() + " ms=0"
        m.sectionScreen.epgData = {id: sIdStr, epg: memHit}
        return
    end if
    print "[JESSFLIX_LOG][EPG_REQUEST] streamId=" + sIdStr
    if m.epgTask <> invalid then
        dispatchDedicatedEpgRequest(streamId)
    else
        pending = []
        for each op in m.xtreamQueue
            if op.reqType <> "short_epg" then pending.Push(op)
        end for
        m.xtreamQueue = pending
        queueXtreamRequest("short_epg", "all", streamId, false)
    end if
end sub

sub onLivePreviewStatus()
    if m.activeView = "section" then m.sectionScreen.previewStatus = m.videoPlayerScreen.previewStatus
end sub

sub onLiveFormatMemSaved()
    if m.videoPlayerScreen = invalid then return
    memData = m.videoPlayerScreen.liveFormatMemOut
    if type(memData) = "roAssociativeArray" then
        enqueueStorageOperation({ op: "save_live_format_mem", liveFormatMem: memData })
    end if
end sub

sub onSectionPreviewFocusChanged()
    if m.videoPlayerScreen <> invalid and m.sectionScreen <> invalid then
        m.videoPlayerScreen.previewFocused = (m.sectionScreen.previewFocused = true)
    end if
end sub

sub onLiveExpandPreviewRequested()
    if m.activeView <> "section" or m.currentSectionKey <> "live" then return
    if m.videoPlayerScreen = invalid then return
    existing = m.videoPlayerScreen.playbackRequest
    if existing = invalid then return
    status = m.videoPlayerScreen.previewStatus
    isBroken = (status <> invalid and (status.state = "error" or status.state = "stopped"))
    if m.videoPlayerScreen.previewMode = true and not isBroken then
        m.videoPlayerScreen.keepPreviewOnLiveBack = true
        m.videoPlayerScreen.previewFocused = false
        if m.sectionScreen <> invalid then m.sectionScreen.previewFocused = false
        m.videoPlayerScreen.previewMode = false
        print "[JESSFLIX_LOG][FULLSCREEN_PROMOTION] source=mini_player_shortcut"
        navigateToView("player", true)
    else
        m.videoPlayerScreen.previewFocused = false
        if m.sectionScreen <> invalid then m.sectionScreen.previewFocused = false
        openMediaItem(existing, false)
    end if
end sub

sub syncLiveZappingContext(targetItem as object)
    if m.videoPlayerScreen = invalid or targetItem = invalid then return
    targetCat = SafeToString(targetItem.categoryId, "")
    curId = SafeToString(targetItem.id, "")
    m.liveZapCategoryId = targetCat
    m.liveZapCurrentId = curId

    ' P1-1: popula channelList leve (sem gerar candidatos para todos os canais na Render Thread)
    ' para permitir zap direto via zapToChannel() sem restart completo pelo MainScene.
    zapList = []
    matchIdx = 0
    if type(m.liveStreams) = "roArray" and m.liveStreams.Count() > 1 then
        catPool = []
        for each ch in m.liveStreams
            if type(ch) = "roAssociativeArray" then
                if targetCat = "" or targetCat = "all" or targetCat = "favorites" or SafeToString(ch.categoryId, "") = targetCat then
                    catPool.Push(ch)
                end if
            end if
        end for
        if catPool.Count() <= 1 then catPool = m.liveStreams
        for i = 0 to catPool.Count() - 1
            chItem = catPool[i]
            chId = SafeToString(chItem.id, "")
            if chId = curId then matchIdx = i
            zapList.Push({
                id: chId,
                streamId: SafeToInt(chItem.streamId, SafeToInt(chItem.id, 0)),
                title: SafeToString(chItem.title, "TV ao vivo"),
                categoryId: SafeToString(chItem.categoryId, ""),
                directSource: SafeToString(chItem.directSource, ""),
                streamUrl: SafeToString(chItem.streamUrl, ""),
                streamFormat: SafeToString(chItem.streamFormat, "hls"),
                epgTitle: SafeToString(chItem.epgTitle, "")
            })
        end for
    end if
    m.videoPlayerScreen.channelList = zapList
    m.videoPlayerScreen.channelIndex = matchIdx
end sub

sub onPlayerZapRequested()
    zapReq = m.videoPlayerScreen.zapRequest
    if zapReq = invalid or m.activeView <> "player" then return
    if SafeToInt(zapReq.sessionId, -1) <> SafeToInt(m.activePlaybackSession, 0) then return
    sourcePool = m.liveStreams
    if type(sourcePool) <> "roArray" or sourcePool.Count() <= 1 then return
    zapDir = SafeToInt(zapReq.direction, 1)
    if zapDir = 0 then zapDir = 1
    curId = SafeToString(zapReq.currentId, SafeToString(m.liveZapCurrentId, ""))
    targetCat = SafeToString(zapReq.categoryId, SafeToString(m.liveZapCategoryId, ""))
    catPool = []
    for each ch in sourcePool
        if type(ch) = "roAssociativeArray" then
            if targetCat = "" or targetCat = "all" or targetCat = "favorites" or SafeToString(ch.categoryId, "") = targetCat then
                catPool.Push(ch)
            end if
        end if
    end for
    if catPool.Count() <= 1 then catPool = sourcePool
    matchIdx = -1
    for i = 0 to catPool.Count() - 1
        if SafeToString(catPool[i].id, "") = curId then
            matchIdx = i
            exit for
        end if
    end for
    if matchIdx < 0 then
        catPool = sourcePool
        for i = 0 to catPool.Count() - 1
            if SafeToString(catPool[i].id, "") = curId then
                matchIdx = i
                exit for
            end if
        end for
    end if
    if matchIdx < 0 then matchIdx = 0
    nextIdx = matchIdx + zapDir
    if nextIdx < 0 then nextIdx = catPool.Count() - 1
    if nextIdx >= catPool.Count() then nextIdx = 0
    targetCh = catPool[nextIdx]
    if targetCh = invalid then return
    print "[ZAPPING][CHANNEL_CHANGED] index=" + nextIdx.ToStr() + " id=" + SafeToString(targetCh.id, "") + " name=" + SafeToString(targetCh.title, "")
    openMediaItem(targetCh, false)
end sub

sub onSearchResultSelected()
    item = m.searchScreen.selectedResult
    if item = invalid or m.activeView <> "search" then return
    openMediaItem(item)
end sub

function findHydratedSeriesItem(item as object) as object
    return item ' Selected page already contains canonical series metadata; no catalog scan.
end function

sub openMediaItem(rawItem as object, asPreview = false as boolean)
    if rawItem = invalid or rawItem.placeholder = true then return
    item = {}
    for each field in rawItem
        item[field] = rawItem[field]
    end for
    if item.isProgress = true or item.positionSecs <> invalid then
        record = item
        if NormalizeMediaTypeKey(SafeToString(record.itemType, "movie")) = "series" then
            sId = SafeToString(record.seriesId, "")
            tEpId = SafeToString(record.resumeEpisodeId, SafeToString(record.episodeId, SafeToString(record.id, "")))
            if sId <> "" and sId <> SafeToString(record.id, "") then
                record.resumeEpisodeId = SafeToString(record.id, "")
                if tEpId <> "" then record.resumeEpisodeId = tEpId
                record.id = sId
            end if
            if record.resumeEpisodeId = invalid or SafeToString(record.resumeEpisodeId, "") = "" then
                record.resumeEpisodeId = SafeToString(record.id, "")
                if tEpId <> "" then record.resumeEpisodeId = tEpId
            end if
        end if
    end if
    if item.isProgress = true and item.parentItem <> invalid then
        record = item
        tEpId = SafeToString(record.resumeEpisodeId, SafeToString(record.episodeId, SafeToString(record.id, "")))
        item = {}
        for each key in record.parentItem
            item[key] = record.parentItem[key]
        end for
        if NormalizeMediaTypeKey(SafeToString(item.itemType, "movie")) = "series" then
            item.resumeEpisodeId = tEpId
            item.resumePositionSecs = SafeToInt(record.positionSecs, 0)
            item.resumeDurationSecs = SafeToInt(record.durationSecs, 0)
            item.seriesId = SafeToString(record.seriesId, SafeToString(item.id, ""))
        end if
    end if
    cType = SafeToString(item.itemType, SafeToString(item.contentType, "movie"))

    if cType = "action_open_search" then
        navigateToView("search", true)
        return
    else if cType = "action_add_m3u" or SafeToString(item.id, "") = "m3u_add" then
        navigateToView("login", true)
        return
    else if cType = "action_retry" or SafeToString(item.id, "") = "action_retry_load" then
        itemCatId = SafeToString(item.categoryId, "")
        if itemCatId <> "" and m.activeView = "section" then
            retryCategoryLoad(itemCatId)
        else
            retryActiveCatalogLoad()
        end if
        return
    else if cType = "action_select_m3u" then
        selUrl = SafeToString(item.playlistUrl, "")
        selName = SafeToString(item.playlistName, "Minha Lista M3U")
        if selUrl <> "" then
            startM3uLoad(selName, selUrl)
            navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
        end if
        return
    end if

    normType = NormalizeMediaTypeKey(cType)

    ' Canais de TV ao vivo abrem diretamente no VideoPlayerScreen
    if normType = "live" then
        existing = m.videoPlayerScreen.playbackRequest
        status = m.videoPlayerScreen.previewStatus
        samePreview = false
        if m.videoPlayerScreen.previewMode and existing <> invalid then
            samePreview = (SafeToString(existing.id, "") = SafeToString(item.id, ""))
            if status <> invalid then
                if SafeToString(status.id, "") = SafeToString(item.id, "") and (status.state = "error" or status.state = "stopped") then samePreview = false
            end if
        end if
        if samePreview then
            if not asPreview then
                m.videoPlayerScreen.keepPreviewOnLiveBack = (m.activeView = "section" and m.currentSectionKey = "live")
                m.videoPlayerScreen.previewFocused = false
                if m.sectionScreen <> invalid then m.sectionScreen.previewFocused = false
                m.videoPlayerScreen.previewMode = false
                print "[JESSFLIX_LOG][FULLSCREEN_PROMOTION]"
                navigateToView("player", true)
            end if
            return
        end if
        candidates = []
        if item.candidates <> invalid and type(item.candidates) = "roArray" and item.candidates.Count() > 0 then
            candidates = item.candidates
        else if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" then
            sId = SafeToInt(item.streamId, SafeToInt(item.id, 0))
            if sId > 0 then
                candidates = BuildRokuLiveStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, sId, SafeToString(item.directSource, ""), m.currentAccount.allowedOutputFormats)
            end if
        end if
        if candidates.Count() = 0 and item.streamUrl <> invalid and item.streamUrl <> "" then
            candidates = BuildM3uPlaybackCandidates(SafeToString(item.streamUrl, ""), SafeToString(item.streamFormat, "hls"), true)
        end if

        fmtList = []
        for each cand in candidates
            if type(cand) = "roAssociativeArray" then fmtList.Push(SafeToString(cand.streamFormat, "hls"))
        end for
        print "[LIVE_TRACE] stage=request streamId=" + SafeToString(item.id, "live_0") + " candidates=" + candidates.Count().ToStr() + " formats=" + fmtList.Join(",") + " preview=" + asPreview.ToStr() + " ms=0"

        liveAuthCtx = invalid
        if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" then
            liveAuthCtx = {
                serverUrl: m.currentAccount.serverUrl,
                username: m.currentAccount.username,
                password: m.currentAccount.password,
                allowedOutputFormats: m.currentAccount.allowedOutputFormats
            }
        end if

        okOffsetMs = 0
        if m.liveOkClock <> invalid then
            okOffsetMs = m.liveOkClock.TotalMilliseconds()
            m.liveOkClock = invalid
        end if
        request = {
            id: SafeToString(item.id, "live_0"),
            title: SafeToString(item.title, "TV ao vivo"),
            subtitle: SafeToString(item.subtitle, ""),
            categoryId: SafeToString(item.categoryId, ""),
            itemType: "live",
            contentType: "live",
            iconUrl: SafeToString(item.iconUrl, ""),
            groupTitle: SafeToString(item.groupTitle, SafeToString(item.category, "")),
            streamUrl: SafeToString(item.streamUrl, ""),
            streamFormat: SafeToString(item.streamFormat, "hls"),
            candidates: candidates,
            liveAuthContext: liveAuthCtx,
            okOffsetMs: okOffsetMs,
            initialPositionSecs: 0,
            isDemo: false
        }
        if m.activeView <> "player" then
            m.videoPlayerScreen.keepPreviewOnLiveBack = (m.activeView = "section" and m.currentSectionKey = "live")
        end if
        syncLiveZappingContext(item)
        beginPlayback(request, asPreview)
        return
    end if

    resolvedItem = {}
    for each field in item
        resolvedItem[field] = item[field]
    end for
    if normType = "series" then
        resolvedItem = findHydratedSeriesItem(resolvedItem)
        if resolvedItem.resumeEpisodeId = invalid or SafeToString(resolvedItem.resumeEpisodeId, "") = "" then
            targetSeriesId = SafeToString(resolvedItem.seriesId, SafeToString(resolvedItem.id, ""))
            for each entry in m.continueWatchingList
                entrySeriesId = SafeToString(entry.seriesId, "")
                if entrySeriesId = "" and entry.parentItem <> invalid then
                    entrySeriesId = SafeToString(entry.parentItem.seriesId, SafeToString(entry.parentItem.id, ""))
                end if
                if entrySeriesId = "" then entrySeriesId = SafeToString(entry.id, "")
                if entrySeriesId = targetSeriesId then
                    targetEpId = SafeToString(entry.resumeEpisodeId, SafeToString(entry.episodeId, SafeToString(entry.id, "")))
                    if targetEpId <> "" then
                        resolvedItem.resumeEpisodeId = targetEpId
                        resolvedItem.resumePositionSecs = SafeToInt(entry.positionSecs, 0)
                        resolvedItem.resumeDurationSecs = SafeToInt(entry.durationSecs, 0)
                        exit for
                    end if
                end if
            end for
        end if
        if resolvedItem.seasons <> invalid and resolvedItem.episodesBySeason <> invalid then
            m.currentSeriesInfo = resolvedItem
        end if
    end if

    m.detailScreen.scopeKey = m.scopeKey
    m.detailScreen.favoriteItems = m.favoritesList
    m.detailScreen.continueWatchingItems = m.continueWatchingList
    m.detailScreen.detailedInfo = invalid
    m.detailScreen.detailsLoading = (m.activeSourceMode = "xtream")
    m.detailScreen.resumeEpisodeId = SafeToString(resolvedItem.resumeEpisodeId, "")
    m.detailScreen.itemData = resolvedItem
    m.activeDetailId = SafeToInt(resolvedItem.seriesId, SafeToInt(resolvedItem.streamId, SafeToInt(resolvedItem.id, 0)))
    navigateToView("detail", true)

    if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" then
        if normType = "series" then
            sId = SafeToInt(resolvedItem.seriesId, SafeToInt(resolvedItem.id, 0))
            if sId > 0 then
                print "[SERIES][INFO_REQUEST] seriesId=" + sId.ToStr()
                triggerXtreamRequest("series_info", SafeToString(resolvedItem.resumeEpisodeId, "all"), sId, false)
            end if
        else if normType = "movie" then
            vId = SafeToInt(resolvedItem.streamId, SafeToInt(resolvedItem.id, 0))
            if vId > 0 then
                triggerXtreamRequest("vod_info", "all", vId, false)
            end if
        end if
    end if
end sub

' =============================================================================
' REPRODUÇÃO A PARTIR DA TELA DE DETALHES E RETOMADA / PRÓXIMO EPISÓDIO
' =============================================================================
sub onDetailPlayTriggered()
    if m.activeView <> "detail" then return
    m.videoPlayerScreen.previewMode = false
    playReq = m.detailScreen.playAction
    if playReq = invalid then return

    cType = SafeToString(playReq.itemType, SafeToString(playReq.contentType, "movie"))
    ext = SafeToString(playReq.containerExtension, "")
    fmt = SafeToString(playReq.streamFormat, ext)
    targetStreamId = SafeToInt(playReq.streamId, SafeToInt(playReq.id, 0))
    rawPlayUrl = SafeToString(playReq.streamUrl, "")

    if NormalizeMediaTypeKey(cType) = "series" then
        print "[SERIES][EPISODE_SELECTED] seriesId=" + SafeToString(playReq.seriesId, "") + " episodeId=" + SafeToString(playReq.id, "") + " container=" + ext
    end if

    candidates = []
    if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" and targetStreamId > 0 then
        if NormalizeMediaTypeKey(cType) = "series" then
            directSrc = ""
            if playReq.episode <> invalid then directSrc = SafeToString(playReq.episode.directSource, "")
            candidates = BuildRokuSeriesStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, targetStreamId, ext, directSrc, SafeToInt(playReq.altStreamId, 0))
        else
            candidates = BuildRokuVodStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, targetStreamId, ext, SafeToString(playReq.directSource, ""))
        end if
    end if

    if candidates.Count() = 0 and m.activeSourceMode = "xtream" and targetStreamId > 0 and m.currentAccount.serverUrl <> "" then
        fallbackKind = "movie"
        if NormalizeMediaTypeKey(cType) = "series" then fallbackKind = "series"
        fallbackExt = ext
        if fallbackExt = "" then fallbackExt = "mp4"
        candidates = BuildExactXtreamCandidates(fallbackKind, m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, targetStreamId, fallbackExt, "")
    end if

    if candidates.Count() = 0 and rawPlayUrl <> "" and m.activeSourceMode <> "xtream" then
        candidates = BuildM3uPlaybackCandidates(rawPlayUrl, fmt, false)
    end if

    nextEp = playReq.nextEpisode
    prevEp = playReq.prevEpisode
    reqSeriesStr = SafeToString(playReq.seriesId, "")
    if NormalizeMediaTypeKey(cType) = "series" and reqSeriesStr <> "" and playReq.episode <> invalid then
        epIdStr = SafeToString(playReq.episode.id, SafeToString(playReq.id, ""))
        sNum = SafeToInt(playReq.episode.seasonNumber, 1)
        strictInfo = invalid
        if m.currentSeriesInfo <> invalid and SafeToString(m.currentSeriesInfo.seriesId, "") = reqSeriesStr then
            strictInfo = m.currentSeriesInfo
        else if m.detailScreen <> invalid and m.detailScreen.itemData <> invalid and SafeToString(m.detailScreen.itemData.seriesId, SafeToString(m.detailScreen.itemData.id, "")) = reqSeriesStr then
            strictInfo = m.detailScreen.itemData
        end if
        if strictInfo <> invalid then
            if nextEp = invalid then nextEp = FindNextSeriesEpisode(strictInfo, sNum, epIdStr)
            if prevEp = invalid then prevEp = FindPrevSeriesEpisode(strictInfo, sNum, epIdStr)
        end if
    end if
    attachEpisodePlaybackCandidates(nextEp)
    attachEpisodePlaybackCandidates(prevEp)

    if candidates.Count() = 0 then
        m.detailScreen.statusMessage = "Metadados de reprodução incompletos ou contêiner não suportado. Aguarde os detalhes ou tente novamente."
        return
    end if
    parentSeriesTitle = ""
    if m.detailScreen.itemData <> invalid then
        parentSeriesTitle = SafeToString(m.detailScreen.itemData.title, "")
    end if
    request = {
        id: SafeToString(playReq.id, "0"),
        seriesId: SafeToString(playReq.seriesId, ""),
        seriesTitle: parentSeriesTitle,
        categoryId: SafeToString(playReq.categoryId, ""),
        episode: playReq.episode,
        itemType: cType,
        contentType: cType,
        title: SafeToString(playReq.title, "Reproduzindo"),
        subtitle: SafeToString(playReq.subtitle, ""),
        iconUrl: SafeToString(playReq.iconUrl, ""),
        containerExtension: ext,
        streamFormat: fmt,
        streamUrl: rawPlayUrl,
        candidates: candidates,
        initialPositionSecs: SafeToInt(playReq.initialPositionSecs, 0),
        durationSecs: SafeToInt(playReq.durationSecs, 0),
        nextEpisode: nextEp,
        prevEpisode: prevEp,
        parentItem: m.detailScreen.itemData,
        scopeKey: m.scopeKey,
        isDemo: false
    }
    if playReq.isManualReset = true then
        resetNowMs = cdbl(CreateObject("roDateTime").AsSeconds()) * 1000.0#
        request.initialPositionSecs = 0
        resetTarget = {
            id: request.id,
            seriesId: request.seriesId,
            seriesTitle: parentSeriesTitle,
            categoryId: request.categoryId,
            episode: request.episode,
            itemType: cType,
            contentType: cType,
            title: SafeToString(playReq.seriesTitle, SafeToString(playReq.title, "Reproduzindo")),
            subtitle: request.subtitle,
            iconUrl: request.iconUrl,
            containerExtension: ext,
            scopeKey: m.scopeKey
        }
        m.continueWatchingList = UpsertItemInProgressList(m.continueWatchingList, resetTarget, 0, SafeToInt(playReq.durationSecs, 0), {isManualReset: true, updatedAtMs: resetNowMs, manualResetAt: resetNowMs})
        m.catalogViews.continueWatching = m.continueWatchingList
        m.homeScreen.continueWatchingItems = m.continueWatchingList
        m.homeRevision = m.homeRevision + 1
        refreshHomeDynamicData()
        m.detailScreen.continueWatchingItems = m.continueWatchingList
        queuePersonalProjection()
        dispatchStorageAction({
            op: "manual_reset_progress",
            scopeKey: m.scopeKey,
            item: resetTarget,
            resetAtMs: resetNowMs
        })
        if m.cloudSyncState <> invalid and m.cloudSyncState.isPaired = true then
            triggerCloudSync("sync_push", true)
        end if
    end if
    beginPlayback(request, false)
end sub

sub handleToggleFavoriteInMemoryAndPersist(itemObj as object)
    if itemObj = invalid then return
    res = ToggleItemInFavoritesList(m.scopeKey, m.favoritesList, itemObj)
    m.favoritesList = res.favorites
    m.appliedHomeRevision = -1
    queuePersonalProjection()
    syncInMemoryPersistenceToScreens()
    refreshHomeDynamicData()
    if m.activeView="section" and m.currentSectionKey="favorites" then
        m.sectionScreen.callFunc("requestCurrentPage")
        onSectionPageRequest()
    end if

    dispatchStorageAction({
        op: "toggle_favorite",
        scopeKey: m.scopeKey,
        item: itemObj
    })
end sub

sub onDetailFavoriteChanged()
    if m.activeView = "detail" and m.detailScreen.itemData <> invalid then
        handleToggleFavoriteInMemoryAndPersist(m.detailScreen.itemData)
    end if
end sub

sub onFavoriteToggled()
    if m.activeView = "section" then
        item = m.sectionScreen.favoriteAction
        if item <> invalid then
            handleToggleFavoriteInMemoryAndPersist(item)
        end if
    end if
end sub

sub onHomeRemoveContinueWatching()
    evt = m.homeScreen.removeContinueWatching
    if evt = invalid or evt.item = invalid then return
    item = evt.item
    print "[HOME][CONTINUE_REMOVE] Removendo item de Continuar assistindo: " + SafeToString(item.title, "")
    itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    itemId = SafeToString(item.id, "")
    seriesId = SafeToString(item.seriesId, "")
    if seriesId = "" and item.parentItem <> invalid then
        seriesId = SafeToString(item.parentItem.seriesId, SafeToString(item.parentItem.id, ""))
    end if
    if itemType = "series" and seriesId = "" then seriesId = itemId
    canonKey = BuildCanonicalProgressKey(item)
    if canonKey <> "" then
        if m.deletedProgressKeys = invalid then m.deletedProgressKeys = {}
        m.deletedProgressKeys[canonKey] = true
    end if
    m.continueWatchingList = RemoveItemFromProgressList(m.continueWatchingList, item, itemType, seriesId)
    m.catalogViews.continueWatching = m.continueWatchingList
    m.homeScreen.continueWatchingItems = m.continueWatchingList
    print "[HOME][CONTINUE_READY] Trilho Continuar assistindo preparado (" + m.continueWatchingList.Count().ToStr() + " itens)"
    m.detailScreen.continueWatchingItems = m.continueWatchingList
    queuePersonalProjection()
    resetNowMs = cdbl(CreateObject("roDateTime").AsSeconds()) * 1000.0#
    dispatchStorageAction({
        op: "delete_progress",
        scopeKey: m.scopeKey,
        itemId: itemId,
        itemType: itemType,
        seriesId: seriesId,
        item: item,
        resetAtMs: resetNowMs
    })
    if m.cloudSyncState <> invalid and m.cloudSyncState.isPaired = true then
        triggerCloudSync("sync_push", true)
    end if
    m.homeRevision = m.homeRevision + 1
    refreshHomeDynamicData()
end sub

sub onHomeFavoriteToggled()
    if m.activeView = "home" then
        item = m.homeScreen.favoriteAction
        if item <> invalid then
            handleToggleFavoriteInMemoryAndPersist(item)
        end if
    end if
end sub

sub onSearchFavoriteToggled()
    if m.activeView = "search" then
        item = m.searchScreen.favoriteAction
        if item <> invalid then
            handleToggleFavoriteInMemoryAndPersist(item)
        end if
    end if
end sub

' =============================================================================
' IMPORTAÇÃO ATÔMICA DE LISTAS M3U REAIS E AUTENTICAÇÃO XTREAM CODES
' Se uma nova lista/URL falhar na validação, a fonte ativa anterior é preservada!
' =============================================================================
sub startM3uLoad(playlistName as string, playlistUrl as string)
    normUrl = NormalizeM3uUrl(playlistUrl)
    if normUrl = "" then return
    m.xtreamPipelineActive = false
    m.xtreamQueue = []
    if m.activeXtreamOp <> invalid then m.activeXtreamOp.obsolete = true

    cleanName = playlistName.Trim()
    if cleanName = "" then cleanName = "Minha Lista M3U"

    ' Mantém em pendingM3u* para NÃO sobrescrever m.activeM3uUrl caso o download/parse falhe!
    m.pendingM3uName = cleanName
    m.pendingM3uUrl = normUrl
    m.isCatalogLoading = true
    m.catalogErrorMessage = ""
    refreshHomeDynamicData()
    refreshOpenSectionIfVisible()

    token = nextM3uToken()
    m.m3uTask.control = "STOP"
    m.m3uTask.requestToken = token
    m.m3uTask.playlistName = cleanName
    m.m3uTask.playlistUrl = normUrl
    m.m3uTask.timeoutMs = 45000
    m.m3uTask.control = "RUN"
end sub

sub startXtreamAuthValidation(serverUrl as string, username as string, password as string, remember as boolean)
    m.pendingServerUrl = SafeToString(serverUrl, "")
    m.pendingUsername = SafeToString(username, "")
    m.pendingPassword = SafeToString(password, "")
    m.rememberPending = remember
    m.xtreamPipelineActive = true

    m.loginScreen.isBusy = true
    m.isCatalogLoading = true
    m.catalogErrorMessage = ""
    refreshHomeDynamicData()

    ' Invalida trabalho antigo sem interromper uma Task antes de publicar sua resposta.
    m.activeM3uToken = nextM3uToken()
    m.m3uTask.control = "STOP"
    m.xtreamQueue = []
    if m.activeXtreamOp <> invalid then m.activeXtreamOp.obsolete = true
    m.xtreamQueue.Push({
        reqType: "auth", catId: "all", targetId: 0, forceRefresh: true,
        credentials: { serverUrl: m.pendingServerUrl, username: m.pendingUsername, password: m.pendingPassword },
        remember: remember
    })
    processNextXtreamQueueItem()
end sub

sub onLoginActionTriggered()
    act = m.loginScreen.loginAction
    if act = invalid then return

    actionName = SafeToString(act.action, SafeToString(act.type, ""))

    if actionName = "load_m3u" then
        m3uUrl = SafeToString(act.playlistUrl, SafeToString(act.m3uUrl, ""))
        pName = SafeToString(act.playlistName, "Minha Lista M3U")
        m.loginScreen.isBusy = true
        startM3uLoad(pName, m3uUrl)
    else if actionName = "connect_xtream" then
        srv = SafeToString(act.serverUrl, "")
        usr = SafeToString(act.username, "")
        pwd = SafeToString(act.password, "")
        remFlag = (act.remember <> false)
        startXtreamAuthValidation(srv, usr, pwd, remFlag)
    else if actionName = "clear_credentials" then
        clearAllActiveSessionState()
        dispatchStorageAction({
            op: "clear_credentials",
            clearXtream: true,
            clearM3u: true,
            clearTempCache: true
        })
    end if
end sub

sub clearAllActiveSessionState()
    resetSearchIndexerState()
    m.hiddenCategories = {live: {}, movies: {}, series: {}}
    m.homeProjectionSnapshot = invalid
    m.homeSeeds = {}
    m.pendingSectionPage = invalid
    m.catalogViews = invalid
    ensureCatalogViews()
    m.homeRevision = m.homeRevision + 1
    markCatalogDirty()
    m.xtreamPipelineActive = false
    m.xtreamQueue = []
    if m.activeXtreamOp <> invalid then m.activeXtreamOp.obsolete = true
    m.activeM3uToken = nextM3uToken()
    m.m3uTask.control = "STOP"
    if m.cloudSyncTask <> invalid then
        m.cloudSyncTask.cancelRequested = true
        m.cloudSyncTask.control = "STOP"
    end if
    if m.cloudSyncRetryTimer <> invalid then m.cloudSyncRetryTimer.control = "stop"
    m.cloudSyncBusy = false
    m.cloudSyncPendingOp = invalid
    if m.cloudSyncState <> invalid then m.cloudSyncState.Delete("pairingCodeDisplay")
    m.activeSourceMode = "none"
    m.activeM3uUrl = ""
    m.activeM3uName = "Minha Lista M3U"
    m.pendingM3uUrl = ""
    m.pendingM3uName = "Minha Lista M3U"
    m.isDemoMode = false
    m.isCatalogLoading = false
    m.catalogErrorMessage = ""
    m.scopeKey = "unconfigured_scope"
    m.currentAccount = {
        isAuthenticated: false,
        isAuthorized: false,
        username: "",
        serverUrl: "",
        password: "",
        status: "Desconectado",
        scopeKey: "unconfigured_scope"
    }
    m.liveCategories = []
    m.vodCategories = []
    m.seriesCategories = []
    m.liveStreams = []
    m.vodStreams = []
    m.seriesList = []
    m.m3uChannels = []
    m.m3uCategories = []
    m.savedPlaylists = []
    m.favoritesList = []
    m.favoriteAttempted = {}
    m.continueWatchingList = []
    m.deletedProgressKeys = {}
    m.currentSeriesInfo = invalid
    m.catalogDiagnostics = {}
    m.categoryCounts = {live: {}, movies: {}, series: {}}
    m.catalogUncategorized = {movies: 0, series: 0}
    m.fullCatalogQueued = {movies: false, series: false}
    m.fullCatalogRetries = {movies: 0, series: 0}
    m.fullCatalogCancelCount = {movies: 0, series: 0}
    m.fullCatalogNextAllowedSecs = {movies: 0, series: 0}
    m.enqueueFullCatalogBg = false
    m.epgMemCache = {}
    m.epgMemOrder = []
    m.epgPendingReq = invalid
    m.loginScreen.hasActiveCatalog = false
    syncInMemoryPersistenceToScreens()
    refreshHomeDynamicData()
end sub

' =============================================================================
' FILA SEQUENCIAL DETERMINÍSTICA XTREAM (Single-Task Safe)
' =============================================================================
sub queueXtreamRequest(reqType as string, catId = "all" as string, targetId = 0 as integer, forceRefresh = false as boolean)
    if m.currentAccount.serverUrl = "" or m.currentAccount.username = "" or m.currentAccount.password = "" then
        return
    end if

    ' Evita duplicação se já estiver na fila pendente (Scenario C: promove searchIndex pendente para interativo)
    for each pending in m.xtreamQueue
        if pending.reqType = reqType and pending.catId = catId and pending.targetId = targetId then
            if pending.searchIndex = true and m.enqueueSearchIndex <> true then
                pending.searchIndex = false
                pending.homeSeed = (m.enqueueHomeSeed = true)
                pending.navEpoch = m.navigationEpoch
                processNextXtreamQueueItem()
                return
            end if
            scoped = (reqType = "vod_info" or reqType = "series_info" or reqType = "short_epg")
            if not scoped or pending.navEpoch = m.navigationEpoch then return
        end if
    end for

    ' Evita duplicação se já for a operação ativa em execução (Scenario C: promove download em voo sem segundo HTTP)
    if m.activeXtreamOp <> invalid and m.activeXtreamOp.reqType = reqType and m.activeXtreamOp.catId = catId and m.activeXtreamOp.targetId = targetId then
        if m.activeXtreamOp.searchIndex = true and m.enqueueSearchIndex <> true then
            m.activeXtreamOp.promotedInteractive = true
            m.activeXtreamOp.navEpoch = m.navigationEpoch
            m.xtreamTask.promoteInteractive = true
            return
        end if
        scoped = (reqType = "vod_info" or reqType = "series_info" or reqType = "short_epg")
        if not scoped or m.activeXtreamOp.navEpoch = m.navigationEpoch then return
    end if

    op = {
        reqType: reqType,
        catId: catId,
        targetId: targetId,
        forceRefresh: forceRefresh,
        favoriteHydration: (catId = "favorite"),
        homeSeed: m.enqueueHomeSeed = true,
        fullCatalogBg: m.enqueueFullCatalogBg = true,
        searchIndex: m.enqueueSearchIndex = true,
        navEpoch: m.navigationEpoch
    }
    if reqType = "auth" then print "[JESSFLIX_LOG][NETWORK_BOOTSTRAP]"
    if reqType = "vod_info" or reqType = "series_info" then print "[JESSFLIX_LOG][DETAIL_LOAD]"
    if reqType = "short_epg" then print "[JESSFLIX_LOG][EPG_LOAD]"
    m.xtreamQueue.Push(op)
    if reqType = "auth" then m.xtreamPipelineActive = true
    processNextXtreamQueueItem()
end sub

sub processNextXtreamQueueItem()
    if m.isXtreamTaskBusy then return
    ' Maintenance must never sit in front of an interactive category (loga apenas na mudanca de estado para evitar spam).
    hasDeferredHomeSeed = false
    if m.activeView <> "home" then
        for each pending in m.xtreamQueue
            if pending.homeSeed = true then
                hasDeferredHomeSeed = true
                exit for
            end if
        end for
    end if
    if hasDeferredHomeSeed then
        if m.homeSeedDeferredLogged <> true then
            m.homeSeedDeferredLogged = true
            print "[JESSFLIX_LOG][HOME_SEED_DEFERRED_FOR_INTERACTIVE]"
        end if
    else
        m.homeSeedDeferredLogged = false
    end if
    ' response é publicada antes de executeXtreamRequest retornar. RUN nesse
    ' intervalo seria ignorado pelo Roku. O observer de state retoma após DONE.
    if UCase(m.xtreamTask.state) = "RUN" then return
    if m.xtreamQueue.Count() = 0 then
        if m.xtreamPipelineActive then
            m.xtreamPipelineActive = false
            m.isCatalogLoading = false
            if m.activeSourceMode = "xtream" and m.liveStreams.Count() = 0 and m.vodStreams.Count() = 0 and m.seriesList.Count() = 0 and m.catalogErrorMessage = "" then
                m.catalogErrorMessage = "Autenticação concluída, mas nenhum item de catálogo foi recebido."
            end if
            refreshHomeDynamicData()
            refreshOpenSectionIfVisible()
            if m.activeView = "settings" then
                m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
                if m.catalogErrorMessage <> "" then
                    m.settingsScreen.statusMessage = "Sincronização encerrada com falha: " + m.catalogErrorMessage
                else
                    m.settingsScreen.statusMessage = "Catálogo sincronizado (" + m.liveStreams.Count().ToStr() + " canais, " + m.vodStreams.Count().ToStr() + " filmes, " + m.seriesList.Count().ToStr() + " séries)."
                end if
            end if
        end if
        return
    end if

    selected = -1
    if m.activeView="section" and m.sectionScreen<>invalid then
        current=m.sectionScreen.pageRequest
        if current<>invalid then
            for i=0 to m.xtreamQueue.Count()-1
                candidate=m.xtreamQueue[i]
                sameType=(current.kind="movies" and candidate.reqType="vod_streams") or (current.kind="series" and candidate.reqType="series_list")
                if sameType and candidate.catId=current.categoryId and candidate.searchIndex<>true then
                    selected=i
                    exit for
                end if
            end for
        end if
    end if
    ' Priority 1: interactive requests (auth, categories, live_streams fora da Home, details, EPG, user-selected categories)
    ' TV ao vivo nunca fica bloqueada atras de fullCatalogBg (filmes/series completos).
    for i = 0 to m.xtreamQueue.Count() - 1
        if selected>=0 then exit for
        if m.xtreamQueue[i].homeSeed <> true and m.xtreamQueue[i].searchIndex <> true and m.xtreamQueue[i].favoriteHydration <> true and m.xtreamQueue[i].fullCatalogBg <> true then
            isBgLiveAll = (m.activeView = "home" and m.xtreamQueue[i].reqType = "live_streams" and m.xtreamQueue[i].catId = "all")
            if not isBgLiveAll then
                selected = i
                exit for
            end if
        end if
    end for
    ' Priority 2: Home seeds when on Home
    if selected < 0 and m.activeView = "home" then
        for i=0 to m.xtreamQueue.Count()-1
            if m.xtreamQueue[i].homeSeed=true then
                selected=i
                exit for
            end if
        end for
    else if selected < 0 and m.activeView <> "home" then
        if hasDeferredHomeSeed and m.homeSeedQueueDeferredLogged <> true then
            m.homeSeedQueueDeferredLogged = true
            print "[JESSFLIX_LOG][HOME_SEED_DEFERRED] queue=true"
        end if
    else
        m.homeSeedQueueDeferredLogged = false
    end if
    ' Priority 2.5: Live TV 'all' logo apos homeSeed (sempre ANTES de fullCatalogBg e SearchIndex)
    if selected < 0 and m.activeView = "home" then
        for i = 0 to m.xtreamQueue.Count() - 1
            if m.xtreamQueue[i].reqType = "live_streams" and m.xtreamQueue[i].catId = "all" and m.xtreamQueue[i].searchIndex <> true then
                selected = i
                exit for
            end if
        end for
    end if
    ' Priority 3: Favorite hydration requests (background, does not starve interactive)
    if selected < 0 then
        for i = 0 to m.xtreamQueue.Count() - 1
            if m.xtreamQueue[i].favoriteHydration = true then
                selected = i
                exit for
            end if
        end for
    end if
    ' Priority 3.5: Background full-catalog ingestion ('all') ONLY when not in Player / Live TV / active section browsing
    ' and respecting exponential backoff (H-M2) so background 'all' NEVER blocks or loops against interactive pages.
    isPlayerBusy = (m.activeView = "player") or (m.videoPlayerScreen <> invalid and m.videoPlayerScreen.visible = true)
    isInteractiveSectionBusy = (m.activeView = "section") or (m.pendingSectionPage <> invalid)
    if selected < 0 and not isPlayerBusy and not isInteractiveSectionBusy and m.isCatalogLoading <> true then
        nowBgSecs = CreateObject("roDateTime").AsSeconds()
        for i = 0 to m.xtreamQueue.Count() - 1
            if m.xtreamQueue[i].fullCatalogBg = true then
                bgKindChk = "movies"
                if m.xtreamQueue[i].reqType = "series_list" then bgKindChk = "series"
                nextAllowed = 0
                if type(m.fullCatalogNextAllowedSecs) = "roAssociativeArray" then nextAllowed = SafeToInt(m.fullCatalogNextAllowedSecs[bgKindChk], 0)
                if nowBgSecs >= nextAllowed then
                    selected = i
                    exit for
                end if
            end if
        end for
    end if
    ' Priority 4: background SearchIndex (runs discretely across views ONLY when not preempted by Player/Preview/interactive work)
    if selected < 0 and not isSearchIndexerTaskBlocked() then
        for i = 0 to m.xtreamQueue.Count() - 1
            if m.xtreamQueue[i].searchIndex = true then
                selected = i
                exit for
            end if
        end for
    end if
    if selected < 0 then return
    op = m.xtreamQueue[selected]
    if op.reqType = "vod_streams" or op.reqType = "series_list" then
        if m.catalogBusy = true then return
        if UCase(SafeToString(m.catalogTask.state, "DONE")) = "RUN" then return
        if m.catalogQueue.Count() > 0 then
            processCatalogQueue()
            return
        end if
    end if
    m.xtreamQueue.Delete(selected)
    if op = invalid then return

    m.isXtreamTaskBusy = true
    m.activeXtreamOp = op

    token = nextXtreamToken()
    if op.reqType = "auth" then
        m.syncOutcomes = {}
        m.bootstrapState = "AUTHENTICATING"
        print "[JESSFLIX_LOG][AUTH_START]"
    else if Instr(1, op.reqType, "_categories") > 0 then
        m.bootstrapState = "SYNCING_CATEGORIES"
        print "[JESSFLIX_LOG][CATEGORY_SYNC_START] type=" + op.reqType
    else if op.reqType = "live_streams" or op.reqType = "vod_streams" or op.reqType = "series_list" then
        m.bootstrapState = "SYNCING_CATALOG"
    end if
    m.xtreamTask.requestToken = token
    m.xtreamTask.cancelRequested=false
    m.xtreamTask.promoteInteractive = (op.promotedInteractive = true)
    m.xtreamTask.searchIndex=op.searchIndex=true
    m.xtreamTask.diskDescriptors=m.diskCatalogs
    cleanup=[]
    for each pool in [m.searchIndexGarbage,m.obsoleteDiskDescriptors]
        if type(pool)="roArray" then
            for each descriptor in pool
                cleanup.Push(descriptor)
            end for
        end if
    end for
    m.xtreamTask.cleanupDescriptors=cleanup
    m.searchIndexGarbage=[]:m.obsoleteDiskDescriptors=[]
    m.xtreamTask.compactPolicy=invalid
    if op.reqType="vod_streams" or op.reqType="series_list" then
        kind="movies":cats=m.vodCategories
        if op.reqType="series_list" then kind="series":cats=m.seriesCategories
        adult=CatalogCategoryMap(cats)
        policyKey=BuildM3uScopeKey("https://policy.invalid/"+FormatJson({category:op.catId,adult:adult,hidden:m.hiddenCategories[kind]}))
        rangeKey=BuildM3uScopeKey("https://range.invalid/"+FormatJson({adult:adult,hidden:m.hiddenCategories[kind]}))
        m.xtreamTask.compactPolicy={kind:kind,categoryId:op.catId,adult:adult,hidden:m.hiddenCategories,key:policyKey,rangeKey:rangeKey,totalCategories:CatalogCategoryCount(cats)}
    end if
    m.xtreamTask.catalogGeneration = SafeToInt(m.catalogGeneration, 0)
    m.xtreamTask.requestType = op.reqType
    credentials = m.currentAccount
    if op.credentials <> invalid then credentials = op.credentials
    m.xtreamTask.serverUrl = credentials.serverUrl
    m.xtreamTask.username = credentials.username
    m.xtreamTask.password = credentials.password
    m.xtreamTask.categoryId = op.catId
    m.xtreamTask.targetId = op.targetId
    m.xtreamTask.favoriteScopeKey = m.scopeKey
    m.xtreamTask.forceRefresh = op.forceRefresh
    print "[JESSFLIX_LOG][XTREAM_REQUEST_DISPATCHED] requestId=" + token.ToStr() + " type=" + op.reqType
    print "[QUEUE_TRACE] stage=dispatch token=" + token.ToStr() + " type=" + op.reqType + " cat=" + SafeToString(op.catId, "all") + " bg=" + (op.fullCatalogBg = true).ToStr() + " seed=" + (op.homeSeed = true).ToStr() + " sidx=" + (op.searchIndex = true).ToStr() + " remaining=" + m.xtreamQueue.Count().ToStr()
    refreshHomeDynamicData()
    if m.xtreamWatchdog <> invalid then
        m.xtreamOperationClock = CreateObject("roTimespan")
        m.xtreamOperationClock.Mark()
        m.xtreamWatchdog.control = "start"
    end if
    m.xtreamTask.control = "RUN"
end sub

sub onXtreamWatchdogFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=MainScene callback=onXtreamWatchdogFired"
    if m.xtreamOperationClock <> invalid then
        if m.xtreamOperationClock.TotalMilliseconds() < 120000 then return
    end if
    if not m.storageBootstrapped then
        m.storageBootstrapped = true
        m.catalogErrorMessage = "Tempo limite ao restaurar conta. Tente novamente em Configurações."
        tryCompleteStartupTransition()
        m.catalogErrorMessage = "Tempo limite ao restaurar conta."
        refreshHomeDynamicData()
        return
    end if
    if m.activeXtreamOp = invalid then return
    print "[JESSFLIX_LOG][XTREAM_DEADLINE_EXCEEDED] requestId=" + m.activeXtreamToken.ToStr()
    m.xtreamTask.control = "STOP"
    m.xtreamTask.response = {
        requestToken: m.activeXtreamToken, requestType: m.activeXtreamOp.reqType,
        categoryId: m.activeXtreamOp.catId, isSuccess: false, httpCode: 0,
        message: "Tempo limite da operação Xtream. As demais áreas continuarão sincronizando."
    }
end sub

sub onXtreamTaskStateChanged()
    st = UCase(SafeToString(m.xtreamTask.state, ""))
    if st = "STOP" and m.isXtreamTaskBusy = true and m.activeXtreamOp <> invalid and m.xtreamTask.response = invalid then
        print "[JESSFLIX_LOG][XTREAM_ABNORMAL_STOP] requestId=" + m.activeXtreamToken.ToStr() + " type=" + SafeToString(m.activeXtreamOp.reqType, "")
        m.xtreamTask.response = {
            requestToken: m.activeXtreamToken,
            requestType: m.activeXtreamOp.reqType,
            categoryId: m.activeXtreamOp.catId,
            isSuccess: false,
            httpCode: 0,
            message: "Operação Xtream interrompida inesperadamente. A fila continuará automaticamente."
        }
        return
    end if
    processNextXtreamQueueItem()
end sub

sub triggerXtreamRequest(reqType as string, catId = "all" as string, targetId = 0 as integer, forceRefresh = false as boolean)
    queueXtreamRequest(reqType, catId, targetId, forceRefresh)
end sub

sub onXtreamTaskResponse()
    print "[JESSFLIX_LOG][XTREAM_RESPONSE] generation=" + SafeToInt(m.navigationEpoch, 0).ToStr() + " view=" + SafeToString(m.activeView, "unknown")
    resp = m.xtreamTask.response
    if resp = invalid then return

    ' 1. Validação estrita de token ANTES de alterar qualquer estado ou semáforo
    respToken = 0
    if resp.requestToken <> invalid then respToken = SafeToInt(resp.requestToken, 0)
    if respToken = 0 or respToken <> m.activeXtreamToken or m.activeXtreamOp = invalid then
        print "[JESSFLIX_LOG][REQUEST_MISMATCH_IGNORED] requestId=" + respToken.ToStr() + " activeRequestId=" + m.activeXtreamToken.ToStr()
        return
    end if

    ' 2. Libera a operação ativa
    if m.xtreamWatchdog <> invalid then m.xtreamWatchdog.control = "stop"
    m.isXtreamTaskBusy = false
    activeOp = m.activeXtreamOp
    m.activeXtreamOp = invalid
    m.xtreamTask.response = invalid
    if activeOp.obsolete = true then
        processNextXtreamQueueItem()
        return
    end if
    if resp.cancelled=true and resp.isSuccess<>true then
        if activeOp.homeSeed=true then print "[JESSFLIX_LOG][HOME_SEED_CANCELLED]"
        if type(m.homeSeeds)="roAssociativeArray" then
            kind="movies"
            if activeOp.reqType="series_list" then kind="series"
            seed=m.homeSeeds[kind]
            if seed<>invalid then
                if seed.pending=activeOp.catId then
                    seed.pending=""
                    if type(seed.tried)="roAssociativeArray" then seed.tried.Delete(activeOp.catId)
                end if
            end if
        end if
        if activeOp.fullCatalogBg = true then
            bgKind = "movies"
            if activeOp.reqType = "series_list" then bgKind = "series"
            if type(m.fullCatalogCancelCount) <> "roAssociativeArray" then m.fullCatalogCancelCount = {movies: 0, series: 0}
            if type(m.fullCatalogNextAllowedSecs) <> "roAssociativeArray" then m.fullCatalogNextAllowedSecs = {movies: 0, series: 0}
            cCount = SafeToInt(m.fullCatalogCancelCount[bgKind], 0) + 1
            m.fullCatalogCancelCount[bgKind] = cCount
            if cCount <= 4 then
                backoffList = [5, 15, 30, 60]
                bIdx = cCount - 1
                if bIdx >= backoffList.Count() then bIdx = backoffList.Count() - 1
                delaySecs = backoffList[bIdx]
                m.fullCatalogNextAllowedSecs[bgKind] = CreateObject("roDateTime").AsSeconds() + delaySecs
                print "[QUEUE_TRACE] stage=bg_all_cancel_backoff kind=" + bgKind + " cancelCount=" + cCount.ToStr() + "/4 delaySecs=" + delaySecs.ToStr()
                if type(m.fullCatalogQueued) <> "roAssociativeArray" then m.fullCatalogQueued = {movies: false, series: false}
                m.fullCatalogQueued[bgKind] = false
                queueFullCatalogBackground(bgKind)
            else
                print "[QUEUE_TRACE] stage=bg_all_cancel_paused kind=" + bgKind + " cancelCount=" + cCount.ToStr()
            end if
        end if
        if activeOp.searchIndex = true then
            cancelledKind = "movies"
            if activeOp.reqType = "series_list" then cancelledKind = "series"
            unshiftSearchCategory(cancelledKind, activeOp.catId)
            scheduleSearchIndexTick()
        end if
        if m.activeView="section" and m.pendingSectionPage<>invalid then
            pending=m.pendingSectionPage
            if pending.kind="movies" or pending.kind="series" then ensureDiskCategory(pending.kind,pending.categoryId)
        end if
        processNextXtreamQueueItem()
        processCatalogQueue()
        return
    end if
    if activeOp.searchIndex = true then
        kind = "movies"
        if resp.requestType = "series_list" then kind = "series"
        if type(resp.categoryCounts) = "roAssociativeArray" and type(resp.categoryCounts.counts) = "roAssociativeArray" then
            m.categoryCounts = resp.categoryCounts.counts
        end if
        if activeOp.catId = "all" and resp.isSuccess = true and resp.diskManifest <> invalid then
            m.diskCatalogs = resp.diskCatalogs
            markSearchAllIndexed(kind, resp.diskManifest)
            logSearchIndexProgress()
            updateSearchIndexUiIndicator()
        else
            onSearchIndexCategoryFinished(kind, activeOp.catId, resp.isSuccess = true)
        end if
        if (activeOp.promotedInteractive = true or resp.promotedInteractive = true) and resp.diskManifest <> invalid then
            if m.diskFailures <> invalid then m.diskFailures.Delete(resp.requestType + ":" + activeOp.catId)
            m.diskCatalogs = resp.diskCatalogs
            if type(m.diskPageStatsCache) <> "roAssociativeArray" then m.diskPageStatsCache = {}
            m.diskPageStatsCache.Delete(resp.diskManifest.prefix)
            if resp.diskManifest.pageStats <> invalid then m.diskPageStatsCache[resp.diskManifest.prefix] = {policyKey: resp.diskManifest.policyKey, stats: resp.diskManifest.pageStats}
            markCatalogDirty(false)
            m.catalogBuiltRevision = invalid
            if m.pendingSectionPage <> invalid then
                if m.pendingSectionPage.kind = kind and m.pendingSectionPage.categoryId = activeOp.catId then m.pendingSectionPage.requiredRevision = m.catalogRevision
            end if
            resumePendingSectionPage()
            processCatalogQueue()
            refreshHomeDynamicData()
        else if activeOp.promotedInteractive = true or (m.activeView = "section" and m.pendingSectionPage <> invalid and m.pendingSectionPage.kind = kind and m.pendingSectionPage.categoryId = activeOp.catId) then
            if resp.isSuccess = true then
                ensureDiskCategory(kind, activeOp.catId)
            else
                if m.diskFailures = invalid then m.diskFailures = {}
                m.diskFailures[resp.requestType + ":" + activeOp.catId] = true
                if m.activeView = "section" then m.sectionScreen.callFunc("showCategoryError")
            end if
        end if
        if m.activeView = "search" and resp.isSuccess = true then
            m.searchScreen.callFunc("refreshProgressiveQuery")
        end if
        processCatalogQueue()
        processNextXtreamQueueItem()
        scheduleSearchIndexTick()
        return
    end if

    reqType = SafeToString(resp.requestType, "auth")
    if resp.isSuccess = true and (Instr(1, reqType, "_categories") > 0 or reqType = "live_streams") then markCatalogDirty(reqType = "live_categories" or reqType = "live_streams")
    print "[JESSFLIX_LOG][XTREAM_RESPONSE_ACCEPTED] requestId=" + respToken.ToStr() + " type=" + reqType + " success=" + (resp.isSuccess = true).ToStr()
    if m.syncOutcomes = invalid then m.syncOutcomes = {}
    if reqType = "auth" or Instr(1, reqType, "_categories") > 0 or reqType = "live_streams" or reqType = "vod_streams" or reqType = "series_list" then
        m.syncOutcomes[reqType] = (resp.isSuccess = true)
    end if
    if m.syncOutcomes.DoesExist("live_categories") and m.syncOutcomes.DoesExist("vod_categories") and m.syncOutcomes.DoesExist("series_categories") and m.syncOutcomes.DoesExist("live_streams") then m.isCatalogLoading = false
    httpCode = SafeToInt(resp.httpCode, 200)
    m.lastHttpStatus = "HTTP " + httpCode.ToStr() + " (" + reqType + ")"
    m.loginScreen.isBusy = false

    if m.diagnosticOverlay <> invalid then
        m.diagnosticOverlay.httpStatus = "HTTP " + httpCode.ToStr()
        if httpCode = 200 then
            m.diagnosticOverlay.serverStatus = "CONECTADO"
        else if httpCode > 0 then
            m.diagnosticOverlay.serverStatus = "HTTP " + httpCode.ToStr()
        else
            m.diagnosticOverlay.serverStatus = "FALHA / TIMEOUT"
        end if
    end if

    if activeOp.catId="favorite" and (reqType="vod_info" or reqType="series_info") then
        if m.activeView="section" and m.currentSectionKey="favorites" and activeOp.navEpoch=m.navigationEpoch then m.sectionScreen.callFunc("requestCurrentPage")
        processNextXtreamQueueItem()
        return
    end if
    if resp.isSuccess <> true then
        if reqType = "vod_streams" or reqType = "series_list" then
            failKind = "movies"
            if reqType = "series_list" then failKind = "series"
            if activeOp.fullCatalogBg = true and activeOp.catId = "all" then
                if type(m.fullCatalogRetries) <> "roAssociativeArray" then m.fullCatalogRetries = {movies: 0, series: 0}
                if type(m.fullCatalogNextAllowedSecs) <> "roAssociativeArray" then m.fullCatalogNextAllowedSecs = {movies: 0, series: 0}
                tries = SafeToInt(m.fullCatalogRetries[failKind], 0) + 1
                m.fullCatalogRetries[failKind] = tries
                dlWhy = SafeToString(resp.downloadReason, "unknown")
                if tries < 3 then
                    bgDelays = [5, 15, 45]
                    delaySecs = bgDelays[tries - 1]
                    m.fullCatalogNextAllowedSecs[failKind] = CreateObject("roDateTime").AsSeconds() + delaySecs
                    print "[QUEUE_TRACE] stage=bg_all_retry_backoff kind=" + failKind + " attempt=" + tries.ToStr() + "/3 delaySecs=" + delaySecs.ToStr() + " reason=" + dlWhy
                    if type(m.fullCatalogQueued) <> "roAssociativeArray" then m.fullCatalogQueued = {movies: false, series: false}
                    m.fullCatalogQueued[failKind] = false
                    queueFullCatalogBackground(failKind)
                else
                    print "[QUEUE_TRACE] stage=bg_all_retry_exhausted kind=" + failKind + " attempts=" + tries.ToStr() + " reason=" + dlWhy
                    if m.diskFailures = invalid then m.diskFailures = {}
                    m.diskFailures[reqType + ":all"] = true
                end if
            else
                if m.diskFailures = invalid then m.diskFailures = {}
                m.diskFailures[reqType + ":" + activeOp.catId] = true
            end if
            CategoryTrace("CATEGORY_LOAD_FAILED", failKind, activeOp.catId, httpCode, respToken)
            print "[JESSFLIX_LOG][CATEGORY_LOAD_FAILED] HTTP_STATUS=" + httpCode.ToStr() + " type=" + reqType
            if m.activeView = "section" then
                pageContext = m.sectionScreen.pageRequest
                if pageContext <> invalid then
                    expectedType = "vod_streams"
                    if pageContext.kind = "series" then expectedType = "series_list"
                    if (pageContext.kind = "favorites") or (expectedType = reqType and pageContext.categoryId = activeOp.catId) then
                        stopCategoryLoadWatchdog()
                        m.pendingSectionPage = invalid
                        m.sectionScreen.callFunc("showCategoryError")
                    end if
                end if
            end if
            if m.activeView = "search" then m.searchScreen.statusMessage = "Não foi possível completar a busca. Tente novamente."
            if type(m.homeSeeds) = "roAssociativeArray" then
                kind = "movies"
                if reqType = "series_list" then kind = "series"
                seed = m.homeSeeds[kind]
                if seed <> invalid then
                    if seed.pending = activeOp.catId then seed.pending = ""
                end if
            end if
            resumePendingSectionPage()
            processCatalogQueue()
            processNextXtreamQueueItem()
            scheduleSearchIndexTick()
            return
        end if
        if (reqType = "vod_info" or reqType = "series_info") and m.activeView = "detail" and activeOp.navEpoch = m.navigationEpoch and activeOp.targetId = m.activeDetailId then
            m.detailScreen.detailsLoading = false
            m.detailScreen.statusMessage = "Não foi possível obter os detalhes. A reprodução exige ID e contêiner válidos da API."
        end if
        errMsg = SanitizeErrorMessage(SafeToString(resp.message, "Falha de comunicação com o servidor Xtream."))
        print "[JESSFLIX_LOG][" + UCase(reqType) + "_ERROR] HTTP " + httpCode.ToStr() + " - " + errMsg
        if m.diagnosticOverlay <> invalid then
            if reqType = "auth" then m.diagnosticOverlay.authStatus = "FALHA"
            m.diagnosticOverlay.lastEventText = "Falha em " + reqType + ": " + errMsg
        end if

        if reqType = "short_epg" and m.activeView = "section" and m.currentSectionKey = "live" and activeOp.navEpoch = m.navigationEpoch then
            m.sectionScreen.epgData = {id: activeOp.targetId.ToStr(), epg: []}
        end if
        respCatId = SafeToString(resp.categoryId, activeOp.catId)
        if respCatId <> "" and respCatId <> "all" and m.activeView = "section" then
            m.sectionScreen.categoryContent = {
                categoryId: respCatId,
                items: [],
                isTruncated: false,
                totalCount: 0,
                isLoading: false,
                errorMessage: errMsg
            }
        else
            ' Se auth falhou, atualiza mensagem de erro
            if reqType = "auth" then
                m.catalogErrorMessage = errMsg
            else if reqType <> "vod_info" and reqType <> "series_info" and reqType <> "short_epg" then
                m.catalogErrorMessage = errMsg
            end if
        end if

        processCatalogQueue()
        refreshHomeDynamicData()
        refreshOpenSectionIfVisible()
        if m.activeView = "login" then
            m.loginScreen.statusIsError = true
            m.loginScreen.statusMessage = errMsg
        else if m.activeView = "settings" then
            m.settingsScreen.statusMessage = "Falha na sincronização: " + errMsg
        else if m.activeView = "detail" then
            m.detailScreen.detailsLoading = false
            m.detailScreen.statusMessage = "Não foi possível carregar os detalhes do servidor: " + errMsg
        end if

        processNextXtreamQueueItem()
        return
    end if

    if type(resp.categoryCounts) = "roAssociativeArray" and type(resp.categoryCounts.counts) = "roAssociativeArray" then
        m.categoryCounts = resp.categoryCounts.counts
    end if
    if resp.diskManifest <> invalid then
        navKind = "movies"
        if reqType = "series_list" then navKind = "series"
        if type(resp.diagnostics) = "roAssociativeArray" then
            if m.catalogDiagnostics = invalid then m.catalogDiagnostics = {}
            m.catalogDiagnostics[navKind] = resp.diagnostics
        end if
        if activeOp.catId = "all" then
            if type(m.catalogUncategorized) <> "roAssociativeArray" then m.catalogUncategorized = {movies: 0, series: 0}
            m.catalogUncategorized[navKind] = SafeToInt(resp.diskManifest.uncategorizedCount, 0)
            if m.diagnosticOverlay <> invalid then
                if navKind = "movies" then m.diagnosticOverlay.vodStatus = "OK (" + SafeToInt(resp.diskManifest.totalAvailable, 0).ToStr() + ")"
                if navKind = "series" then m.diagnosticOverlay.seriesStatus = "OK (" + SafeToInt(resp.diskManifest.totalAvailable, 0).ToStr() + ")"
            end if
        end if
        if resp.sidxIndexed = true then
            if activeOp.catId = "all" then
                markSearchAllIndexed(navKind, resp.diskManifest)
            else
                markSearchCategoryIndexedFromNav(navKind, activeOp.catId)
            end if
        end if
        if resp.cacheHit = true then
            m.diskCatalogs = resp.diskCatalogs
            scheduleSearchIndexTick()
            if m.diskFailures <> invalid then m.diskFailures.Delete(reqType + ":" + activeOp.catId)
            if type(m.diskPageStatsCache) <> "roAssociativeArray" then m.diskPageStatsCache = {}
            m.diskPageStatsCache.Delete(resp.diskManifest.prefix)
            if resp.diskManifest.pageStats <> invalid then m.diskPageStatsCache[resp.diskManifest.prefix] = {policyKey: resp.diskManifest.policyKey, stats: resp.diskManifest.pageStats}
            if type(m.homeSeeds) = "roAssociativeArray" then
                seed = m.homeSeeds[navKind]
                if seed <> invalid then
                    if seed.pending = activeOp.catId then seed.pending = ""
                end if
            end if
            needsHomeBuild = (activeOp.homeSeed = true)
            if not needsHomeBuild and m.catalogViews <> invalid then
                if navKind = "movies" and type(m.catalogViews.recentMovies) = "roArray" and m.catalogViews.recentMovies.Count() = 0 then needsHomeBuild = true
                if navKind = "series" and type(m.catalogViews.recentSeries) = "roArray" and m.catalogViews.recentSeries.Count() = 0 then needsHomeBuild = true
            end if
            if needsHomeBuild then
                markCatalogDirty(false)
                m.catalogBuiltRevision = invalid
            end if
            if m.pendingSectionPage <> invalid then
                if m.pendingSectionPage.kind = navKind and (m.pendingSectionPage.categoryId = activeOp.catId or activeOp.catId = "all" or (resp.diskManifest.filterIgnored = true and resp.diskManifest.isGlobalDump = true)) then m.pendingSectionPage.requiredRevision = m.catalogRevision
            end if
            resumePendingSectionPage()
            processCatalogQueue()
            if needsHomeBuild then refreshHomeDynamicData()
            processNextXtreamQueueItem()
            return
        end if
        if m.diskFailures <> invalid then m.diskFailures.Delete(reqType + ":" + activeOp.catId)
        m.diskCatalogs = resp.diskCatalogs
        if type(m.diskPageStatsCache)<>"roAssociativeArray" then m.diskPageStatsCache={}
        m.diskPageStatsCache.Delete(resp.diskManifest.prefix)
        if resp.diskManifest.pageStats<>invalid then m.diskPageStatsCache[resp.diskManifest.prefix]={policyKey:resp.diskManifest.policyKey,stats:resp.diskManifest.pageStats}
        kind = "movies"
        if reqType = "series_list" then kind = "series"
        CategoryTrace("CATEGORY_DISK_READY", kind, activeOp.catId, SafeToInt(resp.diskManifest.totalAvailable, 0), respToken)
        if type(m.homeSeeds) = "roAssociativeArray" then
            seed = m.homeSeeds[kind]
            if seed <> invalid then
                if seed.pending = activeOp.catId then seed.pending = ""
            end if
        end if
        markCatalogDirty(false)
        m.catalogBuiltRevision = invalid
        if m.pendingSectionPage <> invalid then
            if m.pendingSectionPage.kind = kind and (m.pendingSectionPage.categoryId = activeOp.catId or activeOp.catId = "all" or (resp.diskManifest.filterIgnored = true and resp.diskManifest.isGlobalDump = true)) then m.pendingSectionPage.requiredRevision = m.catalogRevision
        end if
        resumePendingSectionPage()
        processCatalogQueue()
        refreshHomeDynamicData()
        if m.activeView = "search" then m.searchScreen.callFunc("refreshProgressiveQuery")
        processNextXtreamQueueItem()
        scheduleSearchIndexTick()
        return
    end if
    if reqType = "auth" then
        acc = resp.account
        if acc <> invalid and acc.isAuthorized = true then
            print "[JESSFLIX_LOG][AUTH_SUCCESS] Handshake HTTP " + httpCode.ToStr() + " autorizado com sucesso"
            if m.diagnosticOverlay <> invalid then
                m.diagnosticOverlay.authStatus = "OK"
                m.diagnosticOverlay.lastEventText = "Autenticação Xtream com sucesso! Sincronizando catálogo..."
            end if
            srvUrl = NormalizeServerUrl(resp.account.serverUrl)
            if srvUrl = "" then srvUrl = NormalizeServerUrl(m.currentAccount.serverUrl)
            if srvUrl = "" then srvUrl = NormalizeServerUrl(m.pendingServerUrl)

            usr = SafeToString(resp.account.username, "")
            if usr = "" then usr = m.currentAccount.username
            if usr = "" then usr = m.pendingUsername.Trim()

            pwd = m.currentAccount.password
            if activeOp.credentials <> invalid then pwd = activeOp.credentials.password

            if type(m.obsoleteDiskDescriptors)<>"roArray" then m.obsoleteDiskDescriptors=[]
            if type(m.diskCatalogs)="roArray" then
                for each descriptor in m.diskCatalogs
                    m.obsoleteDiskDescriptors.Push(descriptor)
                end for
            end if
            newScope = BuildAccountScopeKey(srvUrl, usr)
            if newScope <> m.scopeKey then
                resetSearchIndexerState()
                m.catalogViews = invalid
                ensureCatalogViews()
                m.hiddenCategories = {live: {}, movies: {}, series: {}}
                m.homeRevision = m.homeRevision + 1
                markCatalogDirty()
                m.diskCatalogs = []
                m.liveStreams = []
                m.vodStreams = []
                m.seriesList = []
                m.liveCategories = []
                m.vodCategories = []
                m.seriesCategories = []
                m.favoritesList = []
                m.favoriteAttempted = {}
                m.continueWatchingList = []
                m.xtreamCategoryCache = {}
                m.xtreamCategoryCacheOrder = []
            end if
            m.diskCatalogs = []
            m.diskFailures = {}
            m.epgMemCache = {}
            m.epgMemOrder = []
            m.epgPendingReq = invalid
            m.fullCatalogQueued = {movies: false, series: false}
            m.fullCatalogRetries = {movies: 0, series: 0}
            m.homeProjectionSnapshot = invalid
            m.homeSeeds = {}
            m.pendingSectionPage = invalid
            m.lastSectionRequestKey = ""
            m.catalogGeneration = SafeToInt(m.catalogGeneration, 0) + 1
            if m.sectionScreen <> invalid then m.sectionScreen.catalogGeneration = m.catalogGeneration
            markCatalogDirty()
            m.scopeKey = newScope
            acc.scopeKey = m.scopeKey
            acc.password = pwd
            acc.isAuthenticated = true
            m.currentAccount = acc
            m.syncOutcomes = {auth: true}
            m.activeSourceMode = "xtream"
            m.isCatalogLoading = true
            m.catalogErrorMessage = ""

            m.loginScreen.hasActiveCatalog = true
            m.loginScreen.statusIsError = false
            m.loginScreen.statusMessage = "Autenticado com sucesso! Sincronizando catálogo..."
            processCatalogQueue()
        refreshHomeDynamicData()

            ' A sincronização de uma conta restaurada não regrava credenciais.
            if activeOp.credentials <> invalid then
                dispatchStorageAction({
                    op: "save_credentials",
                    scopeKey: m.scopeKey,
                    serverUrl: srvUrl,
                    username: usr,
                    password: pwd,
                    remember: activeOp.remember
                })
            end if

            if m.activeView = "login" then
                m.navStack = []
                navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
            end if

            ' Enfileira as 4 requisições iniciais de forma independente.
            ' Uma falha em canais NÃO impede que filmes e séries executem.
            queueXtreamRequest("live_categories", "all", 0, true)
            queueXtreamRequest("vod_categories", "all", 0, true)
            queueXtreamRequest("series_categories", "all", 0, true)
            queueXtreamRequest("live_streams", "all", 0, true)
            print "[JESSFLIX_LOG][CATALOG_BOOTSTRAP_MODE] categories_and_live_only"
            print "[JESSFLIX_LOG][MEMORY_ARCH_MODE] disk_pages_v153"
        end if
    else if reqType = "live_categories" then
        m.liveCategories = []
        catCount = 0
        if resp.categories <> invalid then
            m.liveCategories = resp.categories
            print "[JESSFLIX_LOG][CATEGORY_SYNC_COMPLETE] type=live_categories count=" + CatalogCategoryCount(m.liveCategories).ToStr()
            catCount = m.liveCategories.Count()
        end if
        print "[JESSFLIX_LOG][LIVE_CATEGORIES_SUCCESS] HTTP " + httpCode.ToStr() + " - " + catCount.ToStr() + " categorias interpretadas"
        processCatalogQueue()
        refreshHomeDynamicData()
        refreshOpenSectionIfVisible()
    else if reqType = "live_streams" then
        if type(resp.categoryCounts) = "roAssociativeArray" and type(resp.categoryCounts.counts) = "roAssociativeArray" then
            m.categoryCounts = resp.categoryCounts.counts
        end if
        streamItems = resp.items
        if streamItems = invalid then streamItems = []

        respCatId = SafeToString(resp.categoryId, "all")
        if respCatId <> "all" and respCatId <> "" then
            cacheKey = "live_" + respCatId
            cacheCategoryData(cacheKey, streamItems, (resp.isTruncated = true), SafeToInt(resp.totalCount, streamItems.Count()))
            if m.activeView = "section" and m.currentSectionKey = "live" then
                m.sectionScreen.categoryContent = {
                    categoryId: respCatId,
                    items: streamItems,
                    isTruncated: (resp.isTruncated = true),
                    totalCount: SafeToInt(resp.totalCount, streamItems.Count()),
                    isLoading: false,
                    errorMessage: ""
                }
            end if
        else
            if streamItems.Count() > 0 or m.liveStreams.Count() = 0 then
                m.liveStreams = streamItems
            else
                print "[JESSFLIX_LOG][LIVE_SYNC_PRESERVED_PREVIOUS] prevCount=" + m.liveStreams.Count().ToStr()
            end if
            print "[JESSFLIX_LOG][LIVE_SYNC_COMPLETE] type=live_streams count=" + m.liveStreams.Count().ToStr()
            print "[JESSFLIX_LOG][LIVE_STREAMS_SUCCESS] HTTP " + httpCode.ToStr() + " - " + m.liveStreams.Count().ToStr() + " canais armazenados"
            processCatalogQueue()
        refreshHomeDynamicData()
            refreshOpenSectionIfVisible()
        end if
    else if reqType = "vod_categories" then
        m.vodCategories = []
        vodCatCount = 0
        if resp.categories <> invalid then
            m.vodCategories = resp.categories
            print "[JESSFLIX_LOG][CATEGORY_SYNC_COMPLETE] type=vod_categories count=" + CatalogCategoryCount(m.vodCategories).ToStr()
            vodCatCount = m.vodCategories.Count()
        end if
        seedDiskHome("movies", m.vodCategories)
        queueFullCatalogBackground("movies")
        print "[JESSFLIX_LOG][VOD_CATEGORIES_SUCCESS] HTTP " + httpCode.ToStr() + " - " + vodCatCount.ToStr() + " categorias VOD interpretadas"
        processCatalogQueue()
        refreshHomeDynamicData()
        refreshOpenSectionIfVisible()
    else if reqType = "vod_streams" then
        vodItems = resp.items
        if vodItems = invalid then vodItems = []

        respCatId = SafeToString(resp.categoryId, "all")
        if respCatId <> "all" and respCatId <> "" then
            cacheKey = "movies_" + respCatId
            cacheCategoryData(cacheKey, vodItems, (resp.isTruncated = true), SafeToInt(resp.totalCount, vodItems.Count()))
            if m.activeView = "section" and m.currentSectionKey = "movies" then
                m.sectionScreen.categoryContent = {
                    categoryId: respCatId,
                    items: vodItems,
                    isTruncated: (resp.isTruncated = true),
                    totalCount: SafeToInt(resp.totalCount, vodItems.Count()),
                    isLoading: false,
                    errorMessage: ""
                }
            end if
        else
            m.vodStreams = vodItems
            print "[JESSFLIX_LOG][VOD_SYNC_COMPLETE] type=vod_streams count=" + m.vodStreams.Count().ToStr()
            print "[JESSFLIX_LOG][VOD_STREAMS_SUCCESS] HTTP " + httpCode.ToStr() + " - " + m.vodStreams.Count().ToStr() + " filmes armazenados"
            processCatalogQueue()
        refreshHomeDynamicData()
            refreshOpenSectionIfVisible()
        end if
    else if reqType = "series_categories" then
        m.seriesCategories = []
        serCatCount = 0
        if resp.categories <> invalid then
            m.seriesCategories = resp.categories
            print "[JESSFLIX_LOG][CATEGORY_SYNC_COMPLETE] type=series_categories count=" + CatalogCategoryCount(m.seriesCategories).ToStr()
            serCatCount = m.seriesCategories.Count()
        end if
        seedDiskHome("series", m.seriesCategories)
        queueFullCatalogBackground("series")
        print "[JESSFLIX_LOG][SERIES_CATEGORIES_SUCCESS] HTTP " + httpCode.ToStr() + " - " + serCatCount.ToStr() + " categorias de séries interpretadas"
        processCatalogQueue()
        refreshHomeDynamicData()
        refreshOpenSectionIfVisible()
    else if reqType = "series_list" then
        serItems = []
        if resp.items <> invalid then serItems = resp.items

        respCatId = SafeToString(resp.categoryId, "all")
        if respCatId <> "all" and respCatId <> "" then
            cacheKey = "series_" + respCatId
            cacheCategoryData(cacheKey, serItems, (resp.isTruncated = true), SafeToInt(resp.totalCount, serItems.Count()))
            if m.activeView = "section" and m.currentSectionKey = "series" then
                m.sectionScreen.categoryContent = {
                    categoryId: respCatId,
                    items: serItems,
                    isTruncated: (resp.isTruncated = true),
                    totalCount: SafeToInt(resp.totalCount, serItems.Count()),
                    isLoading: false,
                    errorMessage: ""
                }
            end if
        else
            m.seriesList = serItems
            print "[JESSFLIX_LOG][SERIES_SYNC_COMPLETE] type=series_list count=" + m.seriesList.Count().ToStr()
            print "[JESSFLIX_LOG][SERIES_LIST_SUCCESS] HTTP " + httpCode.ToStr() + " - " + m.seriesList.Count().ToStr() + " séries armazenadas"
            if m.diagnosticOverlay <> invalid then
                m.diagnosticOverlay.seriesStatus = "OK"
                m.diagnosticOverlay.countsSummary = "Live: " + m.liveStreams.Count().ToStr() + " | Filmes: " + m.vodStreams.Count().ToStr() + " | Séries: " + m.seriesList.Count().ToStr()
                m.diagnosticOverlay.lastEventText = "Resposta de séries recebida; atualizando Home."
            end if
            processCatalogQueue()
        refreshHomeDynamicData()
            refreshOpenSectionIfVisible()
        end if
    else if reqType = "short_epg" then
        if m.activeView = "section" and m.currentSectionKey = "live" and activeOp.navEpoch = m.navigationEpoch then
            print "[JESSFLIX_LOG][EPG_READY]"
            m.sectionScreen.epgData = {id: activeOp.targetId.ToStr(), epg: resp.epg}
        end if
    else if reqType = "vod_info" or reqType = "series_info" then
        if m.activeView = "detail" and activeOp.navEpoch = m.navigationEpoch and activeOp.targetId = m.activeDetailId then
            info = resp.vodInfo
            if reqType = "series_info" then info = resp.seriesInfo
            if info <> invalid then
                info.requestTargetId = activeOp.targetId
                if reqType = "series_info" then
                    resumeId = SafeToString(m.detailScreen.resumeEpisodeId, activeOp.catId)
                    info.resumeLocation = SeriesResumeLocation(info, resumeId)
                    m.currentSeriesInfo = info
                    epCount = 0
                    if info.episodeLocations <> invalid then epCount = info.episodeLocations.Count()
                    print "[SERIES][EPISODES_PARSED] seriesId=" + activeOp.targetId.ToStr() + " count=" + epCount.ToStr()
                end if
                m.detailScreen.detailedInfo = info
            else
                m.detailScreen.detailsLoading = false
                m.detailScreen.statusMessage = "Não foi possível carregar os episódios do servidor. Tente novamente."
                if reqType = "series_info" then print "[SERIES][INFO_ERROR] seriesId=" + activeOp.targetId.ToStr()
            end if
        else if reqType = "series_info" and m.activeView = "player" and not m.videoPlayerScreen.previewMode and activeOp.catId = "player_drawer" and activeOp.navEpoch = m.navigationEpoch then
            info = resp.seriesInfo
            playReqNow = m.videoPlayerScreen.playbackRequest
            if info <> invalid and playReqNow <> invalid and SafeToInt(playReqNow.seriesId, 0) = activeOp.targetId then
                info.requestTargetId = activeOp.targetId
                m.currentSeriesInfo = info
                m.videoPlayerScreen.seriesProgressMap = buildSeriesProgressMap(SafeToString(playReqNow.seriesId, ""))
                m.videoPlayerScreen.seriesEpisodesData = info
            end if
        else
            print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=details"
        end if
    end if

    processNextXtreamQueueItem()
end sub

sub cacheCategoryData(cacheKey as string, items as object, isTruncated as boolean, totalCount as integer)
    if m.xtreamCategoryCache = invalid then m.xtreamCategoryCache = {}
    if m.xtreamCategoryCacheOrder = invalid then m.xtreamCategoryCacheOrder = []

    m.xtreamCategoryCache[cacheKey] = {
        items: items,
        isTruncated: isTruncated,
        totalCount: totalCount
    }

    alreadyIdx = -1
    for i = 0 to m.xtreamCategoryCacheOrder.Count() - 1
        if m.xtreamCategoryCacheOrder[i] = cacheKey then
            alreadyIdx = i
            exit for
        end if
    end for
    if alreadyIdx >= 0 then m.xtreamCategoryCacheOrder.Delete(alreadyIdx)
    m.xtreamCategoryCacheOrder.Push(cacheKey)
    if m.xtreamCategoryCacheOrder.Count() > 25 then
        oldest = m.xtreamCategoryCacheOrder.Shift()
        if oldest <> invalid and oldest <> cacheKey then
            m.xtreamCategoryCache.Delete(oldest)
        end if
    end if
end sub

sub onSectionCategorySelected()
    sel = m.sectionScreen.categorySelected
    if sel = invalid or m.activeView <> "section" then return
    CategoryTrace("CATEGORY_SELECTED", sel.section, sel.categoryId, -1, SafeToInt(sel.selectionId, 0))
    if sel.section = "live" then CategoryTrace("LIVE_CATEGORY_SELECTED", sel.section, sel.categoryId)
    if sel.section <> "live" then
        if sel.section<>m.currentSectionKey then return
        m.lastSectionRequestKey = ""
        if (sel.section = "movies" or sel.section = "series") and m.diskFailures <> invalid then
            clrType = "vod_streams"
            if sel.section = "series" then clrType = "series_list"
            m.diskFailures.Delete(clrType + ":" + SafeToString(sel.categoryId, "all"))
        end if
        m.categoryActivationBusy=true
        activated=m.sectionScreen.callFunc("activateSectionCategory",sel)
        m.categoryActivationBusy=false
        if activated=true then
            retained=[]
            for each queued in m.catalogQueue
                if queued.mode<>"page" or queued.kind="live" then retained.Push(queued)
            end for
            m.catalogQueue=retained:m.pendingSectionPage=invalid
            active=m.catalogActiveOperation
            if active<>invalid then
                if active.mode="page" and active.kind<>"live" then
                    m.catalogTask.control="STOP":m.catalogTask.request=invalid
                    m.catalogTaskLiveRev=-1
                    m.catalogBusy=false:m.catalogActiveOperation=invalid
                    if m.catalogWatchdog<>invalid then m.catalogWatchdog.control="stop"
                end if
            end if
            onSectionPageRequest()
            return
        else if activated=false then
            CategoryTrace("CATEGORY_OLD_RESPONSE_IGNORED",sel.section,sel.categoryId)
            return
        end if
    end if
    if sel.section = "favorites" then ensureDiskTypes(sel.categoryId, true)
    if m.activeSourceMode = "xtream" and (sel.section = "movies" or sel.section = "series") and sel.categoryId <> "all" and sel.categoryId <> "favorites" then
        reqType = "vod_streams"
        if sel.section = "series" then reqType = "series_list"
        retry = false
        if m.diskFailures <> invalid then
            retry = m.diskFailures[reqType + ":" + sel.categoryId] = true
            m.diskFailures.Delete(reqType + ":" + sel.categoryId)
        end if
        cached = false
        if type(m.diskCatalogs) = "roArray" then
            for each entry in m.diskCatalogs
                if entry.kind = sel.section and (entry.categoryId = sel.categoryId or (sel.categoryId = "all" and entry.categoryId = "all") or (entry.filterIgnored = true and entry.isGlobalDump = true)) then cached = true
            end for
        end if
        if cached and retry then
            queueXtreamRequest(reqType, sel.categoryId, 0, true)
        else if cached then
            print "[JESSFLIX_LOG][CATEGORY_CACHE_HIT] descriptor_only=true"
        else
            ensureDiskCategory(sel.section, sel.categoryId)
        end if
    end if

    secKey = SafeToString(sel.section, m.currentSectionKey)
    catId = SafeToString(sel.categoryId, "all")
    catName = SafeToString(sel.categoryName, "Categoria")

    ' Selection filters the complete logical catalog locally. No first-download side effect.
    return
end sub

sub retryCategoryLoad(catId as string)
    if m.activeSourceMode <> "xtream" then
        retryActiveCatalogLoad()
        return
    end if

    secKey = m.currentSectionKey
    cacheKey = secKey + "_" + catId
    if m.xtreamCategoryCache <> invalid and m.xtreamCategoryCache[cacheKey] <> invalid then
        m.xtreamCategoryCache.Delete(cacheKey)
    end if

    m.sectionScreen.categoryContent = {
        categoryId: catId,
        items: [],
        isTruncated: false,
        totalCount: 0,
        isLoading: true,
        errorMessage: ""
    }

    reqType = "live_streams"
    if secKey = "movies" then
        reqType = "vod_streams"
    else if secKey = "series" then
        reqType = "series_list"
    end if

    queueXtreamRequest(reqType, catId, 0, true)
end sub

sub onM3uTaskResponse()
    resp = m.m3uTask.response
    if resp = invalid then return

    if resp.requestToken <> invalid and SafeToInt(resp.requestToken, 0) <> m.activeM3uToken then
        return
    end if

    m.loginScreen.isBusy = false
    m.isCatalogLoading = false

    httpCode = SafeToInt(resp.httpCode, 0)

    if resp.isSuccess <> true then
        errMsg = SafeToString(resp.message, "Falha ao carregar lista M3U.")
        if httpCode > 0 then
            m.lastHttpStatus = "HTTP " + httpCode.ToStr() + " (Falha M3U)"
        else
            m.lastHttpStatus = "Erro de conexão M3U"
        end if

        ' Substituição atômica: se já havia um catálogo ativo válido em memória, NÃO o apaga!
        hasExistingLoadedItems = (m.liveStreams.Count() > 0 or m.vodStreams.Count() > 0 or m.seriesList.Count() > 0)
        if not hasExistingLoadedItems then
            m.catalogErrorMessage = errMsg
        end if

        processCatalogQueue()
        refreshHomeDynamicData()
        refreshOpenSectionIfVisible()

        if m.activeView = "login" then
            m.loginScreen.statusIsError = true
            if hasExistingLoadedItems then
                m.loginScreen.statusMessage = errMsg + " (Sua lista anterior permanece ativa e protegida)."
            else
                m.loginScreen.statusMessage = errMsg
            end if
        else if m.activeView = "settings" then
            m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
            m.settingsScreen.statusMessage = "Falha ao atualizar M3U: " + errMsg
        end if
        return
    end if

    ' Sucesso validado: comita atomicamente a nova lista M3U ativa (usando rawPlaylistUrl real, nunca a string mascarada!)
    m.diskCatalogs = []
    m.diskFailures = {}
    m.diskPageStatsCache = {}
    markCatalogDirty()
    m.activeSourceMode = "m3u"
    m.isDemoMode = false
    m.catalogErrorMessage = ""

    resolvedRawUrl = SafeToString(resp.rawPlaylistUrl, m.pendingM3uUrl)
    if resolvedRawUrl <> "" then
        m.activeM3uUrl = resolvedRawUrl
    end if
    if resp.playlistName <> invalid and SafeToString(resp.playlistName, "") <> "" then
        m.activeM3uName = SafeToString(resp.playlistName, m.activeM3uName)
    else if m.pendingM3uName <> "" then
        m.activeM3uName = m.pendingM3uName
    end if
    if resp.scopeKey <> invalid and SafeToString(resp.scopeKey, "") <> "" then
        m.scopeKey = SafeToString(resp.scopeKey, m.scopeKey)
    end if

    m.hiddenCategories = {live: {}, movies: {}, series: {}}
    if resp.hiddenCategories <> invalid then m.hiddenCategories = resp.hiddenCategories
    m.catalogViews = invalid
    ensureCatalogViews()
    m.homeRevision = m.homeRevision + 1

    m.liveStreams = []
    if resp.liveStreams <> invalid and type(resp.liveStreams) = "roArray" then
        m.liveStreams = resp.liveStreams
    end if
    m.liveCategories = []
    if resp.liveCategories <> invalid and type(resp.liveCategories) = "roArray" then
        m.liveCategories = resp.liveCategories
    end if

    m.vodStreams = []
    if resp.vodStreams <> invalid and type(resp.vodStreams) = "roArray" then
        m.vodStreams = resp.vodStreams
    end if
    m.vodCategories = []
    if resp.vodCategories <> invalid and type(resp.vodCategories) = "roArray" then
        m.vodCategories = resp.vodCategories
    end if

    m.seriesList = []
    if resp.seriesList <> invalid and type(resp.seriesList) = "roArray" then
        m.seriesList = resp.seriesList
    end if
    m.seriesCategories = []
    if resp.seriesCategories <> invalid and type(resp.seriesCategories) = "roArray" then
        m.seriesCategories = resp.seriesCategories
    end if

    m.m3uChannels = []
    if resp.channels <> invalid and type(resp.channels) = "roArray" then
        m.m3uChannels = resp.channels
    end if
    m.m3uCategories = []
    if resp.categories <> invalid and type(resp.categories) = "roArray" then
        m.m3uCategories = resp.categories
    end if

    if resp.playlists <> invalid and type(resp.playlists) = "roArray" then
        m.savedPlaylists = resp.playlists
    end if
    if resp.favorites <> invalid and type(resp.favorites) = "roArray" then
        m.favoritesList = resp.favorites
    end if
    if resp.continueWatching <> invalid and type(resp.continueWatching) = "roArray" then
        m.continueWatchingList = MergeContinueWatchingLists(m.continueWatchingList, resp.continueWatching, m.deletedProgressKeys, m.scopeKey)
    end if

    totalEntries = SafeToInt(resp.channelCount, m.liveStreams.Count() + m.vodStreams.Count())
    m.lastHttpStatus = "HTTP " + httpCode.ToStr() + " OK (M3U: " + totalEntries.ToStr() + " entradas)"
    if m.diagnosticOverlay <> invalid then
        m.diagnosticOverlay.serverStatus = "CONECTADO"
        m.diagnosticOverlay.authStatus = "OK"
        m.diagnosticOverlay.httpStatus = m.lastHttpStatus
        m.diagnosticOverlay.countsSummary = "Live: " + m.liveStreams.Count().ToStr() + " | Filmes: " + m.vodStreams.Count().ToStr() + " | Séries: " + m.seriesList.Count().ToStr()
        m.diagnosticOverlay.lastEventText = SafeToString(resp.message, "Lista M3U carregada!")
    end if

    m.loginScreen.hasActiveCatalog = true
    m.loginScreen.statusIsError = false
    m.loginScreen.statusMessage = SafeToString(resp.message, "Lista M3U carregada com sucesso!")

    syncInMemoryPersistenceToScreens()
    processCatalogQueue()
        refreshHomeDynamicData()
    refreshOpenSectionIfVisible()

    if m.activeView = "login" then
        m.navStack = []
        navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
    else if m.activeView = "settings" then
        m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
        m.settingsScreen.statusMessage = SafeToString(resp.message, "Lista M3U atualizada com sucesso!")
    end if
end sub

' =============================================================================
' PESQUISA GLOBAL E CONFIGURAÇÕES / DIAGNÓSTICO SEGURO
' =============================================================================
function buildUnifiedSearchIndex() as object
    ' Compatibility accessor: complete index lives in CatalogIndexTask, not on the render thread.
    return []
end function

function buildSettingsStateSnapshot() as object
    sourceLabel = "Nenhuma fonte configurada"
    accLabel = "Não configurado"
    srvSanitized = "Nenhuma URL configurada"
    usrStr = "Não configurado"

    if m.activeSourceMode = "m3u" and m.activeM3uUrl <> "" then
        sourceLabel = "Lista M3U / M3U8 Remota"
        usrStr = m.activeM3uName
        accLabel = m.activeM3uName + " (Ativa)"
        srvSanitized = SanitizeUrl(m.activeM3uUrl)
    else if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true then
        sourceLabel = "Servidor Xtream Codes"
        usrStr = "Conta autenticada"
        accLabel = usrStr + " (" + SafeToString(m.currentAccount.status, "Ativo") + ")"
        srvSanitized = SanitizeUrl(SafeToString(m.currentAccount.serverUrl, ""))
    end if

    return {
        sourceLabel: sourceLabel,
        username: usrStr,
        accountStatus: accLabel,
        serverUrlSanitized: srvSanitized,
        scopeKey: m.scopeKey,
        favoritesCount: m.favoritesList.Count(),
        historyCount: m.continueWatchingList.Count(),
        m3uCount: m.savedPlaylists.Count(),
        liveCount: resolveFullCatalogCount("live"),
        vodCount: resolveFullCatalogCount("movies"),
        seriesCount: resolveFullCatalogCount("series"),
        deviceModel: SafeToString(m.deviceInfoSummary.modelName, "Roku TV"),
        osVersion: SafeToString(m.deviceInfoSummary.osVersion, "12.0"),
        localIp: SafeToString(m.deviceInfoSummary.localIp, ""),
        lastHttpStatus: m.lastHttpStatus,
        catalogDiagnostics: m.catalogDiagnostics,
        catalogUncategorized: m.catalogUncategorized,
        diskManifestCount: m.diskCatalogs.Count(),
        searchIndexSummary: searchIndexProgressText("all"),
        lastPlayerError: SafeToString(m.videoPlayerScreen.lastErrorSummary, "")
    }
end function

sub onSettingsActionTriggered()
    act = m.settingsScreen.settingsAction
    if act = invalid then return

    aType = SafeToString(act.action, SafeToString(act.type, ""))
    if aType = "open_login" then
        navigateToView("login", true)
    else if aType = "sync_catalog" then
        if m.activeSourceMode = "m3u" and m.activeM3uUrl <> "" then
            m.settingsScreen.statusMessage = "Baixando e atualizando lista M3U '" + m.activeM3uName + "'..."
            startM3uLoad(m.activeM3uName, m.activeM3uUrl)
        else if m.activeSourceMode = "xtream" and m.currentAccount.serverUrl <> "" then
            dispatchStorageAction({ op: "clear_temp_cache" })
            m.isCatalogLoading = true
            m.catalogErrorMessage = ""
            m.settingsScreen.statusMessage = "Sincronizando catálogo Xtream com o servidor..."
            triggerXtreamRequest("auth", "all", 0, true)
        else
            m.settingsScreen.statusMessage = "Nenhuma fonte ativa para sincronizar. Use a opção 1 para configurar sua lista."
        end if
    else if aType = "manage_categories" then
        navigateToView("category_manager", true)
    else if aType = "clear_temp_cache" then
        dispatchStorageAction({ op: "clear_temp_cache" })
    else if aType = "refresh_diagnostics" then
        m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
    else if aType = "exit_app" then
        showExitModal()
    else if aType = "logout" then
        clearAllActiveSessionState()
        m.loginScreen.serverUrl = ""
        m.loginScreen.username = ""
        m.loginScreen.password = ""
        m.loginScreen.m3uUrl = ""
        dispatchStorageAction({
            op: "clear_credentials",
            clearXtream: true,
            clearM3u: true,
            clearTempCache: true
        })
        m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
    else if aType = "cloud_sync_create" then
        triggerCloudSync("pair_create", true)
    else if aType = "cloud_sync_join" then
        rawCodeArg = SafeToString(act.pairingCode, "")
        if rawCodeArg <> "" then
            triggerCloudSync("pair_join", true, rawCodeArg)
        else
            openCloudSyncCodeDialog()
        end if
    else if aType = "cloud_sync_now" then
        if m.cloudSyncState.isPaired = true then
            triggerCloudSync("sync_now", true)
        else
            m.settingsScreen.statusMessage = "Nenhum código pareado. Gere ou insira um código primeiro."
        end if
    else if aType = "cloud_sync_unpair" then
        triggerCloudSync("unpair", true)
    end if
end sub

sub openCloudSyncCodeDialog()
    dlg = CreateObject("roSGNode", "KeyboardDialog")
    if dlg = invalid then return
    dlg.title = "Sincronização em Nuvem"
    dlg.message = ["Digite o código de 20 caracteres (XXXX-XXXX-XXXX-XXXX-XXXX) gerado no Celular ou Fire TV:"]
    dlg.buttons = ["Conectar", "Cancelar"]
    dlg.observeField("buttonSelected", "onCloudSyncDialogButtonSelected")
    dlg.observeField("wasClosed", "onCloudSyncDialogClosed")
    m.cloudSyncDialogRef = dlg
    m.top.dialog = dlg
end sub

sub onCloudSyncDialogClosed()
    dlg = m.cloudSyncDialogRef
    if dlg = invalid then return
    if dlg.wasClosed = true then
        m.top.dialog = invalid
        m.cloudSyncDialogRef = invalid
        if m.activeView = "settings" and m.settingsScreen <> invalid then
            m.settingsScreen.callFunc("restoreFocus")
        end if
    end if
end sub

sub onCloudSyncDialogButtonSelected()
    dlg = m.cloudSyncDialogRef
    if dlg = invalid then return
    btnIdx = SafeToInt(dlg.buttonSelected, 1)
    enteredCode = SafeToString(dlg.text, "")
    m.top.dialog = invalid
    m.cloudSyncDialogRef = invalid
    if btnIdx = 0 and enteredCode <> "" then
        triggerCloudSync("pair_join", true, enteredCode)
    else if btnIdx = 0 then
        m.settingsScreen.statusMessage = "Informe um código de pareamento válido para conectar."
    end if
    if m.activeView = "settings" and m.settingsScreen <> invalid then
        m.settingsScreen.callFunc("restoreFocus")
    end if
end sub

sub triggerCloudSync(syncOp as string, forceSync = false as boolean, pairingCode = "" as string)
    if m.cloudSyncTask = invalid then return
    if m.scopeKey = "unconfigured_scope" and syncOp <> "pair_create" and syncOp <> "pair_join" and syncOp <> "unpair" then return
    if m.cloudSyncRetryTimer <> invalid and forceSync then m.cloudSyncRetryTimer.control = "stop"
    if m.cloudSyncBusy then
        m.cloudSyncPendingOp = {op: syncOp, force: forceSync, pairingCode: pairingCode}
        return
    end if
    m.cloudSyncBusy = true
    m.cloudSyncRequestCounter = SafeToInt(m.cloudSyncRequestCounter, 0) + 1
    m.cloudSyncActiveToken = m.cloudSyncRequestCounter
    if m.cloudSyncState <> invalid then
        m.cloudSyncState.isSyncing = true
        syncInMemoryPersistenceToScreens()
    end if
    m.cloudSyncTask.control = "STOP"
    m.cloudSyncTask.cancelRequested = false
    m.cloudSyncTask.request = {
        op: syncOp,
        requestToken: m.cloudSyncActiveToken,
        scopeKey: m.scopeKey,
        profileId: "default_profile",
        force: forceSync,
        pairingCode: pairingCode
    }
    m.cloudSyncTask.control = "RUN"
end sub

sub onCloudSyncRetryTimerFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=MainScene callback=onCloudSyncRetryTimerFired"
    if m.cloudSyncState <> invalid and m.cloudSyncState.isPaired = true and m.scopeKey <> "unconfigured_scope" then
        triggerCloudSync("sync_now", true)
    end if
end sub

sub onCloudSyncResponse()
    resp = m.cloudSyncTask.response
    m.cloudSyncBusy = false
    if resp = invalid or type(resp) <> "roAssociativeArray" then return
    if SafeToInt(resp.requestToken, -1) <> m.cloudSyncActiveToken then return

    if resp.cloudSyncState <> invalid and type(resp.cloudSyncState) = "roAssociativeArray" then
        prevDisp = SafeToString(m.cloudSyncState.pairingCodeDisplay, "")
        m.cloudSyncState = resp.cloudSyncState
        newDisp = SafeToString(resp.pairingCodeDisplay, "")
        if newDisp <> "" then
            m.cloudSyncState.pairingCodeDisplay = newDisp
        else if prevDisp <> "" and m.cloudSyncState.isPaired = true and SafeToString(resp.op, "") <> "unpair" then
            m.cloudSyncState.pairingCodeDisplay = prevDisp
        end if
        m.cloudSyncState.isSyncing = false
    end if

    respOp = SafeToString(resp.op, "sync_now")
    if resp.isSuccess = true then
        m.cloudSyncBackoffSecs = 30
        if m.cloudSyncRetryTimer <> invalid then m.cloudSyncRetryTimer.control = "stop"
        if respOp <> "unpair" and resp.throttled <> true and SafeToString(resp.scopeKey, "") = m.scopeKey then
            if type(resp.continueWatching) = "roArray" and (resp.localChanged = true or respOp = "pair_join" or respOp = "sync_now") then
                m.continueWatchingList = MergeContinueWatchingLists([], resp.continueWatching, m.deletedProgressKeys, m.scopeKey)
                ensureCatalogViews()
                m.catalogViews.continueWatching = m.continueWatchingList
                m.homeScreen.continueWatchingItems = m.continueWatchingList
                m.homeRevision = m.homeRevision + 1
                queuePersonalProjection()
                refreshHomeDynamicData()
                if m.activeView = "player" and not m.videoPlayerScreen.previewMode then
                    curPlay = m.videoPlayerScreen.playbackRequest
                    if curPlay <> invalid and NormalizeMediaTypeKey(SafeToString(curPlay.itemType, "movie")) = "series" then
                        m.videoPlayerScreen.seriesProgressMap = buildSeriesProgressMap(SafeToString(curPlay.seriesId, ""))
                    end if
                end if
            end if
        end if
        if m.activeView = "settings" and m.settingsScreen <> invalid then
            if respOp = "pair_create" then
                m.settingsScreen.statusMessage = "Código criado e conectado! Digite o mesmo código no Celular e no Fire TV."
            else if respOp = "pair_join" then
                m.settingsScreen.statusMessage = "Aparelho pareado e progresso sincronizado com sucesso!"
            else if respOp = "unpair" then
                m.settingsScreen.statusMessage = "Sincronização desconectada. Seu progresso local neste Roku foi preservado."
            else if resp.throttled <> true then
                m.settingsScreen.statusMessage = "Sincronização em nuvem concluída com sucesso!"
            end if
        end if
    else if resp.cancelled <> true and resp.throttled <> true then
        errMsg = SafeToString(resp.errorMessage, "Não foi possível sincronizar agora.")
        errCode = SafeToString(resp.errorCode, "")
        if m.activeView = "settings" and m.settingsScreen <> invalid then
            m.settingsScreen.statusMessage = errMsg
        end if
        if (errCode = "network_offline" or errCode = "rate_limited" or errCode = "http_error") and m.cloudSyncState.isPaired = true then
            if m.cloudSyncRetryTimer <> invalid then
                m.cloudSyncRetryTimer.duration = m.cloudSyncBackoffSecs
                m.cloudSyncRetryTimer.control = "start"
            end if
            if m.cloudSyncBackoffSecs < 300 then
                m.cloudSyncBackoffSecs = m.cloudSyncBackoffSecs * 2
                if m.cloudSyncBackoffSecs > 300 then m.cloudSyncBackoffSecs = 300
            end if
        end if
    end if

    syncInMemoryPersistenceToScreens()
    if m.cloudSyncPendingOp <> invalid then
        nxtOp = m.cloudSyncPendingOp
        m.cloudSyncPendingOp = invalid
        triggerCloudSync(SafeToString(nxtOp.op, "sync_now"), (nxtOp.force = true), SafeToString(nxtOp.pairingCode, ""))
    end if
end sub

' =============================================================================
' MODAL DE CONFIRMAÇÃO DE SAÍDA E TRATAMENTO GLOBAL DO BOTÃO VOLTAR
' =============================================================================
sub showExitModal()
    print "[JESSFLIX_LOG][FOCUS_CHANGED] Abrindo modal de saída - Foco direcionado ao botão Cancelar"
    m.isExitModalOpen = true
    m.exitFocusIndex = 0
    m.exitModalGroup.visible = true
    if m.exitModalFocusCatcher <> invalid then m.exitModalFocusCatcher.setFocus(true)
    updateExitModalFocus()
end sub

sub hideExitModal()
    print "[JESSFLIX_LOG][FOCUS_CHANGED] Fechando modal de saída - Retornando foco para a tela " + m.activeView
    m.isExitModalOpen = false
    m.exitModalGroup.visible = false
    navigateToView(m.activeView, false)
end sub

sub updateExitModalFocus()
    if m.exitFocusIndex = 0 then
        m.exitCancelBorder.color = "0xEB040BFF"
        m.exitCancelBg.color = "0x18314CFF"
        m.exitCancelLabel.color = "0xFFFFFFFF"

        m.exitConfirmBorder.color = "0x121214FF"
        m.exitConfirmBg.color = "0x2B161EFF"
        m.exitConfirmLabel.color = "0xEF5350FF"

        if m.btnExitCancel <> invalid then m.btnExitCancel.setFocus(true)
    else
        m.exitCancelBorder.color = "0x121214FF"
        m.exitCancelBg.color = "0x121214FF"
        m.exitCancelLabel.color = "0x9E9EA8FF"

        m.exitConfirmBorder.color = "0xEB040BFF"
        m.exitConfirmBg.color = "0x4A1822FF"
        m.exitConfirmLabel.color = "0xFFFFFFFF"

        if m.btnExitConfirm <> invalid then m.btnExitConfirm.setFocus(true)
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false

    if m.isExitModalOpen then
        if key = "left" then
            m.exitFocusIndex = 0
            updateExitModalFocus()
            return true
        else if key = "right" then
            m.exitFocusIndex = 1
            updateExitModalFocus()
            return true
        else if key = "back" then
            hideExitModal()
            return true
        else if key = "OK" then
            if m.exitFocusIndex = 1 then
                m.top.exitApp = true
            else
                hideExitModal()
            end if
            return true
        end if
        return true
    end if

    if key = "options" then
        if m.activeView = "diagnostic" then
            navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
        else if m.activeView = "home" or m.activeView = "settings" then
            navigateToView("diagnostic", true)
        end if
        return true
    end if

    if key = "back" then
        if m.activeView = "diagnostic" then
            navigateToView("home", false)
    print "[HOME][INTERACTIVE] Home interativa pronta para navegacao"
            return true
        else if m.activeView = "home" then
            showExitModal()
            return true
        else if m.activeView <> "splash" then
            onScreenNavigateBack()
            return true
        end if
    end if

    return false
end function

sub markCatalogDirty(affectsLive = true as boolean)
    if m.catalogRevision = invalid then m.catalogRevision = 0
    m.catalogRevision = m.catalogRevision + 1
    if affectsLive then m.liveDataRevision = SafeToInt(m.liveDataRevision, 0) + 1
    if m.catalogDirty = true then print "[JESSFLIX_LOG][CATALOG_BUILD_COALESCED]"
    m.catalogDirty = true
end sub

sub queuePersonalProjection()
    if m.catalogQueue = invalid then return
    pending = []
    for each operation in m.catalogQueue
        if operation.mode <> "personal" then pending.Push(operation)
    end for
    pending.Push({mode: "personal", priority: "maintenance"})
    m.catalogQueue = pending
    processCatalogQueue()
end sub

sub queueCatalogQuery(operation as object)
    pending = []
    for each queued in m.catalogQueue
        if queued.mode <> operation.mode then pending.Push(queued)
    end for
    operation.navEpoch = m.navigationEpoch
    if operation.requiredRevision = invalid then operation.requiredRevision = m.catalogRevision
    operation.priority = "interactive"
    print "[JESSFLIX_LOG][CATALOG_QUEUE_ENQUEUE] mode=" + operation.mode + " kind=" + SafeToString(operation.kind, "") + " category=" + SafeToString(operation.categoryId, "all") + " requestId=" + SafeToInt(operation.clientRequestId, 0).ToStr() + " priority=interactive revision=" + m.catalogRevision.ToStr()
    pending.Unshift(operation)
    m.catalogQueue = pending
    processCatalogQueue()
end sub

sub processCatalogQueue()
    if m.catalogTask = invalid or m.catalogQueue = invalid then return
    if m.catalogBusy then return
    if UCase(SafeToString(m.catalogTask.state, "DONE")) = "RUN" then return
    retained=[]
    for each queued in m.catalogQueue
        stale=false
        if queued.mode="page" or queued.mode="search" then
            if queued.navEpoch<>invalid then stale=queued.navEpoch<>m.navigationEpoch
        end if
        if not stale then retained.Push(queued)
    end for
    m.catalogQueue=retained
    ' A build already in flight may finish; no second background build can overtake PAGE.
    interactive = invalid
    if m.catalogQueue.Count() > 0 then
        if m.catalogQueue[0].mode = "page" or m.catalogQueue[0].mode = "search" then interactive = m.catalogQueue[0]
    end if
    livePage = false
    if interactive <> invalid then livePage = interactive.mode = "page" and interactive.kind = "live"
    personalPage = false
    searchPage = false
    if interactive <> invalid then
        searchPage = interactive.mode = "search"
        personalPage = interactive.mode = "page" and interactive.kind = "favorites"
    end if
    diskPage = false
    if interactive <> invalid then
        diskPage = interactive.mode = "page" and (interactive.kind = "movies" or interactive.kind = "series") and m.activeSourceMode = "xtream" and type(m.diskCatalogs) = "roArray"
    end if
    needsBuild = m.catalogDirty
    if m.catalogBuiltScope <> m.scopeKey then m.catalogBuiltRevision = invalid
    if livePage or diskPage or searchPage or personalPage then
        needsBuild = false
    else if m.catalogQueue.Count() > 0 and m.catalogQueue[0].mode = "sidx_warm" then
        needsBuild = false
    else if m.catalogQueue.Count() > 0 and m.catalogQueue[0].mode = "personal" then
        if m.catalogBuiltScope = m.scopeKey and m.catalogBuiltRevision <> invalid then
            needsBuild = false
        else if needsBuild and m.activeView <> "home" then
            ' Pending build already runs RefreshPersonalIndex; drop redundant personal op so m.catalogQueue never deadlocks vod_streams/series_list in section view.
            m.catalogQueue.Shift()
        end if
    else if interactive <> invalid and m.catalogBuiltRevision <> invalid then
        ' The last completed snapshot serves the waiting page before maintenance.
        needsBuild = m.catalogBuiltRevision < SafeToInt(interactive.requiredRevision, 0)
    end if
    nextIsWarm = (not needsBuild and m.catalogQueue.Count() > 0 and m.catalogQueue[0].mode = "sidx_warm")
    if not livePage and not diskPage and not searchPage and not personalPage and not nextIsWarm and m.activeXtreamOp <> invalid and m.isXtreamTaskBusy = true then
        if m.activeXtreamOp.reqType = "vod_streams" or m.activeXtreamOp.reqType = "series_list" then return
    end if
    if needsBuild and interactive=invalid and m.activeView<>"home" then return
    if needsBuild then
        operation = {
            mode: "build", live: m.liveStreams, liveRevision: SafeToInt(m.liveDataRevision, 0), movies: m.vodStreams, series: m.seriesList,
            liveCategories: m.liveCategories, vodCategories: m.vodCategories, seriesCategories: m.seriesCategories,
            hidden: m.hiddenCategories, diskEnabled: m.activeSourceMode = "xtream" and type(m.diskCatalogs) = "roArray", diskCatalogs: m.diskCatalogs
        }
    else
        if m.catalogQueue.Count() = 0 then return
        operation = m.catalogQueue.Shift()
    end if
    if livePage then
        operation.live = m.liveStreams
        operation.liveCategories = m.liveCategories
        operation.hidden = m.hiddenCategories
        operation.favorites = m.favoritesList
        operation.liveDirect = true
        operation.liveRevision = SafeToInt(m.liveDataRevision, 0)
    end if
    if diskPage then
        ' Self-contained per RUN. No media arrays or dependency on an earlier worker store.
        operation.diskDirect = true
        operation.diskCatalogs = catalogPageManifests(operation.kind, operation.categoryId)
        operation.hidden = m.hiddenCategories
        operation.categories = m.vodCategories
        if operation.kind = "series" then operation.categories = m.seriesCategories
        operation.favoriteIds = {}
        mediaType = "movie"
        if operation.kind = "series" then mediaType = "series"
        for each reference in m.favoritesList
            if NormalizeMediaTypeKey(SafeToString(reference.itemType, "live")) = mediaType then
                operation.favoriteIds[mediaType + ":" + SafeToString(reference.id, "")] = true
            end if
        end for
        operation.catalogGeneration = SafeToInt(m.catalogGeneration, 0)
        ' Scalar page counts preserve fast paging across independent Task RUNs.
        operation.diskPolicyKey = BuildM3uScopeKey("https://policy.invalid/" + FormatJson({category: operation.categoryId, adult: CatalogCategoryMap(operation.categories), hidden: m.hiddenCategories[operation.kind]}))
        operation.diskRangePolicyKey=BuildM3uScopeKey("https://range.invalid/"+FormatJson({adult:CatalogCategoryMap(operation.categories),hidden:m.hiddenCategories[operation.kind]}))
        operation.diskPageStats = {}
        if type(m.diskPageStatsCache) <> "roAssociativeArray" then m.diskPageStatsCache = {}
        for each manifest in operation.diskCatalogs
            cached = m.diskPageStatsCache[manifest.prefix]
            if cached <> invalid then
                if cached.policyKey = operation.diskPolicyKey then operation.diskPageStats[manifest.prefix] = cached.stats
            end if
        end for
    end if
    if searchPage or personalPage then
        ' Explicit context on every RUN; omit cross-thread copy of 2,177 liveStreams when CatalogIndexTask already holds current liveDataRevision.
        operation.localDirect = true
        curLiveRev = SafeToInt(m.liveDataRevision, 0)
        operation.liveRevision = curLiveRev
        ' v3.2.3 Item 5: elimina double-dispatch por needLivePoolCheck; anexa live apenas quando filtro inclui canais ao vivo
        operation.needLivePoolCheck = false
        reqFilterSearch = SafeToString(operation.filterType, "all")
        if searchPage and (reqFilterSearch = "movie" or reqFilterSearch = "series") then
            operation.live = []
        else
            operation.live = m.liveStreams
        end if
        operation.liveCategories = m.liveCategories
        operation.vodCategories = m.vodCategories
        operation.seriesCategories = m.seriesCategories
        operation.hidden = m.hiddenCategories
        operation.favorites = m.favoritesList
        operation.favoriteAttempted = m.favoriteAttempted
        operation.diskCatalogs = m.diskCatalogs
        if searchPage and m.activeSourceMode = "xtream" then
            operation.globalSearch = true
            operation.sourceFailures = m.searchIndexFailures
            operation.indexPending = searchIndexPending(operation.filterType)
            operation.indexFailed = searchIndexFailed(operation.filterType)
            operation.searchProgressText = searchIndexProgressText(operation.filterType)
            completeMap = { movies: false, series: false }
            if m.searchIndexState <> invalid and m.searchIndexState.warmed = true then
                completeMap.movies = (m.searchIndexState.movies.complete = true)
                completeMap.series = (m.searchIndexState.series.complete = true)
            end if
            operation.searchIndexComplete = completeMap
            if SafeToString(operation.query, "").Trim() = "" then
                operation.live = []
                operation.needLivePoolCheck = false
                operation.diskCatalogs = []
                operation.indexPending = ""
                operation.indexFailed = false
            end if
        end if
        if m.activeSourceMode <> "xtream" then
            operation.movies = m.vodStreams
            operation.series = m.seriesList
        end if
    end if
    if operation.priority = invalid then operation.priority = "maintenance"
    if operation.mode = "build" or operation.mode = "personal" then
        operation.homeProjection = m.homeProjectionSnapshot
        operation.favorites = m.favoritesList
        operation.progress = m.continueWatchingList
        if operation.mode = "personal" then
            ' v3.2.3 Item 8: Task RUN cria contexto novo no Roku (m.store=invalid); envia contexto completo para rebuild sem store_invalid
            operation.live = m.liveStreams
            operation.liveRevision = SafeToInt(m.liveDataRevision, 0)
            operation.movies = m.vodStreams
            operation.series = m.seriesList
            operation.liveCategories = m.liveCategories
            operation.vodCategories = m.vodCategories
            operation.seriesCategories = m.seriesCategories
            operation.hidden = m.hiddenCategories
            operation.diskEnabled = m.activeSourceMode = "xtream" and type(m.diskCatalogs) = "roArray"
            operation.diskCatalogs = m.diskCatalogs
        end if
    end if
    m.catalogRequestCounter = m.catalogRequestCounter + 1
    operation.requestId = m.catalogRequestCounter
    operation.revision = m.catalogRevision
    if operation.mode <> "build" and operation.mode <> "sidx_warm" and not livePage and not diskPage and not searchPage and not personalPage and m.catalogBuiltRevision <> invalid then operation.revision = m.catalogBuiltRevision
    operation.scopeKey = m.scopeKey
    m.catalogActiveOperation = {categoryContext:operation.categoryContext,diskPolicyKey: operation.diskPolicyKey, diskDirect: operation.diskDirect, liveRevision: operation.liveRevision, priority: operation.priority, revision: operation.revision, liveDirect: operation.liveDirect, requestId: operation.requestId, clientRequestId: operation.clientRequestId, mode: operation.mode, kind: operation.kind, categoryId: operation.categoryId, navEpoch: operation.navEpoch, catalogGeneration: SafeToInt(m.catalogGeneration, 0), page: operation.page, query: operation.query, queryGeneration: operation.queryGeneration, filterType: operation.filterType, sourcePages: operation.sourcePages}
    print "[JESSFLIX_LOG][CATALOG_QUEUE_DISPATCH] mode=" + operation.mode + " kind=" + SafeToString(operation.kind, "") + " category=" + SafeToString(operation.categoryId, "all") + " requestId=" + operation.requestId.ToStr() + " priority=" + SafeToString(operation.priority, "maintenance") + " revision=" + operation.revision.ToStr()
    m.catalogBusy = true
    if m.catalogWatchdog <> invalid then
        m.catalogClock = PerfStart()
        m.catalogWatchdog.control = "start"
    end if
    m.catalogTask.request = operation
    m.catalogTask.control = "RUN"
end sub

sub onCatalogStateChanged()
    ' A queued DONE event may run after the response already armed the next RUN.
    ' Never erase an active successor's request; the response owner releases its payload.
    if UCase(SafeToString(m.catalogTask.state, "DONE")) = "DONE" and not m.catalogBusy then m.catalogTask.request = invalid
    processCatalogQueue()
    processNextXtreamQueueItem()
end sub

sub onCatalogResponse()
    print "[JESSFLIX_LOG][TASK_RESPONSE] generation=" + SafeToInt(m.navigationEpoch, 0).ToStr() + " view=" + SafeToString(m.activeView, "unknown")
    response = m.catalogTask.response
    operation = m.catalogActiveOperation
    if response = invalid or operation = invalid then return
    if response.requestId <> operation.requestId then
        if response.mode="page" and response.kind<>"live" then CategoryTrace("CATEGORY_OLD_RESPONSE_IGNORED",SafeToString(response.kind,"movies"),SafeToString(response.categoryId,"all"),-1,SafeToInt(response.requestId,0))
        return
    end if
    published = m.catalogTask.request
    if published <> invalid then
        if published.requestId = response.requestId then m.catalogTask.request = invalid
    end if
    m.catalogTask.response = invalid
    if m.catalogWatchdog <> invalid then m.catalogWatchdog.control = "stop"
    m.catalogBusy = false
    m.catalogActiveOperation = invalid
    if response.liveCachedRev <> invalid then m.catalogTaskLiveRev = SafeToInt(response.liveCachedRev, -1)
    if response.mode = "search" and response.needLivePool = true then
        m.catalogTaskLiveRev = -1
        if m.activeView = "search" then
            queueCatalogQuery({mode: "search", query: operation.query, queryGeneration: SafeToInt(operation.queryGeneration, 0), filterType: operation.filterType, page: operation.page, sourcePages: operation.sourcePages, clientRequestId: operation.clientRequestId})
        end if
        processCatalogQueue()
        return
    end if
    print "[JESSFLIX_LOG][CATALOG_QUEUE_COMPLETE] mode=" + response.mode + " kind=" + SafeToString(operation.kind, "") + " category=" + SafeToString(operation.categoryId, "all") + " requestId=" + response.requestId.ToStr() + " priority=" + SafeToString(operation.priority, "interactive") + " revision=" + response.revision.ToStr()
    if response.scopeKey <> m.scopeKey or operation.catalogGeneration <> SafeToInt(m.catalogGeneration, 0) then
        if response.mode = "search" then print "[JESSFLIX_LOG][SEARCH_STALE_IGNORED] reason=context_changed"
        print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=catalog"
        processCatalogQueue()
        return
    end if
    if response.mode = "page" and operation.liveDirect = true then
        if SafeToInt(operation.liveRevision, 0) <> SafeToInt(m.liveDataRevision, 0) then
            print "[JESSFLIX_LOG][CATALOG_PAGE_RETRY_STALE] kind=live relevant_revision=true"
            resumePendingSectionPage()
            processCatalogQueue()
            return
        end if
    end if
    if response.mode = "page" and operation.kind <> "live" and m.pendingSectionPage <> invalid then
        if response.revision < SafeToInt(m.pendingSectionPage.requiredRevision, 0) then
            print "[JESSFLIX_LOG][CATALOG_PAGE_RETRY_STALE] relevant_category=true"
            resumePendingSectionPage()
            processCatalogQueue()
            return
        end if
    end if
    if response.mode = "search" and response.stale = true then
        print "[JESSFLIX_LOG][SEARCH_STALE_IGNORED]"
        processCatalogQueue()
        return
    end if
    if response.stale = true then
        retryKey = m.scopeKey + ":" + m.navigationEpoch.ToStr() + ":" + response.mode + ":" + SafeToString(operation.kind, "") + ":" + SafeToString(operation.categoryId, "all") + ":" + SafeToInt(operation.clientRequestId, 0).ToStr()
        if m.catalogStaleRetryKey <> retryKey then m.catalogStaleRetries = 0
        m.catalogStaleRetryKey = retryKey
        m.catalogStaleRetries = SafeToInt(m.catalogStaleRetries, 0) + 1
        if m.catalogStaleRetries <= 2 then
            print "[JESSFLIX_LOG][CATALOG_PAGE_RETRY_STALE] revision=" + m.catalogRevision.ToStr() + " attempt=" + m.catalogStaleRetries.ToStr()
            m.catalogBuiltRevision = invalid
            m.catalogDirty = true
            resumePendingSectionPage()
            processCatalogQueue()
            return
        end if
        ' A persistent worker failure after two rebuilds is a real unavailable index.
        response.isSuccess = false
    end if
    if response.isSuccess <> true then
        m.catalogErrorMessage = "Índice de navegação indisponível. Atualize o catálogo em Configurações."
        m.catalogQueue = []
        m.catalogDirty = false
        m.syncOutcomes.catalog_index = false
        if m.activeView = "section" then m.sectionScreen.callFunc("showCategoryError")
        refreshHomeDynamicData()
    else if response.summary <> invalid then
        m.catalogViews = response.summary
        nextProjection = {movies: response.summary.recentMovies, series: response.summary.recentSeries}
        if FormatJson(m.homeProjectionSnapshot) <> FormatJson(nextProjection) then
            m.homeProjectionRevision = SafeToInt(m.homeProjectionRevision, 0) + 1
            m.homeProjectionSnapshot = nextProjection
        end if
        if response.mode = "build" then
            m.catalogBuiltScope = response.scopeKey
            m.catalogBuiltRevision = response.revision
            m.catalogDirty = response.revision <> m.catalogRevision
        end if
        m.homeRevision = m.homeRevision + 1
        refreshHomeDynamicData()
        ' Keep the waiting logical request intact; sectionData can emit a new pageRequest.
        if m.pendingSectionPage = invalid then refreshOpenSectionIfVisible()
        resumePendingSectionPage()
        if m.activeSourceMode = "xtream" then
            if response.summary.recentMovies.Count() = 0 then seedDiskHome("movies", m.vodCategories)
            if response.summary.recentSeries.Count() = 0 then seedDiskHome("series", m.seriesCategories)
            scheduleSearchIndexTick()
        end if
        if m.activeView = "search" then m.searchScreen.callFunc("refreshProgressiveQuery")
        if m.activeView = "category_manager" then publishCategoryManager()
    else if response.mode = "sidx_warm" and response.sidxWarm <> invalid then
        applySearchWarmInspection(response.sidxWarm)
    else if response.navEpoch = m.navigationEpoch and response.page <> invalid then
        data = response.page
        data.requestId = operation.clientRequestId
        if response.mode = "page" and m.activeView = "section" then
            pageKind = SafeToString(operation.kind, "")
            pageCategory = SafeToString(operation.categoryId, "all")
            errorType = "vod_streams"
            if pageKind = "series" then errorType = "series_list"
            if m.diskFailures <> invalid then data.categoryError = m.diskFailures[errorType + ":" + SafeToString(operation.categoryId, "all")] = true
            if pageKind = "favorites" or data.items.Count() > 0 then
                data.isLoading = false
            else
                data.isLoading = (m.isCatalogLoading = true) or diskCategoryPending(SafeToString(operation.kind, ""), SafeToString(operation.categoryId, "all"))
            end if
            if m.activeSourceMode = "xtream" and (pageKind = "movies" or pageKind = "series") and pageCategory = "all" and not data.isLoading then
                globalReady = false
                if type(m.diskCatalogs) = "roArray" then
                    for each entry in m.diskCatalogs
                        if entry.kind = pageKind and entry.categoryId = "all" then globalReady = true
                    end for
                end if
                if not globalReady and data.items.Count() = 0 then
                    ensureDiskCategory(pageKind, "all")
                    data.isLoading = true
                end if
                data.requiresSelection = false
            end if
            if type(m.continueWatchingList)="roArray" then
                for each item in data.items
                    item.progressRatio=-1.0
                    for each record in m.continueWatchingList
                        same=SafeToString(record.id,"")=SafeToString(item.id,"")
                        if pageKind="series" then same=SafeToString(record.seriesId,"")=SafeToString(item.id,"")
                        if same and NormalizeMediaTypeKey(SafeToString(record.itemType,"movie"))=NormalizeMediaTypeKey(SafeToString(item.itemType,"movie")) then
                            duration=SafeToInt(record.durationSecs,0)
                            if duration>0 then item.progressRatio=SafeToInt(record.positionSecs,0)/duration
                            exit for
                        end if
                    end for
                end for
            end if
            data.categoryContext=operation.categoryContext
            data.kind = pageKind
            data.categoryId = pageCategory
            data.navigationGeneration = response.navEpoch
            data.catalogGeneration = SafeToInt(m.catalogGeneration, 0)
            CategoryTrace("CATEGORY_PAGE_READY", pageKind, pageCategory, data.items.Count(), SafeToInt(operation.clientRequestId, 0))
            if pageKind = "live" then CategoryTrace("LIVE_PAGE_READY", pageKind, pageCategory, data.items.Count(), SafeToInt(operation.clientRequestId, 0))
            if m.pendingSectionPage <> invalid then
                if operation.clientRequestId <> m.pendingSectionPage.clientRequestId then
                    CategoryTrace("CATEGORY_OLD_RESPONSE_IGNORED",pageKind,pageCategory)
                    CategoryTrace("CATEGORY_STALE_IGNORED", pageKind, pageCategory)
                    processCatalogQueue()
                    return
                end if
            end if
            if data.cacheMiss = true and data.isLoading = true and pageCategory <> "all" and pageCategory <> "favorites" and (pageKind = "movies" or pageKind = "series") then
                ' v3.2.3 Item 6a: manifesto ainda baixando em rede -> manter loading sem mostrar erro nem 0 itens
                m.sectionScreen.callFunc("showCategoryLoading")
                startCategoryLoadWatchdog()
                ensureDiskCategory(pageKind, pageCategory)
                processNextXtreamQueueItem()
                processCatalogQueue()
                return
            end if
            if data.cacheMiss = true then
                if m.diskFailures = invalid then m.diskFailures = {}
                m.diskFailures[errorType + ":" + pageCategory] = true
                data.categoryError = true
                data.isLoading = false
            end if
            if data.cacheMiss = true and pageCategory <> "all" and pageCategory <> "favorites" and (pageKind = "movies" or pageKind = "series") then
                retryKey = m.scopeKey + ":" + m.navigationEpoch.ToStr() + ":" + pageKind + ":" + pageCategory + ":" + SafeToInt(operation.clientRequestId, 0).ToStr()
                if m.cacheRecoveryKey <> retryKey then
                    m.cacheRecoveryKey = retryKey
                    print "[JESSFLIX_LOG][CATEGORY_CACHE_INVALID] kind=" + pageKind
                    print "[JESSFLIX_LOG][CATEGORY_CACHE_RECOVERY] kind=" + pageKind
                    print "[JESSFLIX_LOG][CATEGORY_CACHE_FILE_MISSING] kind=" + pageKind + " category=" + pageCategory
                    retained = []
                    for each entry in m.diskCatalogs
                        if entry.kind <> pageKind then
                            retained.Push(entry)
                        else if entry.categoryId <> pageCategory and entry.categoryId <> "all" and entry.filterIgnored <> true then
                            retained.Push(entry)
                        end if
                    end for
                    m.diskCatalogs = retained
                    m.diskFailures.Delete(errorType + ":" + pageCategory)
                    queueXtreamRequest(errorType, pageCategory, 0, true)
                    processCatalogQueue()
                    return
                end if
            end if
            if type(data.diskPageStats) = "roAssociativeArray" then
                ' Drop evicted prefixes; at most the existing bounded manifest cache survives.
                nextStats = {}
                for each manifest in m.diskCatalogs
                    existing = m.diskPageStatsCache[manifest.prefix]
                    if existing <> invalid then nextStats[manifest.prefix] = existing
                    stats = data.diskPageStats[manifest.prefix]
                    if stats <> invalid then nextStats[manifest.prefix] = {policyKey: operation.diskPolicyKey, stats: stats}
                end for
                m.diskPageStatsCache = nextStats
                data.Delete("diskPageStats")
            end if
            isPollutedCategoryPage = (data.filterIgnored = true or data.isGlobalDump = true or SafeToInt(data.leakedBlocked, 0) > 0)
            if (data.items.Count() = 0 or isPollutedCategoryPage) and data.cacheMiss <> true and data.isLoading <> true and data.categoryError <> true and m.activeSourceMode = "xtream" and (pageKind = "movies" or pageKind = "series") and pageCategory <> "all" and pageCategory <> "favorites" then
                hasExactNonDump = false
                if not isPollutedCategoryPage and type(m.diskCatalogs) = "roArray" then
                    for each dEntry in m.diskCatalogs
                        if dEntry.kind = pageKind and NormalizeCategoryId(dEntry.categoryId, "") = NormalizeCategoryId(pageCategory, "") and dEntry.isGlobalDump <> true and dEntry.filterIgnored <> true then
                            hasExactNonDump = true
                        end if
                    end for
                end if
                zeroKey = m.scopeKey + ":" + m.navigationEpoch.ToStr() + ":" + pageKind + ":" + pageCategory
                if (isPollutedCategoryPage or not hasExactNonDump) and m.zeroItemRecoveryKey <> zeroKey then
                    m.zeroItemRecoveryKey = zeroKey
                    print "[CATEGORY][ZERO_VERIFY_NETWORK] kind=" + pageKind + " category=" + pageCategory + " path=" + SafeToString(data.resolvePath, "query") + " filterIgnored=" + (data.filterIgnored = true).ToStr() + " isGlobalDump=" + (data.isGlobalDump = true).ToStr() + " leakedBlocked=" + SafeToInt(data.leakedBlocked, 0).ToStr()
                    if isPollutedCategoryPage and type(m.diskCatalogs) = "roArray" then
                        cleanedCatalogs = []
                        for each keepEntry in m.diskCatalogs
                            if keepEntry.kind = pageKind and NormalizeCategoryId(keepEntry.categoryId, "") = NormalizeCategoryId(pageCategory, "") then
                                ' Remove manifesto contaminado antes de forcar busca de rede
                            else
                                cleanedCatalogs.Push(keepEntry)
                            end if
                        end for
                        m.diskCatalogs = cleanedCatalogs
                    end if
                    if m.diskFailures <> invalid then m.diskFailures.Delete(errorType + ":" + pageCategory)
                    print "[JESSFLIX_LOG][CATEGORY_NETWORK_REQUIRED] kind=" + pageKind
                    queueXtreamRequest(errorType, pageCategory, 0, true)
                    m.sectionScreen.callFunc("showCategoryLoading")
                    startCategoryLoadWatchdog()
                    processNextXtreamQueueItem()
                    processCatalogQueue()
                    return
                end if
            end if
            if data.isLoading=true and data.items.Count()=0 and data.cacheMiss<>true then
                ' Do not flash an empty page ahead of the download currently required.
                m.sectionScreen.callFunc("showCategoryLoading")
                startCategoryLoadWatchdog()
                processNextXtreamQueueItem()
                return
            end if
            if data.items.Count()>0 and m.categoryVisibleRequest=operation.clientRequestId and m.categoryVisibleClock<>invalid then
                print "[PERF][CATEGORY_OPEN] ms=" + m.categoryVisibleClock.TotalMilliseconds().ToStr() + " category=" + SafeToString(operation.categoryId, "")
                m.categoryVisibleClock=invalid
            end if
            stopCategoryLoadWatchdog()
            m.sectionScreen.pageResponse = data
            if pageKind="favorites" and data.missingReferences<>invalid and m.activeSourceMode="xtream" then
                if type(m.favoriteAttempted)<>"roAssociativeArray" then m.favoriteAttempted={}
                queuedThisPage = 0
                for each reference in data.missingReferences
                    if queuedThisPage >= 4 then exit for
                    key=reference.itemType+":"+reference.id
                    if m.favoriteAttempted[key]<>true then
                        m.favoriteAttempted[key]=true
                        req="vod_info"
                        if reference.itemType="series" then req="series_info"
                        queueXtreamRequest(req,"favorite",SafeToInt(reference.id,0),false)
                        queuedThisPage = queuedThisPage + 1
                    end if
                end for
            end if
            if not data.isLoading then m.pendingSectionPage = invalid
        else if response.mode = "search" and m.activeView = "search" then
            ' Graceful degradation: never reset the whole SearchIndex when individual chunks are missing/corrupt.
            if type(data.liveGroupHints) = "roArray" then
                m.lastLiveSearchHints = data.liveGroupHints
            end if
            if type(data.corruptSegments) = "roAssociativeArray" then
                scheduleCorruptSegmentsRebuild(data.corruptSegments)
            end if
            isGlobalSearch = (published <> invalid and published.globalSearch = true)
            if not isGlobalSearch and m.diskFailures <> invalid then data.searchFailed = m.diskFailures["vod_streams:all"] = true or m.diskFailures["series_list:all"] = true
            if m.searchScreen.searchRequest <> invalid and operation.clientRequestId = m.searchScreen.searchRequest.requestId then
                storeSearchMemCache(operation, data)
                print "[JESSFLIX_LOG][SEARCH_RESULTS_PUBLISHED] count=" + data.items.Count().ToStr()
                m.searchScreen.searchResponse = data
            else
                print "[JESSFLIX_LOG][SEARCH_STALE_IGNORED] reason=request_changed"
            end if
        end if
    else
        if response.mode="search" then print "[JESSFLIX_LOG][SEARCH_STALE_IGNORED] reason=view_changed"
        print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=catalog_page"
    end if
    processCatalogQueue()
end sub

sub onCatalogDeadline()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=MainScene callback=onCatalogDeadline"
    if m.catalogActiveOperation = invalid then return
    if m.catalogClock <> invalid then
        if m.catalogClock.TotalMilliseconds() < 120000 then return
    end if
    m.catalogTask.control = "STOP"
    m.catalogTaskLiveRev = -1
    m.catalogBusy = false
    m.catalogDirty = false
    m.catalogActiveOperation = invalid
    m.catalogQueue = []
    m.catalogErrorMessage = "Tempo limite ao preparar navegação. O catálogo anterior foi preservado."
    m.syncOutcomes.catalog_index = false
    print "[JESSFLIX_LOG][CATALOG_INDEX_TIMEOUT]"
    if m.activeView = "section" then m.sectionScreen.callFunc("showCategoryError")
    refreshHomeDynamicData()
end sub

sub startCategoryLoadWatchdog()
    if m.categoryLoadWatchdog <> invalid then
        m.categoryLoadWatchdog.control = "stop"
        m.categoryLoadWatchdog.control = "start"
    end if
end sub

sub stopCategoryLoadWatchdog()
    if m.categoryLoadWatchdog <> invalid then
        m.categoryLoadWatchdog.control = "stop"
    end if
end sub

sub onCategoryLoadWatchdogFired()
    if m.activeView <> "section" or m.pendingSectionPage = invalid then return
    pKind = SafeToString(m.pendingSectionPage.kind, "")
    pCat = SafeToString(m.pendingSectionPage.categoryId, "")
    if pKind <> "movies" and pKind <> "series" then return
    print "[CATEGORY][LOAD_TIMEOUT] kind=" + pKind + " category=" + pCat + " reason=watchdog_25s"
    reqType = "vod_streams"
    if pKind = "series" then reqType = "series_list"
    if m.activeXtreamOp <> invalid and m.activeXtreamOp.reqType = reqType and m.activeXtreamOp.catId = pCat then
        m.xtreamTask.cancelRequested = true
    end if
    if m.diskFailures = invalid then m.diskFailures = {}
    m.diskFailures[reqType + ":" + pCat] = true
    m.pendingSectionPage = invalid
    if m.sectionScreen <> invalid then m.sectionScreen.callFunc("showCategoryError")
    processNextXtreamQueueItem()
    processCatalogQueue()
end sub

function hasDiskCategoryFetchInFlight(kind as string, category as string) as boolean
    reqType = "vod_streams"
    if kind = "series" then reqType = "series_list"
    normCat = NormalizeCategoryId(category, category)
    if m.activeXtreamOp <> invalid and m.activeXtreamOp.reqType = reqType then
        aCat = NormalizeCategoryId(m.activeXtreamOp.catId, "")
        if aCat = normCat or aCat = "all" then return true
    end if
    if type(m.xtreamQueue) = "roArray" then
        for each qOp in m.xtreamQueue
            if qOp.reqType = reqType then
                qCat = NormalizeCategoryId(qOp.catId, "")
                if qCat = normCat or (qCat = "all" and qOp.fullCatalogBg <> true) then return true
            end if
        end for
    end if
    return false
end function

sub onSectionPageRequest()
    if m.activeView <> "section" or m.categoryActivationBusy=true then return
    request = m.sectionScreen.pageRequest
    if request = invalid then return
    key = m.scopeKey + ":" + SafeToInt(m.catalogGeneration, 0).ToStr() + ":" + m.navigationEpoch.ToStr() + ":page:" + request.kind + ":" + request.categoryId + ":" + request.page.ToStr() + ":" + request.requestId.ToStr()
    if m.lastSectionRequestKey = key then return
    m.lastSectionRequestKey = key
    if LCase(SafeToString(request.categoryId, "")) = "recent" and (request.kind = "movies" or request.kind = "series") then
        recPool = []
        if type(m.catalogViews) = "roAssociativeArray" then
            if request.kind = "movies" and type(m.catalogViews.recentMovies) = "roArray" then recPool = m.catalogViews.recentMovies
            if request.kind = "series" and type(m.catalogViews.recentSeries) = "roArray" then recPool = m.catalogViews.recentSeries
        end if
        if recPool.Count() > 0 then
            pSize = SafeToInt(request.pageSize, 10)
            if pSize < 1 then pSize = 10
            pNum = SafeToInt(request.page, 0)
            if pNum < 0 then pNum = 0
            startI = pNum * pSize
            endI = startI + pSize - 1
            if endI >= recPool.Count() then endI = recPool.Count() - 1
            slicedRec = []
            favMapRec = {}
            for idx = startI to endI
                if idx >= 0 and idx < recPool.Count() then
                    itRec = recPool[idx]
                    slicedRec.Push(itRec)
                    itT = NormalizeMediaTypeKey(SafeToString(itRec.itemType, SafeToString(itRec.contentType, "movie")))
                    itI = SafeToString(itRec.id, "")
                    if IsItemInFavoritesList(m.favoritesList, itT, itI) then favMapRec[itT + ":" + itI] = true
                end if
            end for
            m.sectionScreen.pageResponse = {
                requestId: request.requestId,
                categoryContext: request.categoryContext,
                kind: request.kind,
                categoryId: request.categoryId,
                navigationGeneration: m.navigationEpoch,
                catalogGeneration: SafeToInt(m.catalogGeneration, 0),
                items: slicedRec,
                totalCount: recPool.Count(),
                page: pNum,
                favoriteIds: favMapRec,
                isLoading: false,
                categoryError: false,
                requiresSelection: false
            }
            return
        end if
        request.categoryId = "all"
    end if
    if LCase(SafeToString(request.categoryId, "")) = "continue" then
        cwMatch = []
        wantType = ""
        if request.kind = "movies" then wantType = "movie"
        if request.kind = "series" then wantType = "series"
        if request.kind = "live" then wantType = "live"
        if type(m.continueWatchingList) = "roArray" then
            for each cwItem in m.continueWatchingList
                cwNorm = NormalizeMediaTypeKey(SafeToString(cwItem.itemType, SafeToString(cwItem.contentType, "movie")))
                if wantType = "" or cwNorm = wantType then cwMatch.Push(cwItem)
            end for
        end if
        pSize = SafeToInt(request.pageSize, 10)
        if pSize < 1 then pSize = 10
        pNum = SafeToInt(request.page, 0)
        if pNum < 0 then pNum = 0
        startI = pNum * pSize
        endI = startI + pSize - 1
        if endI >= cwMatch.Count() then endI = cwMatch.Count() - 1
        slicedCw = []
        favMapCw = {}
        for idx = startI to endI
            if idx >= 0 and idx < cwMatch.Count() then
                itCw = cwMatch[idx]
                slicedCw.Push(itCw)
                itT = NormalizeMediaTypeKey(SafeToString(itCw.itemType, SafeToString(itCw.contentType, "movie")))
                itI = SafeToString(itCw.id, "")
                if IsItemInFavoritesList(m.favoritesList, itT, itI) then favMapCw[itT + ":" + itI] = true
            end if
        end for
        m.sectionScreen.pageResponse = {
            requestId: request.requestId,
            categoryContext: request.categoryContext,
            kind: request.kind,
            categoryId: request.categoryId,
            navigationGeneration: m.navigationEpoch,
            catalogGeneration: SafeToInt(m.catalogGeneration, 0),
            items: slicedCw,
            totalCount: cwMatch.Count(),
            page: pNum,
            favoriteIds: favMapCw,
            isLoading: false,
            categoryError: false,
            requiresSelection: false
        }
        return
    end if
    if request.kind="movies" or request.kind="series" then
        CategoryTrace("CATEGORY_REQUEST_STARTED", request.kind, request.categoryId, -1, SafeToInt(request.requestId, 0))
        prioritizeInteractiveCategory(request.kind,request.categoryId)
        m.categoryVisibleClock=PerfStart()
        m.categoryVisibleRequest=request.requestId
        print "[JESSFLIX_LOG][INTERACTIVE_CATEGORY_PRIORITY] kind="+request.kind
    end if
    if request.kind = "movies" or request.kind = "series" then
        if request.categoryId <> "all" and request.categoryId <> "favorites" then ensureDiskCategory(request.kind, request.categoryId)
    else if request.kind = "favorites" then
        ensureDiskTypes(request.categoryId)
    end if
    m.pendingSectionPage = {mode: "page", kind: request.kind, categoryId: request.categoryId, page: request.page, pageSize: request.pageSize, clientRequestId: request.requestId, categoryContext:request.categoryContext, navEpoch: m.navigationEpoch, scopeKey: m.scopeKey, catalogGeneration: SafeToInt(m.catalogGeneration, 0)}
    CategoryTrace("CATEGORY_PAGE_ACCEPTED", request.kind, request.categoryId, -1, SafeToInt(request.requestId, 0))
    if m.activeSourceMode="xtream" and (request.kind="movies" or request.kind="series") and request.categoryId<>"all" and request.categoryId<>"favorites" then
        available=catalogPageManifests(request.kind,request.categoryId)
        if available.Count()=0 then
            reqFailType = "vod_streams"
            if request.kind = "series" then reqFailType = "series_list"
            if m.diskFailures <> invalid and m.diskFailures[reqFailType + ":" + request.categoryId] = true then
                stopCategoryLoadWatchdog()
                m.pendingSectionPage = invalid
                CategoryTrace("CATEGORY_LOAD_FAILED", request.kind, request.categoryId, 0, SafeToInt(request.requestId, 0))
                m.sectionScreen.callFunc("showCategoryError")
                processNextXtreamQueueItem()
                return
            end if
            if not hasDiskCategoryFetchInFlight(request.kind, request.categoryId) then
                stopCategoryLoadWatchdog()
                m.pendingSectionPage = invalid
                print "[CATEGORY][FETCH_UNAVAILABLE] kind=" + request.kind + " category=" + request.categoryId
                m.sectionScreen.callFunc("showCategoryError")
                processNextXtreamQueueItem()
                return
            end if
            CategoryTrace("CATEGORY_CACHE_MISS",request.kind,request.categoryId)
            m.sectionScreen.callFunc("showCategoryLoading")
            startCategoryLoadWatchdog()
            processNextXtreamQueueItem()
            return
        end if
    end if
    queueCatalogQuery(m.pendingSectionPage)
end sub

function currentSearchCacheSignature() as string
    sDone = 0 : mDone = 0
    if m.searchIndexState <> invalid then
        if m.searchIndexState.series <> invalid then sDone = m.searchIndexState.series.indexed.Count()
        if m.searchIndexState.movies <> invalid then mDone = m.searchIndexState.movies.indexed.Count()
    end if
    return SafeToString(m.scopeKey, "") + "|r=" + SafeToInt(m.catalogRevision, 0).ToStr() + "|s=" + sDone.ToStr() + "|m=" + mDone.ToStr()
end function

sub storeSearchMemCache(operation as object, data as object)
    if operation = invalid or data = invalid then return
    if type(data.cacheSeed) <> "roAssociativeArray" or data.cacheSeed.capped = true then return
    normQ = normalizeSchedulerText(SafeToString(operation.query, ""))
    if normQ = "" then return
    if type(m.searchMemLru) <> "roArray" then m.searchMemLru = []
    sig = currentSearchCacheSignature()
    entry = {
        normQuery: normQ,
        sig: sig,
        rows: data.cacheSeed.rows,
        allSourcesComplete: (data.allSourcesComplete = true),
        sourceStates: data.sourceStates,
        indexPending: SafeToString(data.indexPending, ""),
        searchProgressText: SafeToString(data.searchProgressText, "")
    }
    for i = 0 to m.searchMemLru.Count() - 1
        if m.searchMemLru[i].normQuery = normQ then
            m.searchMemLru.Delete(i)
            exit for
        end if
    end for
    m.searchMemLru.Push(entry)
    while m.searchMemLru.Count() > 8
        m.searchMemLru.Shift()
    end while
end sub

function tryServeSearchFromMemCache(request as object) as boolean
    if request = invalid or m.searchScreen = invalid then return false
    if type(m.searchMemLru) <> "roArray" or m.searchMemLru.Count() = 0 then return false
    normQ = normalizeSchedulerText(SafeToString(request.query, ""))
    if normQ = "" then return false
    sig = currentSearchCacheSignature()
    matchedEntry = invalid
    hitType = ""
    bestPrefixLen = -1
    for i = m.searchMemLru.Count() - 1 to 0 step -1
        e = m.searchMemLru[i]
        if e.sig = sig then
            if e.normQuery = normQ then
                matchedEntry = e
                hitType = "exact"
                exit for
            else if Len(normQ) > Len(e.normQuery) and Left(normQ, Len(e.normQuery)) = e.normQuery and Len(e.normQuery) > bestPrefixLen then
                matchedEntry = e
                hitType = "prefix_narrow"
                bestPrefixLen = Len(e.normQuery)
            end if
        end if
    end for
    if matchedEntry = invalid then return false

    clockMem = PerfStart()
    filter = SafeToString(request.filterType, "all")
    reqPage = SafeToInt(request.page, 0)
    if reqPage < 0 then reqPage = 0
    pageSize = 6
    if filter = "all" then pageSize = 4
    tokens = []
    for each tk in normQ.Split(" ")
        if tk.Trim() <> "" then tokens.Push(tk.Trim())
    end for

    groups = {live: [], movies: [], series: []}
    totals = {live: 0, movies: 0, series: 0}
    narrowRows = {live: [], movies: [], series: []}
    for each k in ["live", "movies", "series"]
        srcList = matchedEntry.rows[k]
        if type(srcList) = "roArray" then
            kPage = reqPage
            if filter = "all" and type(request.sourcePages) = "roAssociativeArray" then kPage = SafeToInt(request.sourcePages[k], 0)
            if kPage < 0 then kPage = 0
            kSkip = kPage * pageSize
            for each r in srcList
                okMatch = (hitType = "exact")
                if not okMatch then
                    okMatch = true
                    for each tk in tokens
                        if Instr(1, r.norm, tk) = 0 then
                            okMatch = false
                            exit for
                        end if
                    end for
                end if
                if okMatch then
                    narrowRows[k].Push(r)
                    if totals[k] >= kSkip and groups[k].Count() < pageSize then
                        groups[k].Push(r.item)
                    end if
                    totals[k] = totals[k] + 1
                end if
            end for
        end if
    end for

    items = []
    grandTotal = totals.live + totals.movies + totals.series
    selectedTotal = grandTotal
    if filter = "live" then
        items = groups.live : selectedTotal = totals.live
    else if filter = "movie" then
        items = groups.movies : selectedTotal = totals.movies
    else if filter = "series" then
        items = groups.series : selectedTotal = totals.series
    else
        for each k in ["live", "movies", "series"]
            for each gIt in groups[k]
                items.Push(gIt)
            end for
        end for
    end if

    respFavs = {}
    favLookup = {}
    if type(m.favoritesList) = "roArray" then
        for each fRef in m.favoritesList
            favLookup[NormalizeMediaTypeKey(SafeToString(fRef.itemType, "live")) + ":" + SafeToString(fRef.id, "")] = true
        end for
    end if
    for each outIt in items
        fk = NormalizeMediaTypeKey(SafeToString(outIt.itemType, "live")) + ":" + SafeToString(outIt.id, "")
        respFavs[fk] = (favLookup[fk] = true)
    end for

    if hitType = "prefix_narrow" then
        storeSearchMemCache({query: normQ}, {
            cacheSeed: {capped: false, rows: narrowRows},
            allSourcesComplete: matchedEntry.allSourcesComplete,
            sourceStates: matchedEntry.sourceStates,
            indexPending: matchedEntry.indexPending,
            searchProgressText: matchedEntry.searchProgressText
        })
    end if

    elapsedMemMs = clockMem.TotalMilliseconds()
    print "[SEARCH][MEM_CACHE_HIT] type=" + hitType + " qlen=" + Len(normQ).ToStr() + " total=" + grandTotal.ToStr() + " ms=" + elapsedMemMs.ToStr()
    print "[JESSFLIX_LOG][SEARCH_RESULTS_PUBLISHED] count=" + items.Count().ToStr()
    m.searchScreen.searchResponse = {
        items: items,
        groups: groups,
        sourceTotals: totals,
        sourceStates: matchedEntry.sourceStates,
        sourceResults: {},
        searchCursors: {},
        corruptSegments: {movies: [], series: []},
        liveGroupHints: [],
        hasContinuation: false,
        partial: false,
        allSourcesComplete: matchedEntry.allSourcesComplete,
        indexPending: matchedEntry.indexPending,
        totalCount: selectedTotal,
        grandTotal: grandTotal,
        page: reqPage,
        favoriteIds: respFavs,
        residentCount: items.Count(),
        pendingNetwork: (matchedEntry.indexPending <> ""),
        searchProgressText: searchIndexProgressText(filter),
        searchFailed: false,
        scanMode: "mem_prefix_cache",
        queryGeneration: SafeToInt(request.queryGeneration, 0)
    }
    return true
end function

sub onSearchPageRequest()
    if m.activeView <> "search" then return
    request = m.searchScreen.searchRequest
    if request = invalid then return
    if m.activeSourceMode = "xtream" then
        updateSearchIndexUiIndicator()
        scheduleSearchIndexTick()
    else
        m.searchScreen.indexUpdating = false
    end if
    print "[JESSFLIX_LOG][SEARCH_REQUEST] requestId=" + request.requestId.ToStr()
    if tryServeSearchFromMemCache(request) then return
    queueCatalogQuery({mode: "search", query: request.query, queryGeneration: SafeToInt(request.queryGeneration, 0), filterType: request.filterType, page: request.page, sourcePages: request.sourcePages, clientRequestId: request.requestId})
end sub

sub onSearchFilterChanged()
    if m.activeView <> "search" or m.activeSourceMode <> "xtream" then return
    updateSearchIndexUiIndicator()
    scheduleSearchIndexTick()
end sub

function navigationNode(viewName as string) as dynamic
    nodes = {home: m.homeScreen, section: m.sectionScreen, detail: m.detailScreen, player: m.videoPlayerScreen, search: m.searchScreen, login: m.loginScreen, settings: m.settingsScreen, diagnostic: m.diagnosticOverlay, category_manager: m.categoryManager}
    return nodes[viewName]
end function

function buildSeriesProgressMap(seriesId as string) as object
    pMap = {}
    cleanSeriesId = SafeToString(seriesId, "")
    if cleanSeriesId = "" or type(m.continueWatchingList) <> "roArray" then return pMap
    for each entry in m.continueWatchingList
        if type(entry) = "roAssociativeArray" and NormalizeMediaTypeKey(SafeToString(entry.itemType, SafeToString(entry.contentType, "movie"))) = "series" then
            eSeries = SafeToString(entry.seriesId, SafeToString(entry.id, ""))
            if eSeries = cleanSeriesId then
                if entry.episodeStates <> invalid and type(entry.episodeStates) = "roAssociativeArray" then
                    for each epKey in entry.episodeStates
                        stObj = entry.episodeStates[epKey]
                        if type(stObj) = "roAssociativeArray" then
                            pMap[epKey] = {
                                positionSecs: SafeToInt(stObj.positionSecs, SafeToInt(stObj.posSecs, 0)),
                                durationSecs: SafeToInt(stObj.durationSecs, SafeToInt(stObj.durSecs, 0)),
                                completed: (stObj.completed = true)
                            }
                        end if
                    end for
                end if
                curEp = SafeToString(entry.resumeEpisodeId, SafeToString(entry.episodeId, ""))
                if curEp <> "" then
                    pMap[curEp] = {
                        positionSecs: SafeToInt(entry.positionSecs, 0),
                        durationSecs: SafeToInt(entry.durationSecs, 0),
                        completed: (entry.completed = true)
                    }
                end if
            end if
        end if
    end for
    return pMap
end function

sub beginPlayback(request as object, preview as boolean)
    preemptBackgroundTasksForLive("begin_playback")
    if m.videoPlayerScreen.visible = true then
        m.videoPlayerScreen.callFunc("stopPlayback")
        onPlayerProgressReported()
    end if
    m.activePlaybackSession = m.activePlaybackSession + 1
    request.sessionId = m.activePlaybackSession
    request.navigationGeneration = m.navigationEpoch
    request.sourceMode = m.activeSourceMode
    request.redactValues = [SafeToString(m.currentAccount.username, ""), SafeToString(m.currentAccount.password, "")]
    m.videoPlayerScreen.scopeKey = m.scopeKey
    m.videoPlayerScreen.previewMode = preview
    if not preview and NormalizeMediaTypeKey(SafeToString(request.itemType, "movie")) = "series" then
        reqSeriesId = SafeToString(request.seriesId, "")
        m.videoPlayerScreen.seriesProgressMap = buildSeriesProgressMap(reqSeriesId)
        if m.currentSeriesInfo <> invalid and SafeToString(m.currentSeriesInfo.seriesId, "") = reqSeriesId then
            m.videoPlayerScreen.seriesEpisodesData = m.currentSeriesInfo
        else if request.parentItem <> invalid and request.parentItem.episodesBySeason <> invalid then
            m.videoPlayerScreen.seriesEpisodesData = request.parentItem
        else
            m.videoPlayerScreen.seriesEpisodesData = invalid
        end if
    end if
    m.videoPlayerScreen.visible = true
    m.videoPlayerScreen.playbackRequest = request
    if not preview then navigateToView("player", m.activeView <> "player")
end sub

sub attachEpisodePlaybackCandidates(epObj as dynamic)
    if epObj = invalid then return
    if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" then
        epIdNum = SafeToInt(epObj.streamId, SafeToInt(epObj.id, 0))
        epExt = SafeToString(epObj.containerExtension, "")
        if epIdNum > 0 then
            epObj.candidates = BuildRokuSeriesStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, epIdNum, epExt, SafeToString(epObj.directSource, ""), SafeToInt(epObj.altStreamId, 0))
        end if
    else if epObj.streamUrl <> invalid and SafeToString(epObj.streamUrl, "") <> "" then
        epFmt = SafeToString(epObj.streamFormat, SafeToString(epObj.containerExtension, "mp4"))
        epObj.candidates = BuildM3uPlaybackCandidates(SafeToString(epObj.streamUrl, ""), epFmt, false)
    end if
end sub

function resolveStrictSeriesInfo(reqSeriesId as string, previous as object) as dynamic
    if reqSeriesId = "" or reqSeriesId = "0" then return invalid
    if m.currentSeriesInfo <> invalid and SafeToString(m.currentSeriesInfo.seriesId, "") = reqSeriesId then
        return m.currentSeriesInfo
    end if
    if m.detailScreen <> invalid then
        if m.detailScreen.detailedInfo <> invalid and SafeToString(m.detailScreen.detailedInfo.seriesId, "") = reqSeriesId then
            return m.detailScreen.detailedInfo
        else if m.detailScreen.itemData <> invalid and m.detailScreen.itemData.episodesBySeason <> invalid and SafeToString(m.detailScreen.itemData.seriesId, SafeToString(m.detailScreen.itemData.id, "")) = reqSeriesId then
            return m.detailScreen.itemData
        end if
    end if
    if previous <> invalid and previous.parentItem <> invalid and previous.parentItem.episodesBySeason <> invalid then
        pSid = SafeToString(previous.parentItem.seriesId, SafeToString(previous.parentItem.id, ""))
        if pSid = reqSeriesId then return previous.parentItem
    end if
    return invalid
end function

sub launchSeriesEpisodeFromPlayer(episode as object, previous as object, preserveProgress as boolean)
    if previous = invalid or episode = invalid then return
    reqSeriesId = SafeToString(previous.seriesId, "")
    epSeriesId = SafeToString(episode.seriesId, "")
    if epSeriesId <> "" and reqSeriesId <> "" and epSeriesId <> reqSeriesId then
        print "[SERIES][ISOLATION_BLOCK] expected=" + reqSeriesId + " got=" + epSeriesId
        return
    end if

    epIdStr = SafeToString(episode.id, "0")
    epNumId = SafeToInt(episode.streamId, SafeToInt(epIdStr, 0))
    ext = SafeToString(episode.containerExtension, "")
    rawEpUrl = SafeToString(episode.streamUrl, "")
    fmt = SafeToString(episode.streamFormat, PlaybackContainerFormat(ext))
    candidates = []
    if episode.candidates <> invalid and type(episode.candidates) = "roArray" and episode.candidates.Count() > 0 then
        candidates = episode.candidates
    else if m.activeSourceMode = "xtream" and m.currentAccount.serverUrl <> "" and epNumId > 0 then
        candidates = BuildRokuSeriesStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, epNumId, ext, SafeToString(episode.directSource, ""), SafeToInt(episode.altStreamId, 0))
    else if rawEpUrl <> "" then
        candidates = BuildM3uPlaybackCandidates(rawEpUrl, fmt, false)
    end if
    if candidates.Count() = 0 then return

    seriesInfoSource = resolveStrictSeriesInfo(reqSeriesId, previous)
    nextEpObj = invalid
    prevEpObj = invalid
    if seriesInfoSource <> invalid then
        nextEpObj = FindNextSeriesEpisode(seriesInfoSource, SafeToInt(episode.seasonNumber, 1), epIdStr)
        prevEpObj = FindPrevSeriesEpisode(seriesInfoSource, SafeToInt(episode.seasonNumber, 1), epIdStr)
    end if
    attachEpisodePlaybackCandidates(nextEpObj)
    attachEpisodePlaybackCandidates(prevEpObj)

    resumePos = 0
    if preserveProgress and reqSeriesId <> "" then
        epProg = GetEpisodeProgressFromList(m.continueWatchingList, reqSeriesId, epIdStr)
        if epProg.completed <> true and epProg.positionSecs >= 10 then resumePos = epProg.positionSecs
    end if

    seriesBaseTitle = SafeToString(previous.seriesTitle, "")
    if seriesBaseTitle = "" and previous.parentItem <> invalid then seriesBaseTitle = SafeToString(previous.parentItem.title, "")
    if seriesBaseTitle = "" then
        seriesBaseTitle = SafeToString(previous.title, "Série")
        dashIdx = Instr(1, seriesBaseTitle, " — ")
        if dashIdx > 0 then seriesBaseTitle = Left(seriesBaseTitle, dashIdx - 1)
    end if
    epBadge = SafeToString(episode.badge, "T" + SafeToInt(episode.seasonNumber, 1).ToStr() + ":E" + SafeToInt(episode.episodeNum, 1).ToStr())
    playTitle = seriesBaseTitle + " — " + epBadge
    playSub = SafeToString(episode.title, epBadge)

    if m.detailScreen <> invalid and m.detailScreen.itemData <> invalid then
        m.detailScreen.resumeEpisodeId = epIdStr
    end if

    beginPlayback({
        id: epIdStr,
        seriesId: reqSeriesId,
        seriesTitle: seriesBaseTitle,
        categoryId: SafeToString(previous.categoryId, ""),
        itemType: "series",
        contentType: "series",
        title: playTitle,
        iconUrl: SafeToString(previous.iconUrl, ""),
        subtitle: playSub,
        containerExtension: ext,
        streamFormat: fmt,
        streamUrl: rawEpUrl,
        candidates: candidates,
        episode: episode,
        nextEpisode: nextEpObj,
        prevEpisode: prevEpObj,
        parentItem: previous.parentItem,
        scopeKey: m.scopeKey,
        initialPositionSecs: resumePos,
        durationSecs: SafeToInt(episode.durationSecs, 0)
    }, false)
end sub

sub onNextEpisodeRequested()
    data = m.videoPlayerScreen.nextEpisodeRequest
    if data = invalid or m.activeView <> "player" then return
    if data.previousSessionId <> m.activePlaybackSession then return
    onPlayerProgressReported()
    launchSeriesEpisodeFromPlayer(data.episode, data.request, false)
end sub

sub onPrevEpisodeRequested()
    data = m.videoPlayerScreen.prevEpisodeRequest
    if data = invalid or m.activeView <> "player" then return
    if SafeToInt(data.previousSessionId, -1) <> m.activePlaybackSession then return
    onPlayerProgressReported()
    launchSeriesEpisodeFromPlayer(data.episode, data.request, true)
end sub

sub onEpisodeSwitchRequested()
    data = m.videoPlayerScreen.episodeSwitchRequest
    if data = invalid or m.activeView <> "player" then return
    if SafeToInt(data.previousSessionId, -1) <> m.activePlaybackSession then return
    onPlayerProgressReported()
    launchSeriesEpisodeFromPlayer(data.episode, data.request, true)
end sub

sub onPlayerEpisodeListNeeded()
    req = m.videoPlayerScreen.episodeListNeeded
    if req = invalid or m.activeView <> "player" then return
    if SafeToInt(req.sessionId, -1) <> m.activePlaybackSession then return
    reqSeriesId = SafeToString(req.seriesId, "")
    if reqSeriesId = "" then return
    if m.currentSeriesInfo <> invalid and SafeToString(m.currentSeriesInfo.seriesId, "") = reqSeriesId then
        m.videoPlayerScreen.seriesProgressMap = buildSeriesProgressMap(reqSeriesId)
        m.videoPlayerScreen.seriesEpisodesData = m.currentSeriesInfo
        return
    end if
    sIdInt = SafeToInt(reqSeriesId, 0)
    if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" and sIdInt > 0 then
        triggerXtreamRequest("series_info", "player_drawer", sIdInt, false)
    end if
end sub

sub onPlaybackDiagnosticRequest()
    request = m.videoPlayerScreen.diagnosticRequest
    if request = invalid or m.activeView <> "player" then return
    if request.sessionId <> m.activePlaybackSession then return
    m.pendingProbe = request
    processPlaybackProbe()
end sub

sub processPlaybackProbe()
    if m.probeBusy or m.pendingProbe = invalid then return
    if UCase(m.playbackProbe.state) = "RUN" then return
    request = m.pendingProbe
    m.pendingProbe = invalid
    if request.sessionId <> m.activePlaybackSession then return
    m.probeBusy = true
    m.playbackProbe.request = request
    m.playbackProbe.control = "RUN"
end sub

sub onPlaybackProbeResponse()
    response = m.playbackProbe.response
    if response = invalid then return
    m.probeBusy = false
    if response.sessionId = m.activePlaybackSession and m.activeView = "player" then
        m.videoPlayerScreen.probeResult = response
    else
        print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=playback_probe"
    end if
    processPlaybackProbe()
end sub

sub publishCategoryManager()
    if m.categoryManager = invalid then return
    ensureCatalogViews()
    groups=m.catalogViews.manageCategories
    if m.activeSourceMode="xtream" then
        groups={live:[],movies:[],series:[]}
        source={live:m.liveCategories,movies:m.vodCategories,series:m.seriesCategories}
        for each kind in ["live","movies","series"]
            for each category in CatalogVisibleCategories(source[kind])
                id=SafeToString(category.categoryId,SafeToString(category.id,""))
                if id<>"all" and id<>"favorites" then groups[kind].Push(category)
            end for
        end for
    end if
    m.categoryManager.categoryData = {scopeKey: m.scopeKey, groups: groups, hidden: m.hiddenCategories}
end sub

sub onCategoryVisibilityChanged()
    if m.activeView <> "category_manager" then return
    action = m.categoryManager.visibilityAction
    if action = invalid then return
    if action.scopeKey <> m.scopeKey then return
    preferences = {live: {}, movies: {}, series: {}}
    for each kind in ["live", "movies", "series"]
        source = m.hiddenCategories[kind]
        if source <> invalid then
            for each id in source
                preferences[kind][id] = source[id]
            end for
        end if
    end for
    if action.action = "restore" then
        preferences = {live: {}, movies: {}, series: {}}
    else
        group = preferences[action.kind]
        group[action.categoryId] = (group[action.categoryId] <> true)
    end if
    m.hiddenCategories = preferences
    m.homeProjectionSnapshot = invalid
    m.homeSeeds = {}
    markCatalogDirty()
    publishCategoryManager()
    print "[JESSFLIX_LOG][CATEGORY_VISIBILITY_CHANGED] action=" + action.action
    dispatchStorageAction({op: "save_category_visibility", scopeKey: m.scopeKey, preferences: preferences})
end sub

sub navCheckpoint(stage as string, destination as string)
    ensureCatalogViews()
    counts = m.catalogViews.counts
    print "[JESSFLIX_LOG][" + stage + "] sequence=" + m.navigationEpoch.ToStr() + " from=" + SafeToString(m.navOrigin, m.activeView) + " to=" + destination + " NAV_STACK_DEPTH=" + m.navStack.Count().ToStr() + " bootstrap=" + m.bootstrapState + " isCatalogLoading=" + m.isCatalogLoading.ToStr()
    if stage <> "NAV_BEGIN" and stage <> "NAV_COMPLETE" then return
    fullLive = resolveFullCatalogCount("live")
    fullMovies = resolveFullCatalogCount("movies")
    fullSeries = resolveFullCatalogCount("series")
    flStr = "..."
    if fullLive >= 0 then flStr = fullLive.ToStr()
    fmStr = "..."
    if fullMovies >= 0 then fmStr = fullMovies.ToStr()
    fsStr = "..."
    if fullSeries >= 0 then fsStr = fullSeries.ToStr()
    print "[JESSFLIX_LOG][CATALOG_COUNTS] live=" + flStr + " movie=" + fmStr + " series=" + fsStr + " VISIBLE_COUNTS=" + counts.live.ToStr() + "," + counts.movies.ToStr() + "," + counts.series.ToStr()
    print "[JESSFLIX_LOG][CONTENT_NODE_COUNTS] videoNodes=1 pageSlots=8 searchSlots=18 (fixed pools; not heap)"
    print "[JESSFLIX_LOG][ACTIVE_TIMERS] owners: global_clock, section_epg_if_live, playback_if_active; commands logged at callback"
    print "[JESSFLIX_LOG][CACHE_COUNTS] catalogRevision=" + m.catalogRevision.ToStr() + " dirty=" + m.catalogDirty.ToStr()
    print "[JESSFLIX_LOG][PENDING_TASKS] xtream=" + m.xtreamQueue.Count().ToStr() + " catalog=" + m.catalogQueue.Count().ToStr() + " catalogBusy=" + m.catalogBusy.ToStr()
end sub

 ' At most three deterministic seeds per kind and catalog/policy generation.
sub seedDiskHome(kind as string, categories as object)
    if m.activeView <> "home" then
        print "[JESSFLIX_LOG][HOME_SEED_DEFERRED] kind=" + kind
        return
    end if
    if type(m.diskCatalogs) <> "roArray" then return
    if type(m.homeSeeds) <> "roAssociativeArray" then m.homeSeeds = {}
    state = m.homeSeeds[kind]
    if state = invalid then
        state = {tried: {}, pending: ""}
        m.homeSeeds[kind] = state
    end if
    if state.pending <> "" or state.tried.Count() >= 3 then return
    for each category in CatalogVisibleCategories(categories)
        id = SafeToString(category.categoryId, SafeToString(category.id, "all"))
        if id <> "all" and id <> "favorites" and not CategoryIsHidden(m.hiddenCategories, kind, id) then
            if not state.tried.DoesExist(id) then
                state.tried[id] = true
                cached = false
                for each entry in m.diskCatalogs
                    if entry.kind = kind and (entry.categoryId = id or (entry.categoryId = "all" and diskAllManifestCoversCategory(entry, id))) then cached = true
                end for
                if cached then
                    print "[HOME][CACHE_HIT] kind=" + kind + " id=" + id
                else
                    print "[HOME][CACHE_MISS] kind=" + kind + " id=" + id
                end if
                if not cached then
                    state.pending = id
                    m.enqueueHomeSeed = true
                    ensureDiskCategory(kind, id)
                    m.enqueueHomeSeed = false
                    for each operation in m.xtreamQueue
                        if operation.catId = id then
                            if (kind = "movies" and operation.reqType = "vod_streams") or (kind = "series" and operation.reqType = "series_list") then operation.homeSeed = true
                        end if
                    end for
                    exit for
                end if
                if state.tried.Count() >= 3 then exit for
            end if
        end if
    end for
end sub

sub resumePendingSectionPage()
    pending = m.pendingSectionPage
    if pending = invalid then return
    if m.activeView <> "section" or pending.navEpoch <> m.navigationEpoch or pending.scopeKey <> m.scopeKey or pending.catalogGeneration <> SafeToInt(m.catalogGeneration, 0) then
        CategoryTrace("CATEGORY_STALE_IGNORED", pending.kind, pending.categoryId)
        m.pendingSectionPage = invalid
        return
    end if
    current = m.sectionScreen.pageRequest
    if current = invalid then return
    if current.requestId <> pending.clientRequestId or current.kind <> pending.kind or current.categoryId <> pending.categoryId then return
    if m.catalogActiveOperation <> invalid then
        if m.catalogActiveOperation.mode = "page" and m.catalogActiveOperation.clientRequestId = pending.clientRequestId and m.catalogActiveOperation.navEpoch = pending.navEpoch then return
    end if
    for each queued in m.catalogQueue
        if queued.mode = "page" and queued.clientRequestId = pending.clientRequestId and queued.navEpoch = pending.navEpoch then return
    end for
    queueCatalogQuery(pending)
end sub

sub queueFullCatalogBackground(kind as string)
    if m.activeSourceMode <> "xtream" or m.currentAccount.isAuthenticated <> true then return
    if type(m.fullCatalogQueued) <> "roAssociativeArray" then m.fullCatalogQueued = {movies: false, series: false}
    if m.fullCatalogQueued[kind] = true then return
    if type(m.diskCatalogs) = "roArray" then
        for each entry in m.diskCatalogs
            if entry.kind = kind and entry.categoryId = "all" then
                m.fullCatalogQueued[kind] = true
                return
            end if
        end for
    end if
    m.fullCatalogQueued[kind] = true
    reqType = "vod_streams"
    if kind = "series" then reqType = "series_list"
    m.enqueueFullCatalogBg = true
    queueXtreamRequest(reqType, "all", 0, false)
    m.enqueueFullCatalogBg = false
end sub

function diskAllManifestCoversCategory(allEntry as object, normCat as string) as boolean
    if allEntry = invalid or type(allEntry) <> "roAssociativeArray" then return false
    if normCat = "" or normCat = "all" or normCat = "favorites" then return true
    if type(allEntry.categoryRanges) = "roAssociativeArray" then
        r = allEntry.categoryRanges[normCat]
        if r <> invalid and SafeToInt(r.count, 0) > 0 then return true
    end if
    return false
end function

sub markSearchAllIndexed(kind as string, diskManifest = invalid as dynamic)
    if m.searchIndexState = invalid or m.searchIndexState[kind] = invalid then return
    st = m.searchIndexState[kind]
    coveredCount = 0
    remainingQueue = []
    fullAllCompleted = (diskManifest <> invalid and SafeToString(diskManifest.categoryId, "") = "all" and SafeToInt(diskManifest.totalAvailable, 0) > 0)
    for each cid in st.allIds
        if fullAllCompleted or st.indexed[cid] = true or diskAllManifestCoversCategory(diskManifest, cid) then
            st.indexed[cid] = true
            coveredCount = coveredCount + 1
        else
            remainingQueue.Push(cid)
        end if
    end for
    st.queue = remainingQueue
    st.inFlight = ""
    st.complete = (st.queue.Count() = 0)
    print "[SEARCH_TRACE] stage=all_indexed kind=" + kind + " fullAll=" + fullAllCompleted.ToStr() + " covered=" + coveredCount.ToStr() + "/" + st.allIds.Count().ToStr() + " pending=" + st.queue.Count().ToStr() + " complete=" + st.complete.ToStr()
    updateSearchIndexUiIndicator()
end sub

sub ensureDiskCategory(kind as string, category as string)
    if m.activeSourceMode <> "xtream" or type(m.diskCatalogs) <> "roArray" then return
    if category = "favorites" or category = "" then return
    if m.enqueueHomeSeed <> true then
        for each queued in m.xtreamQueue
            if queued.catId = category then
                if (kind = "movies" and queued.reqType = "vod_streams") or (kind = "series" and queued.reqType = "series_list") then
                    queued.homeSeed = false
                    if category = "all" then queued.fullCatalogBg = false
                end if
            end if
        end for
    end if
    if m.currentAccount.isAuthenticated <> true then return
    categories = m.vodCategories
    if kind = "series" then categories = m.seriesCategories
    if CatalogCategoryCount(categories) = 0 then return
    normTargetCat = NormalizeCategoryId(category, category)
    if normTargetCat <> "all" then
        permitted = false
        for each cat in CatalogVisibleCategories(categories)
            if NormalizeCategoryId(cat.categoryId, NormalizeCategoryId(cat.id, "")) = normTargetCat then permitted = true
        end for
        if normTargetCat = "0" and type(m.catalogUncategorized) = "roAssociativeArray" and SafeToInt(m.catalogUncategorized[kind], 0) > 0 then permitted = true
        if not permitted or CategoryIsHidden(m.hiddenCategories, kind, normTargetCat) then return
    end if
    clockCatLookup = PerfStart()
    print "[CATEGORY][CACHE_LOOKUP] kind=" + kind + " category=" + category
    for each entry in m.diskCatalogs
        if entry.kind = kind then
            entryCat = NormalizeCategoryId(entry.categoryId, "")
            isExactHit = (entryCat = normTargetCat)
            isAllHit = (entryCat = "all" and (normTargetCat = "all" or diskAllManifestCoversCategory(entry, normTargetCat)))
            if isExactHit or isAllHit then
                elapsedHit = clockCatLookup.TotalMilliseconds()
                hitSrc = "exact"
                if not isExactHit then hitSrc = "all_covered"
                print "[CATEGORY_TRACE] stage=cache_hit source=" + hitSrc + " kind=" + kind + " cat=" + normTargetCat + " ms=" + elapsedHit.ToStr()
                print "[CATEGORY][CACHE_HIT] kind=" + kind + " category=" + category + " elapsedMs=" + elapsedHit.ToStr()
                print "[JESSFLIX_LOG][CATEGORY_CACHE_HIT] kind=" + kind
                return
            end if
        end if
    end for
    ' v3.2.3 Item 6c: verifica tambem particao cat_vod_<id>.dat / cat_series_<id>.dat ja persistida antes de ir a rede
    if normTargetCat <> "all" and type(m.categoryCounts) = "roAssociativeArray" and type(m.categoryCounts[kind]) = "roAssociativeArray" then
        if SafeToInt(m.categoryCounts[kind][normTargetCat], 0) > 0 then
            elapsedPartHit = clockCatLookup.TotalMilliseconds()
            print "[CATEGORY_TRACE] stage=cache_hit source=partition kind=" + kind + " cat=" + normTargetCat + " ms=" + elapsedPartHit.ToStr()
            print "[CATEGORY][CACHE_HIT] kind=" + kind + " category=" + category + " elapsedMs=" + elapsedPartHit.ToStr() + " source=partition"
            print "[JESSFLIX_LOG][CATEGORY_CACHE_HIT] kind=" + kind
            return
        end if
    end if
    print "[CATEGORY_TRACE] stage=cache_miss_fetch kind=" + kind + " cat=" + normTargetCat + " diskManifests=" + m.diskCatalogs.Count().ToStr()
    reqType = "vod_streams"
    if kind = "series" then reqType = "series_list"
    if m.diskFailures <> invalid then
        if m.diskFailures[reqType + ":" + category] = true then return
    end if
    pending = []
    for each operation in m.xtreamQueue
        if operation.reqType <> reqType or operation.catId = "all" or operation.homeSeed = true or operation.fullCatalogBg = true or operation.searchIndex = true then pending.Push(operation)
    end for
    m.xtreamQueue = pending
    if m.activeView = "section" then
        m.sectionScreen.callFunc("showCategoryLoading")
        startCategoryLoadWatchdog()
    end if
    print "[JESSFLIX_LOG][CATEGORY_NETWORK_REQUIRED] kind="+kind
    queueXtreamRequest(reqType, category, 0, false)
end sub

function diskCategoryPending(kind as string, category as string) as boolean
    if kind = "favorites" then
        if category = "Canais" then return false
        if category = "Filmes" then return diskCategoryPending("movies", "all")
        if category = "Séries" then return diskCategoryPending("series", "all")
        return diskCategoryPending("movies", "all") or diskCategoryPending("series", "all")
    end if
    if m.activeSourceMode <> "xtream" or (kind <> "movies" and kind <> "series") then return false
    if type(m.diskCatalogs) <> "roArray" then return false
    reqType = "vod_streams"
    if kind = "series" then reqType = "series_list"
    if m.diskFailures <> invalid then
        if m.diskFailures[reqType + ":" + category] = true then return false
    end if
    normPendCat = NormalizeCategoryId(category, category)
    for each entry in m.diskCatalogs
        if entry.kind = kind then
            eCat = NormalizeCategoryId(entry.categoryId, "")
            if eCat = normPendCat then return false
            if eCat = "all" and (normPendCat = "all" or diskAllManifestCoversCategory(entry, normPendCat)) then return false
            if entry.filterIgnored = true and entry.isGlobalDump = true and diskAllManifestCoversCategory(entry, normPendCat) then return false
        end if
    end for
    if category = "all" then
        if m.activeXtreamOp <> invalid then
            if m.activeXtreamOp.reqType = reqType and m.activeXtreamOp.catId = "all" then return true
        end if
        for each operation in m.xtreamQueue
            if operation.reqType = reqType and operation.catId = "all" then return true
        end for
        return false
    end if
    return true
end function

sub ensureDiskTypes(filter as string, retry = false as boolean)
    ' Favorites resolve locally and then by exact ID in onCatalogResponse.
    ' Retained entry point for existing category notifications; no catalog fetch.
end sub

' Select scalar manifest metadata only. Disk IO remains exclusively in Tasks.
function catalogPageManifests(kind as string, category as string) as object
    manifests = []
    exact = invalid
    allEntry = invalid
    broad = invalid
    normCat = NormalizeCategoryId(category, "all")
    for each entry in m.diskCatalogs
        if entry.kind = kind then
            entryCat = NormalizeCategoryId(entry.categoryId, "")
            if entryCat = "all" then allEntry = entry
            if entryCat = normCat then exact = entry
            if entry.filterIgnored = true and entry.isGlobalDump = true then broad = entry
            manifests.Push(entry)
        end if
    end for
    if normCat = "all" or normCat = "" then
        if allEntry <> invalid then return [allEntry]
        if broad <> invalid then return [broad]
        return manifests
    end if
    if normCat = "favorites" then return manifests
    if exact <> invalid and exact.filterIgnored <> true then return [exact]
    if allEntry <> invalid and diskAllManifestCoversCategory(allEntry, normCat) then return [allEntry]
    if exact <> invalid then return [exact]
    if broad <> invalid and diskAllManifestCoversCategory(broad, normCat) then return [broad]
    return []
end function

sub updateFigmaChrome()
    if m.figmaSidebar=invalid then return
    visible=m.activeView="home" or m.activeView="section" or m.activeView="search" or m.activeView="settings"
    m.figmaSidebar.myListMode=false
    m.figmaSidebar.visible=false
    m.globalHeader.visible=(m.activeView="section" or m.activeView="search" or m.activeView="settings")
    index=0
    if m.activeView="section" then
        kinds={live:1,movies:2,series:3,favorites:4,playlists:4}
        if kinds.DoesExist(m.currentSectionKey) then index=kinds[m.currentSectionKey]
    else if m.activeView="search" then
        index=5
    else if m.activeView="settings" then
        index=6
    end if
    if m.activeView<>"home" then m.figmaSidebar.activeIndex=index
    if visible then
        node=navigationNode(m.activeView)
        if node<>invalid then node.sidebarFocused=false
    end if
    if visible then print "[JESSFLIX_LOG][UI_SCREEN_READY] view="+m.activeView
end sub
sub onGlobalSidebarRequested()
    if m.figmaSidebar=invalid then return
    if m.activeView="home" then
        m.figmaSidebar.visible=false
        if m.homeScreen<>invalid then
            m.homeScreen.sidebarFocused=false
            m.homeScreen.callFunc("restoreFocus")
        end if
        return
    end if
    m.figmaSidebar.visible=true
    node=navigationNode(m.activeView)
    if node<>invalid then node.sidebarFocused=true
    m.figmaSidebar.callFunc("restoreSidebarFocus")
end sub
sub onGlobalSidebarDismissed()
    node=navigationNode(m.activeView)
    if node<>invalid then node.sidebarFocused=false
    if m.figmaSidebar<>invalid then m.figmaSidebar.visible=false
    if m.activeView="home" then
        m.homeScreen.callFunc("restoreFocus")
    else if m.activeView="section" then
        m.sectionScreen.callFunc("restoreFocus")
    else if m.activeView="search" then
        m.searchScreen.callFunc("restoreSearchLeafFocus")
    else if m.activeView="settings" then
        m.settingsScreen.callFunc("restoreFocus")
    end if
    m.figmaSidebar.callFunc("renderSidebar")
end sub
sub onGlobalSidebarSelected()
    index=m.figmaSidebar.selectedIndex
    if index=0 then
        m.figmaSidebar.activeIndex=0
        navigateToView("home",m.activeView<>"home")
    else if index=1 then
        openCatalogSection("live","TV ao vivo")
    else if index=2 then
        openCatalogSection("movies","Filmes")
    else if index=3 then
        openCatalogSection("series","Séries")
    else if index=4 then
        openCatalogSection("favorites","Minha Lista")
    else if index=5 then
        navigateToView("search",m.activeView<>"search")
    else if index=6 then
        navigateToView("settings",m.activeView<>"settings")
    end if
    m.figmaSidebar.callFunc("renderSidebar")
end sub


sub prioritizeInteractiveCategory(kind as string, category as string)
    active=m.activeXtreamOp
    if active<>invalid then
        needed=(active.catId=category and ((kind="movies" and active.reqType="vod_streams") or (kind="series" and active.reqType="series_list")))
        if needed then m.xtreamTask.cancelRequested = false
        if needed and (active.homeSeed=true or active.fullCatalogBg=true or active.searchIndex=true) then
            active.homeSeed=false
            active.fullCatalogBg=false
            if active.searchIndex=true then
                active.promotedInteractive=true
                m.xtreamTask.promoteInteractive=true
                print "[SEARCH][PREEMPTED] reason=promoted_interactive kind=" + kind + " category=" + category
            end if
        else if active.homeSeed=true or active.fullCatalogBg=true or active.searchIndex=true or ((active.reqType="vod_streams" or active.reqType="series_list") and not needed) then
            if active.searchIndex=true then
                print "[SEARCH][PREEMPTED] reason=interactive_category kind=" + kind + " category=" + category
            end if
            m.xtreamTask.cancelRequested=true
            print "[JESSFLIX_LOG][HOME_SEED_DEFERRED_FOR_INTERACTIVE] active=true"
        end if
    end if
    if m.catalogActiveOperation<>invalid then
        if m.catalogActiveOperation.mode="build" then
            ' BUILD only reads immutable files. Its stale response is rejected by requestId.
            m.catalogTask.control="STOP"
            m.catalogTaskLiveRev=-1
            m.catalogTask.request=invalid
            m.catalogBusy=false
            m.catalogActiveOperation=invalid
            if m.catalogWatchdog<>invalid then m.catalogWatchdog.control="stop"
        end if
    end if
end sub

sub resetSearchIndexerState()
    if m.searchIndexTimer <> invalid then m.searchIndexTimer.control = "stop"
    m.searchIndexState = invalid
    m.searchIndexes = []
    m.searchIndexFailures = { movies: false, series: false }
    m.searchIndexScope = ""
    m.lastLiveSearchHints = []
    m.searchSchedulerIdleLogged = false
    if m.searchScreen <> invalid then
        m.searchScreen.indexUpdating = false
        m.searchScreen.indexProgressText = ""
    end if
end sub

function normalizeSchedulerText(rawText as string) as string
    t = LCase(rawText.Trim())
    if t = "" then return ""
    accents = ["á","à","â","ã","ä","é","è","ê","ë","í","ì","î","ï","ó","ò","ô","õ","ö","ú","ù","û","ü","ç","ñ","Á","À","Â","Ã","Ä","É","È","Ê","Ë","Í","Ì","Î","Ï","Ó","Ò","Ô","Õ","Ö","Ú","Ù","Û","Ü","Ç","Ñ"]
    plain = ["a","a","a","a","a","e","e","e","e","i","i","i","i","o","o","o","o","o","u","u","u","u","c","n","a","a","a","a","a","e","e","e","e","i","i","i","i","o","o","o","o","o","u","u","u","u","c","n"]
    for i = 0 to accents.Count() - 1
        t = t.Replace(accents[i], plain[i])
    end for
    return t
end function

function isSearchIndexerTaskBlocked() as boolean
    ' Priority 1: Fullscreen Playback
    if m.activeView = "player" then return true
    ' Priority 2: Live TV Preview
    if m.videoPlayerScreen <> invalid and m.videoPlayerScreen.visible = true then return true
    ' Priority 3..5: Bootstrap, navigation transitions, Details loading, or user category waiting
    if m.startupTransitionDone <> true or m.isCatalogLoading = true or m.navTransitionBusy = true then return true
    if m.activeView = "detail" and m.detailScreen <> invalid and m.detailScreen.detailsLoading = true then return true
    if m.pendingSectionPage <> invalid then return true
    return false
end function

function isSearchIndexerPreempted() as boolean
    if isSearchIndexerTaskBlocked() then return true
    if m.isXtreamTaskBusy = true or m.activeXtreamOp <> invalid then return true
    if m.catalogBusy = true then return true
    if type(m.catalogQueue) = "roArray" and m.catalogQueue.Count() > 0 then return true
    if type(m.xtreamQueue) = "roArray" then
        nowChkSecs = CreateObject("roDateTime").AsSeconds()
        for each qItem in m.xtreamQueue
            if qItem.searchIndex <> true then
                if qItem.homeSeed = true then
                    ' Home seeds adiados fora da Home nunca bloqueiam o scheduler da busca
                    if m.activeView = "home" then return true
                else if qItem.fullCatalogBg = true then
                    ' fullCatalogBg em backoff ou adiado em secao interativa nao bloqueia o scheduler
                    bgK = "movies"
                    if qItem.reqType = "series_list" then bgK = "series"
                    bgNext = 0
                    if type(m.fullCatalogNextAllowedSecs) = "roAssociativeArray" then bgNext = SafeToInt(m.fullCatalogNextAllowedSecs[bgK], 0)
                    if nowChkSecs >= bgNext and m.activeView <> "section" and m.pendingSectionPage = invalid then return true
                else
                    return true
                end if
            end if
        end for
    end if
    return false
end function

function currentSearchFilterPriority() as string
    if m.activeView = "search" and m.searchScreen <> invalid then
        return SafeToString(m.searchScreen.activeFilterType, "all")
    end if
    if m.activeView = "section" then
        if m.currentSectionKey = "movies" then return "movie"
        if m.currentSectionKey = "series" then return "series"
    end if
    return "all"
end function

sub scheduleSearchIndexTick()
    if m.searchIndexTimer = invalid then return
    if m.activeSourceMode <> "xtream" or m.currentAccount.isAuthenticated <> true then return
    if isSearchIndexerTaskBlocked() then
        if m.searchSchedulerIdleLogged <> true then
            m.searchSchedulerIdleLogged = true
            print "[SEARCH][SCHEDULER_IDLE] reason=priority_blocked view=" + SafeToString(m.activeView, "unknown")
        end if
        return
    end if
    if m.searchIndexState <> invalid and m.searchIndexState.warmed = true then
        if m.searchIndexState.series.complete = true and m.searchIndexState.movies.complete = true then
            updateSearchIndexUiIndicator()
            return
        end if
    end if
    if m.searchSchedulerIdleLogged = true then
        m.searchSchedulerIdleLogged = false
        print "[SEARCH][SCHEDULER_RESUME] view=" + SafeToString(m.activeView, "unknown")
    end if
    m.searchIndexTimer.control = "stop"
    m.searchIndexTimer.control = "start"
end sub

sub onSearchIndexTimerFired()
    ' Retoma fullCatalogBg cujo backoff ja expirou antes de agendar o proximo passo da busca
    if type(m.xtreamQueue) = "roArray" and m.xtreamQueue.Count() > 0 and not m.isXtreamTaskBusy then
        processNextXtreamQueueItem()
    end if
    ensureSearchIndexes(currentSearchFilterPriority())
end sub

sub queueSearchWarmInspect()
    if m.catalogQueue = invalid then return
    for each existing in m.catalogQueue
        if existing.mode = "sidx_warm" then return
    end for
    m.catalogQueue.Push({mode: "sidx_warm", priority: "maintenance", navEpoch: m.navigationEpoch})
    processCatalogQueue()
end sub

sub ensureSearchIndexes(filter as string)
    if m.activeSourceMode <> "xtream" or m.currentAccount.isAuthenticated <> true then return
    if m.isCatalogLoading = true or m.startupTransitionDone <> true then return
    if m.vodCategories.Count() = 0 and m.seriesCategories.Count() = 0 then return
    if m.searchIndexFailures = invalid then m.searchIndexFailures = { movies: false, series: false }
    if m.searchIndexes = invalid then m.searchIndexes = []

    if m.searchIndexState = invalid or m.searchIndexScope <> m.scopeKey then
        m.searchIndexes = []
        m.searchIndexFailures = { movies: false, series: false }
        m.searchIndexScope = m.scopeKey
        seriesAll = []
        sNames = CreateObject("roAssociativeArray")
        sNames.SetModeCaseSensitive()
        if type(m.seriesCategories) = "roArray" then
            for each sCat in CatalogVisibleCategories(m.seriesCategories)
                sId = SafeToString(sCat.categoryId, SafeToString(sCat.id, ""))
                if sId <> "" and sId <> "all" and sId <> "favorites" and not CategoryIsHidden(m.hiddenCategories, "series", sId) then
                    seriesAll.Push(sId)
                    sNames[sId] = normalizeSchedulerText(SafeToString(sCat.categoryName, SafeToString(sCat.name, "")))
                end if
            end for
        end if
        moviesAll = []
        mNames = CreateObject("roAssociativeArray")
        mNames.SetModeCaseSensitive()
        if type(m.vodCategories) = "roArray" then
            for each mCat in CatalogVisibleCategories(m.vodCategories)
                mId = SafeToString(mCat.categoryId, SafeToString(mCat.id, ""))
                if mId <> "" and mId <> "all" and mId <> "favorites" and not CategoryIsHidden(m.hiddenCategories, "movies", mId) then
                    moviesAll.Push(mId)
                    mNames[mId] = normalizeSchedulerText(SafeToString(mCat.categoryName, SafeToString(mCat.name, "")))
                end if
            end for
        end if
        sIndexed = CreateObject("roAssociativeArray")
        sIndexed.SetModeCaseSensitive()
        sRetries = CreateObject("roAssociativeArray")
        sRetries.SetModeCaseSensitive()
        sFailed = CreateObject("roAssociativeArray")
        sFailed.SetModeCaseSensitive()
        mIndexed = CreateObject("roAssociativeArray")
        mIndexed.SetModeCaseSensitive()
        mRetries = CreateObject("roAssociativeArray")
        mRetries.SetModeCaseSensitive()
        mFailed = CreateObject("roAssociativeArray")
        mFailed.SetModeCaseSensitive()
        schedClock = PerfStart()
        m.searchIndexState = {
            warmed: false,
            warmPending: true,
            readyLogged: false,
            lastKind: "movies",
            startedClock: schedClock,
            series: { allIds: seriesAll, names: sNames, queue: [], indexed: sIndexed, retries: sRetries, failedCats: sFailed, inFlight: "", allTried: false, total: seriesAll.Count(), complete: false },
            movies: { allIds: moviesAll, names: mNames, queue: [], indexed: mIndexed, retries: mRetries, failedCats: mFailed, inFlight: "", allTried: false, total: moviesAll.Count(), complete: false }
        }
        updateSearchIndexUiIndicator()
        queueSearchWarmInspect()
        return
    end if

    if m.searchIndexState.warmPending = true then
        queueSearchWarmInspect()
        return
    end if

    if isSearchIndexerPreempted() then
        if m.searchSchedulerIdleLogged <> true then
            m.searchSchedulerIdleLogged = true
            print "[SEARCH][SCHEDULER_IDLE] reason=busy view=" + SafeToString(m.activeView, "unknown")
        end if
        return
    end if
    processNextSearchIndexCategory(filter)
end sub

sub applySearchWarmInspection(warm as object)
    if m.searchIndexState = invalid or m.searchIndexScope <> m.scopeKey then return
    if type(warm.categoryCounts) = "roAssociativeArray" and type(warm.categoryCounts.counts) = "roAssociativeArray" then
        m.categoryCounts = warm.categoryCounts.counts
    end if
    m.searchIndexState.warmPending = false
    m.searchIndexState.warmed = true
    if m.searchIndexState.startedClock <> invalid then m.searchIndexState.startedClock.Mark()

    for each kind in ["series", "movies"]
        st = m.searchIndexState[kind]
        validMap = {}
        if type(warm.validCategories) = "roAssociativeArray" and type(warm.validCategories[kind]) = "roAssociativeArray" then
            validMap = warm.validCategories[kind]
        end if
        if type(warm.corruptCategories) = "roAssociativeArray" and type(warm.corruptCategories[kind]) = "roArray" then
            for each badCat in warm.corruptCategories[kind]
                print "[SEARCH][CHUNK_REBUILD] kind=" + kind + " category=" + SafeToString(badCat, "") + " reason=warm_missing"
            end for
        end if
        st.queue = []
        hasAllCovered = (validMap["all"] = true or st.complete = true)
        for each catId in st.allIds
            if hasAllCovered or validMap[catId] = true then
                st.indexed[catId] = true
            else
                st.queue.Push(catId)
            end if
        end for
        st.complete = (st.queue.Count() = 0)
    end for

    print "[SEARCH][SCHEDULER_START] series_pending=" + m.searchIndexState.series.queue.Count().ToStr() + "/" + m.searchIndexState.series.total.ToStr() + " movies_pending=" + m.searchIndexState.movies.queue.Count().ToStr() + "/" + m.searchIndexState.movies.total.ToStr()
    logSearchIndexProgress()
    updateSearchIndexUiIndicator()
    if m.activeView = "search" then m.searchScreen.callFunc("refreshProgressiveQuery")
    scheduleSearchIndexTick()
end sub

function pickBestPendingCategoryIdx(kind as string, state as object, activeQueryTokens as object, genreHints as object) as integer
    qCount = state.queue.Count()
    if qCount = 0 then return -1

    ' 1. Zero-HTTP reuse: any pending category already present in m.diskCatalogs!
    if type(m.diskCatalogs) = "roArray" and m.diskCatalogs.Count() > 0 then
        for i = 0 to qCount - 1
            candId = state.queue[i]
            if state.indexed[candId] <> true then
                for each dEntry in m.diskCatalogs
                    if dEntry.kind = kind and dEntry.categoryId = candId then return i
                end for
            end if
        end for
    end if

    ' 2. Active search relevance boost: match category name against query tokens or matched live-channel genre hints
    if activeQueryTokens.Count() > 0 or genreHints.Count() > 0 then
        bestIdx = -1
        bestScore = 0
        for i = 0 to qCount - 1
            candId = state.queue[i]
            if state.indexed[candId] <> true then
                cName = SafeToString(state.names[candId], "")
                score = 0
                if cName <> "" then
                    for each qt in activeQueryTokens
                        if Len(qt) >= 3 and Instr(1, cName, qt) > 0 then score = score + 10
                    end for
                    for each gh in genreHints
                        if Len(gh) >= 3 and Instr(1, cName, gh) > 0 then score = score + 6
                    end for
                end if
                if score > bestScore then
                    bestScore = score
                    bestIdx = i
                end if
            end if
        end for
        if bestIdx >= 0 then return bestIdx
    end if

    ' 3. Popularity & size priority (prioritize releases, popular genres, and larger known categories)
    bestPopIdx = -1
    bestPopScore = 0
    popKeywords = ["lancament", "cinema", "acao", "comedia", "drama", "animac", "netflix", "prime", "disney", "novela", "terror", "aventura", "top"]
    for i = 0 to qCount - 1
        candId = state.queue[i]
        if state.indexed[candId] <> true then
            cName = SafeToString(state.names[candId], "")
            popScore = 0
            if cName <> "" then
                for each kw in popKeywords
                    if Instr(1, cName, kw) > 0 then popScore = popScore + 12
                end for
            end if
            if type(m.categoryCounts) = "roAssociativeArray" and type(m.categoryCounts[kind]) = "roAssociativeArray" then
                cCnt = SafeToInt(m.categoryCounts[kind][candId], 0)
                if cCnt > 0 then popScore = popScore + 5
                if cCnt >= 200 then popScore = popScore + 8
            end if
            if popScore > bestPopScore then
                bestPopScore = popScore
                bestPopIdx = i
            end if
        end if
    end for
    if bestPopIdx >= 0 then return bestPopIdx

    return 0
end function

sub processNextSearchIndexCategory(filter = "all" as string)
    if m.activeSourceMode <> "xtream" or m.searchIndexState = invalid then return
    if m.searchIndexState.warmed <> true then return
    if isSearchIndexerPreempted() then return
    for each qExisting in m.xtreamQueue
        if qExisting.searchIndex = true then return
    end for

    ' Smart ordering:
    ' - Filmes section or Movie search filter -> movies first
    ' - Séries section or Series search filter -> series first
    ' - Home / Todos -> interleave series & movies so both populate rapidly!
    kinds = ["series", "movies"]
    if filter = "movie" then
        kinds = ["movies", "series"]
    else if filter = "series" then
        kinds = ["series", "movies"]
    else if m.searchIndexState.lastKind = "series" then
        kinds = ["movies", "series"]
    end if

    activeQueryTokens = []
    genreHints = []
    if m.activeView = "search" and m.searchScreen <> invalid and m.searchScreen.searchRequest <> invalid then
        normActiveQ = normalizeSchedulerText(SafeToString(m.searchScreen.searchRequest.query, ""))
        if normActiveQ <> "" then
            for each tok in normActiveQ.Split(" ")
                if Len(tok) >= 3 then activeQueryTokens.Push(tok)
            end for
            if type(m.lastLiveSearchHints) = "roArray" then
                for each rawHint in m.lastLiveSearchHints
                    for each hWord in SafeToString(rawHint, "").Split(" ")
                        if Len(hWord) >= 4 and hWord <> "canais" and hWord <> "canal" then genreHints.Push(hWord)
                    end for
                    if Instr(1, rawHint, "24h") > 0 or Instr(1, rawHint, "desenh") > 0 or Instr(1, rawHint, "kids") > 0 or Instr(1, rawHint, "infantil") > 0 then
                        genreHints.Push("animacao")
                        genreHints.Push("infantil")
                        genreHints.Push("desenh")
                        genreHints.Push("kids")
                    end if
                end for
            end if
        end if
    end if

    for each kind in kinds
        state = m.searchIndexState[kind]
        reqType = "vod_streams"
        if kind = "series" then reqType = "series_list"
        ' v3.2.2 BUG 2: Em vez de 30-56 requests sequenciais, prioriza 1 unica passagem cat=all que particiona cat_*.dat e search_*.idx de uma vez
        if state.queue.Count() >= 3 and state.allTried <> true and (m.diskFailures = invalid or m.diskFailures[reqType + ":all"] <> true) then
            state.allTried = true
            state.inFlight = "all"
            m.searchIndexState.lastKind = kind
            print "[SEARCH][BULK_ALL_START] kind=" + kind + " pendingCats=" + state.queue.Count().ToStr()
            m.enqueueSearchIndex = true
            queueXtreamRequest(reqType, "all", 0, false)
            m.enqueueSearchIndex = false
            updateSearchIndexUiIndicator()
            return
        end if
        while state.queue.Count() > 0
            pickIdx = pickBestPendingCategoryIdx(kind, state, activeQueryTokens, genreHints)
            if pickIdx < 0 then exit while
            catId = state.queue[pickIdx]
            state.queue.Delete(pickIdx)
            if state.indexed[catId] = true then
                ' Already indexed via interactive navigation
            else
                state.inFlight = catId
                m.searchIndexState.lastKind = kind
                m.enqueueSearchIndex = true
                queueXtreamRequest(reqType, catId, 0, false)
                m.enqueueSearchIndex = false
                updateSearchIndexUiIndicator()
                return
            end if
        end while
        if state.queue.Count() = 0 and state.inFlight = "" then state.complete = true
    end for
    logSearchIndexProgress()
    updateSearchIndexUiIndicator()
end sub

sub unshiftSearchCategory(kind as string, catId as string)
    if m.searchIndexState = invalid or m.searchIndexState[kind] = invalid or catId = "" then return
    st = m.searchIndexState[kind]
    if st.inFlight = catId then st.inFlight = ""
    if catId = "all" then
        st.allTried = false
        updateSearchIndexUiIndicator()
        return
    end if
    if st.indexed[catId] = true then return
    for each qCat in st.queue
        if qCat = catId then return
    end for
    st.queue.Unshift(catId)
    st.complete = false
    m.searchIndexState.readyLogged = false
    updateSearchIndexUiIndicator()
end sub

sub onSearchIndexCategoryFinished(kind as string, catId as string, succeeded as boolean)
    if m.searchIndexState = invalid or m.searchIndexState[kind] = invalid then return
    st = m.searchIndexState[kind]
    if st.inFlight = catId then st.inFlight = ""
    if catId = "all" then
        if succeeded then
            markSearchAllIndexed(kind, invalid)
        else
            print "[SEARCH][BULK_ALL_FALLBACK] kind=" + kind + " pendingCats=" + st.queue.Count().ToStr()
        end if
        logSearchIndexProgress()
        updateSearchIndexUiIndicator()
        return
    end if
    if succeeded then
        st.indexed[catId] = true
        st.failedCats.Delete(catId)
    else
        tries = SafeToInt(st.retries[catId], 0)
        if tries < 1 then
            st.retries[catId] = tries + 1
            st.queue.Push(catId)
        else
            st.failedCats[catId] = true
        end if
    end if
    st.complete = (st.queue.Count() = 0 and st.inFlight = "")
    if st.complete and st.indexed.Count() = 0 and st.failedCats.Count() > 0 then
        m.searchIndexFailures[kind] = true
    else
        m.searchIndexFailures[kind] = false
    end if
    logSearchIndexProgress()
    updateSearchIndexUiIndicator()
end sub

sub markSearchCategoryIndexedFromNav(kind as string, catId as string)
    if m.searchIndexState = invalid or m.searchIndexState[kind] = invalid or catId = "" then return
    st = m.searchIndexState[kind]
    if st.indexed[catId] = true then return
    st.indexed[catId] = true
    st.failedCats.Delete(catId)
    filteredQueue = []
    for each qCat in st.queue
        if qCat <> catId then filteredQueue.Push(qCat)
    end for
    st.queue = filteredQueue
    st.complete = (st.queue.Count() = 0 and st.inFlight = "")
    logSearchIndexProgress()
    updateSearchIndexUiIndicator()
end sub

sub scheduleCorruptSegmentsRebuild(corruptSegments as object)
    if m.searchIndexState = invalid or type(corruptSegments) <> "roAssociativeArray" then return
    anyScheduled = false
    for each kind in ["series", "movies"]
        badList = corruptSegments[kind]
        if type(badList) = "roArray" and m.searchIndexState[kind] <> invalid then
            st = m.searchIndexState[kind]
            for each rawCat in badList
                badCat = SafeToString(rawCat, "")
                if badCat <> "" then
                    st.indexed.Delete(badCat)
                    alreadyQueued = (st.inFlight = badCat)
                    for each qCat in st.queue
                        if qCat = badCat then alreadyQueued = true
                    end for
                    if not alreadyQueued then
                        st.queue.Unshift(badCat)
                        st.complete = false
                        m.searchIndexState.readyLogged = false
                        anyScheduled = true
                        print "[SEARCH][CHUNK_REBUILD] kind=" + kind + " category=" + badCat + " reason=scan_missing"
                    end if
                end if
            end for
        end if
    end for
    if anyScheduled then
        updateSearchIndexUiIndicator()
        scheduleSearchIndexTick()
    end if
end sub

sub logSearchIndexProgress()
    if m.searchIndexState = invalid or m.searchIndexState.warmed <> true then return
    sDone = m.searchIndexState.series.indexed.Count()
    sTotal = m.searchIndexState.series.total
    mDone = m.searchIndexState.movies.indexed.Count()
    mTotal = m.searchIndexState.movies.total
    elapsedMs = 0
    if m.searchIndexState.startedClock <> invalid then elapsedMs = m.searchIndexState.startedClock.TotalMilliseconds()
    print "[SEARCH][INDEX_PROGRESS] series=" + sDone.ToStr() + "/" + sTotal.ToStr() + " movies=" + mDone.ToStr() + "/" + mTotal.ToStr() + " elapsedMs=" + elapsedMs.ToStr()
    if m.searchIndexState.series.complete = true and m.searchIndexState.movies.complete = true and m.searchIndexState.readyLogged <> true then
        m.searchIndexState.readyLogged = true
        print "[SEARCH][INDEX_READY] series=" + sDone.ToStr() + "/" + sTotal.ToStr() + " movies=" + mDone.ToStr() + "/" + mTotal.ToStr() + " totalIndexMs=" + elapsedMs.ToStr()
        print "[SEARCH][INDEX_COMPLETE] series=" + sDone.ToStr() + " movies=" + mDone.ToStr() + " totalIndexMs=" + elapsedMs.ToStr()
    end if
end sub

sub updateSearchIndexUiIndicator()
    if m.searchScreen = invalid then return
    if m.activeSourceMode <> "xtream" or m.currentAccount.isAuthenticated <> true then
        m.searchScreen.indexUpdating = false
        m.searchScreen.indexProgressText = ""
        return
    end if
    if m.searchIndexState = invalid then
        m.searchScreen.indexUpdating = true
        m.searchScreen.indexProgressText = "Carregando índice do disco..."
        return
    end if
    updating = (m.searchIndexState.warmed <> true or m.searchIndexState.series.complete <> true or m.searchIndexState.movies.complete <> true)
    m.searchScreen.indexUpdating = updating
    if updating then
        m.searchScreen.indexProgressText = searchIndexProgressText(currentSearchFilterPriority())
    else
        m.searchScreen.indexProgressText = ""
    end if
end sub

function searchIndexPending(filter as string) as string
    if m.searchIndexState = invalid then return "series"
    if m.searchIndexState.warmed <> true then return "series"
    kinds = ["series", "movies"]
    if filter = "movie" then kinds = ["movies"]
    if filter = "series" then kinds = ["series"]
    if filter = "live" then return ""
    for each kind in kinds
        state = m.searchIndexState[kind]
        if not state.complete and m.searchIndexFailures[kind] <> true then return kind
    end for
    return ""
end function

function searchIndexProgressText(filter as string) as string
    if m.searchIndexState = invalid or m.searchIndexState.warmed <> true then return "Carregando índice do disco..."
    if searchIndexPending(filter) = "" then return ""
    sDone = m.searchIndexState.series.indexed.Count()
    sTotal = m.searchIndexState.series.total
    mDone = m.searchIndexState.movies.indexed.Count()
    mTotal = m.searchIndexState.movies.total
    sPending = (not m.searchIndexState.series.complete and sTotal > 0)
    mPending = (not m.searchIndexState.movies.complete and mTotal > 0)
    if filter = "movie" or (mPending and not sPending) then
        if m.searchIndexState.movies.inFlight = "all" then return "Indexando catálogo de filmes (" + mDone.ToStr() + "/" + mTotal.ToStr() + ")..."
        return "Indexando... " + mDone.ToStr() + "/" + mTotal.ToStr() + " categorias de filmes"
    else if filter = "series" or (sPending and not mPending) then
        if m.searchIndexState.series.inFlight = "all" then return "Indexando catálogo de séries (" + sDone.ToStr() + "/" + sTotal.ToStr() + ")..."
        return "Indexando... " + sDone.ToStr() + "/" + sTotal.ToStr() + " categorias de séries"
    else if mPending and sPending then
        return "Indexando... " + mDone.ToStr() + "/" + mTotal.ToStr() + " filmes • " + sDone.ToStr() + "/" + sTotal.ToStr() + " séries"
    end if
    return "Indexando catálogo..."
end function

function searchIndexFailed(filter as string) as boolean
    if type(m.searchIndexFailures)<>"roAssociativeArray" then return false
    if filter="live" then return false
    return ((filter="all" or filter="movie") and m.searchIndexFailures.movies=true) or ((filter="all" or filter="series") and m.searchIndexFailures.series=true)
end function

sub onGlobalSidebarBack()
    if m.activeView="section" and m.currentSectionKey="favorites" then onScreenNavigateBack()
end sub
