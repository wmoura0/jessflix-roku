' =============================================================================
' M3uLoaderTask.brs — Download Seguro, Redirecionamento e Parsing de Listas M3U Reais
' Suporta listas grandes via AsyncGetToFile em tmp:/, redirecionamentos 301/302/307/308,
' fallback de User-Agent contra bloqueio de painéis IPTV e separação Live/VOD/Séries.
' =============================================================================
sub init()
    m.top.functionName = "executeM3uFetch"
end sub

sub executeM3uFetch()
    token = m.top.requestToken
    pName = m.top.playlistName.Trim()
    rawUrl = m.top.playlistUrl.Trim()
    timeoutMs = m.top.timeoutMs
    if timeoutMs <= 5000 then timeoutMs = 45000
    if pName = "" then pName = "Minha Lista M3U"

    validation = ValidateHttpUrl(rawUrl, true)
    if not validation.isValid then
        m.top.response = {
            requestToken: token,
            isSuccess: false,
            httpCode: 0,
            message: validation.errorMessage
        }
        return
    end if

    cleanUrl = validation.normalizedUrl
    sanitized = SanitizeUrl(cleanUrl)
    tempFilePath = "tmp:/jf_active_m3u_raw.m3u"

    ' Tentativa 1 com User-Agent padrão Fire TV (PlayerTV); se falhar, tenta VLC
    dlResult = DownloadM3uToFileWithRedirects(cleanUrl, tempFilePath, timeoutMs, "Mozilla/5.0 (Windows NT 10.0; Win64; x64) PlayerTV/1.0")
    if not dlResult.isOk and (dlResult.httpCode = 403 or dlResult.httpCode = 401 or dlResult.httpCode = 406 or dlResult.httpCode = 404) then
        dlResult = DownloadM3uToFileWithRedirects(cleanUrl, tempFilePath, timeoutMs, "VLC/3.0.20 LibVLC/3.0.20")
    end if

    if not dlResult.isOk then
        m.top.response = {
            requestToken: token,
            isSuccess: false,
            httpCode: dlResult.httpCode,
            message: dlResult.errorMessage
        }
        return
    end if

    fs = CreateObject("roFileSystem")
    if fs = invalid or not fs.Exists(tempFilePath) then
        m.top.response = {
            requestToken: token,
            isSuccess: false,
            httpCode: dlResult.httpCode,
            message: "Não foi possível ler o arquivo temporário da lista M3U em " + sanitized
        }
        return
    end if

    fileSize = 0
    if fs.Exists(tempFilePath) then
        fileStat = fs.Stat(tempFilePath)
        if fileStat <> invalid and fileStat.size <> invalid then
            fileSize = fileStat.size
        end if
    end if

    body = ReadAsciiFile(tempFilePath)
    fs.Delete(tempFilePath)

    diag = InspectHttpResponsePayload(body, dlResult.httpCode, dlResult.contentType, fileSize.ToStr(), 4, "Recebimento M3U")

    if diag.isHtml then
        m.top.response = {
            requestToken: token,
            isSuccess: false,
            httpCode: 200,
            message: "A URL informada respondeu HTTP 200 com página HTML (bloqueio ou erro de painel) em vez de lista M3U."
        }
        return
    end if

    if body = invalid or Len(body.Trim()) = 0 then
        m.top.response = {
            requestToken: token,
            isSuccess: false,
            httpCode: 200,
            message: "O servidor em " + sanitized + " respondeu HTTP 200, mas enviou uma lista vazia (0 bytes)."
        }
        return
    end if

    parsed = ParseM3uContent(body, 20000)
    ' Libera string bruta da memória imediatamente após o parse
    body = ""

    if not parsed.isValid then
        m.top.response = {
            requestToken: token,
            isSuccess: false,
            httpCode: 200,
            message: parsed.errorMessage
        }
        return
    end if

    m3uScope = BuildM3uScopeKey(cleanUrl)
    SaveM3uPlaylistEntry(pName, cleanUrl, parsed.totalEntries, parsed.liveCount, parsed.vodCount, parsed.seriesCount)
    savedPlaylists = LoadSavedM3uPlaylists()
    favs = LoadFavoritesList(m3uScope)
    cw = LoadContinueWatchingList(m3uScope)

    summaryParts = []
    if parsed.liveCount > 0 then summaryParts.Push(parsed.liveCount.ToStr() + " canais")
    if parsed.vodCount > 0 then summaryParts.Push(parsed.vodCount.ToStr() + " filmes")
    if parsed.seriesCount > 0 then summaryParts.Push(parsed.seriesCount.ToStr() + " séries")
    summaryText = summaryParts.Join(", ")
    if summaryText = "" then summaryText = parsed.totalEntries.ToStr() + " itens"

    m.top.response = {
        requestToken: token,
        isSuccess: true,
        httpCode: 200,
        scopeKey: m3uScope,
        hiddenCategories: LoadCategoryVisibility(m3uScope),
        playlistName: pName,
        playlistUrl: sanitized,
        rawPlaylistUrl: cleanUrl,
        channelCount: parsed.totalEntries,
        liveCount: parsed.liveCount,
        vodCount: parsed.vodCount,
        seriesCount: parsed.seriesCount,
        liveStreams: parsed.liveStreams,
        liveCategories: parsed.liveCategories,
        vodStreams: parsed.vodStreams,
        vodCategories: parsed.vodCategories,
        seriesList: parsed.seriesList,
        seriesCategories: parsed.seriesCategories,
        categories: parsed.categories,
        channels: parsed.channels,
        playlists: savedPlaylists,
        favorites: favs,
        continueWatching: cw,
        epgUrl: parsed.epgUrl,
        message: "Lista '" + pName + "' carregada: " + summaryText + "!"
    }
end sub

' Extrai URL de redirecionamento do cabeçalho Location (case-insensitive) e resolve caminhos relativos
function ResolveRedirectLocation(currentUrl as string, headers as dynamic) as string
    if headers = invalid or type(headers) <> "roAssociativeArray" then return ""
    locValue = ""
    for each hKey in headers
        if LCase(hKey) = "location" then
            locValue = SafeToString(headers[hKey], "")
            exit for
        end if
    end for
    if locValue = "" then return ""

    lowerLoc = LCase(locValue)
    if Left(lowerLoc, 7) = "http://" or Left(lowerLoc, 8) = "https://" then
        return locValue
    end if

    ' Resolve caminho relativo (/novo/caminho.m3u8) contra esquema+host da URL atual
    lowerCur = LCase(currentUrl)
    schemePrefix = "http://"
    restUrl = currentUrl
    if Left(lowerCur, 8) = "https://" then
        schemePrefix = "https://"
        restUrl = Mid(currentUrl, 9)
    else if Left(lowerCur, 7) = "http://" then
        schemePrefix = "http://"
        restUrl = Mid(currentUrl, 8)
    end if

    slashIdx = Instr(1, restUrl, "/")
    hostPart = restUrl
    if slashIdx > 0 then hostPart = Left(restUrl, slashIdx - 1)

    if Left(locValue, 1) = "/" then
        return schemePrefix + hostPart + locValue
    end if
    return schemePrefix + hostPart + "/" + locValue
end function

' Baixa a lista M3U diretamente para arquivo temporário seguindo até 5 redirecionamentos HTTP
function DownloadM3uToFileWithRedirects(initialUrl as string, destFilePath as string, timeoutMs as integer, userAgent as string) as object
    currentUrl = initialUrl
    maxHops = 5

    for hop = 0 to maxHops
        sanitized = SanitizeUrl(currentUrl)
        ut = CreateObject("roUrlTransfer")
        if ut = invalid then
            return {
                isOk: false,
                httpCode: 0,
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
        ut.AddHeader("User-Agent", userAgent)
        ut.AddHeader("Accept", "*/*")

        if not ut.AsyncGetToFile(destFilePath) then
            return {
                isOk: false,
                httpCode: 0,
                errorMessage: "Endereço M3U recusado pela pilha HTTP (" + sanitized + "). Verifique o formato da URL."
            }
        end if

        msg = wait(timeoutMs, port)
        if msg = invalid then
            ut.AsyncCancel()
            return {
                isOk: false,
                httpCode: 0,
                errorMessage: "Tempo limite esgotado (" + Int(timeoutMs / 1000).ToStr() + "s) ao baixar a lista M3U em " + sanitized + ". Verifique sua internet ou o servidor."
            }
        end if

        if type(msg) = "roUrlEvent" then
            code = msg.GetResponseCode()
            headers = msg.GetResponseHeaders()
            ct = ""
            if headers <> invalid and headers.DoesExist("content-type") then ct = headers["content-type"]
            if code = 200 or code = 206 then
                return {
                    isOk: true,
                    httpCode: code,
                    contentType: ct,
                    errorMessage: ""
                }
            else if code = 301 or code = 302 or code = 303 or code = 307 or code = 308 then
                nextUrl = ResolveRedirectLocation(currentUrl, msg.GetResponseHeaders())
                if nextUrl <> "" and hop < maxHops then
                    currentUrl = nextUrl
                else
                    return {
                        isOk: false,
                        httpCode: code,
                        errorMessage: "Redirecionamento HTTP " + code.ToStr() + " sem destino válido em " + sanitized
                    }
                end if
            else if code = 401 or code = 403 then
                return {
                    isOk: false,
                    httpCode: code,
                    errorMessage: "Acesso negado pelo servidor da lista M3U (HTTP " + code.ToStr() + "). Verifique usuário, senha ou validade da sua lista."
                }
            else if code = 404 then
                return {
                    isOk: false,
                    httpCode: 404,
                    errorMessage: "Lista M3U não encontrada no servidor (HTTP 404) em " + sanitized + ". Confira a URL digitada."
                }
            else if code < 0 then
                reason = SanitizeErrorMessage(msg.GetFailureReason())
                return {
                    isOk: false,
                    httpCode: code,
                    errorMessage: "Erro de conexão de rede ao acessar " + sanitized + " (" + reason + ")."
                }
            else
                return {
                    isOk: false,
                    httpCode: code,
                    errorMessage: "O servidor da lista M3U respondeu com erro HTTP " + code.ToStr() + " em " + sanitized + "."
                }
            end if
        else
            return {
                isOk: false,
                httpCode: 0,
                errorMessage: "Evento inesperado ao baixar lista M3U em " + sanitized
            }
        end if
    end for

    return {
        isOk: false,
        httpCode: 310,
        errorMessage: "Número máximo de redirecionamentos excedido ao baixar a lista M3U."
    }
end function
