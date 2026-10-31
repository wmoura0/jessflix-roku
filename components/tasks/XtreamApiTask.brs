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

    scopeKey = BuildAccountScopeKey(cleanServer, user)

    ' Verifica cache temporário de sessão em tmp:/ quando não for forceRefresh
    if not forceRefresh and reqType <> "auth" then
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
        url = url + "&action=get_short_epg&stream_id=" + targetId.ToStr() + "&limit=4"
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

    bodyStr = httpResult.body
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

    ' Um objeto JSON de erro com HTTP 200 não é uma lista de catálogo válida.
    isCatalogRequest = (reqType = "live_categories" or reqType = "vod_categories" or reqType = "series_categories" or reqType = "live_streams" or reqType = "vod_streams" or reqType = "series_list")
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
    if reqType = "live_streams" or reqType = "vod_streams" or reqType = "series_list" then
        items = []
        totalRawCount = 0
        if type(json) = "roArray" then
            totalRawCount = json.Count()
            ' Limite prudente para o modelo de memória Roku Express (512MB/1GB)
            maxCount = 200
            for each rawItem in json
                if items.Count() >= maxCount then exit for
                parsedItem = invalid
                if reqType = "live_streams" then
                    parsedItem = ParseXtreamLiveStream(rawItem)
                else if reqType = "vod_streams" then
                    parsedItem = ParseXtreamVodStream(rawItem)
                else if reqType = "series_list" then
                    parsedItem = ParseXtreamSeriesItem(rawItem)
                end if
                if parsedItem <> invalid then
                    items.Push(parsedItem)
                end if
            end for
        end if

        resPayload = {
            requestToken: token,
            requestType: reqType,
            categoryId: catId,
            isSuccess: true,
            items: items,
            isTruncated: (totalRawCount > 200),
            totalCount: totalRawCount
        }
        ' Salva cache apenas se lista for moderada para evitar lentidão
        if items.Count() < 500 then
            cacheKey = scopeKey + "_" + reqType + "_" + catId + "_" + targetId.ToStr()
            WriteTempSessionCache(cacheKey, resPayload)
        end if
        m.top.response = resPayload
        return
    end if

    ' 4. Detalhes de Filme (VOD Info)
    if reqType = "vod_info" then
        vodInfo = ParseXtreamVodInfo(json, targetId, "")
        resPayload = {
            requestToken: token,
            requestType: reqType,
            targetId: targetId,
            isSuccess: (vodInfo <> invalid),
            vodInfo: vodInfo
        }
        cacheKey = scopeKey + "_" + reqType + "_" + catId + "_" + targetId.ToStr()
        WriteTempSessionCache(cacheKey, resPayload)
        m.top.response = resPayload
        return
    end if

    ' 5. Detalhes de Série (Series Info + Temporadas + Episódios)
    if reqType = "series_info" then
        seriesInfo = ParseXtreamSeriesInfo(json, targetId, "")
        resPayload = {
            requestToken: token,
            requestType: reqType,
            targetId: targetId,
            isSuccess: (seriesInfo <> invalid),
            seriesInfo: seriesInfo
        }
        cacheKey = scopeKey + "_" + reqType + "_" + catId + "_" + targetId.ToStr()
        WriteTempSessionCache(cacheKey, resPayload)
        m.top.response = resPayload
        return
    end if
end sub

' Executa requisição HTTP GET com suporte a redirecionamentos, headers padrão do Fire TV e timeout controlado
function PerformHttpGetWithRedirects(initialUrl as string, timeoutMs as integer) as object
    currentUrl = initialUrl
    maxHops = 5
    ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) PlayerTV/1.0"

    for hop = 0 to maxHops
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

        if not ut.AsyncGetToString() then
            return {
                isOk: false,
                httpCode: 0,
                contentType: "",
                errorStatus: "network_error",
                errorMessage: "Não foi possível iniciar a conexão com " + sanitized
            }
        end if

        msg = wait(timeoutMs, port)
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
                loc = ""
                if headers <> invalid then
                    if headers.DoesExist("location") then
                        loc = headers["location"]
                    else if headers.DoesExist("Location") then
                        loc = headers["Location"]
                    end if
                end if
                if loc <> "" and hop < maxHops then
                    currentUrl = loc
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
