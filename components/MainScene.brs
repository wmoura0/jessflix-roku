' =============================================================================
' MainScene.brs — Controlador principal da cena, pilha de navegação entre telas,
' inicialização automática direto no catálogo, recepção LAN via InputListenerTask,
' substituição atômica de lista M3U/Xtream e integração assíncrona com Tasks.
' Nenhum acesso a roRegistrySection, roFileSystem ou roUrlTransfer ocorre na
' Render Thread.
' =============================================================================
sub init()
    m.top.backgroundURI = ""
    m.top.backgroundColor = "0x080A0FFF"

    ' Referências às Telas
    m.splashScreen = m.top.findNode("splashScreen")
    m.diagnosticOverlay = m.top.findNode("diagnosticOverlay")
    m.homeScreen = m.top.findNode("homeScreen")
    m.sectionScreen = m.top.findNode("sectionScreen")
    m.loginScreen = m.top.findNode("loginScreen")
    m.detailScreen = m.top.findNode("detailScreen")
    m.searchScreen = m.top.findNode("searchScreen")
    m.settingsScreen = m.top.findNode("settingsScreen")
    m.videoPlayerScreen = m.top.findNode("videoPlayerScreen")
    m.exitModalGroup = m.top.findNode("exitModalGroup")
    m.exitModalFocusCatcher = m.top.findNode("exitModalFocusCatcher")

    ' Referências às Tasks Assíncronas (Background Threads)
    m.storageTask = m.top.findNode("storageTask")
    m.xtreamTask = m.top.findNode("xtreamTask")
    m.m3uTask = m.top.findNode("m3uTask")
    m.inputTask = m.top.findNode("inputTask")
    m.xtreamWatchdog = m.top.findNode("xtreamWatchdog")
    m.xtreamWatchdog.observeField("fire", "onXtreamWatchdogFired")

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
    m.continueWatchingList = []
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

    m.sectionScreen.observeField("selectedItem", "onSectionItemSelected")
    m.sectionScreen.observeField("liveFocusRequest", "onLiveFocusRequest")
    m.videoPlayerScreen.observeField("previewStatus", "onLivePreviewStatus")
    m.sectionScreen.observeField("favoriteAction", "onFavoriteToggled")
    m.sectionScreen.observeField("categorySelected", "onSectionCategorySelected")
    m.sectionScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.loginScreen.observeField("loginAction", "onLoginActionTriggered")
    m.loginScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.detailScreen.observeField("playAction", "onDetailPlayTriggered")
    m.detailScreen.observeField("favoriteChanged", "onDetailFavoriteChanged")
    m.detailScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.searchScreen.observeField("selectedResult", "onSearchResultSelected")
    m.searchScreen.observeField("favoriteAction", "onSearchFavoriteToggled")
    m.searchScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.settingsScreen.observeField("settingsAction", "onSettingsActionTriggered")
    m.settingsScreen.observeField("navigateBack", "onScreenNavigateBack")

    m.videoPlayerScreen.observeField("progressReport", "onPlayerProgressReported")
    m.videoPlayerScreen.observeField("playerClosed", "onPlayerClosed")

    ' Observadores das Tasks Assíncronas
    m.storageTask.observeField("response", "onStorageTaskResponse")
    m.storageTask.observeField("state", "onStorageTaskStateChanged")
    m.xtreamTask.observeField("response", "onXtreamTaskResponse")
    m.xtreamTask.observeField("state", "onXtreamTaskStateChanged")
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
    refreshHomeDynamicData()
    if m.xtreamWatchdog <> invalid then m.xtreamWatchdog.control = "start"
    dispatchStorageAction({
        op: "bootstrap",
        scopeKey: m.scopeKey
    })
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

sub onStorageTaskResponse()
    resp = m.storageTask.response
    if resp = invalid or type(resp) <> "roAssociativeArray" then return
    if m.activeStorageToken <> invalid then
        if m.isStorageTaskBusy <> true then return
        if SafeToInt(resp.requestToken, 0) <> m.activeStorageToken then return
    end if
    m.isStorageTaskBusy = false

    op = SafeToString(resp.op, "")
    if op <> "bootstrap" and resp.scopeKey <> invalid then
        if SafeToString(resp.scopeKey, "") <> m.scopeKey then
            processNextStorageQueueItem()
            return
        end if
    end if
    if resp.favorites <> invalid and type(resp.favorites) = "roArray" then
        m.favoritesList = resp.favorites
    end if
    if resp.continueWatching <> invalid and type(resp.continueWatching) = "roArray" then
        m.continueWatchingList = resp.continueWatching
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

    if op = "bootstrap" then
        if m.xtreamWatchdog <> invalid then m.xtreamWatchdog.control = "stop"
        m.storageBootstrapped = true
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
        refreshHomeDynamicData()
        if m.startupTransitionDone then
            retryActiveCatalogLoad()
        else
            tryCompleteStartupTransition()
        end if
    else if op = "save_credentials" then
        print "[JESSFLIX_LOG][CREDENTIALS_SAVE_SUCCESS] Credenciais persistidas fisicamente no Flash Registry"
        if resp.scopeKey <> invalid and resp.scopeKey <> "" then
            m.scopeKey = SafeToString(resp.scopeKey, m.scopeKey)
        end if
        syncInMemoryPersistenceToScreens()
        refreshHomeDynamicData()
    else if op = "load_scope" or op = "activate_m3u_scope" or op = "clear_credentials" then
        if resp.scopeKey <> invalid and resp.scopeKey <> "" then
            m.scopeKey = SafeToString(resp.scopeKey, m.scopeKey)
        end if
        syncInMemoryPersistenceToScreens()
        refreshHomeDynamicData()
    else if op = "toggle_favorite" or op = "save_progress" then
        if op = "toggle_favorite" and resp.isSuccess <> true then
            print "[JESSFLIX_LOG][FAVORITES_SAVE_FAILED] Registry write/flush failed"
            m.settingsScreen.statusMessage = "Não foi possível salvar favorito: espaço do Registry indisponível."
            if m.diagnosticOverlay <> invalid then m.diagnosticOverlay.lastEventText = "Falha ao persistir favorito no Registry."
        end if
        syncInMemoryPersistenceToScreens()
        refreshHomeDynamicData()
    else if op = "clear_temp_cache" then
        removed = SafeToInt(resp.removedCount, 0)
        m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
        m.settingsScreen.statusMessage = "Cache temporário limpo (" + removed.ToStr() + " arquivo(s) removido(s)). Lista, credenciais e favoritos preservados!"
    end if
    processNextStorageQueueItem()
end sub

sub onSplashCompleted()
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
    m.navStack = []

    ' Se recebeu parâmetros via ECP /launch/dev na abertura, dispara o carregamento imediatamente na Home
    if m.pendingLaunchProvision <> invalid then
        prov = m.pendingLaunchProvision
        m.pendingLaunchProvision = invalid
        navigateToView("home", false)
        applyExternalProvisionPayload(prov)
        return
    end if

    if m.activeSourceMode = "m3u" and m.activeM3uUrl <> "" then
        m.isCatalogLoading = true
        m.catalogErrorMessage = ""
        m.loginScreen.hasActiveCatalog = true
        navigateToView("home", false)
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
    m.sectionScreen.favoriteItems = CatalogResolvePersonalItems(m.favoritesList, m.liveStreams, m.vodStreams, m.seriesList, m.liveCategories, m.vodCategories, m.seriesCategories)

    m.detailScreen.scopeKey = m.scopeKey
    m.detailScreen.favoriteItems = m.favoritesList
    m.detailScreen.continueWatchingItems = m.continueWatchingList

    m.videoPlayerScreen.scopeKey = m.scopeKey
    m.loginScreen.hasActiveCatalog = hasUsableCatalogOrSource()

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
    live = CatalogVisibleItems(m.liveStreams, m.liveCategories)
    movies = CatalogVisibleItems(m.vodStreams, m.vodCategories)
    series = CatalogVisibleItems(m.seriesList, m.seriesCategories)
    m.catalogViews = {
        live: live, movies: movies, series: series,
        recentMovies: CatalogRecentItems(movies),
        recentSeries: CatalogRecentItems(series),
        liveHighlights: CatalogPage(live, 0, 6)
    }
end sub

function buildHomeAccountSnapshot() as object
    displayPlName = m.activeM3uName
    if m.isCatalogLoading and m.activeSourceMode = "none" and m.pendingM3uName <> "" then
        displayPlName = m.pendingM3uName
    end if
    return {
        bootstrapState: m.bootstrapState,
        activeSourceMode: m.activeSourceMode,
        isDemoMode: false,
        isLoading: m.isCatalogLoading,
        errorMessage: m.catalogErrorMessage,
        playlistName: displayPlName,
        playlistUrl: SanitizeUrl(m.activeM3uUrl),
        isAuthenticated: (m.currentAccount.isAuthenticated = true),
        username: SafeToString(m.currentAccount.username, ""),
        serverUrl: SanitizeUrl(SafeToString(m.currentAccount.serverUrl, "")),
        liveCount: m.catalogViews.live.Count(),
        vodCount: m.catalogViews.movies.Count(),
        seriesCount: m.catalogViews.series.Count(),
        favoritesCount: m.favoritesList.Count(),
        scopeKey: m.scopeKey
    }
end function

sub updateBootstrapState()
    if not m.storageBootstrapped then
        m.bootstrapState = "RESTORING_CREDENTIALS"
        return
    end if
    count = m.catalogViews.live.Count() + m.catalogViews.movies.Count() + m.catalogViews.series.Count()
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
    else if count > 0 then
        m.bootstrapState = "READY"
        if failed then m.bootstrapState = "PARTIAL_READY"
        print "[JESSFLIX_LOG][CATALOG_READY] state=" + m.bootstrapState + " liveCategories=" + CatalogCategoryCount(m.liveCategories).ToStr() + " liveItems=" + m.liveStreams.Count().ToStr() + " vodCategories=" + CatalogCategoryCount(m.vodCategories).ToStr() + " vodItems=" + m.vodStreams.Count().ToStr() + " seriesCategories=" + CatalogCategoryCount(m.seriesCategories).ToStr() + " seriesItems=" + m.seriesList.Count().ToStr()
    else
        m.bootstrapState = "ERROR"
    end if
end sub

sub refreshHomeDynamicData()
    ensureCatalogViews()
    updateBootstrapState()
    if m.activeView = "search" then m.searchScreen.searchableItems = buildUnifiedSearchIndex()
    m.homeScreen.accountInfo = buildHomeAccountSnapshot()
    m.homeScreen.continueWatchingItems = []
    m.homeScreen.favoriteItems = []

    moviesRow = m.catalogViews.recentMovies
    seriesRow = m.catalogViews.recentSeries
    liveRow = m.catalogViews.liveHighlights

    m.homeScreen.recentMovies = moviesRow
    m.homeScreen.recentSeries = seriesRow
    m.homeScreen.liveHighlights = liveRow
    print "[JESSFLIX_LOG][HOME_PUBLISHED] source=" + m.activeSourceMode + " loading=" + m.isCatalogLoading.ToStr() + " live=" + m.liveStreams.Count().ToStr() + " vod=" + m.vodStreams.Count().ToStr() + " series=" + m.seriesList.Count().ToStr()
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
sub hideAllScreens()
    m.splashScreen.visible = false
    m.diagnosticOverlay.visible = false
    m.homeScreen.visible = false
    m.sectionScreen.visible = false
    m.loginScreen.visible = false
    m.detailScreen.visible = false
    m.searchScreen.visible = false
    m.settingsScreen.visible = false
    m.videoPlayerScreen.visible = false
end sub

sub navigateToView(viewName as string, pushCurrent = true as boolean)
    if pushCurrent and m.activeView <> "splash" and m.activeView <> viewName then
        m.navStack.Push(m.activeView)
    end if

    if m.videoPlayerScreen.previewMode = true and viewName <> "player" then
        m.videoPlayerScreen.callFunc("stopPlayback")
        m.videoPlayerScreen.previewMode = false
    end if
    hideAllScreens()
    m.activeView = viewName

    if viewName = "home" then
        refreshHomeDynamicData()
        m.homeScreen.visible = true
        m.homeScreen.callFunc("restoreFocus")
    else if viewName = "section" then
        m.sectionScreen.scopeKey = m.scopeKey
        m.sectionScreen.favoriteItems = CatalogResolvePersonalItems(m.favoritesList, m.liveStreams, m.vodStreams, m.seriesList, m.liveCategories, m.vodCategories, m.seriesCategories)
        m.sectionScreen.visible = true
        m.sectionScreen.callFunc("restoreFocus")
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
        m.detailScreen.setFocus(true)
    else if viewName = "search" then
        m.searchScreen.searchableItems = buildUnifiedSearchIndex()
        m.searchScreen.visible = true
        m.searchScreen.callFunc("restoreSearchLeafFocus")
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
    end if
end sub

sub onScreenNavigateBack()
    if m.navStack.Count() > 0 then
        prevView = m.navStack.Pop()
        navigateToView(prevView, false)
    else
        navigateToView("home", false)
    end if
end sub

sub onDiagnosticActionSelected()
    act = m.diagnosticOverlay.actionSelected
    if act = "open_home_offline" or act = "close_diagnostic" then
        navigateToView("home", false)
    else if act = "open_settings" then
        navigateToView("settings", true)
    end if
end sub

sub onPlayerProgressReported()
    rep = m.videoPlayerScreen.progressReport
    if rep = invalid or type(rep) <> "roAssociativeArray" then return

    posSecs = SafeToInt(rep.positionSecs, 0)
    durSecs = SafeToInt(rep.durationSecs, 0)
    mediaItem = rep.item
    if mediaItem = invalid or durSecs <= 0 or posSecs < 10 then return

    m.continueWatchingList = UpsertItemInProgressList(m.continueWatchingList, mediaItem, posSecs, durSecs)
    m.detailScreen.continueWatchingItems = m.continueWatchingList
    m.homeScreen.continueWatchingItems = []

    dispatchStorageAction({
        op: "save_progress",
        scopeKey: m.scopeKey,
        item: mediaItem,
        positionSecs: posSecs,
        durationSecs: durSecs
    })
end sub

sub onPlayerClosed()
    if m.videoPlayerScreen.playerClosed = true then
        refreshHomeDynamicData()
        if m.detailScreen.itemData <> invalid then
            m.detailScreen.continueWatchingItems = m.continueWatchingList
            m.detailScreen.itemData = m.detailScreen.itemData
        end if
        onScreenNavigateBack()
    end if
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
            openCatalogSection(sec, SafeToString(action.title, "Catálogo"))
        end if
    else if aType = "open_item" then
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

function buildSectionPayload(secKey as string, secTitle as string) as object
    ensureCatalogViews()
    if secKey = "playlists" then
        secKey = "favorites"
        secTitle = "Minha Lista"
    end if
    secData = {
        scopeKey: m.scopeKey,
        section: secKey,
        title: secTitle,
        subtitle: "",
        isDemoMode: false,
        isLoading: m.isCatalogLoading,
        errorMessage: m.catalogErrorMessage,
        categories: [],
        items: []
    }

    sourcePrefix = "Lista M3U"
    if m.activeSourceMode = "xtream" then
        sourcePrefix = "Catálogo Ativo"
    end if

    if secKey = "live" then
        secData.categories = CatalogVisibleCategories(m.liveCategories)
        secData.items = m.catalogViews.live
        if m.isCatalogLoading and m.liveStreams.Count() = 0 then
            secData.subtitle = "Sincronizando canais ao vivo da sua lista..."
        else if m.catalogErrorMessage <> "" and m.liveStreams.Count() = 0 then
            secData.subtitle = "Falha ao carregar canais: " + SanitizeErrorMessage(m.catalogErrorMessage)
        else if m.liveStreams.Count() > 0 then
            secData.subtitle = sourcePrefix + " • " + m.liveStreams.Count().ToStr() + " canais ao vivo"
        else
            secData.subtitle = "Nenhum canal ao vivo carregado no momento"
        end if
    else if secKey = "movies" then
        secData.categories = CatalogVisibleCategories(m.vodCategories)
        secData.items = m.catalogViews.movies
        if m.isCatalogLoading and m.vodStreams.Count() = 0 then
            secData.subtitle = "Sincronizando filmes sob demanda..."
        else if m.catalogErrorMessage <> "" and m.vodStreams.Count() = 0 then
            secData.subtitle = "Falha ao carregar filmes: " + SanitizeErrorMessage(m.catalogErrorMessage)
        else if m.vodStreams.Count() > 0 then
            secData.subtitle = sourcePrefix + " • " + m.vodStreams.Count().ToStr() + " filmes sob demanda"
        else
            secData.subtitle = "Nenhum filme carregado no momento"
        end if
    else if secKey = "series" then
        secData.categories = CatalogVisibleCategories(m.seriesCategories)
        secData.items = m.catalogViews.series
        if m.isCatalogLoading and m.seriesList.Count() = 0 then
            secData.subtitle = "Organizando séries, temporadas e episódios..."
        else if m.catalogErrorMessage <> "" and m.seriesList.Count() = 0 then
            secData.subtitle = "Falha ao carregar séries: " + SanitizeErrorMessage(m.catalogErrorMessage)
        else if m.seriesList.Count() > 0 then
            secData.subtitle = sourcePrefix + " • " + m.seriesList.Count().ToStr() + " séries organizadas"
        else
            secData.subtitle = "Nenhuma série carregada no momento"
        end if
    else if secKey = "favorites" then
        secData.categories = [
            { id: "all", name: "Todos os Favoritos" },
            { id: "Canais", name: "Canais" },
            { id: "Filmes", name: "Filmes" },
            { id: "Séries", name: "Séries" }
        ]
        secData.items = CatalogResolvePersonalItems(m.favoritesList, m.liveStreams, m.vodStreams, m.seriesList, m.liveCategories, m.vodCategories, m.seriesCategories)
        if m.favoritesList.Count() > 0 then
            secData.subtitle = m.favoritesList.Count().ToStr() + " favorito(s) salvo(s) neste aparelho"
        else
            secData.subtitle = "Use a tecla [*] no controle remoto para favoritar qualquer canal, filme ou série"
        end if

    end if

    rawCount = 0
    if secKey = "live" then rawCount = m.liveStreams.Count()
    if secKey = "movies" then rawCount = m.vodStreams.Count()
    if secKey = "series" then rawCount = m.seriesList.Count()
    if rawCount > 0 then secData.subtitle = secData.items.Count().ToStr() + " disponíveis • " + rawCount.ToStr() + " recebidos da fonte"
    return secData
end function

sub openCatalogSection(secKey as string, secTitle as string)
    m.currentSectionKey = secKey
    m.currentSectionTitle = secTitle
    m.sectionScreen.scopeKey = m.scopeKey
    m.sectionScreen.favoriteItems = CatalogResolvePersonalItems(m.favoritesList, m.liveStreams, m.vodStreams, m.seriesList, m.liveCategories, m.vodCategories, m.seriesCategories)
    m.sectionScreen.sectionData = buildSectionPayload(secKey, secTitle)
    navigateToView("section", true)
end sub

sub refreshOpenSectionIfVisible()
    if m.activeView = "section" then
        m.sectionScreen.scopeKey = m.scopeKey
        m.sectionScreen.favoriteItems = CatalogResolvePersonalItems(m.favoritesList, m.liveStreams, m.vodStreams, m.seriesList, m.liveCategories, m.vodCategories, m.seriesCategories)
        m.sectionScreen.sectionData = buildSectionPayload(m.currentSectionKey, m.currentSectionTitle)
    end if
end sub

' =============================================================================
' ABERTURA DE ITEM DE MÍDIA (CANAL AO VIVO, FILME OU SÉRIE)
' =============================================================================
sub onSectionItemSelected()
    item = m.sectionScreen.selectedItem
    if item = invalid then return
    openMediaItem(item)
end sub

sub onLiveFocusRequest()
    request = m.sectionScreen.liveFocusRequest
    if request = invalid or m.activeView <> "section" or m.currentSectionKey <> "live" then return
    item = request.item
    if item = invalid then return
    if request.refreshOnly <> true then openMediaItem(item, true)
    if m.activeSourceMode <> "xtream" or not m.currentAccount.isAuthenticated then return
    pending = []
    for each op in m.xtreamQueue
        if op.reqType <> "short_epg" then pending.Push(op)
    end for
    m.xtreamQueue = pending
    streamId = SafeToInt(item.streamId, SafeToInt(item.id, 0))
    if streamId > 0 then queueXtreamRequest("short_epg", "all", streamId, true)
end sub

sub onLivePreviewStatus()
    if m.activeView = "section" then m.sectionScreen.previewStatus = m.videoPlayerScreen.previewStatus
end sub

sub onSearchResultSelected()
    item = m.searchScreen.selectedResult
    if item = invalid then return
    openMediaItem(item)
end sub

function findHydratedSeriesItem(item as object) as object
    if item = invalid then return invalid
    if item.seasons <> invalid and type(item.seasons) = "roArray" and item.seasons.Count() > 0 and item.episodesBySeason <> invalid then
        return item
    end if

    targetId = SafeToString(item.id, "")
    targetSeriesId = SafeToString(item.seriesId, "")
    targetTitle = LCase(SafeToString(item.title, "").Trim())

    for each sr in m.seriesList
        srId = SafeToString(sr.id, "")
        srSeriesId = SafeToString(sr.seriesId, "")
        if (targetId <> "" and (srId = targetId or srSeriesId = targetId)) or (targetSeriesId <> "" and (srId = targetSeriesId or srSeriesId = targetSeriesId)) then
            return sr
        end if
        if targetTitle <> "" and LCase(SafeToString(sr.title, "").Trim()) = targetTitle then
            return sr
        end if
    end for

    return item
end function

sub openMediaItem(item as object, asPreview = false as boolean)
    if item = invalid then return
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
        end if
        return
    end if

    normType = NormalizeMediaTypeKey(cType)

    ' Canais de TV ao vivo abrem diretamente no VideoPlayerScreen
    if normType = "live" then
        existing = m.videoPlayerScreen.playbackRequest
        status = m.videoPlayerScreen.previewStatus
        samePreview = false
        if m.videoPlayerScreen.previewMode and existing <> invalid and status <> invalid then
            samePreview = (SafeToString(existing.id, "") = SafeToString(item.id, "") and (status.state = "playing" or status.state = "buffering"))
        end if
        if samePreview then
            if not asPreview then
                m.videoPlayerScreen.previewMode = false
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
                candidates = BuildRokuLiveStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, sId, SafeToString(item.directSource, ""))
            end if
        end if
        if candidates.Count() = 0 and item.streamUrl <> invalid and item.streamUrl <> "" then
            candidates = BuildM3uPlaybackCandidates(SafeToString(item.streamUrl, ""), SafeToString(item.streamFormat, "hls"), true)
        end if

        m.videoPlayerScreen.scopeKey = m.scopeKey
        m.videoPlayerScreen.previewMode = asPreview
        m.videoPlayerScreen.playbackRequest = {
            id: SafeToString(item.id, "live_0"),
            title: SafeToString(item.title, "TV ao vivo"),
            subtitle: SafeToString(item.subtitle, ""),
            itemType: "live",
            contentType: "live",
            iconUrl: SafeToString(item.iconUrl, ""),
            groupTitle: SafeToString(item.groupTitle, SafeToString(item.category, "")),
            streamUrl: SafeToString(item.streamUrl, ""),
            streamFormat: SafeToString(item.streamFormat, "hls"),
            candidates: candidates,
            initialPositionSecs: 0,
            isDemo: false
        }
        if asPreview then
            m.videoPlayerScreen.visible = true
        else
            navigateToView("player", true)
        end if
        return
    end if

    resolvedItem = item
    if normType = "series" then
        resolvedItem = findHydratedSeriesItem(item)
    end if

    m.detailScreen.scopeKey = m.scopeKey
    m.detailScreen.favoriteItems = m.favoritesList
    m.detailScreen.continueWatchingItems = m.continueWatchingList
    m.detailScreen.itemData = resolvedItem
    navigateToView("detail", true)

    if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" then
        if normType = "series" then
            sId = SafeToInt(resolvedItem.seriesId, SafeToInt(resolvedItem.id, 0))
            if sId > 0 then
                triggerXtreamRequest("series_info", "all", sId, false)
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
    m.videoPlayerScreen.previewMode = false
    playReq = m.detailScreen.playAction
    if playReq = invalid then return

    cType = SafeToString(playReq.itemType, SafeToString(playReq.contentType, "movie"))
    ext = SafeToString(playReq.containerExtension, "mp4")
    fmt = SafeToString(playReq.streamFormat, ext)
    targetStreamId = SafeToInt(playReq.streamId, SafeToInt(playReq.id, 0))
    rawPlayUrl = SafeToString(playReq.streamUrl, "")

    candidates = []
    if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" and targetStreamId > 0 then
        if NormalizeMediaTypeKey(cType) = "series" then
            directSrc = ""
            if playReq.episode <> invalid then directSrc = SafeToString(playReq.episode.directSource, "")
            candidates = BuildRokuSeriesStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, targetStreamId, ext, directSrc)
        else
            candidates = BuildRokuVodStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, targetStreamId, ext)
        end if
    end if

    if candidates.Count() = 0 and rawPlayUrl <> "" then
        candidates = BuildM3uPlaybackCandidates(rawPlayUrl, fmt, false)
    end if

    nextEp = playReq.nextEpisode
    if nextEp <> invalid then
        if m.activeSourceMode = "xtream" and m.currentAccount.isAuthenticated = true and m.currentAccount.serverUrl <> "" then
            nextEpId = SafeToInt(nextEp.id, 0)
            nextExt = SafeToString(nextEp.containerExtension, "mp4")
            if nextEpId > 0 then
                nextEp.candidates = BuildRokuSeriesStreamCandidates(m.currentAccount.serverUrl, m.currentAccount.username, m.currentAccount.password, nextEpId, nextExt, SafeToString(nextEp.directSource, ""))
            end if
        else if nextEp.streamUrl <> invalid and SafeToString(nextEp.streamUrl, "") <> "" then
            nextFmt = SafeToString(nextEp.streamFormat, SafeToString(nextEp.containerExtension, "mp4"))
            nextEp.candidates = BuildM3uPlaybackCandidates(SafeToString(nextEp.streamUrl, ""), nextFmt, false)
        end if
    end if

    m.videoPlayerScreen.scopeKey = m.scopeKey
    m.videoPlayerScreen.playbackRequest = {
        id: SafeToString(playReq.id, "0"),
        seriesId: SafeToString(playReq.seriesId, ""),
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
        nextEpisode: nextEp,
        isDemo: false
    }
    navigateToView("player", true)
end sub

sub handleToggleFavoriteInMemoryAndPersist(itemObj as object)
    if itemObj = invalid then return
    res = ToggleItemInFavoritesList(m.scopeKey, m.favoritesList, itemObj)
    m.favoritesList = res.favorites
    syncInMemoryPersistenceToScreens()
    refreshHomeDynamicData()

    dispatchStorageAction({
        op: "toggle_favorite",
        scopeKey: m.scopeKey,
        item: itemObj
    })
end sub

sub onDetailFavoriteChanged()
    if m.detailScreen.itemData <> invalid then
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
    m.catalogViews = invalid
    m.xtreamPipelineActive = false
    m.xtreamQueue = []
    if m.activeXtreamOp <> invalid then m.activeXtreamOp.obsolete = true
    m.activeM3uToken = nextM3uToken()
    m.m3uTask.control = "STOP"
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
    m.continueWatchingList = []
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

    ' Evita duplicação se já estiver na fila pendente
    for each pending in m.xtreamQueue
        if pending.reqType = reqType and pending.catId = catId and pending.targetId = targetId then
            return
        end if
    end for

    ' Evita duplicação se já for a operação ativa em execução
    if m.activeXtreamOp <> invalid and m.activeXtreamOp.reqType = reqType and m.activeXtreamOp.catId = catId and m.activeXtreamOp.targetId = targetId then
        return
    end if

    op = {
        reqType: reqType,
        catId: catId,
        targetId: targetId,
        forceRefresh: forceRefresh
    }
    m.xtreamQueue.Push(op)
    if reqType = "auth" then m.xtreamPipelineActive = true
    processNextXtreamQueueItem()
end sub

sub processNextXtreamQueueItem()
    if m.isXtreamTaskBusy then return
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

    op = m.xtreamQueue.Shift()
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
    m.xtreamTask.requestType = op.reqType
    credentials = m.currentAccount
    if op.credentials <> invalid then credentials = op.credentials
    m.xtreamTask.serverUrl = credentials.serverUrl
    m.xtreamTask.username = credentials.username
    m.xtreamTask.password = credentials.password
    m.xtreamTask.categoryId = op.catId
    m.xtreamTask.targetId = op.targetId
    m.xtreamTask.forceRefresh = op.forceRefresh
    print "[JESSFLIX_LOG][XTREAM_REQUEST_DISPATCHED] requestId=" + token.ToStr() + " type=" + op.reqType
    refreshHomeDynamicData()
    if m.xtreamWatchdog <> invalid then
        m.xtreamOperationClock = CreateObject("roTimespan")
        m.xtreamOperationClock.Mark()
        m.xtreamWatchdog.control = "start"
    end if
    m.xtreamTask.control = "RUN"
end sub

sub onXtreamWatchdogFired()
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
    processNextXtreamQueueItem()
end sub

sub triggerXtreamRequest(reqType as string, catId = "all" as string, targetId = 0 as integer, forceRefresh = false as boolean)
    queueXtreamRequest(reqType, catId, targetId, forceRefresh)
end sub

sub onXtreamTaskResponse()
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
    if activeOp.obsolete = true then
        processNextXtreamQueueItem()
        return
    end if

    reqType = SafeToString(resp.requestType, "auth")
    if resp.isSuccess = true and (Instr(1, reqType, "_categories") > 0 or reqType = "live_streams" or reqType = "vod_streams" or reqType = "series_list") then m.catalogViews = invalid
    print "[JESSFLIX_LOG][XTREAM_RESPONSE_ACCEPTED] requestId=" + respToken.ToStr() + " type=" + reqType + " success=" + (resp.isSuccess = true).ToStr()
    if m.syncOutcomes = invalid then m.syncOutcomes = {}
    if reqType = "auth" or Instr(1, reqType, "_categories") > 0 or reqType = "live_streams" or reqType = "vod_streams" or reqType = "series_list" then
        m.syncOutcomes[reqType] = (resp.isSuccess = true)
    end if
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

    if resp.isSuccess <> true then
        errMsg = SanitizeErrorMessage(SafeToString(resp.message, "Falha de comunicação com o servidor Xtream."))
        print "[JESSFLIX_LOG][" + UCase(reqType) + "_ERROR] HTTP " + httpCode.ToStr() + " - " + errMsg
        if m.diagnosticOverlay <> invalid then
            if reqType = "auth" then m.diagnosticOverlay.authStatus = "FALHA"
            m.diagnosticOverlay.lastEventText = "Falha em " + reqType + ": " + errMsg
        end if

        if reqType = "short_epg" then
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

        refreshHomeDynamicData()
        refreshOpenSectionIfVisible()
        if m.activeView = "login" then
            m.loginScreen.statusIsError = true
            m.loginScreen.statusMessage = errMsg
        else if m.activeView = "settings" then
            m.settingsScreen.statusMessage = "Falha na sincronização: " + errMsg
        end if

        processNextXtreamQueueItem()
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

            newScope = BuildAccountScopeKey(srvUrl, usr)
            if newScope <> m.scopeKey then
                m.catalogViews = invalid
                m.liveStreams = []
                m.vodStreams = []
                m.seriesList = []
                m.liveCategories = []
                m.vodCategories = []
                m.seriesCategories = []
                m.favoritesList = []
                m.continueWatchingList = []
                m.xtreamCategoryCache = {}
                m.xtreamCategoryCacheOrder = []
            end if
            m.scopeKey = newScope
            acc.scopeKey = m.scopeKey
            acc.password = pwd
            acc.isAuthenticated = true
            m.currentAccount = acc
            m.activeSourceMode = "xtream"
            m.isCatalogLoading = true
            m.catalogErrorMessage = ""

            m.loginScreen.hasActiveCatalog = true
            m.loginScreen.statusIsError = false
            m.loginScreen.statusMessage = "Autenticado com sucesso! Sincronizando catálogo..."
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
            end if

            ' Enfileira as 6 requisições iniciais de forma independente.
            ' Uma falha em canais NÃO impede que filmes e séries executem.
            queueXtreamRequest("live_categories", "all", 0, true)
            queueXtreamRequest("vod_categories", "all", 0, true)
            queueXtreamRequest("series_categories", "all", 0, true)
            queueXtreamRequest("live_streams", "all", 0, true)
            queueXtreamRequest("vod_streams", "all", 0, true)
            queueXtreamRequest("series_list", "all", 0, true)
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
        refreshHomeDynamicData()
        refreshOpenSectionIfVisible()
    else if reqType = "live_streams" then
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
            m.liveStreams = streamItems
            print "[JESSFLIX_LOG][LIVE_SYNC_COMPLETE] type=live_streams count=" + m.liveStreams.Count().ToStr()
            print "[JESSFLIX_LOG][LIVE_STREAMS_SUCCESS] HTTP " + httpCode.ToStr() + " - " + m.liveStreams.Count().ToStr() + " canais armazenados"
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
        print "[JESSFLIX_LOG][VOD_CATEGORIES_SUCCESS] HTTP " + httpCode.ToStr() + " - " + vodCatCount.ToStr() + " categorias VOD interpretadas"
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
        print "[JESSFLIX_LOG][SERIES_CATEGORIES_SUCCESS] HTTP " + httpCode.ToStr() + " - " + serCatCount.ToStr() + " categorias de séries interpretadas"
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
            refreshHomeDynamicData()
            refreshOpenSectionIfVisible()
        end if
    else if reqType = "short_epg" then
        if m.activeView = "section" and m.currentSectionKey = "live" then
            m.sectionScreen.epgData = {id: activeOp.targetId.ToStr(), epg: resp.epg}
        end if
    else if reqType = "vod_info" and resp.vodInfo <> invalid and m.activeView = "detail" then
        m.detailScreen.detailedInfo = resp.vodInfo
    else if reqType = "series_info" and resp.seriesInfo <> invalid and m.activeView = "detail" then
        m.detailScreen.detailedInfo = resp.seriesInfo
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
    if sel = invalid then return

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
    m.catalogViews = invalid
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
        m.continueWatchingList = resp.continueWatching
    end if

    totalEntries = SafeToInt(resp.channelCount, m.liveStreams.Count() + m.vodStreams.Count())
    m.lastHttpStatus = "HTTP " + httpCode.ToStr() + " OK (M3U: " + totalEntries.ToStr() + " entradas)"

    m.loginScreen.hasActiveCatalog = true
    m.loginScreen.statusIsError = false
    m.loginScreen.statusMessage = SafeToString(resp.message, "Lista M3U carregada com sucesso!")

    syncInMemoryPersistenceToScreens()
    refreshHomeDynamicData()
    refreshOpenSectionIfVisible()

    if m.activeView = "login" then
        m.navStack = []
        navigateToView("home", false)
    else if m.activeView = "settings" then
        m.settingsScreen.accountSummary = buildSettingsStateSnapshot()
        m.settingsScreen.statusMessage = SafeToString(resp.message, "Lista M3U atualizada com sucesso!")
    end if
end sub

' =============================================================================
' PESQUISA GLOBAL E CONFIGURAÇÕES / DIAGNÓSTICO SEGURO
' =============================================================================
function buildUnifiedSearchIndex() as object
    ensureCatalogViews()
    results = []
    seenIds = {}
    pools = [m.catalogViews.live, m.catalogViews.movies, m.catalogViews.series]
    for each pool in pools
        for each item in pool
            key = NormalizeMediaTypeKey(SafeToString(item.itemType, "live")) + ":" + SafeToString(item.id, "")
            if not seenIds.DoesExist(key) then
                seenIds[key] = true
                results.Push(item)
            end if
        end for
    end for
    return results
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
        usrStr = SafeToString(m.currentAccount.username, "Autenticado")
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
        liveCount: m.liveStreams.Count(),
        vodCount: m.vodStreams.Count(),
        seriesCount: m.seriesList.Count(),
        deviceModel: SafeToString(m.deviceInfoSummary.modelName, "Roku TV"),
        osVersion: SafeToString(m.deviceInfoSummary.osVersion, "12.0"),
        localIp: SafeToString(m.deviceInfoSummary.localIp, ""),
        lastHttpStatus: m.lastHttpStatus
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
        m.exitCancelBorder.color = "0x00E5FFFF"
        m.exitCancelBg.color = "0x18314CFF"
        m.exitCancelLabel.color = "0xFFFFFFFF"

        m.exitConfirmBorder.color = "0x171D27FF"
        m.exitConfirmBg.color = "0x2B161EFF"
        m.exitConfirmLabel.color = "0xEF5350FF"

        if m.btnExitCancel <> invalid then m.btnExitCancel.setFocus(true)
    else
        m.exitCancelBorder.color = "0x171D27FF"
        m.exitCancelBg.color = "0x10151EFF"
        m.exitCancelLabel.color = "0xA0A9B7FF"

        m.exitConfirmBorder.color = "0x00E5FFFF"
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
        else
            navigateToView("diagnostic", true)
        end if
        return true
    end if

    if key = "back" then
        if m.activeView = "diagnostic" then
            navigateToView("home", false)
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
