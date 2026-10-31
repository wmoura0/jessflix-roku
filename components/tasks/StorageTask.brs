' =============================================================================
' StorageTask.brs — Executor em Background para Persistência Local Roku
' Operações suportadas via requestPayload.op:
' - "bootstrap": Carrega fonte ativa (M3U ou Xtream), credenciais, escopo,
'                favoritos, progresso, listas M3U salvas e info do dispositivo.
' - "load_scope": Recarrega favoritos e progresso para um scopeKey específico.
' - "activate_m3u_scope": Define lista M3U como fonte ativa e carrega favoritos/progresso do escopo.
' - "save_credentials": Salva credenciais Xtream e carrega dados do escopo Xtream.
' - "clear_credentials": Remove credenciais e/ou listas M3U salvas.
' - "toggle_favorite": Alterna favorito no Registry e retorna lista atualizada.
' - "save_progress": Salva progresso de reprodução e retorna lista atualizada.
' - "clear_temp_cache": Limpa apenas arquivos temporários jf_* em tmp:/.
' =============================================================================
sub init()
    m.top.functionName = "executeStorageOperation"
end sub

sub executeStorageOperation()
    req = m.top.requestPayload
    if req = invalid or type(req) <> "roAssociativeArray" then
        req = { op: "bootstrap" }
    end if

    op = SafeToString(req.op, "bootstrap")
    scopeKey = SafeToString(req.scopeKey, "unconfigured_scope")
    print "[JESSFLIX_LOG][REGISTRY_READ] Executando StorageTask op=" + op

    if op = "bootstrap" then
        sourceCfg = LoadActiveSourceConfig()
        scopeKey = sourceCfg.scopeKey
        favs = LoadFavoritesList(scopeKey)
        cw = LoadContinueWatchingList(scopeKey)
        devInfo = GetSafeDeviceInfoSummary()

        hasCreds = (sourceCfg.credentials <> invalid and sourceCfg.credentials.hasCredentials = true)
        print "[JESSFLIX_LOG][CREDENTIALS_FOUND] bootstrap concluido mode=" + sourceCfg.activeSourceMode + " hasCreds=" + hasCreds.ToStr()

        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "bootstrap",
            hiddenCategories: LoadCategoryVisibility(scopeKey),
            isSuccess: true,
            activeSourceMode: sourceCfg.activeSourceMode,
            activeM3uUrl: sourceCfg.activeM3uUrl,
            activeM3uName: sourceCfg.activeM3uName,
            credentials: sourceCfg.credentials,
            scopeKey: scopeKey,
            favorites: favs,
            continueWatching: cw,
            playlists: sourceCfg.playlists,
            deviceInfo: devInfo
        }
        return
    else if op = "load_scope" then
        favs = LoadFavoritesList(scopeKey)
        cw = LoadContinueWatchingList(scopeKey)
        playlists = LoadSavedM3uPlaylists()
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "load_scope",
            hiddenCategories: LoadCategoryVisibility(scopeKey),
            isSuccess: true,
            scopeKey: scopeKey,
            favorites: favs,
            continueWatching: cw,
            playlists: playlists
        }
        return
    else if op = "activate_m3u_scope" then
        m3uUrl = NormalizeM3uUrl(SafeToString(req.m3uUrl, ""))
        m3uName = SafeToString(req.m3uName, "Minha Lista M3U")
        if m3uUrl <> "" then
            SaveActiveSourceConfig("m3u", m3uUrl, m3uName)
            scopeKey = BuildM3uScopeKey(m3uUrl)
        end if
        favs = LoadFavoritesList(scopeKey)
        cw = LoadContinueWatchingList(scopeKey)
        playlists = LoadSavedM3uPlaylists()
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "activate_m3u_scope",
            hiddenCategories: LoadCategoryVisibility(scopeKey),
            isSuccess: true,
            scopeKey: scopeKey,
            activeM3uUrl: m3uUrl,
            activeM3uName: m3uName,
            favorites: favs,
            continueWatching: cw,
            playlists: playlists
        }
        return
    else if op = "save_credentials" then
        srv = SafeToString(req.serverUrl, "")
        usr = SafeToString(req.username, "")
        pwd = SafeToString(req.password, "")
        remember = (req.remember <> false)
        if remember and srv <> "" and usr <> "" and pwd <> "" then
            SaveXtreamCredentials(srv, usr, pwd)
        end if
        if scopeKey = "" or scopeKey = "unconfigured_scope" or scopeKey = "demo_scope" then
            scopeKey = BuildAccountScopeKey(srv, usr)
        end if
        favs = LoadFavoritesList(scopeKey)
        cw = LoadContinueWatchingList(scopeKey)
        playlists = LoadSavedM3uPlaylists()
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "save_credentials",
            hiddenCategories: LoadCategoryVisibility(scopeKey),
            isSuccess: true,
            scopeKey: scopeKey,
            favorites: favs,
            continueWatching: cw,
            playlists: playlists
        }
        return
    else if op = "clear_credentials" then
        if req.clearXtream <> false then
            ClearXtreamCredentials()
        end if
        if req.clearM3u = true then
            ClearSavedM3uPlaylists()
        end if
        removedCount = 0
        if req.clearTempCache = true then
            removedCount = ClearTempSessionCacheOnly()
        end if
        sourceCfg = LoadActiveSourceConfig()
        favs = LoadFavoritesList(sourceCfg.scopeKey)
        cw = LoadContinueWatchingList(sourceCfg.scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "clear_credentials",
            hiddenCategories: LoadCategoryVisibility(sourceCfg.scopeKey),
            isSuccess: true,
            activeSourceMode: sourceCfg.activeSourceMode,
            activeM3uUrl: sourceCfg.activeM3uUrl,
            activeM3uName: sourceCfg.activeM3uName,
            scopeKey: sourceCfg.scopeKey,
            removedCount: removedCount,
            favorites: favs,
            continueWatching: cw,
            playlists: sourceCfg.playlists
        }
        return
    else if op = "toggle_favorite" then
        isAdded = false
        saved = false
        if req.item <> invalid then
            result = ToggleItemInFavoritesList(scopeKey, LoadFavoritesList(scopeKey), req.item)
            isAdded = result.isAdded
            saved = SaveFavoritesList(scopeKey, result.favorites)
        end if
        favs = LoadFavoritesList(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "toggle_favorite",
            isSuccess: saved,
            scopeKey: scopeKey,
            isAdded: isAdded,
            favorites: favs
        }
        return
    else if op = "save_progress" then
        posSecs = SafeToInt(req.positionSecs, 0)
        durSecs = SafeToInt(req.durationSecs, 0)
        saved = false
        if req.item <> invalid and durSecs > 0 and posSecs >= 10 then
            saved = SavePlaybackProgressItem(scopeKey, req.item, posSecs, durSecs)
        end if
        cw = LoadContinueWatchingList(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "save_progress",
            isSuccess: saved,
            scopeKey: scopeKey,
            continueWatching: cw
        }
        return
    else if op = "save_category_visibility" then
        saved = SaveCategoryVisibility(scopeKey, req.preferences)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0), op: op, scopeKey: scopeKey,
            isSuccess: saved, hiddenCategories: LoadCategoryVisibility(scopeKey)
        }
        return
    else if op = "clear_temp_cache" then
        removed = ClearTempSessionCacheOnly()
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "clear_temp_cache",
            isSuccess: true,
            removedCount: removed
        }
        return
    end if
end sub
