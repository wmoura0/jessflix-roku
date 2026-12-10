' =============================================================================
' XtreamApiTask.brs — Implementação do Task Node de Rede Xtream Codes
' Paridade com XtreamAuthService e XtreamCatalogService do projeto Android
' Suporta User-Agent Mozilla/PlayerTV oficial, redirecionamentos HTTP,
' paginação por categoria e tratamento de payloads grandes sem esgotar heap.
' =============================================================================
sub init()
    m.top.functionName = "executeXtreamRequest"
end sub

sub executeXtreamRequest()
    token = m.top.requestToken
    reqType = m.top.requestType
    rawServer = m.top.serverUrl
    user = m.top.username.Trim()
    pass = m.top.password.Trim()
    catId = m.top.categoryId
    targetId = m.top.targetId
    forceRefresh = m.top.forceRefresh
    timeoutMs = m.top.timeoutMs
    if timeoutMs <= 1000 then timeoutMs = 15000

    cleanServer = NormalizeServerUrl(rawServer)
    sanitizedBase = SanitizeUrl(cleanServer)

    print "[JESSFLIX_LOG][" + UCase(reqType) + "_START] Conectando em " + sanitizedBase + " (timeout " + timeoutMs.ToStr() + "ms)"

    if cleanServer = "" or user = "" or pass = "" then
        m.top.response = {
            requestToken: token,
            requestType: reqType,
            isSuccess: false,
            errorStatus: "invalid_input",
            message: "Informe o endereço do servidor, usuário e senha."
        }
        return
    end if

    scopeKey = "v150_" + BuildM3uScopeKey(cleanServer + "/" + PercentEncodeComponent(user))

    ' Verifica cache temporário de sessão em tmp:/ quando não for forceRefresh
    if not forceRefresh and (reqType = "live_categories" or reqType = "vod_categories" or reqType = "series_categories") then
        cacheKey = scopeKey + "_" + reqType + "_" + catId + "_" + targetId.ToStr()
        cachedData = ReadTempSessionCache(cacheKey)
        if cachedData <> invalid then
            cachedData.requestToken = token
            cachedData.fromCache = true
            m.top.response = cachedData
            return
        end if
    end if

    encUser = PercentEncodeComponent(user)
    encPass = PercentEncodeComponent(pass)

    url = cleanServer + "/player_api.php?username=" + encUser + "&password=" + encPass
    if reqType = "live_categories" then
        url = url + "&action=get_live_categories"
    else if reqType = "vod_categories" then
        url = url + "&action=get_vod_categories"
    else if reqType = "series_categories" then
        url = url + "&action=get_series_categories"
    else if reqType = "live_streams" then
        url = url + "&action=get_live_streams"
        if catId <> "" and catId <> "all" and catId <> "favorites" then
            url = url + "&category_id=" + PercentEncodeComponent(catId)
        end if
    else if reqType = "vod_streams" then
        url = url + "&action=get_vod_streams"
        if catId <> "" and catId <> "all" and catId <> "favorites" then
            url = url + "&category_id=" + PercentEncodeComponent(catId)
        end if
    else if reqType = "series_list" then
        url = url + "&action=get_series"
        if catId <> "" and catId <> "all" and catId <> "favorites" then
            url = url + "&category_id=" + PercentEncodeComponent(catId)
        end if
    else if reqType = "vod_info" then
        url = url + "&action=get_vod_info&vod_id=" + targetId.ToStr()
    else if reqType = "series_info" then
        url = url + "&action=get_series_info&series_id=" + targetId.ToStr()
    else if reqType = "short_epg" then
        epgClock = PerfStart()
        epgCacheKey = scopeKey + "_" + targetId.ToStr()
        if not forceRefresh then
            cachedEpg = GetChannelEpgCached(epgCacheKey)
            if cachedEpg <> invalid and type(cachedEpg) = "roArray" then
                print "[EPG][CACHE_HIT] streamId=" + targetId.ToStr() + " listings=" + cachedEpg.Count().ToStr()
                print "[EPG_TRACE] stage=disk_cache_hit streamId=" + targetId.ToStr() + " listings=" + cachedEpg.Count().ToStr() + " ms=" + epgClock.TotalMilliseconds().ToStr()
                m.top.response = {
                    requestToken: token,
                    requestType: reqType,
                    targetId: targetId,
                    isSuccess: true,
                    fromCache: true,
                    httpCode: 200,
                    epg: cachedEpg
                }
                return
            end if
        end if
        if timeoutMs > 7000 then timeoutMs = 7000
        url = url + "&action=get_short_epg&stream_id=" + targetId.ToStr() + "&limit=4"
    end if

    if reqType = "vod_streams" or reqType = "series_list" then
        executeDiskCatalog(url, scopeKey, reqType, catId, token, timeoutMs, forceRefresh)
        return
    end if
    httpResult = PerformHttpGetWithRedirects(url, timeoutMs)

    if not httpResult.isOk then
        print "[JESSFLIX_LOG][" + UCase(reqType) + "_ERROR] HTTP " + httpResult.httpCode.ToStr() + " - " + SanitizeErrorMessage(httpResult.errorMessage)
        m.top.response = {
            requestToken: token,
            requestType: reqType,
            isSuccess: false,
            errorStatus: httpResult.errorStatus,
            httpCode: httpResult.httpCode,
            message: httpResult.errorMessage
        }
        return
    end if

    bodyStr = SafeToString(httpResult.body, "")
    httpResult.body = ""
    if Len(bodyStr) >= 3 and Left(bodyStr, 3) = (Chr(&hEF) + Chr(&hBB) + Chr(&hBF)) then
        bodyStr = Mid(bodyStr, 4)
    end if
    diag = InspectHttpResponsePayload(bodyStr, httpResult.httpCode, httpResult.contentType, "", 4, "Recebimento Xtream")

    if diag.isHtml then
        print "[JESSFLIX_LOG][" + UCase(reqType) + "_ERROR] Resposta HTML inesperada"
        m.top.response = {
            requestToken: token,
            requestType: reqType,
            isSuccess: false,
            errorStatus: "html_response",
            httpCode: httpResult.httpCode,
            message: "O servidor em " + sanitizedBase + " respondeu com uma página HTML em vez de dados da API. Verifique credenciais ou bloqueio no painel."
        }
        return
    end if

    json = ParseJson(bodyStr)
    bodyStr = "" ' Libera string imediatamente

    if json = invalid then
        print "[JESSFLIX_LOG][" + UCase(reqType) + "_ERROR] ParseJson retornou invalid"
        m.top.response = {
            requestToken: token,
            requestType: reqType,
            isSuccess: false,
            errorStatus: "incompatible_response",
            httpCode: httpResult.httpCode,
            message: "O servidor em " + sanitizedBase + " respondeu em formato incompatível (não-JSON)."
        }
        return
    end if

    ' Um objeto JSON de erro com HTTP 200 não é uma lista de catálogo válida; objetos PHP chaveados são convertidos.
    isCatalogRequest = (reqType = "live_categories" or reqType = "vod_categories" or reqType = "series_categories" or reqType = "live_streams" or reqType = "vod_streams" or reqType = "series_list")
    if isCatalogRequest and type(json) = "roAssociativeArray" then
        coerced = DiskCoerceJsonCatalogArray(json)
        if type(coerced) = "roArray" then json = coerced
    end if
    if isCatalogRequest and type(json) <> "roArray" then
        m.top.response = {
            requestToken: token, requestType: reqType, categoryId: catId,
            isSuccess: false, errorStatus: "incompatible_response",
            httpCode: httpResult.httpCode,
            message: "A API retornou JSON, mas não uma lista de catálogo."
        }
        return
    end if

    print "[JESSFLIX_LOG][XTREAM_PAYLOAD_PARSED] requestId=" + token.ToStr() + " type=" + reqType

    ' 1. Tratamento de Autenticação
    if reqType = "auth" then
        account = ParseXtreamAccountFromJson(cleanServer, user, json)
        if account = invalid then
            m.top.response = {
                requestToken: token,
                requestType: reqType,
                isSuccess: false,
                errorStatus: "incompatible_response",
                message: "Resposta inesperada da API: o servidor não retornou 'user_info'."
            }
            return
        end if

        if not account.isAuthorized then
            m.top.response = {
                requestToken: token,
                requestType: reqType,
                isSuccess: false,
                errorStatus: "invalid_credentials",
                message: "Credenciais inválidas ou conta não autorizada."
            }
            return
        end if

        m.top.response = {
            requestToken: token,
            requestType: reqType,
            isSuccess: true,
            errorStatus: "success",
            message: "Autenticado com sucesso!",
            account: account
        }
        return
    end if

    ' 2. Tratamento de Categorias
    if reqType = "live_categories" or reqType = "vod_categories" or reqType = "series_categories" then
        categories = [
            { id: "all", name: "Todas as Categorias" },
            { id: "favorites", name: "Favoritos" }
        ]
        if type(json) = "roArray" then
            for each rawCat in json
                cObj = ParseXtreamCategory(rawCat)
                if cObj <> invalid then
                    categories.Push(cObj)
                end if
            end for
        end if

        resPayload = {
            requestToken: token,
            requestType: reqType,
            isSuccess: true,
            categories: categories
        }
        cacheKey = scopeKey + "_" + reqType + "_" + catId + "_" + targetId.ToStr()
        WriteTempSessionCache(cacheKey, resPayload)
        m.top.response = resPayload
        return
    end if

    ' 3. Tratamento de Listagens de Streams (Canais, Filmes, Séries)
    if reqType = "live_streams" then
        totalRawCount = 0
        if type(json) = "roArray" then totalRawCount = json.Count()
        items = ParseCompleteXtreamCatalog(json, reqType)
        json = invalid
        liveCountsMeta = invalid
        if catId = "all" then
            sidxScopeLive = SafeToString(m.top.favoriteScopeKey, "")
            if sidxScopeLive = "" then sidxScopeLive = BuildAccountScopeKey(cleanServer, user)
            liveCountsMeta = PartitionWriteLiveStreams(sidxScopeLive, items)
        end if
        resPayload = {
            requestToken: token,
            requestType: reqType,
            categoryId: catId,
            isSuccess: true,
            items: items,
            categoryCounts: liveCountsMeta,
            isTruncated: false,
            totalCount: totalRawCount,
            diagnostics: {
                kind: "live",
                categoryId: catId,
                serverRawCount: totalRawCount,
                processedCount: items.Count(),
                discardedInvalid: totalRawCount - items.Count(),
                mem: SampleRokuMemory()
            }
        }
        LogMemorySnapshot("live_streams", "raw=" + totalRawCount.ToStr() + " kept=" + items.Count().ToStr())
        m.top.response = resPayload
        return
    end if

    if reqType = "short_epg" then
        epgCacheKey = scopeKey + "_" + targetId.ToStr()
        parsedEpg = ParseShortEpg(json)
        SaveChannelEpgCache(epgCacheKey, parsedEpg)
        print "[EPG][CACHE_SAVED] streamId=" + targetId.ToStr() + " listings=" + parsedEpg.Count().ToStr()
        print "[EPG_TRACE] stage=network_saved streamId=" + targetId.ToStr() + " listings=" + parsedEpg.Count().ToStr()
        m.top.response = {
            requestToken: token, requestType: reqType, targetId: targetId,
            isSuccess: true, httpCode: httpResult.httpCode, epg: parsedEpg
        }
        return
    end if

    if catId="favorite" and (reqType="vod_info" or reqType="series_info") then
        info=json.info
        if type(info)<>"roAssociativeArray" then info={}
        movie=json.movie_data
        if type(movie)<>"roAssociativeArray" then movie={}
        kind="movies":media="movie"
        if reqType="series_info" then kind="series":media="series"
        raw={stream_id:targetId,series_id:targetId,name:SafeToString(info.name,SafeToString(movie.name,"")),category_id:SafeToString(movie.category_id,SafeToString(info.category_id,"0")),cover:SafeToString(info.cover,SafeToString(info.movie_image,"")),container_extension:SafeToString(movie.container_extension,"")}
        row=DiskCompactRow(raw,kind,[user,pass])
        success=false
        if row<>invalid and raw.name<>"" then success=DiskWrite(DiskFavoritePath(m.top.favoriteScopeKey,media,targetId.ToStr()),FormatJson([row]))
        json=invalid
        m.top.response={requestToken:token,requestType:reqType,targetId:targetId,isSuccess:success}
        return
    end if

    ' 4. Detalhes de Filme (VOD Info)
    if reqType = "vod_info" then
        vodInfo = ParseXtreamVodInfo(json, targetId, "")
        json = invalid
        resPayload = {
            requestToken: token,
            requestType: reqType,
            targetId: targetId,
            isSuccess: (vodInfo <> invalid),
            vodInfo: vodInfo
        }
        cacheKey = scopeKey + "_" + reqType + "_" + catId + "_" + targetId.ToStr()

        m.top.response = resPayload
        return
    end if

    ' 5. Detalhes de Série (Series Info + Temporadas + Episódios)
    if reqType = "series_info" then
        seriesInfo = ParseXtreamSeriesInfo(json, targetId, "")
        json = invalid
        if seriesInfo <> invalid and catId <> "all" then seriesInfo.resumeLocation = SeriesResumeLocation(seriesInfo, catId)
        resPayload = {
            requestToken: token,
            requestType: reqType,
            targetId: targetId,
            catId: catId,
            isSuccess: (seriesInfo <> invalid),
            seriesInfo: seriesInfo
        }
        m.top.response = resPayload
        return
    end if
end sub

' Executa requisição HTTP GET com suporte a redirecionamentos, headers padrão do Fire TV e timeout controlado
function PerformHttpGetWithRedirects(initialUrl as string, timeoutMs as integer) as object
    clockTotal = PerfStart()
    currentUrl = initialUrl
    maxHops = 5
    ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) PlayerTV/1.0"

    for hop = 0 to maxHops
        remainingMs = timeoutMs
        if clockTotal <> invalid then remainingMs = timeoutMs - clockTotal.TotalMilliseconds()
        if remainingMs <= 0 then
            return {
                isOk: false,
                httpCode: 0,
                contentType: "",
                errorStatus: "timeout",
                errorMessage: "Tempo limite esgotado ao conectar em " + SanitizeUrl(currentUrl) + "."
            }
        end if
        sanitized = SanitizeUrl(currentUrl)
        ut = CreateObject("roUrlTransfer")
        if ut = invalid then
            return {
                isOk: false,
                httpCode: 0,
                contentType: "",
                errorStatus: "network_error",
                errorMessage: "Serviço de rede Roku indisponível para conectar em " + sanitized
            }
        end if

        port = CreateObject("roMessagePort")
        ut.SetMessagePort(port)
        ut.SetUrl(currentUrl)
        ut.SetCertificatesFile("common:/certs/ca-bundle.crt")
        ut.InitClientCertificates()
        ut.EnableEncodings(true)
        ut.RetainBodyOnError(true)
        ut.AddHeader("User-Agent", ua)
        ut.AddHeader("Accept", "application/json, */*")
        ut.AddHeader("Connection", "close")

        if not ut.AsyncGetToString() then
            return {
                isOk: false,
                httpCode: 0,
                contentType: "",
                errorStatus: "network_error",
                errorMessage: "Não foi possível iniciar a conexão com " + sanitized
            }
        end if

        msg = invalid
        while true
            if m.top <> invalid and m.top.cancelRequested = true then
                ut.AsyncCancel()
                return {
                    isOk: false,
                    httpCode: 0,
                    cancelled: true,
                    contentType: "",
                    errorStatus: "cancelled",
                    errorMessage: "Requisição cancelada por prioridade de navegação."
                }
            end if
            leftMs = remainingMs
            if clockTotal <> invalid then leftMs = timeoutMs - clockTotal.TotalMilliseconds()
            if leftMs <= 0 then exit while
            sliceMs = 250
            if leftMs < sliceMs then sliceMs = leftMs
            msg = wait(sliceMs, port)
            if msg <> invalid then exit while
        end while
        if msg = invalid then
            ut.AsyncCancel()
            return {
                isOk: false,
                httpCode: 0,
                contentType: "",
                errorStatus: "timeout",
                errorMessage: "Tempo limite esgotado ao conectar em " + sanitized + ". Verifique sua conexão ou servidor."
            }
        end if

        if type(msg) = "roUrlEvent" then
            code = msg.GetResponseCode()
            body = msg.GetString()
            headers = msg.GetResponseHeaders()
            ct = ""
            if headers <> invalid and headers.DoesExist("content-type") then
                ct = headers["content-type"]
            end if

            if code = 200 then
                return {
                    isOk: true,
                    httpCode: 200,
                    contentType: ct,
                    body: body,
                    errorStatus: "success",
                    errorMessage: ""
                }
            else if code = 301 or code = 302 or code = 303 or code = 307 or code = 308 then
                loc = HeaderValue(headers, "location")
                resolvedLoc = ""
                if loc <> "" then resolvedLoc = ResolveStreamRedirect(currentUrl, loc)
                if resolvedLoc <> "" and hop < maxHops then
                    currentUrl = resolvedLoc
                else
                    return {
                        isOk: false,
                        httpCode: code,
                        contentType: ct,
                        errorStatus: "redirect_failed",
                        errorMessage: "Redirecionamento HTTP " + code.ToStr() + " sem destino válido em " + sanitized
                    }
                end if
            else if code = 404 then
                return {
                    isOk: false,
                    httpCode: 404,
                    contentType: ct,
                    errorStatus: "endpoint_not_found",
                    errorMessage: "Conta ou endereço não encontrado (HTTP 404) em " + sanitized + ". Verifique usuário e senha."
                }
            else if code = 401 or code = 403 then
                return {
                    isOk: false,
                    httpCode: code,
                    contentType: ct,
                    errorStatus: "unauthorized",
                    errorMessage: "Acesso negado pelo servidor (HTTP " + code.ToStr() + "). Verifique suas credenciais."
                }
            else if code < 0 then
                reason = SanitizeErrorMessage(msg.GetFailureReason())
                return {
                    isOk: false,
                    httpCode: code,
                    contentType: ct,
                    errorStatus: "network_error",
                    errorMessage: "Falha de rede ao conectar em " + sanitized + " (" + reason + ")."
                }
            else
                return {
                    isOk: false,
                    httpCode: code,
                    contentType: ct,
                    errorStatus: "http_error",
                    errorMessage: "O servidor retornou código HTTP " + code.ToStr() + " em " + sanitized
                }
            end if
        end if
    end for

    return {
        isOk: false,
        httpCode: 0,
        contentType: "",
        errorStatus: "network_error",
        errorMessage: "Erro de rede ao conectar com " + sanitized
    }
end function

sub executeDiskCatalog(url as string, scope as string, reqType as string, category as string, token as integer, timeoutMs as integer, force as boolean)
    kind = "movies"
    if reqType = "series_list" then kind = "series"
    if category = "all" and timeoutMs < 45000 then timeoutMs = 45000
    if type(m.top.cleanupDescriptors)="roArray" then
        for each obsolete in m.top.cleanupDescriptors
            DiskDelete(obsolete)
        end for
    end if
    if type(m.pendingRawPrefix) = "roString" or type(m.pendingRawPrefix) = "String" then
        if m.pendingRawPrefix <> "" then
            fs = CreateObject("roFileSystem")
            for each dlRoot in DiskNavCandidateRoots()
                slashIdx = Instr(1, m.pendingRawPrefix, ":/")
                basePrefixName = m.pendingRawPrefix
                if slashIdx > 0 then basePrefixName = Mid(m.pendingRawPrefix, slashIdx + 2)
                leftovers = fs.Find(dlRoot, basePrefixName + "_dl_")
                if leftovers <> invalid then
                    for each file in leftovers
                        fs.Delete(dlRoot + file)
                    end for
                end if
            end for
            print "[JESSFLIX_LOG][TASK_PAYLOAD_RELEASED] interrupted_files=true"
        end if
    end if
    m.pendingRawPrefix = ""
    m.pendingDiskPrefix = ""
    ' Every RUN receives descriptors explicitly. Never purge another RUN's files.
    if type(m.top.diskDescriptors)="roArray" then
        m.diskCache=m.top.diskDescriptors
    else if type(m.diskCache)<>"roArray" then
        m.diskCache=[]
    end if
    m.diskScope=scope
    m.diskGeneration=SafeToInt(m.top.catalogGeneration,0)
    validCache = []
    for each entry in m.diskCache
        if DiskManifestValid(entry) then validCache.Push(entry)
    end for
    m.diskCache = validCache

    sidxScopeKey = SafeToString(m.top.favoriteScopeKey, "")
    if sidxScopeKey = "" then sidxScopeKey = BuildAccountScopeKey(NormalizeServerUrl(m.top.serverUrl), m.top.username.Trim())
    secrets = [m.top.username, m.top.password]

    response = {requestToken: token, requestType: reqType, categoryId: category, isSuccess: false, httpCode: 0, message: "Não foi possível preparar a categoria em armazenamento temporário. Tente novamente."}
    navRoot = DiskNavPrimaryRoot()
    prefix = navRoot + "jf_153_" + BuildM3uScopeKey("https://cache.invalid/" + scope + kind + category)
    fs = CreateObject("roFileSystem")
    clockLookup = PerfStart()

    if m.top.searchIndex = true then
        print "[SEARCH][INDEX_CATEGORY_BEGIN] kind=" + kind + " category=" + category
        ' Scenario A: Reuse valid navigation cache (jf_153_*) without HTTP if present
        if not force then
            existingNav = invalid
            for each entry in m.diskCache
                if entry.kind = kind and entry.categoryId = category then existingNav = entry
            end for
            if existingNav = invalid and fs <> invalid and fs.Exists(prefix + "_manifest.json") then
                candNav = ParseJson(ReadAsciiFile(prefix + "_manifest.json"))
                if candNav <> invalid and DiskManifestValid(candNav) and candNav.kind = kind and candNav.categoryId = category then existingNav = candNav
            end if
            if existingNav <> invalid then
                sidxSeg = invalid
                if SearchIndexHasValidSegment(sidxScopeKey, kind, category) then
                    sidxSeg = {categoryId: category, reused: true}
                else
                    sidxSeg = SearchIndexWriteFromNavManifest(sidxScopeKey, kind, category, existingNav, secrets)
                end if
                if sidxSeg <> invalid then
                    if m.top.promoteInteractive = true then
                        m.diskCache = DiskCachePut(m.diskCache, existingNav)
                        response.diskManifest = existingNav
                        response.promotedInteractive = true
                    end if
                    elapsedNavReuse = clockLookup.TotalMilliseconds()
                    print "[SEARCH][CACHE_HIT] type=nav_cache kind=" + kind + " category=" + category + " elapsedMs=" + elapsedNavReuse.ToStr()
                    print "[SEARCH][INDEX_CATEGORY_MS] kind=" + kind + " category=" + category + " httpMs=0 parseMs=0 normMs=0 chunkMs=0 diskMs=" + elapsedNavReuse.ToStr() + " metaMs=0 totalMs=" + elapsedNavReuse.ToStr() + " mode=nav_cache"
                    print "[SEARCH][INDEX_CATEGORY_END] kind=" + kind + " category=" + category + " source=nav_cache status=ok"
                    response.isSuccess = true
                    response.cacheHit = true
                    response.sidxSegment = sidxSeg
                    response.sidxIndexed = true
                    response.diskCatalogs = m.diskCache
                    m.top.response = response
                    return
                end if
            end if
            if SearchIndexHasValidSegment(sidxScopeKey, kind, category) then
                if m.top.promoteInteractive = true then
                    navFromSidx = SearchIndexMaterializeNavManifest(sidxScopeKey, kind, category, prefix, m.top.compactPolicy)
                    if navFromSidx <> invalid then
                        m.diskCache = DiskCachePut(m.diskCache, navFromSidx)
                        response.diskManifest = navFromSidx
                        response.promotedInteractive = true
                    end if
                end if
                elapsedSidxReuse = clockLookup.TotalMilliseconds()
                print "[SEARCH][CACHE_HIT] type=sidx_cache kind=" + kind + " category=" + category + " elapsedMs=" + elapsedSidxReuse.ToStr()
                print "[SEARCH][INDEX_CATEGORY_MS] kind=" + kind + " category=" + category + " httpMs=0 parseMs=0 normMs=0 chunkMs=0 diskMs=0 metaMs=0 totalMs=" + elapsedSidxReuse.ToStr() + " mode=sidx_cache"
                print "[SEARCH][INDEX_CATEGORY_END] kind=" + kind + " category=" + category + " source=sidx_cache status=ok"
                response.isSuccess = true
                response.cacheHit = true
                response.sidxSegment = {categoryId: category, reused: true}
                response.sidxIndexed = true
                response.diskCatalogs = m.diskCache
                m.top.response = response
                return
            end if
        end if
    else
        print "[CATEGORY][CACHE_LOOKUP] kind=" + kind + " category=" + category
        if not force then
            for i = 0 to m.diskCache.Count() - 1
                entry = m.diskCache[i]
                if entry.kind = kind and entry.categoryId = category then
                    entryPolluted = (category <> "all" and (entry.filterIgnored = true or entry.isGlobalDump = true or (SafeToInt(entry.matchCount, 0) = 0 and SafeToInt(entry.mismatchCount, 0) > 0)))
                    if entryPolluted then
                        m.diskCache.Delete(i)
                        DiskDelete(entry)
                        SearchIndexInvalidateSegment(sidxScopeKey, kind, category, "mem_cache_polluted")
                        exit for
                    end if
                    m.diskCache.Delete(i)
                    m.diskCache.Push(entry)
                    if (category = "all" or entry.filterIgnored <> true) and not SearchIndexHasValidSegment(sidxScopeKey, kind, category) then
                        SearchIndexWriteFromNavManifest(sidxScopeKey, kind, category, entry, secrets)
                    end if
                    elapsedHit = clockLookup.TotalMilliseconds()
                    print "[CATEGORY][CACHE_HIT] kind=" + kind + " category=" + category + " elapsedMs=" + elapsedHit.ToStr()
                    print "[JESSFLIX_LOG][CATEGORY_CACHE_HIT] kind=" + kind
                    CategoryTrace("CATEGORY_RESPONSE_RECEIVED", kind, category, SafeToInt(entry.totalAvailable, 0), token)
                    response.isSuccess = true
                    response.cacheHit = true
                    response.diskManifest = entry
                    response.sidxIndexed = (category = "all" or entry.filterIgnored <> true)
                    response.diskCatalogs = m.diskCache
                    m.top.response = response
                    return
                end if
            end for
            if fs <> invalid and fs.Exists(prefix + "_manifest.json") then
                cachedManifest = ParseJson(ReadAsciiFile(prefix + "_manifest.json"))
                if cachedManifest <> invalid and DiskManifestValid(cachedManifest) and cachedManifest.kind = kind and cachedManifest.categoryId = category then
                    cachedPolluted = (category <> "all" and (cachedManifest.filterIgnored = true or cachedManifest.isGlobalDump = true or (SafeToInt(cachedManifest.matchCount, 0) = 0 and SafeToInt(cachedManifest.mismatchCount, 0) > 0)))
                    if cachedPolluted then
                        DiskDelete(cachedManifest)
                        SearchIndexInvalidateSegment(sidxScopeKey, kind, category, "disk_manifest_polluted")
                    else
                        m.diskCache = DiskCachePut(m.diskCache, cachedManifest)
                        if (category = "all" or cachedManifest.filterIgnored <> true) and not SearchIndexHasValidSegment(sidxScopeKey, kind, category) then
                            SearchIndexWriteFromNavManifest(sidxScopeKey, kind, category, cachedManifest, secrets)
                        end if
                        if category = "all" and not PartitionCacheIsFresh(sidxScopeKey, kind, 21600) then
                            response.categoryCounts = PartitionWriteFromManifest(sidxScopeKey, kind, cachedManifest)
                        else
                            response.categoryCounts = PartitionReadCounts(sidxScopeKey)
                        end if
                        elapsedDiskHit = clockLookup.TotalMilliseconds()
                        print "[CATEGORY][CACHE_HIT] kind=" + kind + " category=" + category + " elapsedMs=" + elapsedDiskHit.ToStr() + " source=disk"
                        print "[JESSFLIX_LOG][CATEGORY_CACHE_HIT] kind=" + kind
                        CategoryTrace("CATEGORY_RESPONSE_RECEIVED", kind, category, SafeToInt(cachedManifest.totalAvailable, 0), token)
                        response.isSuccess = true
                        response.cacheHit = true
                        response.diskManifest = cachedManifest
                        response.sidxIndexed = (category = "all" or cachedManifest.filterIgnored <> true)
                        response.diskCatalogs = m.diskCache
                        m.top.response = response
                        return
                    end if
                end if
            end if
            ' Scenario B: Materialize navigation cache directly from valid SearchIndex segment with 0 HTTP
            if SearchIndexHasValidSegment(sidxScopeKey, kind, category) then
                materialized = SearchIndexMaterializeNavManifest(sidxScopeKey, kind, category, prefix, m.top.compactPolicy)
                if materialized <> invalid then
                    sidxPolluted = false
                    sidxPolluteReason = ""
                    if category <> "all" then
                        if materialized.filterIgnored = true or materialized.isGlobalDump = true then
                            sidxPolluted = true
                            sidxPolluteReason = "filter_ignored_or_global_dump"
                        else if SafeToInt(materialized.matchCount, 0) = 0 and SafeToInt(materialized.mismatchCount, 0) > 0 then
                            sidxPolluted = true
                            sidxPolluteReason = "zero_match_with_mismatch"
                        else if SafeToInt(materialized.totalAvailable, 0) > 0 and SafeToString(materialized.fingerprint, "") <> "" then
                            for each prevEntry in m.diskCache
                                if prevEntry.kind = kind and prevEntry.categoryId <> category and prevEntry.categoryId <> "all" then
                                    if SafeToString(prevEntry.fingerprint, "") = materialized.fingerprint then
                                        sidxPolluted = true
                                        sidxPolluteReason = "duplicate_fp_with_" + SafeToString(prevEntry.categoryId, "")
                                        exit for
                                    end if
                                end if
                            end for
                        end if
                    end if
                    if sidxPolluted then
                        print "[CATEGORY][SIDX_INVALIDATED_FALLTHROUGH] kind=" + kind + " category=" + category + " reason=" + sidxPolluteReason + " fp=" + SafeToString(materialized.fingerprint, "")
                        DiskDelete(materialized)
                        SearchIndexInvalidateSegment(sidxScopeKey, kind, category, sidxPolluteReason)
                        materialized = invalid
                    end if
                end if
                if materialized <> invalid then
                    m.diskCache = DiskCachePut(m.diskCache, materialized)
                    elapsedSidxHit = clockLookup.TotalMilliseconds()
                    sidxRangeKeys = "none"
                    if type(materialized.categoryRanges) = "roAssociativeArray" then
                        srk = []
                        for each k in materialized.categoryRanges
                            if srk.Count() < 12 then srk.Push(k)
                        end for
                        if srk.Count() > 0 then sidxRangeKeys = srk.Join(",")
                    end if
                    print "[CATEGORY][CACHE_HIT] kind=" + kind + " category=" + category + " elapsedMs=" + elapsedSidxHit.ToStr() + " source=sidx totalAvailable=" + SafeToInt(materialized.totalAvailable, 0).ToStr() + " match=" + SafeToInt(materialized.matchCount, 0).ToStr() + " mismatch=" + SafeToInt(materialized.mismatchCount, 0).ToStr() + " filterIgnored=" + (materialized.filterIgnored = true).ToStr() + " isGlobalDump=" + (materialized.isGlobalDump = true).ToStr() + " fp=" + SafeToString(materialized.fingerprint, "") + " rangeKeys=" + sidxRangeKeys
                    print "[JESSFLIX_LOG][CATEGORY_CACHE_HIT] kind=" + kind
                    response.isSuccess = true
                    response.cacheHit = true
                    response.diskManifest = materialized
                    response.sidxIndexed = true
                    response.diskCatalogs = m.diskCache
                    m.top.response = response
                    return
                end if
            end if
        end if
    end if

    m.pendingDiskPrefix = prefix
    rawPrefix = prefix
    if m.top.searchIndex = true then rawPrefix = navRoot + "jf_sidx_dl_" + BuildM3uScopeKey("https://cache.invalid/" + scope + kind + category)
    m.pendingRawPrefix = rawPrefix
    CategoryTrace("CATEGORY_REQUEST_START", kind, category, -1, token)
    CategoryTrace("CATEGORY_REQUEST_STARTED", kind, category, -1, token)
    CategoryTrace("CATEGORY_DOWNLOAD", kind, category, -1, token)
    print "[JESSFLIX_LOG][CATEGORY_LOAD_START] kind=" + kind
    rawPath = rawPrefix + "_dl_" + token.ToStr() + ".json"
    clockNetwork = PerfStart()
    print "[CATEGORY][NETWORK_BEGIN] kind=" + kind + " category=" + category
    downloaded = DiskCatalogDownload(url, rawPath, timeoutMs)
    elapsedNetwork = clockNetwork.TotalMilliseconds()
    rawJsonBytes = DiskFileSize(rawPath)
    dlReason = SafeToString(downloaded.reason, "unknown")
    print "[CATEGORY][NETWORK_END] kind=" + kind + " category=" + category + " elapsedMs=" + elapsedNetwork.ToStr() + " status=" + downloaded.httpCode.ToStr() + " bytes=" + rawJsonBytes.ToStr() + " reason=" + dlReason
    response.httpCode = downloaded.httpCode
    response.downloadReason = dlReason
    response.cancelled = m.top.cancelRequested=true
    CategoryTrace("CATEGORY_RESPONSE_RECEIVED", kind, category, SafeToInt(downloaded.httpCode, 0), token)
    CategoryTrace("CATEGORY_REQUEST_COMPLETE", kind, category, -1, token)

    wantNavManifest = (m.top.searchIndex <> true or m.top.promoteInteractive = true or category = "all")
    if downloaded.isOk and m.top.cancelRequested <> true then
        CategoryTrace("CATEGORY_PARSE", kind, category, -1, token)
        clockParse = PerfStart()
        print "[CATEGORY][PARSE_BEGIN] kind=" + kind + " category=" + category
        if wantNavManifest then
            manifest = DiskBuildFile(rawPath, prefix, kind, category, secrets)
            elapsedParse = clockParse.TotalMilliseconds()
            itemCount = 0
            if manifest <> invalid then itemCount = manifest.totalAvailable
            print "[CATEGORY][PARSE_END] kind=" + kind + " category=" + category + " elapsedMs=" + elapsedParse.ToStr() + " count=" + itemCount.ToStr()
            if m.top.cancelRequested = true then
                if manifest <> invalid then DiskDelete(manifest)
                manifest = invalid
                print "[CATEGORY][PARSE_CANCELLED] kind=" + kind + " category=" + category + " rawBytes=" + rawJsonBytes.ToStr()
            else if manifest <> invalid and rawJsonBytes > 16 and SafeToInt(manifest.totalAvailable, 0) = 0 then
                ' Arquivo nao vazio que resultou em 0 itens por cancelamento/truncamento nao grava manifesto vazio falso
                if SafeToInt(manifest.serverRawCount, 0) = 0 then
                    DiskDelete(manifest)
                    manifest = invalid
                    print "[CATEGORY][PARSE_ABORTED_EMPTY] kind=" + kind + " category=" + category + " rawBytes=" + rawJsonBytes.ToStr()
                end if
            end if
            if manifest <> invalid then
                if manifest.filterIgnored <> true and category <> "all" and SafeToInt(manifest.totalAvailable, 0) > 0 and SafeToString(manifest.fingerprint, "") <> "" then
                    for each prevEntry in m.diskCache
                        if prevEntry.kind = kind and prevEntry.categoryId <> category and prevEntry.categoryId <> "all" then
                            if SafeToString(prevEntry.fingerprint, "") = manifest.fingerprint then
                                print "[JESSFLIX_LOG][CATEGORY_FILTER_IGNORED] proof=duplicate_fingerprint kind=" + kind + " category=" + category + " matched=" + prevEntry.categoryId
                                manifest.filterIgnored = true
                                manifest.isGlobalDump = true
                                manifest.Delete("pageStats")
                                manifest.Delete("policyKey")
                                manifest.Delete("categoryRanges")
                                DiskWrite(prefix + "_manifest.json", FormatJson(manifest))
                                SearchIndexInvalidateSegment(sidxScopeKey, kind, category, "network_duplicate_fp")
                                exit for
                            end if
                        end if
                    end for
                end if
                CategoryTrace("CATEGORY_PARSE_COMPLETED", kind, category, itemCount, token)
                m.diskCache = DiskCachePut(m.diskCache, manifest)
                response.isSuccess = true
                response.diskManifest = manifest
                response.diskCatalogs = m.diskCache
                response.promotedInteractive = (m.top.promoteInteractive = true)
                response.diagnostics = {
                    kind: kind,
                    categoryId: category,
                    serverRawCount: SafeToInt(manifest.serverRawCount, itemCount),
                    processedCount: itemCount,
                    discardedInvalid: SafeToInt(manifest.discardedInvalid, 0),
                    discardedDuplicate: SafeToInt(manifest.discardedDuplicate, 0),
                    uncategorizedCount: SafeToInt(manifest.uncategorizedCount, 0),
                    rawJsonBytes: rawJsonBytes,
                    compactBytes: SafeToInt(manifest.bytes, 0),
                    parseElapsedMs: elapsedParse,
                    networkElapsedMs: elapsedNetwork,
                    mem: SampleRokuMemory()
                }
                LogMemorySnapshot("disk_" + kind + "_" + category, "raw=" + SafeToInt(manifest.serverRawCount, itemCount).ToStr() + " kept=" + itemCount.ToStr() + " uncat=" + SafeToInt(manifest.uncategorizedCount, 0).ToStr())
                if (category = "all" or manifest.filterIgnored <> true) and m.top.cancelRequested <> true then
                    sidxSeg = SearchIndexWriteFromNavManifest(sidxScopeKey, kind, category, manifest, secrets)
                    if sidxSeg <> invalid then
                        response.sidxSegment = sidxSeg
                        response.sidxIndexed = true
                    end if
                    response.categoryCounts = PartitionWriteFromManifest(sidxScopeKey, kind, manifest)
                end if
                if m.top.searchIndex = true then
                    totalCatMs = elapsedNetwork + elapsedParse
                    print "[SEARCH][INDEX_CATEGORY_MS] kind=" + kind + " category=" + category + " httpMs=" + elapsedNetwork.ToStr() + " parseMs=" + elapsedParse.ToStr() + " normMs=0 chunkMs=0 diskMs=0 metaMs=0 totalMs=" + totalCatMs.ToStr() + " count=" + manifest.totalAvailable.ToStr() + " mode=promoted_nav"
                    print "[SEARCH][INDEX_CATEGORY_END] kind=" + kind + " category=" + category + " count=" + manifest.totalAvailable.ToStr() + " promoted=true status=ok"
                end if
                print "[JESSFLIX_LOG][CATEGORY_LOAD_COMPLETE] kind=" + kind + " count=" + manifest.totalAvailable.ToStr() + " residentCount=0"
            else
                if m.top.cancelRequested <> true then
                    CategoryTrace("CATEGORY_LOAD_FAILED", kind, category, 0, token)
                    response.errorStatus = "parse_error"
                    response.message = "Resposta da categoria em formato incompatível ou incompleto."
                end if
                if m.top.searchIndex = true then
                    if m.top.cancelRequested = true then print "[SEARCH][PREEMPTED] kind=" + kind + " category=" + category + " stage=parse"
                    print "[SEARCH][INDEX_CATEGORY_END] kind=" + kind + " category=" + category + " status=failed"
                end if
            end if
        else
            ' Pure background SearchIndex build: writes ONLY jf_sidx_*, never touching DiskCachePut
            sidxSeg = SearchIndexBuildFromRawFile(rawPath, sidxScopeKey, kind, category, secrets, false)
            elapsedParse = clockParse.TotalMilliseconds()
            itemCount = 0
            if sidxSeg <> invalid then itemCount = SafeToInt(sidxSeg.count, 0)
            print "[CATEGORY][PARSE_END] kind=" + kind + " category=" + category + " elapsedMs=" + elapsedParse.ToStr() + " count=" + itemCount.ToStr()
            if sidxSeg <> invalid and m.top.cancelRequested <> true then
                CategoryTrace("CATEGORY_PARSE_COMPLETED", kind, category, itemCount, token)
                response.isSuccess = true
                response.sidxSegment = sidxSeg
                response.sidxIndexed = true
                response.diskCatalogs = m.diskCache
                response.diagnostics = {
                    kind: kind,
                    categoryId: category,
                    serverRawCount: SafeToInt(sidxSeg.serverRawCount, itemCount),
                    processedCount: itemCount,
                    discardedInvalid: SafeToInt(sidxSeg.discardedInvalid, 0),
                    discardedDuplicate: SafeToInt(sidxSeg.discardedDuplicate, 0),
                    uncategorizedCount: SafeToInt(sidxSeg.uncategorizedCount, 0),
                    rawJsonBytes: rawJsonBytes,
                    compactBytes: SafeToInt(sidxSeg.bytes, 0),
                    parseElapsedMs: elapsedParse,
                    networkElapsedMs: elapsedNetwork,
                    mem: SampleRokuMemory()
                }
                tInfo = sidxSeg.timings
                pMs = elapsedParse : nMs = 0 : cMs = 0 : dMs = 0 : mMs = 0 : pMode = "native_json"
                if type(tInfo) = "roAssociativeArray" then
                    pMs = SafeToInt(tInfo.parseMs, elapsedParse)
                    nMs = SafeToInt(tInfo.normMs, 0)
                    cMs = SafeToInt(tInfo.chunkMs, 0)
                    dMs = SafeToInt(tInfo.diskMs, 0)
                    mMs = SafeToInt(tInfo.metaMs, 0)
                    pMode = SafeToString(tInfo.mode, "native_json")
                end if
                totalCatMs = elapsedNetwork + elapsedParse
                print "[SEARCH][INDEX_CATEGORY_MS] kind=" + kind + " category=" + category + " httpMs=" + elapsedNetwork.ToStr() + " parseMs=" + pMs.ToStr() + " normMs=" + nMs.ToStr() + " chunkMs=" + cMs.ToStr() + " diskMs=" + dMs.ToStr() + " metaMs=" + mMs.ToStr() + " totalMs=" + totalCatMs.ToStr() + " count=" + itemCount.ToStr() + " mode=" + pMode
                print "[SEARCH][INDEX_CATEGORY_END] kind=" + kind + " category=" + category + " count=" + itemCount.ToStr() + " chunks=" + SafeToInt(sidxSeg.chunks, 0).ToStr() + " bytes=" + SafeToInt(sidxSeg.bytes, 0).ToStr() + " status=ok"
            else
                if m.top.cancelRequested = true then print "[SEARCH][PREEMPTED] kind=" + kind + " category=" + category + " stage=parse"
                print "[SEARCH][INDEX_CATEGORY_END] kind=" + kind + " category=" + category + " status=failed"
            end if
        end if
    else
        if m.top.cancelRequested <> true then
            CategoryTrace("CATEGORY_LOAD_FAILED", kind, category, SafeToInt(downloaded.httpCode, 0), token)
            response.errorStatus = "network_error"
            if SafeToInt(downloaded.httpCode, 0) > 0 then
                response.message = "Servidor retornou HTTP " + SafeToInt(downloaded.httpCode, 0).ToStr() + " ao carregar a categoria."
            else
                response.message = "Falha de rede ou tempo limite ao carregar a categoria."
            end if
        end if
        if m.top.searchIndex = true then
            endStatus = "failed"
            if m.top.cancelRequested = true then
                endStatus = "preempted"
                print "[SEARCH][PREEMPTED] kind=" + kind + " category=" + category + " stage=network"
            end if
            print "[SEARCH][INDEX_CATEGORY_END] kind=" + kind + " category=" + category + " status=" + endStatus
        end if
    end if
    CreateObject("roFileSystem").Delete(rawPath)
    m.pendingDiskPrefix = ""
    m.pendingRawPrefix = ""
    print "[JESSFLIX_LOG][TASK_PAYLOAD_RELEASED] disk_descriptor_only=true"
    response.cancelled=m.top.cancelRequested=true
    m.top.response = response
end sub
