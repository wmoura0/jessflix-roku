' =============================================================================
' RegistryService.brs — Persistência Local Segura na Roku TV (roRegistrySection)
' IMPORTANTE: Este módulo é utilizado exclusivamente em threads de Task (StorageTask,
' XtreamApiTask, M3uLoaderTask) para respeitar o modelo de threads do SceneGraph.
' Todas as chamadas possuem guarda defensiva contra objetos invalid.
' =============================================================================

function GetRegistrySection(sectionName as string) as object
    if sectionName = invalid or sectionName = "" then return invalid
    return CreateObject("roRegistrySection", sectionName)
end function

' =============================================================================
' 1. CONFIGURAÇÃO DE FONTE ATIVA (M3U OU XTREAM) E CREDENCIAIS
' =============================================================================
sub SaveActiveSourceConfig(sourceMode as string, m3uUrl = "" as string, m3uName = "" as string)
    sec = GetRegistrySection("jessflix_auth_v1")
    if sec = invalid then return
    cleanMode = SafeToString(sourceMode, "none")
    sec.Write("active_source_mode", cleanMode)
    if cleanMode = "m3u" then
        sec.Write("active_m3u_url", NormalizeM3uUrl(m3uUrl))
        sec.Write("active_m3u_name", SafeToString(m3uName, "Minha Lista M3U"))
    else if cleanMode = "none" then
        sec.Delete("active_m3u_url")
        sec.Delete("active_m3u_name")
    end if
    sec.Flush()
end sub

sub SaveXtreamCredentials(serverUrl as string, username as string, password as string)
    sec = GetRegistrySection("jessflix_auth_v1")
    if sec = invalid then return
    sec.Write("server_url", NormalizeServerUrl(serverUrl))
    sec.Write("username", SafeToString(username, ""))
    sec.Write("password", SafeToString(password, ""))
    sec.Write("active_source_mode", "xtream")
    sec.Flush()
end sub

function LoadXtreamCredentials() as object
    sec = GetRegistrySection("jessflix_auth_v1")
    if sec = invalid then
        return {
            serverUrl: "",
            username: "",
            password: "",
            hasCredentials: false,
            scopeKey: "unconfigured_scope"
        }
    end if

    serverUrl = SafeToString(sec.Read("server_url"), "")
    username = SafeToString(sec.Read("username"), "")
    password = SafeToString(sec.Read("password"), "")

    hasCreds = (serverUrl <> "" and username <> "" and password <> "")
    scopeKey = "unconfigured_scope"
    if hasCreds then
        scopeKey = BuildAccountScopeKey(serverUrl, username)
    end if
    return {
        serverUrl: serverUrl,
        username: username,
        password: password,
        hasCredentials: hasCreds,
        scopeKey: scopeKey
    }
end function

function LoadActiveSourceConfig() as object
    sec = GetRegistrySection("jessflix_auth_v1")
    serverUrl = ""
    username = ""
    password = ""
    savedMode = ""
    savedM3uUrl = ""
    savedM3uName = ""
    if sec <> invalid then
        serverUrl = SafeToString(sec.Read("server_url"), "")
        username = SafeToString(sec.Read("username"), "")
        password = SafeToString(sec.Read("password"), "")
        savedMode = SafeToString(sec.Read("active_source_mode"), "")
        savedM3uUrl = SafeToString(sec.Read("active_m3u_url"), "")
        savedM3uName = SafeToString(sec.Read("active_m3u_name"), "")
    end if

    hasCreds = (serverUrl <> "" and username <> "" and password <> "")
    scopeKey = "unconfigured_scope"
    if hasCreds then
        scopeKey = BuildAccountScopeKey(serverUrl, username)
    end if
    creds = {
        serverUrl: serverUrl,
        username: username,
        password: password,
        hasCredentials: hasCreds,
        scopeKey: scopeKey
    }

    playlists = LoadSavedM3uPlaylists()

    ' Se active_m3u_url contiver caracteres de máscara '***' de versão antiga, anula para auto-recuperar
    if Instr(1, savedM3uUrl, "***") > 0 then
        savedM3uUrl = ""
    end if

    ' Compatibilidade retroativa caso o usuário já tenha salvo uma lista M3U ou Xtream anteriormente
    if savedM3uUrl = "" and playlists.Count() > 0 then
        firstPl = playlists[0]
        if type(firstPl) = "roAssociativeArray" then
            candPlUrl = SafeToString(firstPl.url, "")
            if Instr(1, candPlUrl, "***") = 0 then
                savedM3uUrl = candPlUrl
                savedM3uName = SafeToString(firstPl.name, "Minha Lista M3U")
            end if
        end if
    end if

    resolvedMode = "none"
    resolvedScope = "unconfigured_scope"

    ' Respeita modo M3U explícito quando o usuário trocou de fonte; auto-recupera Xtream caso contrário
    if savedMode = "m3u" and savedM3uUrl <> "" then
        resolvedMode = "m3u"
        resolvedScope = BuildM3uScopeKey(savedM3uUrl)
    else if creds.hasCredentials = true then
        ' Se credenciais estão salvas e intactas, prioriza Xtream (mesmo protocolo oficial do Fire TV)
        resolvedMode = "xtream"
        resolvedScope = creds.scopeKey
    else if savedM3uUrl <> "" then
        resolvedMode = "m3u"
        resolvedScope = BuildM3uScopeKey(savedM3uUrl)
    end if

    if savedM3uName = "" then savedM3uName = "Minha Lista M3U"

    return {
        activeSourceMode: resolvedMode,
        activeM3uUrl: savedM3uUrl,
        activeM3uName: savedM3uName,
        credentials: creds,
        playlists: playlists,
        scopeKey: resolvedScope
    }
end function

sub ClearXtreamCredentials()
    sec = GetRegistrySection("jessflix_auth_v1")
    if sec = invalid then return
    sec.Delete("server_url")
    sec.Delete("username")
    sec.Delete("password")
    curMode = SafeToString(sec.Read("active_source_mode"), "")
    if curMode = "xtream" then
        sec.Write("active_source_mode", "none")
    end if
    sec.Flush()
end sub

sub ClearSavedM3uPlaylists()
    secM3u = GetRegistrySection("jessflix_m3u_v1")
    if secM3u <> invalid then
        secM3u.Delete("playlists")
        secM3u.Flush()
    end if

    sec = GetRegistrySection("jessflix_auth_v1")
    if sec = invalid then return
    sec.Delete("active_m3u_url")
    sec.Delete("active_m3u_name")
    curMode = SafeToString(sec.Read("active_source_mode"), "")
    if curMode = "m3u" then
        sec.Write("active_source_mode", "none")
    end if
    sec.Flush()
end sub

' =============================================================================
' 2. FAVORITOS (Canais, Filmes, Séries e M3U isolados por scopeKey)
' =============================================================================
function BuildFavoritesRegistryKey(scopeKey as string) as string
    sKey = SafeToString(scopeKey, "unconfigured_scope")
    regexClean = CreateObject("roRegex", "[^a-zA-Z0-9_\-]", "")
    cleanScope = regexClean.ReplaceAll(LCase(sKey), "_")
    if cleanScope = "" then cleanScope = "unconfigured_scope"
    return "favs_" + cleanScope
end function

function LoadFavoritesList(scopeKey as string) as object
    sec = GetRegistrySection("jessflix_favs_v1")
    if sec = invalid then return []
    regKey = BuildFavoritesRegistryKey(scopeKey)
    rawJson = sec.Read(regKey)
    if rawJson = invalid or rawJson = "" then return []

    parsed = ParseJson(rawJson)
    if parsed <> invalid and type(parsed) = "roArray" then
        return DecodeFavoriteRefs(parsed)
    end if
    return []
end function

function LoadCategoryVisibility(scopeKey as string) as object
    defaults = {live: {}, movies: {}, series: {}}
    section = GetRegistrySection("jessflix_categories_v1")
    if section = invalid then return defaults
    text = section.Read(BuildFavoritesRegistryKey(scopeKey))
    if text = "" then return defaults
    parsed = ParseJson(text)
    if type(parsed) <> "roAssociativeArray" then return defaults
    for each kind in ["live", "movies", "series"]
        if type(parsed[kind]) = "roAssociativeArray" then defaults[kind] = parsed[kind]
    end for
    return defaults
end function

function SaveCategoryVisibility(scopeKey as string, preferences as object) as boolean
    section = GetRegistrySection("jessflix_categories_v1")
    if section = invalid then return false
    if not section.Write(BuildFavoritesRegistryKey(scopeKey), FormatJson(preferences)) then return false
    return section.Flush()
end function

function CompactFavoriteForRegistry(f as object) as object
    if f = invalid or type(f) <> "roAssociativeArray" then return invalid
    out = {
        id: SafeToString(f.id, ""),
        title: SafeToString(f.title, ""),
        itemType: NormalizeMediaTypeKey(SafeToString(f.itemType, SafeToString(f.contentType, "live"))),
        categoryId: SafeToString(f.categoryId, "")
    }
    out.contentType = out.itemType
    if SafeToString(f.seriesId, "") <> "" then out.seriesId = SafeToString(f.seriesId, "")
    if SafeToString(f.streamId, "") <> "" then out.streamId = SafeToString(f.streamId, "")
    icon = SafeToString(f.iconUrl, "")
    if icon <> "" and SanitizeUrl(icon) = icon then out.iconUrl = icon
    if SafeToString(f.containerExtension, "") <> "" then out.containerExtension = SafeToString(f.containerExtension, "")
    if SafeToString(f.streamFormat, "") <> "" then out.streamFormat = SafeToString(f.streamFormat, "")
    if SafeToString(f.streamUrl, "") <> "" then out.streamUrl = SafeToString(f.streamUrl, "")
    return out
end function

function SaveFavoritesList(scopeKey as string, favList as object) as boolean
    if favList = invalid or type(favList) <> "roArray" then return false
    sec = GetRegistrySection("jessflix_favs_v1")
    if sec = invalid then return false
    regKey = BuildFavoritesRegistryKey(scopeKey)
    stored = []
    if Left(scopeKey, 3) = "xt_" then
        stored = EncodeFavoriteRefs(favList)
    else
        for each f in favList
            compact = CompactFavoriteForRegistry(f)
            if compact <> invalid then stored.Push(compact)
        end for
    end if
    jsonStr = FormatJson(stored)
    if jsonStr = invalid then return false
    while Len(jsonStr) > 15000 and stored.Count() > 1
        stored.Pop()
        jsonStr = FormatJson(stored)
        if jsonStr = invalid then return false
    end while
    if not sec.Write(regKey, jsonStr) then return false
    return sec.Flush()
end function

sub ClearFavoritesByScope(scopeKey as string)
    sec = GetRegistrySection("jessflix_favs_v1")
    if sec = invalid then return
    regKey = BuildFavoritesRegistryKey(scopeKey)
    sec.Delete(regKey)
    sec.Flush()
end sub

function IsItemFavorite(scopeKey as string, itemType as string, itemId as string) as boolean
    favs = LoadFavoritesList(scopeKey)
    return IsItemInFavoritesList(favs, itemType, itemId)
end function

' Alterna favorito no Registry: retorna true se foi adicionado, false se foi removido
function ToggleFavoriteItem(scopeKey as string, itemObj as object) as boolean
    if itemObj = invalid then return false
    favs = LoadFavoritesList(scopeKey)
    result = ToggleItemInFavoritesList(scopeKey, favs, itemObj)
    SaveFavoritesList(scopeKey, result.favorites)
    return (result.isAdded = true)
end function

' =============================================================================
' 3. PROGRESSO DE REPRODUÇÃO E CONTINUAR ASSISTINDO
' =============================================================================
function BuildProgressMapKey(scopeKey as string) as string
    sKey = SafeToString(scopeKey, "unconfigured_scope")
    regexClean = CreateObject("roRegex", "[^a-zA-Z0-9_\-]", "")
    cleanScope = regexClean.ReplaceAll(LCase(sKey), "_")
    if cleanScope = "" then cleanScope = "unconfigured_scope"
    return "prog_" + cleanScope
end function

' Carrega a lista de ContinueWatching (máximo de 10 itens, ordenada pelos mais recentes)
function LoadContinueWatchingList(scopeKey as string) as object
    sec = GetRegistrySection("jessflix_progress_v1")
    if sec = invalid then return []
    regKey = BuildProgressMapKey(scopeKey)
    rawJson = sec.Read(regKey)
    if rawJson = invalid or rawJson = "" then return []

    parsed = ParseJson(rawJson)
    if parsed = invalid or type(parsed) <> "roArray" then return []

    validItems = []
    for each item in parsed
        if type(item) = "roAssociativeArray" then
            if IsValidContinueWatchingEntry(item) then
                validItems.Push(item)
            end if
        end if
    end for
    return validItems
end function

sub ClearPlaybackHistoryByScope(scopeKey as string)
    sec = GetRegistrySection("jessflix_progress_v1")
    if sec = invalid then return
    regKey = BuildProgressMapKey(scopeKey)
    sec.Delete(regKey)
    sec.Flush()
end sub

' Recupera a posição salva (em segundos) para um filme ou episódio específico
function GetSavedPlaybackPosition(scopeKey as string, itemType as string, streamId as string) as integer
    list = LoadContinueWatchingList(scopeKey)
    return GetPositionFromProgressList(list, itemType, streamId)
end function

' Salva ou atualiza o progresso de um filme ou episódio no índice Continue Watching
function DeletePlaybackProgressItem(scopeKey as string, itemId as string, itemType as string, seriesId = "" as string) as boolean
    currentList = LoadContinueWatchingList(scopeKey)
    updatedList = RemoveItemFromProgressList(currentList, itemId, itemType, seriesId)
    sec = GetRegistrySection("jessflix_progress_v1")
    if sec = invalid then return false
    regKey = BuildProgressMapKey(scopeKey)
    jsonStr = FormatJson(updatedList)
    if jsonStr <> invalid then
        if not sec.Write(regKey, jsonStr) then return false
        return sec.Flush()
    end if
    return false
end function

function CompactProgressEntryForRegistry(entry as object, scopeKey as string) as dynamic
    if entry = invalid or type(entry) <> "roAssociativeArray" then return invalid
    out = {}
    for each k in entry
        if k <> "parentItem" and k <> "nextEpisode" and k <> "candidates" and k <> "episodesBySeason" and k <> "seasons" and k <> "episodeLocations" then
            out[k] = entry[k]
        end if
    end for
    if Left(scopeKey, 3) = "xt_" then out.Delete("streamUrl")
    if out.streamUrl <> invalid then
        sUrl = SafeToString(out.streamUrl, "")
        if SanitizeUrl(sUrl) <> sUrl then out.Delete("streamUrl")
    end if
    if entry.nextEpisode <> invalid and type(entry.nextEpisode) = "roAssociativeArray" then
        ne = entry.nextEpisode
        compactNe = {
            id: SafeToString(ne.id, ""),
            seriesId: SafeToString(ne.seriesId, SafeToString(entry.seriesId, "")),
            seasonNumber: SafeToInt(ne.seasonNumber, 1),
            episodeNum: SafeToInt(ne.episodeNum, 1),
            title: SafeToString(ne.title, ""),
            badge: SafeToString(ne.badge, ""),
            containerExtension: SafeToString(ne.containerExtension, ""),
            durationSecs: SafeToInt(ne.durationSecs, 0)
        }
        neIcon = SafeToString(ne.iconUrl, "")
        if neIcon <> "" and SanitizeUrl(neIcon) = neIcon then compactNe.iconUrl = neIcon
        out.nextEpisode = compactNe
    end if
    return out
end function

function SavePlaybackProgressItem(scopeKey as string, mediaItem as object, positionSecs as integer, durationSecs as integer, extraOpts = invalid as dynamic) as boolean
    if mediaItem = invalid then return false
    allowZero = false
    if extraOpts <> invalid and type(extraOpts) = "roAssociativeArray" then
        allowZero = (extraOpts.allowZero = true or extraOpts.isManualReset = true)
    end if
    if durationSecs <= 0 and not allowZero then return false
    currentList = LoadContinueWatchingList(scopeKey)
    updatedList = UpsertItemInProgressList(currentList, mediaItem, positionSecs, durationSecs, extraOpts)
    storedList = []
    for each itemEntry in updatedList
        cEntry = CompactProgressEntryForRegistry(itemEntry, scopeKey)
        if cEntry <> invalid then storedList.Push(cEntry)
    end for

    sec = GetRegistrySection("jessflix_progress_v1")
    if sec = invalid then return false
    regKey = BuildProgressMapKey(scopeKey)
    jsonStr = FormatJson(storedList)
    while jsonStr <> invalid and Len(jsonStr) > 15000 and storedList.Count() > 1
        storedList.Pop()
        jsonStr = FormatJson(storedList)
    end while
    if jsonStr <> invalid then
        if not sec.Write(regKey, jsonStr) then return false
        return sec.Flush()
    end if
    return false
end function

' =============================================================================
' 4. GERENCIAMENTO DE LISTAS M3U SALVAS
' =============================================================================
function LoadSavedM3uPlaylists() as object
    sec = GetRegistrySection("jessflix_m3u_v1")
    if sec = invalid then return []
    rawJson = sec.Read("playlists")
    if rawJson = invalid or rawJson = "" then return []
    parsed = ParseJson(rawJson)
    if parsed <> invalid and type(parsed) = "roArray" then return parsed
    return []
end function

sub SaveM3uPlaylistEntry(name as string, url as string, totalCount as integer, liveCount = 0 as integer, vodCount = 0 as integer, seriesCount = 0 as integer)
    list = LoadSavedM3uPlaylists()
    newList = []
    dt = CreateObject("roDateTime")

    cleanName = SafeToString(name, "Minha Lista M3U")
    cleanUrl = NormalizeM3uUrl(url)
    if cleanUrl = "" then return

    m3uScope = BuildM3uScopeKey(cleanUrl)
    newEntry = {
        id: m3uScope,
        scopeKey: m3uScope,
        name: cleanName,
        url: cleanUrl,
        channelCount: totalCount,
        liveCount: liveCount,
        vodCount: vodCount,
        seriesCount: seriesCount,
        updatedAt: dt.AsSeconds()
    }
    newList.Push(newEntry)

    for each existing in list
        if type(existing) = "roAssociativeArray" and NormalizeM3uUrl(SafeToString(existing.url, "")) <> cleanUrl and newList.Count() < 8 then
            newList.Push(existing)
        end if
    end for

    sec = GetRegistrySection("jessflix_m3u_v1")
    if sec = invalid then return
    jsonStr = FormatJson(newList)
    if jsonStr <> invalid then
        sec.Write("playlists", jsonStr)
        sec.Flush()
    end if

    SaveActiveSourceConfig("m3u", cleanUrl, cleanName)
end sub

' =============================================================================
' 5. CACHE TEMPORÁRIO DE SESSÃO (tmp:/) E INFORMAÇÕES DE DISPOSITIVO
' =============================================================================
sub WriteTempSessionCache(cacheKey as string, dataObj as object)
    if dataObj = invalid or cacheKey = invalid or cacheKey = "" then return
    regexSafe = CreateObject("roRegex", "[^a-zA-Z0-9_\-]", "")
    safeName = regexSafe.ReplaceAll(cacheKey, "_")
    filePath = "tmp:/jf_cache_" + safeName + ".json"
    dataObj.cachedAt = CreateObject("roDateTime").AsSeconds()
    jsonStr = FormatJson(dataObj)
    if jsonStr <> invalid and jsonStr <> "" then
        WriteAsciiFile(filePath, jsonStr)
    end if
end sub

function ReadTempSessionCache(cacheKey as string) as dynamic
    if cacheKey = invalid or cacheKey = "" then return invalid
    regexSafe = CreateObject("roRegex", "[^a-zA-Z0-9_\-]", "")
    safeName = regexSafe.ReplaceAll(cacheKey, "_")
    filePath = "tmp:/jf_cache_" + safeName + ".json"
    fs = CreateObject("roFileSystem")
    if fs = invalid then return invalid
    if not fs.Exists(filePath) then return invalid
    raw = ReadAsciiFile(filePath)
    if raw = invalid or Len(raw) = 0 then return invalid
    data = ParseJson(raw)
    if data = invalid then return invalid
    age = CreateObject("roDateTime").AsSeconds() - SafeToInt(data.cachedAt, 0)
    if age < 0 or age > 300 then return invalid
    return data
end function

' Limpa apenas os arquivos de cache temporário de catálogo em tmp:/,
' preservando intactos as credenciais, listas M3U, favoritos e histórico do usuário
function ClearTempSessionCacheOnly() as integer
    fs = CreateObject("roFileSystem")
    if fs = invalid then return 0
    deletedCount = 0
    files = fs.Find("tmp:/", "jf_")
    if files <> invalid then
        for each fName in files
            if fs.Delete("tmp:/" + fName) then
                deletedCount = deletedCount + 1
            end if
        end for
    end if
    if fs.Exists("cachefs:/") then
        cacheFiles = fs.Find("cachefs:/", "jf_sidx_")
        if cacheFiles <> invalid then
            for each cName in cacheFiles
                if fs.Delete("cachefs:/" + cName) then
                    deletedCount = deletedCount + 1
                end if
            end for
        end if
    end if
    return deletedCount
end function

' Obtém informações seguras do dispositivo Roku (executado em Task thread)
function GetSafeDeviceInfoSummary() as object
    modelName = "Roku TV"
    osVer = "12.0"
    localIp = ""
    devInfo = CreateObject("roDeviceInfo")
    if devInfo <> invalid then
        modelName = SafeToString(devInfo.GetModelDisplayName(), "Roku TV")
        osObj = devInfo.GetOSVersion()
        if osObj <> invalid and type(osObj) = "roAssociativeArray" then
            osVer = SafeToString(osObj.major, "12") + "." + SafeToString(osObj.minor, "0")
        end if
        ipMap = devInfo.GetIPAddrs()
        if ipMap <> invalid and type(ipMap) = "roAssociativeArray" then
            for each ifaceKey in ipMap
                candidateIp = SafeToString(ipMap[ifaceKey], "")
                if candidateIp <> "" and candidateIp <> "127.0.0.1" then
                    localIp = candidateIp
                    exit for
                end if
            end for
        end if
    end if
    return {
        modelName: modelName,
        osVersion: osVer,
        localIp: localIp
    }
end function


' =============================================================================
' 6. PERFIS, CONTROLE PARENTAL, PREFERÊNCIAS E MIGRAÇÃO v2.0.0
' =============================================================================

function HashParentalPin(pin as string, salt = "jf_roku_2026" as string) as string
    cleanPin = SafeToString(pin, "").Trim()
    if cleanPin = "" then return ""
    combined = salt + "_" + cleanPin + "_jessflix"
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(combined)
    evp = CreateObject("roEVPDigest")
    if evp <> invalid then
        evp.Setup("sha256")
        evp.Update(ba)
        return evp.Final()
    end if
    sum = 0
    for i = 0 to ba.Count() - 1
        sum = (sum * 31 + ba[i]) mod 2147483647
    end for
    return "chk_" + sum.ToStr()
end function

function ResolvePinArg(arg1 as string, arg2 as string) as string
    if arg2 = "" then return arg1
    if Left(arg2, 3) = "xt_" or Left(arg2, 4) = "m3u_" or arg2 = "unconfigured_scope" or arg2 = "demo_scope" then
        return arg1
    end if
    if arg1 = "" or Left(arg1, 3) = "xt_" or Left(arg1, 4) = "m3u_" or arg1 = "unconfigured_scope" or arg1 = "demo_scope" then
        return arg2
    end if
    return arg1
end function

function VerifyParentalPin(arg1 as string, arg2 = "" as string) as boolean
    pin = ResolvePinArg(arg1, arg2)
    sec = GetRegistrySection("jessflix_parental_v2")
    if sec = invalid then return false
    storedHash = SafeToString(sec.Read("pin_hash"), "")
    if storedHash = "" then return true
    inputHash = HashParentalPin(pin)
    if inputHash = "" then return false
    return (inputHash = storedHash)
end function

function SaveParentalPin(arg1 as string, arg2 = "" as string) as boolean
    newPin = ResolvePinArg(arg1, arg2)
    sec = GetRegistrySection("jessflix_parental_v2")
    if sec = invalid then return false
    cleanPin = SafeToString(newPin, "").Trim()
    if cleanPin = "" then
        sec.Delete("pin_hash")
    else
        sec.Write("pin_hash", HashParentalPin(cleanPin))
    end if
    return sec.Flush()
end function

function HasParentalPin(scopeKey = "" as string) as boolean
    sec = GetRegistrySection("jessflix_parental_v2")
    if sec = invalid then return false
    storedHash = SafeToString(sec.Read("pin_hash"), "")
    return (storedHash <> "")
end function

function LoadBlockedCategories(scopeKey = "" as string) as object
    defaults = { live: [], movies: [], series: [] }
    sec = GetRegistrySection("jessflix_parental_v2")
    if sec = invalid then return defaults
    raw = sec.Read("blocked_cats")
    if raw = "" or raw = invalid then return defaults
    parsed = ParseJson(raw)
    if type(parsed) = "roAssociativeArray" then
        for each kind in ["live", "movies", "series"]
            if type(parsed[kind]) = "roArray" then defaults[kind] = parsed[kind]
        end for
    end if
    return defaults
end function

function SaveBlockedCategories(scopeKey as string, blockedMap as object) as boolean
    sec = GetRegistrySection("jessflix_parental_v2")
    if sec = invalid then return false
    if blockedMap = invalid or type(blockedMap) <> "roAssociativeArray" then return false
    sec.Write("blocked_cats", FormatJson(blockedMap))
    return sec.Flush()
end function

function LoadProfilesList(scopeKey = "" as string) as object
    defaults = [
        { id: "profile_main", name: "Principal", isKids: false, avatar: "red" },
        { id: "profile_kids", name: "Infantil", isKids: true, avatar: "yellow" }
    ]
    sec = GetRegistrySection("jessflix_profiles_v2")
    if sec = invalid then return { activeProfileId: "profile_main", profiles: defaults }
    activeId = SafeToString(sec.Read("active_profile_id"), "profile_main")
    rawProfiles = sec.Read("profiles")
    profiles = defaults
    if rawProfiles <> invalid and rawProfiles <> "" then
        parsed = ParseJson(rawProfiles)
        if type(parsed) = "roArray" and parsed.Count() > 0 then
            profiles = parsed
        end if
    end if
    return { activeProfileId: activeId, profiles: profiles }
end function

function SetActiveProfile(scopeKey as string, profileId as string) as boolean
    sec = GetRegistrySection("jessflix_profiles_v2")
    if sec = invalid then return false
    cleanId = SafeToString(profileId, "profile_main")
    sec.Write("active_profile_id", cleanId)
    return sec.Flush()
end function

function LoadSearchHistory(scopeKey as string) as object
    sec = GetRegistrySection("jessflix_search_history_v2")
    if sec = invalid then return []
    raw = sec.Read("recent_queries")
    if raw = invalid or raw = "" then return []
    parsed = ParseJson(raw)
    if type(parsed) = "roArray" then return parsed
    return []
end function

function SaveSearchQuery(scopeKey as string, query as string) as boolean
    cleanQ = SafeToString(query, "").Trim()
    if cleanQ = "" or Len(cleanQ) < 2 then return false
    sec = GetRegistrySection("jessflix_search_history_v2")
    if sec = invalid then return false
    current = LoadSearchHistory(scopeKey)
    updated = [cleanQ]
    lCaseNew = LCase(cleanQ)
    for each q in current
        if LCase(SafeToString(q, "")) <> lCaseNew and updated.Count() < 8 then
            updated.Push(q)
        end if
    end for
    sec.Write("recent_queries", FormatJson(updated))
    return sec.Flush()
end function

function ClearSearchHistory(scopeKey as string) as boolean
    sec = GetRegistrySection("jessflix_search_history_v2")
    if sec = invalid then return false
    sec.Delete("recent_queries")
    return sec.Flush()
end function

function LoadPlaybackPreferences(scopeKey = "" as string) as object
    defaults = {
        autoPlayNextEpisode: true,
        autoPlayCountdownSecs: 10,
        zappingOverlaySecs: 4,
        resumeTolerancePercent: 92
    }
    sec = GetRegistrySection("jessflix_preferences_v2")
    if sec = invalid then return defaults
    raw = sec.Read("playback_prefs")
    if raw = invalid or raw = "" then return defaults
    parsed = ParseJson(raw)
    if type(parsed) = "roAssociativeArray" then
        if parsed.autoPlayNextEpisode <> invalid then defaults.autoPlayNextEpisode = (parsed.autoPlayNextEpisode = true)
        if parsed.autoPlayCountdownSecs <> invalid then defaults.autoPlayCountdownSecs = SafeToInt(parsed.autoPlayCountdownSecs, 10)
        if parsed.zappingOverlaySecs <> invalid then defaults.zappingOverlaySecs = SafeToInt(parsed.zappingOverlaySecs, 4)
    end if
    return defaults
end function

function SavePlaybackPreferences(scopeKey as string, prefs as object) as boolean
    if prefs = invalid or type(prefs) <> "roAssociativeArray" then return false
    sec = GetRegistrySection("jessflix_preferences_v2")
    if sec = invalid then return false
    sec.Write("playback_prefs", FormatJson(prefs))
    return sec.Flush()
end function

function MigrateRegistryToV2(scopeKey = "" as string) as object
    metaSec = GetRegistrySection("jessflix_meta_v2")
    if metaSec = invalid then return { migrated: false, error: "no_registry" }
    currentVer = SafeToInt(metaSec.Read("schema_version"), 0)
    if currentVer >= 2 then
        return { migrated: true, alreadyV2: true, schemaVersion: currentVer }
    end if

    prof = LoadProfilesList(scopeKey)
    prefs = LoadPlaybackPreferences(scopeKey)
    SavePlaybackPreferences(scopeKey, prefs)

    metaSec.Write("schema_version", "2")
    dt = CreateObject("roDateTime")
    metaSec.Write("migrated_at", dt.AsSeconds().ToStr())
    metaSec.Write("previous_version", "1.7.9")
    metaSec.Flush()

    print "[JESSFLIX_LOG][MIGRATION_V2] Migracao para esquema v2.0.0 concluida com sucesso. Dados v1.7.9 preservados."
    return { migrated: true, alreadyV2: false, schemaVersion: 2 }
end function

' =============================================================================
' 6. SINCRONIZACAO EM NUVEM v2 & FILA OFFLINE NO REGISTRY (Task Thread Only)
' =============================================================================

function CloudSyncScopeRegKey(prefix as string, scopeKey as string) as string
    sKey = SafeToString(scopeKey, "unconfigured_scope")
    regexClean = CreateObject("roRegex", "[^a-zA-Z0-9_\-]", "")
    cleanScope = regexClean.ReplaceAll(LCase(sKey), "_")
    if cleanScope = "" then cleanScope = "unconfigured_scope"
    return prefix + cleanScope
end function

function LoadCloudSyncConfig() as object
    defaults = {
        enabled: false,
        pairingCode: "",
        maskedCode: "",
        uid: "",
        idToken: "",
        refreshToken: "",
        tokenExpiresAtMs: 0.0#,
        lastSyncAtMs: 0.0#,
        lastPushAtMs: 0.0#,
        lastSyncStatus: "unconfigured",
        lastErrorMessage: ""
    }
    sec = GetRegistrySection("jessflix_cloud_sync_v2")
    if sec = invalid then return defaults
    raw = sec.Read("config_json")
    if raw = invalid or raw = "" then return defaults
    parsed = ParseJson(raw)
    if type(parsed) <> "roAssociativeArray" then return defaults
    for each k in defaults
        if parsed.DoesExist(k) and parsed[k] <> invalid then defaults[k] = parsed[k]
    end for
    defaults.enabled = (defaults.enabled = true)
    defaults.tokenExpiresAtMs = SafeToLongMs(defaults.tokenExpiresAtMs, 0.0#)
    defaults.lastSyncAtMs = SafeToLongMs(defaults.lastSyncAtMs, 0.0#)
    defaults.lastPushAtMs = SafeToLongMs(defaults.lastPushAtMs, 0.0#)
    return defaults
end function

function SaveCloudSyncConfig(cfg as object) as boolean
    if cfg = invalid or type(cfg) <> "roAssociativeArray" then return false
    sec = GetRegistrySection("jessflix_cloud_sync_v2")
    if sec = invalid then return false
    jsonText = FormatJson(cfg)
    if jsonText = invalid then return false
    if not sec.Write("config_json", jsonText) then return false
    return sec.Flush()
end function

function ClearCloudSyncConfig() as boolean
    sec = GetRegistrySection("jessflix_cloud_sync_v2")
    if sec = invalid then return false
    sec.Delete("config_json")
    return sec.Flush()
end function

function LoadCloudSyncPendingQueue(scopeKey as string) as object
    sec = GetRegistrySection("jessflix_cloud_sync_v2")
    if sec = invalid then return []
    raw = sec.Read(CloudSyncScopeRegKey("queue_", scopeKey))
    if raw = invalid or raw = "" then return []
    parsed = ParseJson(raw)
    if type(parsed) <> "roArray" then return []
    return parsed
end function

function SaveCloudSyncPendingQueue(scopeKey as string, queueList as object) as boolean
    sec = GetRegistrySection("jessflix_cloud_sync_v2")
    if sec = invalid then return false
    trimmed = []
    if type(queueList) = "roArray" then
        for each it in queueList
            if trimmed.Count() >= 20 then exit for
            if type(it) = "roAssociativeArray" then trimmed.Push(it)
        end for
    end if
    jsonText = FormatJson(trimmed)
    if jsonText = invalid then return false
    if not sec.Write(CloudSyncScopeRegKey("queue_", scopeKey), jsonText) then return false
    return sec.Flush()
end function

function EnqueueCloudSyncPending(scopeKey as string, canonKey as string, actionType as string, updatedAtMs as double) as integer
    if canonKey = "" then return LoadCloudSyncPendingQueue(scopeKey).Count()
    q = LoadCloudSyncPendingQueue(scopeKey)
    retained = [{canonKey: canonKey, action: SafeToString(actionType, "upsert"), updatedAtMs: updatedAtMs}]
    for each entry in q
        if retained.Count() >= 20 then exit for
        if type(entry) = "roAssociativeArray" and SafeToString(entry.canonKey, "") <> canonKey then
            retained.Push(entry)
        end if
    end for
    SaveCloudSyncPendingQueue(scopeKey, retained)
    return retained.Count()
end function

function LoadManualResetsMap(scopeKey as string) as object
    sec = GetRegistrySection("jessflix_cloud_sync_v2")
    if sec = invalid then return {}
    raw = sec.Read(CloudSyncScopeRegKey("resets_", scopeKey))
    if raw = invalid or raw = "" then return {}
    parsed = ParseJson(raw)
    if type(parsed) <> "roAssociativeArray" then return {}
    return parsed
end function

function SaveManualResetsMap(scopeKey as string, resetsMap as object) as boolean
    sec = GetRegistrySection("jessflix_cloud_sync_v2")
    if sec = invalid then return false
    if resetsMap = invalid or type(resetsMap) <> "roAssociativeArray" then resetsMap = {}
    jsonText = FormatJson(resetsMap)
    if jsonText = invalid then return false
    if not sec.Write(CloudSyncScopeRegKey("resets_", scopeKey), jsonText) then return false
    return sec.Flush()
end function

function ApplyMergedProgressList(scopeKey as string, mergedList as object) as boolean
    sec = GetRegistrySection("jessflix_progress_v1")
    if sec = invalid then return false
    regKey = BuildProgressMapKey(scopeKey)
    cleanVisible = []
    if type(mergedList) = "roArray" then
        for each entry in mergedList
            if IsValidContinueWatchingEntry(entry) then
                cEntry = CompactProgressEntryForRegistry(entry, scopeKey)
                if cEntry <> invalid then cleanVisible.Push(cEntry)
            end if
        end for
    end if
    jsonText = FormatJson(cleanVisible)
    while jsonText <> invalid and Len(jsonText) > 15000 and cleanVisible.Count() > 1
        cleanVisible.Pop()
        jsonText = FormatJson(cleanVisible)
    end while
    if jsonText = invalid then return false
    if not sec.Write(regKey, jsonText) then return false
    return sec.Flush()
end function

function RecordManualResetProgress(scopeKey as string, mediaItem as object, resetAtMs = 0.0# as double) as object
    if mediaItem = invalid then return LoadContinueWatchingList(scopeKey)
    dt = CreateObject("roDateTime")
    tsMs = resetAtMs
    if tsMs <= 0.0# then tsMs = cdbl(dt.AsSeconds()) * 1000.0#
    canonKey = BuildCanonicalProgressKey(mediaItem)
    resets = LoadManualResetsMap(scopeKey)
    if canonKey <> "" then
        resets[canonKey] = {
            canonKey: canonKey,
            id: SafeToString(mediaItem.id, ""),
            seriesId: SafeToString(mediaItem.seriesId, ""),
            episodeId: SafeToString(mediaItem.episodeId, SafeToString(mediaItem.id, "")),
            itemType: NormalizeMediaTypeKey(SafeToString(mediaItem.itemType, SafeToString(mediaItem.contentType, "movie"))),
            title: SafeToString(mediaItem.title, ""),
            subtitle: SafeToString(mediaItem.subtitle, ""),
            categoryId: SafeToString(mediaItem.categoryId, ""),
            seasonNumber: SafeToInt(mediaItem.seasonNumber, 1),
            episodeNum: SafeToInt(mediaItem.episodeNum, 1),
            durationSecs: SafeToInt(mediaItem.durationSecs, 0),
            manualResetAt: tsMs
        }
        SaveManualResetsMap(scopeKey, resets)
    end if
    currentList = LoadContinueWatchingList(scopeKey)
    updatedList = UpsertItemInProgressList(currentList, mediaItem, 0, SafeToInt(mediaItem.durationSecs, 0), {
        isManualReset: true,
        updatedAtMs: tsMs,
        manualResetAt: tsMs
    })
    ApplyMergedProgressList(scopeKey, updatedList)
    cfg = LoadCloudSyncConfig()
    if cfg.enabled = true and canonKey <> "" then
        EnqueueCloudSyncPending(scopeKey, canonKey, "reset", tsMs)
    end if
    return LoadContinueWatchingList(scopeKey)
end function