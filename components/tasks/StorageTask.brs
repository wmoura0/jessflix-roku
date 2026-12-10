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
        bootTimer = PerfStart()
        print "[BOOT] Bootstrap started"
        print "[BOOT] Registry read started"
        sourceCfg = LoadActiveSourceConfig()
        scopeKey = sourceCfg.scopeKey
        favs = LoadFavoritesList(scopeKey)
        cw = LoadContinueWatchingList(scopeKey)
        devInfo = GetSafeDeviceInfoSummary()
        MigrateRegistryToV2(scopeKey)
        profiles = LoadProfilesList(scopeKey)
        playbackPrefs = LoadPlaybackPreferences(scopeKey)
        blockedCats = LoadBlockedCategories(scopeKey)
        hasPin = HasParentalPin(scopeKey)
        hiddenCats = LoadCategoryVisibility(scopeKey)
        liveFmtMem = loadLiveFormatMemFromDisk()

        hasCreds = (sourceCfg.credentials <> invalid and sourceCfg.credentials.hasCredentials = true)
        print "[BOOT] Registry read finished durationMs=" + bootTimer.TotalMilliseconds().ToStr()
        print "[JESSFLIX_LOG][CREDENTIALS_FOUND] bootstrap concluido mode=" + sourceCfg.activeSourceMode + " hasCreds=" + hasCreds.ToStr()

        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "bootstrap",
            hiddenCategories: hiddenCats,
            isSuccess: true,
            activeSourceMode: sourceCfg.activeSourceMode,
            activeM3uUrl: sourceCfg.activeM3uUrl,
            activeM3uName: sourceCfg.activeM3uName,
            credentials: sourceCfg.credentials,
            scopeKey: scopeKey,
            favorites: favs,
            continueWatching: cw,
            playlists: sourceCfg.playlists,
            deviceInfo: devInfo,
            profiles: profiles,
            playbackPreferences: playbackPrefs,
            blockedCategories: blockedCats,
            hasParentalPin: hasPin,
            cloudSyncState: CloudSyncBuildSafeStatusSummary(LoadCloudSyncConfig(), LoadCloudSyncPendingQueue(scopeKey).Count()),
            liveFormatMem: liveFmtMem,
            schemaVersion: 2
        }
        print "[BOOT] Bootstrap response published isSuccess=true"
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
            playlists: playlists,
            cloudSyncState: CloudSyncBuildSafeStatusSummary(LoadCloudSyncConfig(), LoadCloudSyncPendingQueue(scopeKey).Count())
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
        extraOpts = req.extraOpts
        allowZero = (extraOpts <> invalid and type(extraOpts) = "roAssociativeArray" and (extraOpts.allowZero = true or extraOpts.isManualReset = true))
        saved = false
        if req.item <> invalid and ((durSecs > 0 and posSecs >= 10) or allowZero) then
            saved = SavePlaybackProgressItem(scopeKey, req.item, posSecs, durSecs, extraOpts)
            if saved then
                syncCfg = LoadCloudSyncConfig()
                if syncCfg.enabled = true then
                    dtNow = CreateObject("roDateTime")
                    EnqueueCloudSyncPending(scopeKey, BuildCanonicalProgressKey(req.item), "upsert", cdbl(dtNow.AsSeconds()) * 1000.0#)
                end if
            end if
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
    else if op = "manual_reset_progress" then
        resetAtMs = SafeToLongMs(req.resetAtMs, 0.0#)
        cw = RecordManualResetProgress(scopeKey, req.item, resetAtMs)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "manual_reset_progress",
            isSuccess: true,
            scopeKey: scopeKey,
            continueWatching: cw,
            cloudSyncState: CloudSyncBuildSafeStatusSummary(LoadCloudSyncConfig(), LoadCloudSyncPendingQueue(scopeKey).Count())
        }
        return
    else if op = "apply_cloud_sync" then
        mergedInput = req.mergedList
        applied = false
        if type(mergedInput) = "roArray" then
            applied = ApplyMergedProgressList(scopeKey, mergedInput)
        end if
        if type(req.effectiveManualResets) = "roAssociativeArray" then
            SaveManualResetsMap(scopeKey, req.effectiveManualResets)
        end if
        if req.clearPending = true then SaveCloudSyncPendingQueue(scopeKey, [])
        cw = LoadContinueWatchingList(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "apply_cloud_sync",
            isSuccess: applied,
            scopeKey: scopeKey,
            continueWatching: cw,
            cloudSyncState: CloudSyncBuildSafeStatusSummary(LoadCloudSyncConfig(), LoadCloudSyncPendingQueue(scopeKey).Count())
        }
        return
    else if op = "delete_progress" then
        delId = SafeToString(req.itemId, "")
        delType = SafeToString(req.itemType, "")
        delSeriesId = SafeToString(req.seriesId, "")
        if req.item <> invalid and type(req.item) = "roAssociativeArray" then
            if delId = "" then delId = SafeToString(req.item.id, "")
            if delType = "" then delType = SafeToString(req.item.itemType, SafeToString(req.item.contentType, "movie"))
            if delSeriesId = "" then delSeriesId = SafeToString(req.item.seriesId, "")
            if delSeriesId = "" and req.item.parentItem <> invalid then
                delSeriesId = SafeToString(req.item.parentItem.seriesId, SafeToString(req.item.parentItem.id, ""))
            end if
        end if
        if delType = "" then delType = "movie"
        deleted = DeletePlaybackProgressItem(scopeKey, delId, delType, delSeriesId)
        if req.item <> invalid and type(req.item) = "roAssociativeArray" then
            resetAtMs = SafeToLongMs(req.resetAtMs, 0.0#)
            if resetAtMs <= 0.0# then resetAtMs = cdbl(CreateObject("roDateTime").AsSeconds()) * 1000.0#
            canonKey = BuildCanonicalProgressKey(req.item)
            if canonKey <> "" then
                resetsMap = LoadManualResetsMap(scopeKey)
                resetsMap[canonKey] = {
                    canonKey: canonKey,
                    id: SafeToString(req.item.id, delId),
                    seriesId: SafeToString(req.item.seriesId, delSeriesId),
                    episodeId: SafeToString(req.item.episodeId, SafeToString(req.item.id, delId)),
                    itemType: NormalizeMediaTypeKey(delType),
                    title: SafeToString(req.item.title, ""),
                    subtitle: SafeToString(req.item.subtitle, ""),
                    categoryId: SafeToString(req.item.categoryId, ""),
                    seasonNumber: SafeToInt(req.item.seasonNumber, 1),
                    episodeNum: SafeToInt(req.item.episodeNum, 1),
                    durationSecs: SafeToInt(req.item.durationSecs, 0),
                    manualResetAt: resetAtMs
                }
                SaveManualResetsMap(scopeKey, resetsMap)
                cfgSync = LoadCloudSyncConfig()
                if cfgSync.enabled = true then EnqueueCloudSyncPending(scopeKey, canonKey, "reset", resetAtMs)
            end if
        end if
        cw = LoadContinueWatchingList(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "delete_progress",
            isSuccess: deleted,
            scopeKey: scopeKey,
            continueWatching: cw,
            cloudSyncState: CloudSyncBuildSafeStatusSummary(LoadCloudSyncConfig(), LoadCloudSyncPendingQueue(scopeKey).Count())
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
    else if op = "load_search_history" then
        history = LoadSearchHistory(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "load_search_history",
            isSuccess: true,
            scopeKey: scopeKey,
            searchHistory: history
        }
        return
    else if op = "save_search_query" then
        q = SafeToString(req.query, "")
        saved = SaveSearchQuery(scopeKey, q)
        history = LoadSearchHistory(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "save_search_query",
            isSuccess: saved,
            scopeKey: scopeKey,
            searchHistory: history
        }
        return
    else if op = "clear_search_history" then
        cleared = ClearSearchHistory(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "clear_search_history",
            isSuccess: cleared,
            scopeKey: scopeKey,
            searchHistory: []
        }
        return
    else if op = "load_playback_preferences" then
        prefs = LoadPlaybackPreferences(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "load_playback_preferences",
            isSuccess: true,
            scopeKey: scopeKey,
            playbackPreferences: prefs
        }
        return
    else if op = "save_playback_preferences" then
        saved = SavePlaybackPreferences(scopeKey, req.preferences)
        prefs = LoadPlaybackPreferences(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "save_playback_preferences",
            isSuccess: saved,
            scopeKey: scopeKey,
            playbackPreferences: prefs
        }
        return
    else if op = "load_profiles" then
        profiles = LoadProfilesList(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "load_profiles",
            isSuccess: true,
            scopeKey: scopeKey,
            profiles: profiles
        }
        return
    else if op = "save_active_profile" then
        profId = SafeToString(req.profileId, "profile_main")
        saved = SetActiveProfile(scopeKey, profId)
        profiles = LoadProfilesList(scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "save_active_profile",
            isSuccess: saved,
            scopeKey: scopeKey,
            profiles: profiles
        }
        return
    else if op = "verify_parental_pin" then
        pin = SafeToString(req.pin, "")
        isValid = VerifyParentalPin(pin, scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "verify_parental_pin",
            isSuccess: isValid,
            isValidPin: isValid
        }
        return
    else if op = "save_parental_pin" then
        pin = SafeToString(req.pin, "")
        saved = SaveParentalPin(pin, scopeKey)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "save_parental_pin",
            isSuccess: saved,
            hasPin: HasParentalPin(scopeKey)
        }
        return
    else if op = "save_blocked_categories" then
        saved = SaveBlockedCategories(scopeKey, req.blockedMap)
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "save_blocked_categories",
            isSuccess: saved,
            blockedCategories: LoadBlockedCategories(scopeKey)
        }
        return
    else if op = "save_live_format_mem" then
        savedFmt = false
        if type(req.liveFormatMem) = "roAssociativeArray" then
            payload = FormatJson(req.liveFormatMem)
            savedFmt = WriteAsciiFile("cachefs:/jf_live_fmt_v1.json", payload)
            if not savedFmt then savedFmt = WriteAsciiFile("tmp:/jf_live_fmt_v1.json", payload)
        end if
        m.top.response = {
            requestToken: SafeToInt(req.requestToken, 0),
            op: "save_live_format_mem",
            isSuccess: savedFmt
        }
        return
    end if
    m.top.response = {
        requestToken: SafeToInt(req.requestToken, 0),
        op: op,
        isSuccess: false,
        scopeKey: scopeKey
    }
end sub

function loadLiveFormatMemFromDisk() as object
    fs = CreateObject("roFileSystem")
    if fs <> invalid then
        for each p in ["cachefs:/jf_live_fmt_v1.json", "tmp:/jf_live_fmt_v1.json"]
            if fs.Exists(p) then
                raw = ReadAsciiFile(p)
                if raw <> invalid and Len(raw) > 2 then
                    parsed = ParseJson(raw)
                    if type(parsed) = "roAssociativeArray" then return parsed
                end if
            end if
        end for
    end if
    return {}
end function
