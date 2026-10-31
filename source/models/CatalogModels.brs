' =============================================================================
' CatalogModels.brs — Modelos de Dados, Construtores e Parsers Seguros
' Espelha os contratos funcionais da referência Fire TV para Roku OS
' =============================================================================

' Converte valor dinamico (int, float, string ou invalid) em string segura
function SafeToString(rawValue as dynamic, defaultStr = "" as string) as string
    if rawValue = invalid then return defaultStr
    t = type(rawValue)
    if t = "roString" or t = "String" then
        trimmed = rawValue.Trim()
        if Len(trimmed) = 0 then return defaultStr
        return trimmed
    else if t = "roInt" or t = "roInteger" or t = "Integer" or t = "LongInteger" then
        return rawValue.ToStr().Trim()
    else if t = "roFloat" or t = "Float" or t = "roDouble" or t = "Double" then
        return Str(rawValue).Trim()
    else if t = "roBoolean" or t = "Boolean" then
        if rawValue then return "1" else return "0"
    end if
    return defaultStr
end function

' Converte valor dinamico em inteiro seguro
function SafeToInt(rawValue as dynamic, defaultInt = 0 as integer) as integer
    if rawValue = invalid then return defaultInt
    t = type(rawValue)
    if t = "roInt" or t = "roInteger" or t = "Integer" or t = "LongInteger" then
        return int(rawValue)
    else if t = "roFloat" or t = "Float" or t = "roDouble" or t = "Double" then
        return int(rawValue)
    else if t = "roString" or t = "String" then
        trimmed = rawValue.Trim()
        if Len(trimmed) = 0 then return defaultInt
        return trimmed.ToInt()
    end if
    return defaultInt
end function

' Formata timestamp Unix (segundos) em DD/MM/AAAA
function FormatUnixTimestampDate(rawVal as dynamic) as string
    ts = SafeToInt(rawVal, 0)
    if ts <= 100000 then return "Ativo / Indeterminado"
    dt = CreateObject("roDateTime")
    dt.FromSeconds(ts)
    dayStr = Right("0" + dt.GetDayOfMonth().ToStr(), 2)
    monthStr = Right("0" + dt.GetMonth().ToStr(), 2)
    yearStr = dt.GetYear().ToStr()
    return dayStr + "/" + monthStr + "/" + yearStr
end function

' Decodifica texto Base64 quando aplicavel (usado no EPG Xtream Codes)
function DecodeBase64IfNeeded(rawVal as dynamic) as string
    strVal = SafeToString(rawVal, "")
    if Len(strVal) = 0 then return ""
    if (Len(strVal) mod 4) = 0 and Len(strVal) >= 4 then
        regexB64 = CreateObject("roRegex", "^[A-Za-z0-9+/=]+$", "")
        if regexB64.IsMatch(strVal) then
            ba = CreateObject("roByteArray")
            ba.FromBase64String(strVal)
            decoded = ba.ToAsciiString()
            if decoded <> invalid and Len(decoded.Trim()) > 0 then
                return decoded.Trim()
            end if
        end if
    end if
    return strVal
end function

' Filtra string rapidamente para slug ASCII alfanumérico sem alocar roRegex em loops grandes
function FastSlugifyIdentifier(rawText as string, maxChars = 24 as integer) as string
    if rawText = invalid or Len(rawText) = 0 then return "item"
    lowerTxt = LCase(rawText.Trim())
    slugOut = ""
    lastWasUnderscore = false
    for idx = 1 to Len(lowerTxt)
        cCode = Asc(Mid(lowerTxt, idx, 1))
        isAlpha = (cCode >= 97 and cCode <= 122)
        isNum = (cCode >= 48 and cCode <= 57)
        if isAlpha or isNum then
            slugOut = slugOut + Chr(cCode)
            lastWasUnderscore = false
        else if not lastWasUnderscore and Len(slugOut) > 0 then
            slugOut = slugOut + "_"
            lastWasUnderscore = true
        end if
        if Len(slugOut) >= maxChars then exit for
    end for
    if Right(slugOut, 1) = "_" and Len(slugOut) > 1 then
        slugOut = Left(slugOut, Len(slugOut) - 1)
    end if
    if slugOut = "" then return "item"
    return slugOut
end function

' Extrai a parte estrutural final da URL (sem expor usuario/senha no hash ou identificador)
function ExtractSafeUrlTailForHash(streamUrl as string) as string
    if streamUrl = invalid then return ""
    uTrim = streamUrl.Trim()
    if Len(uTrim) = 0 then return ""

    ' Remove query string se existir credencial e pega o último segmento do path + host sem auth
    qMark = Instr(1, uTrim, "?")
    noQuery = uTrim
    if qMark > 1 then noQuery = Left(uTrim, qMark - 1)

    lastSlash = 0
    for sIdx = Len(noQuery) to 1 step -1
        if Mid(noQuery, sIdx, 1) = "/" then
            lastSlash = sIdx
            exit for
        end if
    end for

    tailPart = noQuery
    if lastSlash > 0 and lastSlash < Len(noQuery) then
        tailPart = Mid(noQuery, lastSlash + 1)
    end if
    return LCase(tailPart)
end function

' Constroi um identificador estavel e sem colisão para itens M3U (hash djb2 31-bit positivo sem roRegex)
' Garante que dois canais distintos que compartilhem o mesmo tvg-id (ex: Globo FHD e Globo HD) tenham IDs distintos!
function BuildStableM3uChannelId(name as string, streamUrl as string, tvgId as string) as string
    safeName = ""
    if name <> invalid then safeName = LCase(name.Trim())
    safeTail = ExtractSafeUrlTailForHash(streamUrl)
    safeTvg = ""
    if tvgId <> invalid then safeTvg = LCase(tvgId.Trim())

    rawKey = safeName + "|" + safeTail + "|" + safeTvg
    hashVal = 5381
    for i = 1 to Len(rawKey)
        chCode = Asc(Mid(rawKey, i, 1))
        hashVal = (((hashVal mod 65000000) * 33) + chCode) mod 1073741824
    end for

    cleanSlug = FastSlugifyIdentifier(safeName, 20)
    hashInt = int(hashVal)
    if hashInt < 0 then hashInt = -hashInt
    return "ch_" + cleanSlug + "_" + LCase(StrI(hashInt, 16).Trim())
end function

' Constroi um identificador estavel para séries agrupadas a partir de lista M3U
function BuildStableM3uSeriesId(seriesTitle as string, groupTitle = "" as string) as string
    sName = ""
    if seriesTitle <> invalid then sName = LCase(seriesTitle.Trim())
    gName = ""
    if groupTitle <> invalid then gName = LCase(groupTitle.Trim())

    rawKey = "series|" + sName + "|" + gName
    hashVal = 5381
    for i = 1 to Len(rawKey)
        chCode = Asc(Mid(rawKey, i, 1))
        hashVal = (((hashVal mod 65000000) * 33) + chCode) mod 1073741824
    end for

    cleanSlug = FastSlugifyIdentifier(sName, 20)
    hashInt = int(hashVal)
    if hashInt < 0 then hashInt = -hashInt
    return "ser_m3u_" + cleanSlug + "_" + LCase(StrI(hashInt, 16).Trim())
end function

' Normaliza tipo de mídia para comparações consistentes em Favoritos e Progresso
function NormalizeMediaTypeKey(rawType as dynamic) as string
    tStr = LCase(SafeToString(rawType, "live"))
    if tStr = "m3u" or tStr = "channel" or tStr = "tv" or tStr = "live" then return "live"
    if tStr = "vod" or tStr = "movie" or tStr = "filme" then return "movie"
    if tStr = "series" or tStr = "serie" or tStr = "série" then return "series"
    return tStr
end function

' Detecta categorias ou grupos adultos (paridade com XtreamCatalogScreen.isAdultCategory no Fire TV)
function IsAdultCategoryText(rawText as dynamic) as boolean
    txt = LCase(SafeToString(rawText, ""))
    if txt = "" then return false
    txt = txt.Replace("ó", "o").Replace("Ó", "o").Replace("é", "e").Replace("ê", "e")
    pattern = "(^|[^a-z0-9])(xxx|adult(o|os|s)?|18[+]|[+]18|porn(o|ografia|ografico)?|erotic(o|a|os|as)?|hentai)([^a-z0-9]|$)"
    return CreateObject("roRegex", pattern, "i").IsMatch(txt)
end function

' Verifica se um item de mídia pertence a grupo/categoria adulto para ocultá-lo das vitrines da Home
function IsAdultMediaItem(itemObj as object, catNameMap = invalid as dynamic) as boolean
    if itemObj = invalid or type(itemObj) <> "roAssociativeArray" then return false
    cId = SafeToString(itemObj.categoryId, "")
    if catNameMap <> invalid and type(catNameMap) = "roAssociativeArray" and cId <> "" and cId <> "0" then
        if catNameMap.DoesExist(cId) then
            value = catNameMap[cId]
            if type(value) = "Boolean" or type(value) = "roBoolean" then return (value = true)
            return IsAdultCategoryText(value)
        end if
        ' Unknown category IDs are withheld until category metadata is available.
        return true
    end if
    grp = SafeToString(itemObj.groupTitle, SafeToString(itemObj.category, ""))
    if IsAdultCategoryText(grp) then return true
    return IsAdultCategoryText(SafeToString(itemObj.title, SafeToString(itemObj.name, "")))
end function

' Constrói URL M3U padrão Xtream (get.php?username=...&password=...&type=m3u_plus&output=ts)
function BuildXtreamGetPhpM3uUrl(serverUrl as string, username as string, password as string) as string
    cleanSrv = NormalizeServerUrl(serverUrl)
    cleanUsr = SafeToString(username, "")
    cleanPwd = SafeToString(password, "")
    if cleanSrv = "" or cleanUsr = "" or cleanPwd = "" then return ""
    encUsr = PercentEncodeComponent(cleanUsr)
    encPwd = PercentEncodeComponent(cleanPwd)
    return cleanSrv + "/get.php?username=" + encUsr + "&password=" + encPwd + "&type=m3u_plus&output=ts"
end function

' =============================================================================
' PARSERS DE RESPOSTA XTREAM CODES (Paridade com lib/models/xtream_*.dart)
' =============================================================================

' Parseia resposta de autenticacao XtreamAccount
function ParseXtreamAccountFromJson(serverUrl as string, username as string, json as object) as object
    if json = invalid or type(json) <> "roAssociativeArray" then return invalid

    userInfo = json.user_info
    if userInfo = invalid or type(userInfo) <> "roAssociativeArray" then return invalid

    authVal = SafeToString(userInfo.auth, "0")
    statusRaw = SafeToString(userInfo.status, "")
    isAuth = (authVal = "1" or LCase(statusRaw) = "active")

    statusStr = statusRaw
    if statusStr = "" then
        if isAuth then statusStr = "Active" else statusStr = "Inactive"
    end if

    expFormatted = FormatUnixTimestampDate(userInfo.exp_date)
    maxConn = SafeToInt(userInfo.max_connections, 1)
    activeConn = SafeToInt(userInfo.active_cons, 0)
    normSrv = NormalizeServerUrl(serverUrl)

    return {
        serverUrl: normSrv,
        username: username.Trim(),
        allowedOutputFormats: userInfo.allowed_output_formats,
        isAuthorized: isAuth,
        isAuthenticated: isAuth,
        status: statusStr,
        expirationDateFormatted: expFormatted,
        maxConnections: maxConn,
        activeConnections: activeConn
    }
end function

' Parseia uma categoria XtreamCategory
function ParseXtreamCategory(json as object) as object
    if json = invalid or type(json) <> "roAssociativeArray" then return invalid
    catId = SafeToString(json.category_id, "0")
    catName = SafeToString(json.category_name, "Sem categoria")
    parentId = SafeToInt(json.parent_id, 0)
    return {
        isAdult: (json.is_adult = true or SafeToString(json.is_adult, "0") = "1"),
        id: catId,
        name: catName,
        categoryId: catId,
        categoryName: catName,
        parentId: parentId
    }
end function

' Parseia um canal de TV ao vivo XtreamLiveStream
function ParseXtreamLiveStream(json as object) as object
    if json = invalid or type(json) <> "roAssociativeArray" then return invalid
    streamId = SafeToInt(json.stream_id, 0)
    name = SafeToString(json.name, "Canal sem nome")
    icon = SafeToString(json.stream_icon, "")
    catId = SafeToString(json.category_id, "0")
    epgId = SafeToString(json.epg_channel_id, "")
    directSrc = SafeToString(json.direct_source, "")
    num = SafeToInt(json.num, 0)

    return {
        id: streamId.ToStr(),
        streamId: streamId,
        num: num,
        title: name,
        name: name,
        subtitle: "Canal #" + streamId.ToStr() + " • TV ao Vivo",
        iconUrl: icon,
        categoryId: catId,
        epgChannelId: epgId,
        directSource: directSrc,
        badge: "AO VIVO",
        itemType: "live",
        contentType: "live"
    }
end function

' Parseia um filme XtreamVodStream
function ParseXtreamVodStream(json as object) as object
    if json = invalid or type(json) <> "roAssociativeArray" then return invalid
    streamId = SafeToInt(json.stream_id, 0)
    name = SafeToString(json.name, "Filme sem título")
    icon = SafeToString(json.stream_icon, "")
    rating = SafeToString(json.rating, "")
    catId = SafeToString(json.category_id, "0")
    ext = LCase(SafeToString(json.container_extension, ""))
    addedTs = SafeToInt(json.added, 0)

    subText = "Filme VOD (" + UCase(ext) + ")"
    if rating <> "" and rating <> "0" then
        subText = "★ " + rating + " • " + subText
    end if

    return {
        id: streamId.ToStr(),
        streamId: streamId,
        title: name,
        name: name,
        subtitle: subText,
        iconUrl: icon,
        rating: rating,
        categoryId: catId,
        containerExtension: ext,
        directSource: SafeToString(json.direct_source, ""),
        addedTimestamp: addedTs,
        badge: "FILME",
        itemType: "movie",
        contentType: "movie"
    }
end function

' Parseia uma serie XtreamSeriesItem
function ParseXtreamSeriesItem(json as object) as object
    if json = invalid or type(json) <> "roAssociativeArray" then return invalid
    seriesId = SafeToInt(json.series_id, 0)
    name = SafeToString(json.name, "Série sem título")
    cover = SafeToString(json.cover, "")
    plot = SafeToString(json.plot, "")
    genre = SafeToString(json.genre, "")
    rating = SafeToString(json.rating, "")
    catId = SafeToString(json.category_id, "0")
    lastMod = SafeToInt(json.last_modified, SafeToInt(json.added, 0))

    subText = "Série sob demanda"
    if genre <> "" then subText = genre
    if rating <> "" and rating <> "0" then subText = "★ " + rating + " • " + subText

    return {
        id: seriesId.ToStr(),
        seriesId: seriesId,
        title: name,
        name: name,
        subtitle: subText,
        iconUrl: cover,
        cover: cover,
        plot: plot,
        genre: genre,
        rating: rating,
        categoryId: catId,
        addedTimestamp: SafeToInt(json.added, 0),
        lastModifiedTimestamp: lastMod,
        badge: "SÉRIE",
        itemType: "series",
        contentType: "series"
    }
end function

' Parseia detalhes de um filme (get_vod_info) -> XtreamVodInfo
function ParseXtreamVodInfo(json as object, fallbackStreamId as integer, fallbackTitle as string) as object
    if json = invalid or type(json) <> "roAssociativeArray" then return invalid

    info = {}
    if json.info <> invalid and type(json.info) = "roAssociativeArray" then
        info = json.info
    end if

    movieData = {}
    if json.movie_data <> invalid and type(json.movie_data) = "roAssociativeArray" then
        movieData = json.movie_data
    end if

    streamId = SafeToInt(movieData.stream_id, SafeToInt(info.stream_id, fallbackStreamId))
    name = SafeToString(info.name, SafeToString(movieData.name, fallbackTitle))
    plot = SafeToString(info.plot, SafeToString(info.description, "Sinopse não informada pelo servidor."))
    castStr = SafeToString(info.cast, SafeToString(info.actors, ""))
    director = SafeToString(info.director, "")
    genre = SafeToString(info.genre, "")
    releaseDate = SafeToString(info.releasedate, SafeToString(info.releaseDate, ""))
    duration = SafeToString(info.duration, "")
    durationSecs = SafeToInt(info.duration_secs, 0)
    rating = SafeToString(info.rating, "")
    cover = SafeToString(info.movie_image, SafeToString(info.cover_big, ""))
    ext = LCase(SafeToString(movieData.container_extension, ""))
    if ext = "" then ext = LCase(SafeToString(info.container_extension, ""))
    directSource = SafeToString(movieData.direct_source, "")
    if directSource = "" then directSource = SafeToString(info.direct_source, "")

    backdrop = ""
    if info.backdrop_path <> invalid then
        if type(info.backdrop_path) = "roArray" and info.backdrop_path.Count() > 0 then
            backdrop = SafeToString(info.backdrop_path[0], "")
        else
            backdrop = SafeToString(info.backdrop_path, "")
        end if
    end if

    return {
        directSource: directSource,
        streamId: streamId,
        name: name,
        plot: plot,
        cast: castStr,
        director: director,
        genre: genre,
        releaseDate: releaseDate,
        duration: duration,
        durationSecs: durationSecs,
        rating: rating,
        cover: cover,
        backdrop: backdrop,
        containerExtension: ext
    }
end function

' Parseia detalhes completos, temporadas e episodios de uma serie (get_series_info) -> XtreamSeriesInfo
function ParseXtreamSeriesInfo(json as object, fallbackSeriesId as integer, fallbackTitle as string) as object
    if json = invalid or type(json) <> "roAssociativeArray" then return invalid

    info = {}
    if json.info <> invalid and type(json.info) = "roAssociativeArray" then
        info = json.info
    end if

    name = SafeToString(info.name, fallbackTitle)
    plot = SafeToString(info.plot, "Selecione uma temporada e episódio para assistir.")
    genre = SafeToString(info.genre, "")
    rating = SafeToString(info.rating, "")
    releaseDate = SafeToString(info.releaseDate, SafeToString(info.releasedate, ""))
    cover = SafeToString(info.cover, "")

    episodesBySeason = {}
    seasonNumbersMap = {}
    rawEpisodes = json.episodes

    if rawEpisodes <> invalid and type(rawEpisodes) = "roAssociativeArray" then
        for each seasonKey in rawEpisodes
            seasonNum = SafeToInt(seasonKey, 1)
            sKey = seasonNum.ToStr()
            epArray = rawEpisodes[seasonKey]
            if epArray <> invalid and type(epArray) = "roArray" then
                parsedList = []
                idx = 1
                for each epJson in epArray
                    if type(epJson) = "roAssociativeArray" then
                        epObj = ParseXtreamSeriesEpisode(epJson, seasonNum, idx)
                        if epObj <> invalid then
                            parsedList.Push(epObj)
                            idx = idx + 1
                        end if
                    end if
                end for
                if parsedList.Count() > 0 then
                    episodesBySeason[sKey] = parsedList
                    seasonNumbersMap[sKey] = seasonNum
                end if
            end if
        end for
    else if rawEpisodes <> invalid and type(rawEpisodes) = "roArray" then
        idx = 1
        for each epJson in rawEpisodes
            if type(epJson) = "roAssociativeArray" then
                sNum = SafeToInt(epJson.season, 1)
                sKey = sNum.ToStr()
                if not episodesBySeason.DoesExist(sKey) then
                    episodesBySeason[sKey] = []
                    seasonNumbersMap[sKey] = sNum
                end if
                epObj = ParseXtreamSeriesEpisode(epJson, sNum, idx)
                if epObj <> invalid then
                    episodesBySeason[sKey].Push(epObj)
                    idx = idx + 1
                end if
            end if
        end for
    end if

    ' Ordena numeros de temporadas em ordem crescente
    sortedSeasons = []
    for each k in seasonNumbersMap
        sortedSeasons.Push(seasonNumbersMap[k])
    end for

    for i = 0 to sortedSeasons.Count() - 2
        for j = i + 1 to sortedSeasons.Count() - 1
            if sortedSeasons[j] < sortedSeasons[i] then
                tmp = sortedSeasons[i]
                sortedSeasons[i] = sortedSeasons[j]
                sortedSeasons[j] = tmp
            end if
        end for
    end for

    seasonsList = []
    for each sNum in sortedSeasons
        sKey = sNum.ToStr()
        epCount = 0
        if episodesBySeason.DoesExist(sKey) then
            epCount = episodesBySeason[sKey].Count()
        end if
        seasonsList.Push({
            seasonNumber: sNum,
            name: "Temporada " + sNum.ToStr(),
            episodeCount: epCount
        })
    end for

    episodeLocations = {}
    for seasonIndex = 0 to seasonsList.Count() - 1
        season = seasonsList[seasonIndex]
        episodes = episodesBySeason[season.seasonNumber.ToStr()]
        for index = 0 to episodes.Count() - 1
            episodeLocations[episodes[index].id] = {seasonIndex: seasonIndex, episodeIndex: index}
        end for
    end for

    return {
        seriesId: fallbackSeriesId,
        name: name,
        plot: plot,
        genre: genre,
        rating: rating,
        releaseDate: releaseDate,
        cover: cover,
        seasons: seasonsList,
        episodesBySeason: episodesBySeason,
        episodeLocations: episodeLocations
    }
end function

' Parseia um episodio individual de serie Xtream
function ParseXtreamSeriesEpisode(epJson as object, fallbackSeason as integer, fallbackEpNum as integer) as object
    info = {}
    if epJson.info <> invalid and type(epJson.info) = "roAssociativeArray" then
        info = epJson.info
    end if

    epId = SafeToInt(epJson.id, SafeToInt(epJson.episode_id, SafeToInt(epJson.stream_id, SafeToInt(info.id, 0))))
    epNum = SafeToInt(epJson.episode_num, SafeToInt(info.episode_num, fallbackEpNum))
    seasonNum = SafeToInt(epJson.season, SafeToInt(info.season, fallbackSeason))
    rawTitle = SafeToString(epJson.title, SafeToString(info.title, "Episódio " + epNum.ToStr()))
    ext = LCase(SafeToString(epJson.container_extension, ""))
    if ext = "" then ext = LCase(SafeToString(info.container_extension, ""))
    plot = SafeToString(info.plot, SafeToString(epJson.plot, ""))
    duration = SafeToString(info.duration, "")
    durationSecs = SafeToInt(info.duration_secs, 0)
    directSrc = SafeToString(epJson.direct_source, "")
    if directSrc = "" then directSrc = SafeToString(info.direct_source, "")

    return {
        id: epId.ToStr(),
        streamId: epId,
        episodeNum: epNum,
        seasonNumber: seasonNum,
        title: rawTitle,
        containerExtension: ext,
        plot: plot,
        duration: duration,
        durationSecs: durationSecs,
        directSource: directSrc,
        badge: "T" + seasonNum.ToStr() + ":E" + epNum.ToStr()
    }
end function

' Localiza o proximo episodio sequencial de uma serie (suporta IDs string M3U e IDs inteiros Xtream)
function FindNextSeriesEpisode(seriesInfo as object, currentSeason as integer, currentEpId as dynamic) as object
    if seriesInfo = invalid or seriesInfo.episodesBySeason = invalid then return invalid
    targetIdStr = SafeToString(currentEpId, "")
    if seriesInfo.episodeLocations <> invalid then
        location = seriesInfo.episodeLocations[targetIdStr]
        if location <> invalid then
            season = seriesInfo.seasons[location.seasonIndex]
            episodes = seriesInfo.episodesBySeason[season.seasonNumber.ToStr()]
            if location.episodeIndex + 1 < episodes.Count() then return episodes[location.episodeIndex + 1]
            if location.seasonIndex + 1 < seriesInfo.seasons.Count() then
                nextSeason = seriesInfo.seasons[location.seasonIndex + 1]
                nextEpisodes = seriesInfo.episodesBySeason[nextSeason.seasonNumber.ToStr()]
                if nextEpisodes.Count() > 0 then return nextEpisodes[0]
            end if
            return invalid
        end if
    end if
    if targetIdStr = "" then return invalid

    sKey = currentSeason.ToStr()
    if seriesInfo.episodesBySeason.DoesExist(sKey) then
        eps = seriesInfo.episodesBySeason[sKey]
        for i = 0 to eps.Count() - 1
            if SafeToString(eps[i].id, "") = targetIdStr then
                if i + 1 < eps.Count() then
                    return eps[i + 1]
                end if
                exit for
            end if
        end for
    end if

    ' Tenta a primeira temporada subsequente disponivel
    if seriesInfo.seasons <> invalid then
        for each sObj in seriesInfo.seasons
            if sObj.seasonNumber > currentSeason then
                nextKey = sObj.seasonNumber.ToStr()
                if seriesInfo.episodesBySeason.DoesExist(nextKey) then
                    nextEps = seriesInfo.episodesBySeason[nextKey]
                    if nextEps.Count() > 0 then
                        return nextEps[0]
                    end if
                end if
            end if
        end for
    end if

    return invalid
end function

' =============================================================================
' CONSTRUTORES DE URLS DE REPRODUCAO COMPATÍVEIS COM ROKU OS
' Seguros para Render Thread e Tasks (utilizam PercentEncodeComponent puro)
' =============================================================================

' Constrói candidatos reais de reprodução para um item de lista M3U (sem qualquer URL fictícia)
function BuildM3uPlaybackCandidates(streamUrl as string, declaredFormat as string, isLive as boolean) as object
    candidates = []
    cleanUrl = SafeToString(streamUrl, "")
    if cleanUrl = "" then return candidates

    lowerUrl = LCase(cleanUrl)
    fmt = LCase(SafeToString(declaredFormat, ""))
    if fmt = "" then
        if Instr(1, lowerUrl, ".m3u8") > 0 then
            fmt = "hls"
        else if Instr(1, lowerUrl, ".mp4") > 0 or Instr(1, lowerUrl, ".m4v") > 0 then
            fmt = "mp4"
        else if Instr(1, lowerUrl, ".mkv") > 0 then
            fmt = "mkv"
        else if Instr(1, lowerUrl, ".ts") > 0 then
            fmt = "ts"
        else if isLive then
            fmt = "hls"
        else
            fmt = "mp4"
        end if
    end if

    ' 1. Candidato primário exatamente com a URL real da lista M3U
    candidates.Push({
        url: cleanUrl,
        streamFormat: fmt,
        isLive: isLive
    })

    ' 2. Se for canal ao vivo M3U (ex: URL sem extensão ou .ts/.m3u8), adiciona contingência de container na MESMA URL real
    if isLive then
        ' Se a URL real M3U for padrão Xtream /live/u/p/123.ts ou /u/p/123.ts, tenta também .m3u8 no mesmo servidor real
        if Right(lowerUrl, 3) = ".ts" then
            hlsVariant = Left(cleanUrl, Len(cleanUrl) - 3) + ".m3u8"
            candidates.Push({
                url: hlsVariant,
                streamFormat: "hls",
                isLive: true
            })
        end if

        if fmt = "hls" and Instr(1, lowerUrl, ".m3u8") = 0 then
            candidates.Push({
                url: cleanUrl,
                streamFormat: "ts",
                isLive: true
            })
        else if fmt = "ts" then
            candidates.Push({
                url: cleanUrl,
                streamFormat: "hls",
                isLive: true
            })
        end if
    else
        ' Para VOD/Séries M3U sem extensão explícita, tenta mp4 e hls na mesma URL real
        if fmt = "mp4" and Instr(1, lowerUrl, ".mp4") = 0 then
            candidates.Push({
                url: cleanUrl,
                streamFormat: "hls",
                isLive: false
            })
        end if
    end if

    return candidates
end function

function BuildRokuLiveStreamCandidates(serverUrl as string, username as string, password as string, streamId as integer, directSource = "" as string, allowedFormats = invalid as dynamic) as object
    result = []
    if directSource <> "" then
        fmt = PlaybackContainerFormat(PlaybackUrlContainer(directSource))
        if fmt = "" then fmt = "hls"
        if Left(LCase(directSource), 7) = "http://" or Left(LCase(directSource), 8) = "https://" then result.Push({url: directSource, streamFormat: fmt, isLive: true})
    end if
    formats = ["m3u8"] ' Existing working live contract; alternatives require provider metadata.
    if type(allowedFormats) = "roArray" and allowedFormats.Count() > 0 then formats = allowedFormats
    if streamId <= 0 then return result
    for each ext in formats
        if ext = "m3u8" or ext = "ts" then
            url = NormalizeServerUrl(serverUrl) + "/live/" + PercentEncodeComponent(username) + "/" + PercentEncodeComponent(password) + "/" + streamId.ToStr() + "." + ext
            result.Push({url: url, streamFormat: PlaybackContainerFormat(ext), isLive: true})
        end if
    end for
    return result
end function

function PlaybackContainerFormat(container as string) as string
    ext = LCase(container.Trim())
    if ext = "ts" then return "ts"
    if ext = "m3u8" or ext = "hls" then return "hls"
    if ext = "mkv" then return "mkv"
    if ext = "mp4" or ext = "m4v" or ext = "mov" then return "mp4"
    return ""
end function

function PlaybackUrlContainer(url as string) as string
    path = LCase(url)
    query = Instr(1, path, "?")
    if query > 0 then path = Left(path, query - 1)
    for each ext in ["m3u8", "mp4", "mkv", "ts", "m4v", "mov"]
        if Right(path, Len(ext) + 1) = "." + ext then return ext
    end for
    return ""
end function

function PlaybackUserAgent(itemType = "movie" as string) as string
    if itemType = "live" then return "VLC/3.0.20 LibVLC/3.0.20"
    return "Mozilla/5.0 (Windows NT 10.0; Win64; x64) PlayerTV/1.0"
end function

function BuildExactXtreamCandidates(kind as string, serverUrl as string, username as string, password as string, streamId as integer, container as string, directSource as string) as object
    result = []
    ext = LCase(container.Trim())
    if ext = "" then ext = PlaybackUrlContainer(directSource)
    fmt = PlaybackContainerFormat(ext)
    if fmt = "" then return result
    if Left(LCase(directSource), 7) = "http://" or Left(LCase(directSource), 8) = "https://" then
        directFormat = PlaybackContainerFormat(PlaybackUrlContainer(directSource))
        if directFormat = "" then directFormat = fmt
        result.Push({url: directSource.Trim(), streamFormat: directFormat, isLive: false})
    end if
    if streamId > 0 and NormalizeServerUrl(serverUrl) <> "" and username <> "" and password <> "" then
        if not CreateObject("roRegex", "^[a-z0-9]+$", "").IsMatch(ext) then return result
        url = NormalizeServerUrl(serverUrl) + "/" + kind + "/" + PercentEncodeComponent(username) + "/" + PercentEncodeComponent(password) + "/" + streamId.ToStr() + "." + ext
        if result.Count() = 0 then
            result.Push({url: url, streamFormat: fmt, isLive: false})
        else if result[0].url <> url then
            result.Push({url: url, streamFormat: fmt, isLive: false})
        end if
    end if
    return result
end function

function BuildRokuVodStreamCandidates(serverUrl as string, username as string, password as string, streamId as integer, containerExt = "" as string, directSource = "" as string) as object
    return BuildExactXtreamCandidates("movie", serverUrl, username, password, streamId, containerExt, directSource)
end function

function BuildRokuSeriesStreamCandidates(serverUrl as string, username as string, password as string, episodeId as integer, containerExt = "" as string, directSource = "" as string) as object
    return BuildExactXtreamCandidates("series", serverUrl, username, password, episodeId, containerExt, directSource)
end function

' =============================================================================
' REGRAS PURAS DE PROGRESSO E FAVORITOS EM MEMÓRIA (Seguras para Render Thread)
' =============================================================================

' Verifica se a posição atingiu o critério de conclusão (restam <= 45s ou >= 96%)
function IsPlaybackCompleted(positionSecs as integer, durationSecs as integer) as boolean
    if durationSecs <= 0 then return false
    remaining = durationSecs - positionSecs
    if remaining <= 45 and durationSecs > 120 then return true
    ratio = positionSecs / durationSecs
    return (ratio >= 0.96)
end function

' Verifica se pode oferecer retomada (assistiu >= 10s e ainda não concluiu)
function CanResumePlayback(positionSecs as integer, durationSecs as integer) as boolean
    if positionSecs < 10 or durationSecs <= 0 then return false
    if IsPlaybackCompleted(positionSecs, durationSecs) then return false
    return true
end function

' Verifica em memória se um item está na lista de favoritos (comparando tipo normalizado + id estável)
function IsItemInFavoritesList(favList as dynamic, itemType as string, itemId as string) as boolean
    if favList = invalid or type(favList) <> "roArray" then return false
    if itemId = "" then return false
    normTargetType = NormalizeMediaTypeKey(itemType)
    for each f in favList
        if type(f) = "roAssociativeArray" then
            fType = NormalizeMediaTypeKey(SafeToString(f.itemType, SafeToString(f.contentType, "live")))
            if fType = normTargetType and SafeToString(f.id, "") = itemId then
                return true
            end if
        end if
    end for
    return false
end function

' Recupera em memória a posição salva (em segundos) para um filme ou episódio
function GetPositionFromProgressList(progressList as dynamic, itemType as string, streamId as string) as integer
    if progressList = invalid or type(progressList) <> "roArray" then return 0
    normTargetType = NormalizeMediaTypeKey(itemType)
    for each item in progressList
        if type(item) = "roAssociativeArray" then
            itType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
            if itType = normTargetType and SafeToString(item.id, "") = streamId then
                return SafeToInt(item.positionSecs, 0)
            end if
        end if
    end for
    return 0
end function

' Alterna um favorito em uma lista em memória e retorna { isAdded, favorites }
' Preserva todos os metadados reais de reprodução M3U/Xtream (streamUrl, streamFormat, groupTitle, iconUrl, etc.)
function ToggleItemInFavoritesList(scopeKey as string, currentFavs as dynamic, itemObj as object) as object
    favs = []
    if currentFavs <> invalid and type(currentFavs) = "roArray" then
        favs = currentFavs
    end if
    if itemObj = invalid or type(itemObj) <> "roAssociativeArray" then
        return { isAdded: false, favorites: favs }
    end if

    itemId = SafeToString(itemObj.id, "")
    rawType = SafeToString(itemObj.itemType, SafeToString(itemObj.contentType, "live"))
    normType = NormalizeMediaTypeKey(rawType)
    if itemId = "" or normType = "action_add_m3u" or normType = "action_retry" or normType = "action_select_m3u" then
        return { isAdded: false, favorites: favs }
    end if

    newList = []
    wasFound = false
    for each f in favs
        if type(f) = "roAssociativeArray" then
            fType = NormalizeMediaTypeKey(SafeToString(f.itemType, SafeToString(f.contentType, "live")))
            if fType = normType and SafeToString(f.id, "") = itemId then
                wasFound = true
            else
                newList.Push(f)
            end if
        end if
    end for

    if wasFound then
        return { isAdded: false, favorites: newList }
    end if

    dt = CreateObject("roDateTime")
    defaultBadge = "AO VIVO"
    if normType = "movie" then defaultBadge = "FILME"
    if normType = "series" then defaultBadge = "SÉRIE"

    favEntry = {
        id: itemId,
        streamId: SafeToInt(itemObj.streamId, 0),
        seriesId: SafeToString(itemObj.seriesId, ""),
        scopeKey: scopeKey,
        itemType: normType,
        contentType: normType,
        title: SafeToString(itemObj.title, SafeToString(itemObj.name, "Sem título")),
        name: SafeToString(itemObj.name, SafeToString(itemObj.title, "Sem título")),
        subtitle: SafeToString(itemObj.subtitle, SafeToString(itemObj.groupTitle, "")),
        groupTitle: SafeToString(itemObj.groupTitle, ""),
        iconUrl: SafeToString(itemObj.iconUrl, SafeToString(itemObj.cover, "")),
        plot: SafeToString(itemObj.plot, ""),
        rating: SafeToString(itemObj.rating, ""),
        categoryId: SafeToString(itemObj.categoryId, SafeToString(itemObj.groupTitle, "0")),
        containerExtension: SafeToString(itemObj.containerExtension, "mp4"),
        streamUrl: SafeToString(itemObj.streamUrl, ""),
        streamFormat: SafeToString(itemObj.streamFormat, ""),
        directSource: SafeToString(itemObj.directSource, ""),
        tvgId: SafeToString(itemObj.tvgId, ""),
        badge: SafeToString(itemObj.badge, defaultBadge),
        isDemo: (itemObj.isDemo = true),
        addedAt: dt.AsSeconds()
    }

    if Left(scopeKey, 3) = "xt_" then
        favEntry.streamUrl = ""
        favEntry.directSource = ""
        if SanitizeUrl(favEntry.iconUrl) <> favEntry.iconUrl then favEntry.iconUrl = ""
    end if
    updated = [favEntry]
    for each existing in newList
        updated.Push(existing)
    end for

    return { isAdded: true, favorites: updated }
end function

' Atualiza em memória a lista de ContinueWatching seguindo as regras de retomada e conclusão
function UpsertItemInProgressList(currentProgress as dynamic, mediaItem as object, positionSecs as integer, durationSecs as integer) as object
    currentList = []
    if currentProgress <> invalid and type(currentProgress) = "roArray" then
        currentList = currentProgress
    end if
    if mediaItem = invalid or durationSecs <= 0 then return currentList

    itemId = SafeToString(mediaItem.id, "")
    normType = NormalizeMediaTypeKey(SafeToString(mediaItem.itemType, SafeToString(mediaItem.contentType, "movie")))
    seriesId = SafeToString(mediaItem.seriesId, "")
    if itemId = "" or normType = "live" then return currentList

    filteredList = []
    previousValidItem = invalid

    for each existing in currentList
        if type(existing) = "roAssociativeArray" then
            sameEntry = false
            exType = NormalizeMediaTypeKey(SafeToString(existing.itemType, SafeToString(existing.contentType, "")))
            if exType = normType then
                if SafeToString(existing.id, "") = itemId then
                    sameEntry = true
                end if
            end if

            if sameEntry then
                previousValidItem = existing
            else
                filteredList.Push(existing)
            end if
        end if
    end for

    completed = IsPlaybackCompleted(positionSecs, durationSecs)
    resumable = CanResumePlayback(positionSecs, durationSecs)

    updatedList = []
    if resumable then
        dt = CreateObject("roDateTime")
        ratio = positionSecs / durationSecs
        if ratio > 1.0 then ratio = 1.0
        baseSub = SafeToString(mediaItem.subtitle, "")
        bulletIdx = Instr(1, baseSub, " • Em ")
        if bulletIdx > 0 then
            baseSub = Left(baseSub, bulletIdx - 1)
        end if
        if baseSub <> "" then
            subFormatted = baseSub + " • Em " + FormatDurationSeconds(positionSecs)
        else
            subFormatted = "Em " + FormatDurationSeconds(positionSecs)
        end if
        episodeMetadata = invalid
        if mediaItem.episode <> invalid then
            ep = mediaItem.episode
            episodeMetadata = {id: ep.id, seasonNumber: ep.seasonNumber, episodeNum: ep.episodeNum, containerExtension: ep.containerExtension}
        end if
        savedUrl = SafeToString(mediaItem.streamUrl, "")
        if mediaItem.sourceMode = "xtream" then savedUrl = ""
        newEntry = {
            id: itemId,
            seriesId: seriesId,
            categoryId: SafeToString(mediaItem.categoryId, ""),
            episode: episodeMetadata,
            itemType: normType,
            contentType: normType,
            title: SafeToString(mediaItem.title, "Sem título"),
            subtitle: subFormatted,
            iconUrl: SafeToString(mediaItem.iconUrl, ""),
            containerExtension: SafeToString(mediaItem.containerExtension, "mp4"),
            streamFormat: SafeToString(mediaItem.streamFormat, ""),
            streamUrl: savedUrl,
            positionSecs: positionSecs,
            durationSecs: durationSecs,
            progressRatio: ratio,
            badge: SafeToString(mediaItem.badge, UCase(normType)),
            isDemo: (mediaItem.isDemo = true),
            updatedAt: dt.AsSeconds()
        }
        updatedList.Push(newEntry)
    else if not completed and previousValidItem <> invalid then
        updatedList.Push(previousValidItem)
    end if

    for each it in filteredList
        if updatedList.Count() >= 10 then exit for
        updatedList.Push(it)
    end for

    return updatedList
end function

function SeriesResumeLocation(info as object, episodeId as string) as dynamic
    if info.episodeLocations <> invalid then return info.episodeLocations[episodeId]
    for seasonIndex = 0 to info.seasons.Count() - 1
        season = info.seasons[seasonIndex]
        episodes = info.episodesBySeason[season.seasonNumber.ToStr()]
        for index = 0 to episodes.Count() - 1
            if SafeToString(episodes[index].id, "") = episodeId then return {seasonIndex: seasonIndex, episodeIndex: index}
        end for
    end for
    return invalid
end function
