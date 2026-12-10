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
    if t = "roInt" or t = "roInteger" or t = "Integer" then
        return rawValue
    else if t = "LongInteger" or t = "roLongInteger" then
        if rawValue > 2147483647& then return 2147483647
        if rawValue < -2147483648& then return -2147483648
        return rawValue
    else if t = "roDouble" or t = "Double" then
        if rawValue > 2147483647.0# then return 2147483647
        if rawValue < -2147483648.0# then return -2147483648
        return Fix(rawValue)
    else if t = "roFloat" or t = "Float" then
        return int(rawValue)
    else if t = "roString" or t = "String" then
        trimmed = rawValue.Trim()
        if Len(trimmed) = 0 then return defaultInt
        return trimmed.ToInt()
    end if
    return defaultInt
end function

' Converte timestamp em milissegundos (13 digitos) para Double sem estouro de 32 bits
function SafeToLongMs(rawValue as dynamic, defaultMs = 0.0# as double) as double
    if rawValue = invalid then return defaultMs
    t = type(rawValue)
    if t = "roInt" or t = "roInteger" or t = "Integer" or t = "LongInteger" or t = "roFloat" or t = "Float" or t = "roDouble" or t = "Double" then
        dVal = cdbl(rawValue)
        if dVal > 0.0# then return dVal
        return defaultMs
    else if t = "roString" or t = "String" then
        cleaned = rawValue.Trim()
        if Len(cleaned) = 0 then return defaultMs
        acc = 0.0#
        hasDigit = false
        for i = 1 to Len(cleaned)
            ch = Asc(Mid(cleaned, i, 1))
            if ch >= 48 and ch <= 57 then
                acc = (acc * 10.0#) + (ch - 48)
                hasDigit = true
            else if ch = 46 then
                exit for
            else
                return defaultMs
            end if
        end for
        if hasDigit then return acc
    end if
    return defaultMs
end function

' Formata Double de milissegundos em inteiro decimal exato sem notacao cientifica
function FormatLongMsString(valMs as double) as string
    if valMs <= 0.0# then return "0"
    high = Int(valMs / 1000000.0#)
    remVal = valMs - (cdbl(high) * 1000000.0#)
    low = Int(remVal + 0.5#)
    if low >= 1000000 then
        high = high + 1
        low = low - 1000000
    else if low < 0 then
        low = 0
    end if
    if high > 0 then
        return high.ToStr() + Right("000000" + low.ToStr(), 6)
    end if
    return low.ToStr()
end function

' Converte string de duracao ("42:15", "01:02:30", "2700") para segundos
function ParseDurationStringToSecs(rawDur as dynamic) as integer
    if rawDur = invalid then return 0
    t = type(rawDur)
    if t = "roInt" or t = "roInteger" or t = "Integer" or t = "roFloat" or t = "Float" or t = "roDouble" or t = "Double" then
        return Int(rawDur)
    end if
    txt = SafeToString(rawDur, "").Trim()
    if txt = "" then return 0
    if Instr(1, txt, ":") = 0 then
        numVal = SafeToInt(txt, 0)
        if numVal > 0 then return numVal
        return 0
    end if
    parts = txt.Split(":")
    if parts.Count() = 3 then
        return (SafeToInt(parts[0], 0) * 3600) + (SafeToInt(parts[1], 0) * 60) + SafeToInt(parts[2], 0)
    else if parts.Count() = 2 then
        return (SafeToInt(parts[0], 0) * 60) + SafeToInt(parts[1], 0)
    end if
    return 0
end function

' Valida e sanitiza URL de imagem (http/https/pkg) rejeitando sentinelas invalidos
function ResolveValidImageUrl(rawUrl as dynamic) as string
    txt = SafeToString(rawUrl, "").Trim()
    if txt = "" then return ""
    lowTxt = LCase(txt)
    if lowTxt = "null" or lowTxt = "n/a" or lowTxt = "none" or lowTxt = "undefined" or lowTxt = "false" or lowTxt = "0" then return ""
    if Left(lowTxt, 7) <> "http://" and Left(lowTxt, 8) <> "https://" and Left(lowTxt, 5) <> "pkg:/" then return ""
    sanitized = SanitizeUrl(txt)
    if sanitized = "" then return ""
    return sanitized
end function

' Monta cadeia de thumbnails para episodio: episodio -> temporada -> poster da serie -> placeholder
function ResolveEpisodeThumbnailChain(epObj as dynamic, seasonCover = "" as string, seriesCover = "" as string) as object
    epUrl = ""
    if epObj <> invalid and type(epObj) = "roAssociativeArray" then
        candidates = [epObj.episodeThumb, epObj.iconUrl, epObj.movieImage, epObj.stillPath, epObj.cover]
        for each c in candidates
            epUrl = ResolveValidImageUrl(c)
            if epUrl <> "" then exit for
        end for
        if seasonCover = "" then seasonCover = SafeToString(epObj.seasonCover, "")
        if seriesCover = "" then seriesCover = SafeToString(epObj.seriesCover, "")
    end if
    sUrl = ResolveValidImageUrl(seasonCover)
    pUrl = ResolveValidImageUrl(seriesCover)
    ordered = []
    if epUrl <> "" then ordered.Push(epUrl)
    if sUrl <> "" and sUrl <> epUrl then ordered.Push(sUrl)
    if pUrl <> "" and pUrl <> epUrl and pUrl <> sUrl then ordered.Push(pUrl)
    primaryUrl = ""
    fallbackUrl = ""
    if ordered.Count() > 0 then primaryUrl = ordered[0]
    if ordered.Count() > 1 then fallbackUrl = ordered[1]
    return {primary: primaryUrl, fallback: fallbackUrl}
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

' Normaliza category_id preservando zeros a esquerda (ex: "04" -> "04") e tratando nulos/vazios como "0"
function NormalizeCategoryId(rawVal as dynamic, defaultCat = "0" as string) as string
    s = SafeToString(rawVal, "").Trim()
    if s = "" then return defaultCat
    low = LCase(s)
    if low = "null" or low = "none" or low = "undefined" or low = "false" or low = "nan" then return defaultCat
    if s = "0" then return "0"
    return s
end function

' Extrai todos os IDs de categoria reais (category_id + category_ids) em ordem e sem duplicatas
function ExtractCategoryIdsList(raw as dynamic, defaultCat = "0" as string) as object
    ids = []
    seen = CreateObject("roAssociativeArray")
    seen.SetModeCaseSensitive()
    if raw <> invalid and type(raw) = "roAssociativeArray" then
        prim = NormalizeCategoryId(raw.category_id, "")
        if prim <> "" and prim <> "0" and not seen.DoesExist(prim) then
            seen[prim] = true
            ids.Push(prim)
        end if
        catIds = raw.category_ids
        if catIds <> invalid then
            cType = type(catIds)
            if cType = "roArray" then
                for each cid in catIds
                    cNorm = NormalizeCategoryId(cid, "")
                    if cNorm <> "" and cNorm <> "0" and not seen.DoesExist(cNorm) then
                        seen[cNorm] = true
                        ids.Push(cNorm)
                    end if
                end for
            else if cType = "roAssociativeArray" then
                for each ck in catIds
                    cNorm = NormalizeCategoryId(catIds[ck], "")
                    if cNorm <> "" and cNorm <> "0" and not seen.DoesExist(cNorm) then
                        seen[cNorm] = true
                        ids.Push(cNorm)
                    end if
                end for
            else if cType = "roString" or cType = "String" then
                for each part in catIds.Split(",")
                    cNorm = NormalizeCategoryId(part, "")
                    if cNorm <> "" and cNorm <> "0" and not seen.DoesExist(cNorm) then
                        seen[cNorm] = true
                        ids.Push(cNorm)
                    end if
                end for
            end if
        end if
    end if
    if ids.Count() = 0 then ids.Push(defaultCat)
    return ids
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
    cId = NormalizeCategoryId(itemObj.categoryId, "")
    if catNameMap <> invalid and type(catNameMap) = "roAssociativeArray" and cId <> "" and cId <> "0" then
        if catNameMap.DoesExist(cId) then
            value = catNameMap[cId]
            if type(value) = "Boolean" or type(value) = "roBoolean" then
                if value = true then return true
                grp0 = SafeToString(itemObj.groupTitle, SafeToString(itemObj.category, ""))
                if IsAdultCategoryText(grp0) then return true
                return IsAdultCategoryText(SafeToString(itemObj.title, SafeToString(itemObj.name, "")))
            end if
            if IsAdultCategoryText(value) then return true
        end if
        ' Categoria ausente do mapa (ex: ID antigo/secundario ou sem metadado): nao descartar item valido como adulto.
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

' Remove emojis e simbolos sem glifo na fonte da Roku para exibicao limpa (sem quadrados □), preservando acentos PT-BR.
' Uso estritamente visual: nunca alterar categoryId.
function SanitizeCategoryDisplayName(rawName as dynamic, fallback = "Categoria" as string) as string
    src = SafeToString(rawName, "").Trim()
    if src = "" then return fallback
    out = ""
    lastWasSpace = true
    totalLen = Len(src)
    for i = 1 to totalLen
        ch = Mid(src, i, 1)
        code = Asc(ch)
        if code = 160 or code = 9 or code = 10 or code = 13 then
            if not lastWasSpace then
                out = out + " "
                lastWasSpace = true
            end if
        else if code = 32 then
            if not lastWasSpace then
                out = out + " "
                lastWasSpace = true
            end if
        else
            isSafeAscii = (code >= 33 and code <= 126)
            isSafeLatin1 = (code >= 161 and code <= 255 and code <> 173)
            isSafeLatinExt = (code >= 256 and code <= 383)
            isSafePunct = (code = 8211 or code = 8212 or (code >= 8216 and code <= 8221) or code = 8226 or code = 8230)
            if isSafeAscii or isSafeLatin1 or isSafeLatinExt or isSafePunct then
                out = out + ch
                lastWasSpace = false
            else
                if not lastWasSpace then
                    out = out + " "
                    lastWasSpace = true
                end if
            end if
        end if
    end for
    cleaned = out.Trim()
    ' Remove separadores orfaos nas pontas que restaram apos remover emojis (ex: "| Acao |" -> "Acao")
    while Len(cleaned) > 0
        firstCh = Left(cleaned, 1)
        if firstCh = "|" or firstCh = "-" or firstCh = ":" or firstCh = "•" or firstCh = "·" or firstCh = "–" or firstCh = "—" then
            cleaned = Mid(cleaned, 2).Trim()
        else
            exit while
        end if
    end while
    while Len(cleaned) > 0
        lastCh = Right(cleaned, 1)
        if lastCh = "|" or lastCh = "-" or lastCh = ":" or lastCh = "•" or lastCh = "·" or lastCh = "–" or lastCh = "—" then
            cleaned = Left(cleaned, Len(cleaned) - 1).Trim()
        else
            exit while
        end if
    end while
    if cleaned = "" then return fallback
    return cleaned
end function

' Parseia uma categoria XtreamCategory
function ParseXtreamCategory(json as object) as object
    if json = invalid or type(json) <> "roAssociativeArray" then return invalid
    catId = NormalizeCategoryId(json.category_id, NormalizeCategoryId(json.id, "0"))
    catName = SafeToString(json.category_name, SafeToString(json.name, "Sem categoria")).Trim()
    if catName = "" then catName = "Sem categoria"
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
    rawId = SafeToString(json.stream_id, SafeToString(json.id, "")).Trim()
    streamId = SafeToInt(rawId, 0)
    if rawId = "" then rawId = streamId.ToStr()
    name = SafeToString(json.name, SafeToString(json.title, SafeToString(json.stream_name, SafeToString(json.channel_name, ""))))
    if name = "" then
        if rawId <> "" then name = "Canal #" + rawId else name = "Canal sem nome"
    end if
    icon = SafeToString(json.stream_icon, SafeToString(json.icon, SafeToString(json.logo, SafeToString(json.tvg_logo, ""))))
    catIds = ExtractCategoryIdsList(json, "0")
    catId = catIds[0]
    epgId = SafeToString(json.epg_channel_id, "")
    directSrc = SafeToString(json.direct_source, "")
    num = SafeToInt(json.num, 0)

    return {
        id: rawId,
        streamId: streamId,
        num: num,
        title: name,
        name: name,
        subtitle: "Canal #" + rawId + " • TV ao Vivo",
        iconUrl: icon,
        categoryId: catId,
        categoryIds: catIds,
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
    rawId = SafeToString(json.stream_id, SafeToString(json.id, "")).Trim()
    streamId = SafeToInt(rawId, 0)
    if rawId = "" then rawId = streamId.ToStr()
    name = SafeToString(json.name, "Filme sem título")
    icon = SafeToString(json.stream_icon, "")
    rating = SafeToString(json.rating, "")
    catIds = ExtractCategoryIdsList(json, "0")
    catId = catIds[0]
    ext = LCase(SafeToString(json.container_extension, ""))
    addedTs = SafeToInt(json.added, 0)

    subText = "Filme VOD (" + UCase(ext) + ")"
    if rating <> "" and rating <> "0" then
        subText = "Nota " + rating + " • " + subText
    end if

    return {
        id: rawId,
        streamId: streamId,
        title: name,
        name: name,
        subtitle: subText,
        iconUrl: icon,
        rating: rating,
        categoryId: catId,
        categoryIds: catIds,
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
    rawId = SafeToString(json.series_id, SafeToString(json.id, "")).Trim()
    seriesId = SafeToInt(rawId, 0)
    if rawId = "" then rawId = seriesId.ToStr()
    name = SafeToString(json.name, "Série sem título")
    cover = SafeToString(json.cover, "")
    plot = SafeToString(json.plot, "")
    genre = SafeToString(json.genre, "")
    rating = SafeToString(json.rating, "")
    catIds = ExtractCategoryIdsList(json, "0")
    catId = catIds[0]
    lastMod = SafeToInt(json.last_modified, SafeToInt(json.added, 0))

    subText = "Série sob demanda"
    if genre <> "" then subText = genre
    if rating <> "" and rating <> "0" then subText = "Nota " + rating + " • " + subText

    return {
        id: rawId,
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
        categoryIds: catIds,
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
    cover = ResolveValidImageUrl(SafeToString(info.cover_big, SafeToString(info.cover, SafeToString(json.cover, ""))))
    if cover = "" then cover = ResolveValidImageUrl(info.backdrop_path)

    seasonCovers = {}
    if json.seasons <> invalid and type(json.seasons) = "roArray" then
        for each rawSeason in json.seasons
            if type(rawSeason) = "roAssociativeArray" then
                sNumItem = SafeToInt(rawSeason.season_number, SafeToInt(rawSeason.season, 0))
                if sNumItem > 0 then
                    sCov = ResolveValidImageUrl(SafeToString(rawSeason.cover_big, SafeToString(rawSeason.cover, SafeToString(rawSeason.still_path, ""))))
                    if sCov <> "" then seasonCovers[sNumItem.ToStr()] = sCov
                end if
            end if
        end for
    end if

    episodesBySeason = {}
    seasonNumbersMap = {}
    rawEpisodes = json.episodes

    if rawEpisodes <> invalid and type(rawEpisodes) = "roAssociativeArray" then
        for each seasonKey in rawEpisodes
            seasonNum = SafeToInt(seasonKey, 1)
            sKey = seasonNum.ToStr()
            sCoverUrl = SafeToString(seasonCovers[sKey], "")
            epArray = rawEpisodes[seasonKey]
            if epArray <> invalid and type(epArray) = "roArray" then
                parsedList = []
                idx = 1
                for each epJson in epArray
                    if type(epJson) = "roAssociativeArray" then
                        epObj = ParseXtreamSeriesEpisode(epJson, seasonNum, idx)
                        if epObj <> invalid then
                            epObj.seriesId = fallbackSeriesId.ToStr()
                            if sCoverUrl <> "" then epObj.seasonCover = sCoverUrl
                            if cover <> "" then epObj.seriesCover = cover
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
                    epObj.seriesId = fallbackSeriesId.ToStr()
                    sCoverUrl = SafeToString(seasonCovers[sKey], "")
                    if sCoverUrl <> "" then epObj.seasonCover = sCoverUrl
                    if cover <> "" then epObj.seriesCover = cover
                    episodesBySeason[sKey].Push(epObj)
                    idx = idx + 1
                end if
            end if
        end for
    end if

    ' Ordena episodios dentro de cada temporada por numero de episodio crescente
    for each sKey in episodesBySeason
        epList = episodesBySeason[sKey]
        if epList <> invalid and epList.Count() > 1 then
            for i = 0 to epList.Count() - 2
                for j = i + 1 to epList.Count() - 1
                    numI = SafeToInt(epList[i].episodeNum, 0)
                    numJ = SafeToInt(epList[j].episodeNum, 0)
                    if numJ < numI then
                        tmpEp = epList[i]
                        epList[i] = epList[j]
                        epList[j] = tmpEp
                    end if
                end for
            end for
        end if
    end for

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
            episodeCount: epCount,
            cover: SafeToString(seasonCovers[sKey], "")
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
        seasonCovers: seasonCovers,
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

    rawEpId = SafeToString(epJson.id, SafeToString(epJson.episode_id, SafeToString(epJson.stream_id, SafeToString(info.id, "")))).Trim()
    epId = SafeToInt(rawEpId, 0)
    idStr = rawEpId
    if idStr = "" and epId > 0 then idStr = epId.ToStr()
    if idStr = "" then idStr = "0"

    altStreamId = SafeToInt(epJson.stream_id, 0)
    if altStreamId = epId then altStreamId = 0

    epNum = SafeToInt(epJson.episode_num, SafeToInt(info.episode_num, fallbackEpNum))
    seasonNum = SafeToInt(epJson.season, SafeToInt(info.season, fallbackSeason))
    rawTitle = SafeToString(epJson.title, SafeToString(info.title, "Episódio " + epNum.ToStr()))
    ext = LCase(SafeToString(epJson.container_extension, ""))
    if ext = "" then ext = LCase(SafeToString(info.container_extension, ""))
    if Left(ext, 1) = "." then ext = Mid(ext, 2)
    if ext = "" then ext = "mp4"
    plot = SafeToString(info.plot, SafeToString(epJson.plot, ""))
    duration = SafeToString(info.duration, SafeToString(epJson.duration, ""))
    durationSecs = SafeToInt(info.duration_secs, SafeToInt(epJson.duration_secs, 0))
    if durationSecs <= 0 and duration <> "" then
        durationSecs = ParseDurationStringToSecs(duration)
    end if
    epThumb = ResolveValidImageUrl(SafeToString(info.movie_image, SafeToString(info.episode_image, SafeToString(info.still_path, SafeToString(info.cover_big, SafeToString(info.cover, ""))))))
    if epThumb = "" then
        epThumb = ResolveValidImageUrl(SafeToString(epJson.movie_image, SafeToString(epJson.episode_image, SafeToString(epJson.still_path, SafeToString(epJson.cover_big, SafeToString(epJson.cover, SafeToString(epJson.stream_icon, "")))))))
    end if
    directSrc = SafeToString(epJson.direct_source, "")
    if directSrc = "" then directSrc = SafeToString(info.direct_source, "")
    if directSrc = "" and epJson.url <> invalid then directSrc = SafeToString(epJson.url, "")

    return {
        id: idStr,
        streamId: epId,
        altStreamId: altStreamId,
        episodeNum: epNum,
        seasonNumber: seasonNum,
        title: rawTitle,
        containerExtension: ext,
        plot: plot,
        duration: duration,
        durationSecs: durationSecs,
        episodeThumb: epThumb,
        iconUrl: epThumb,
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

' Localiza o episodio anterior sequencial de uma serie para o botao Anterior do Player Premium
function FindPrevSeriesEpisode(seriesInfo as object, currentSeason as integer, currentEpId as dynamic) as object
    if seriesInfo = invalid or seriesInfo.episodesBySeason = invalid then return invalid
    targetIdStr = SafeToString(currentEpId, "")
    if seriesInfo.episodeLocations <> invalid and targetIdStr <> "" then
        location = seriesInfo.episodeLocations[targetIdStr]
        if location <> invalid then
            season = seriesInfo.seasons[location.seasonIndex]
            episodes = seriesInfo.episodesBySeason[season.seasonNumber.ToStr()]
            if location.episodeIndex > 0 and episodes <> invalid then return episodes[location.episodeIndex - 1]
            if location.seasonIndex > 0 then
                prevSeason = seriesInfo.seasons[location.seasonIndex - 1]
                prevEpisodes = seriesInfo.episodesBySeason[prevSeason.seasonNumber.ToStr()]
                if prevEpisodes <> invalid and prevEpisodes.Count() > 0 then return prevEpisodes[prevEpisodes.Count() - 1]
            end if
            return invalid
        end if
    end if
    if targetIdStr = "" or seriesInfo.seasons = invalid then return invalid

    sKey = currentSeason.ToStr()
    if seriesInfo.episodesBySeason.DoesExist(sKey) then
        eps = seriesInfo.episodesBySeason[sKey]
        for i = 0 to eps.Count() - 1
            if SafeToString(eps[i].id, "") = targetIdStr then
                if i > 0 then return eps[i - 1]
                exit for
            end if
        end for
    end if

    bestSeason = invalid
    for each sObj in seriesInfo.seasons
        if sObj.seasonNumber < currentSeason then
            bestSeason = sObj
        end if
    end for
    if bestSeason <> invalid then
        prevKey = bestSeason.seasonNumber.ToStr()
        if seriesInfo.episodesBySeason.DoesExist(prevKey) then
            prevEps = seriesInfo.episodesBySeason[prevKey]
            if prevEps <> invalid and prevEps.Count() > 0 then return prevEps[prevEps.Count() - 1]
        end if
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
    directCand = invalid
    if directSource <> "" then
        fmt = PlaybackContainerFormat(PlaybackUrlContainer(directSource))
        if fmt = "" then fmt = "hls"
        if Left(LCase(directSource), 7) = "http://" or Left(LCase(directSource), 8) = "https://" then
            directCand = {url: directSource, streamFormat: fmt, isLive: true}
        end if
    end if
    if directCand <> invalid and directCand.streamFormat = "hls" then
        result.Push(directCand)
    end if
    rawFormats = ["m3u8"] ' Existing working live contract; alternatives require provider metadata.
    if type(allowedFormats) = "roArray" and allowedFormats.Count() > 0 then rawFormats = allowedFormats
    if streamId <= 0 then
        if directCand <> invalid and directCand.streamFormat <> "hls" then result.Push(directCand)
        return result
    end if
    ' Roku <Video> reproduz HLS (.m3u8) de forma muito mais rapida e estavel que .ts bruto.
    ' Sempre prioriza m3u8 antes de ts quando ambos sao permitidos pelo provedor, mantendo ts como fallback.
    hasM3u8 = false
    hasTs = false
    for each rawExt in rawFormats
        lowExt = LCase(SafeToString(rawExt, "").Trim())
        if lowExt = "m3u8" or lowExt = "hls" then hasM3u8 = true
        if lowExt = "ts" then hasTs = true
    end for
    orderedFormats = []
    if hasM3u8 then orderedFormats.Push("m3u8")
    if hasTs then orderedFormats.Push("ts")
    if orderedFormats.Count() = 0 then orderedFormats.Push("m3u8")
    for each ext in orderedFormats
        url = NormalizeServerUrl(serverUrl) + "/live/" + PercentEncodeComponent(username) + "/" + PercentEncodeComponent(password) + "/" + streamId.ToStr() + "." + ext
        result.Push({url: url, streamFormat: PlaybackContainerFormat(ext), isLive: true})
        if ext = "m3u8" and directCand <> invalid and directCand.streamFormat <> "hls" then
            result.Push(directCand)
            directCand = invalid
        end if
    end for
    if directCand <> invalid and directCand.streamFormat <> "hls" then result.Push(directCand)
    return result
end function

function PlaybackContainerFormat(container as string) as string
    ext = LCase(container.Trim())
    if Left(ext, 1) = "." then ext = Mid(ext, 2)
    if ext = "ts" then return "ts"
    if ext = "m3u8" or ext = "hls" then return "hls"
    if ext = "mkv" then return "mkv"
    if ext = "mp4" or ext = "m4v" or ext = "mov" or ext = "avi" then return "mp4"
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
    if Left(ext, 1) = "." then ext = Mid(ext, 2)
    if ext = "" and directSource <> "" then ext = PlaybackUrlContainer(directSource)
    if ext = "" then ext = "mp4"
    fmt = PlaybackContainerFormat(ext)
    if fmt = "" then
        fmt = "mp4"
        ext = "mp4"
    end if
    if Left(LCase(directSource), 7) = "http://" or Left(LCase(directSource), 8) = "https://" then
        directFormat = PlaybackContainerFormat(PlaybackUrlContainer(directSource))
        if directFormat = "" then directFormat = fmt
        result.Push({url: directSource.Trim(), streamFormat: directFormat, isLive: false})
    end if
    if streamId > 0 and NormalizeServerUrl(serverUrl) <> "" and username <> "" and password <> "" then
        if not CreateObject("roRegex", "^[a-z0-9]+$", "").IsMatch(ext) then ext = "mp4"
        baseUrl = NormalizeServerUrl(serverUrl) + "/" + kind + "/" + PercentEncodeComponent(username) + "/" + PercentEncodeComponent(password) + "/" + streamId.ToStr()
        url = baseUrl + "." + ext
        primaryExists = false
        for each cand in result
            if cand.url = url then
                primaryExists = true
                exit for
            end if
        end for
        if not primaryExists then
            result.Push({url: url, streamFormat: fmt, isLive: false})
        end if

        altExt = ""
        if ext = "mp4" then
            altExt = "mkv"
        else if ext = "mkv" then
            altExt = "mp4"
        end if
        if altExt <> "" then
            altUrl = baseUrl + "." + altExt
            altExists = false
            for each cand in result
                if cand.url = altUrl then
                    altExists = true
                    exit for
                end if
            end for
            if not altExists then
                result.Push({url: altUrl, streamFormat: altExt, isLive: false})
            end if
        end if
    end if
    return result
end function

function BuildRokuVodStreamCandidates(serverUrl as string, username as string, password as string, streamId as integer, containerExt = "" as string, directSource = "" as string) as object
    return BuildExactXtreamCandidates("movie", serverUrl, username, password, streamId, containerExt, directSource)
end function

function BuildRokuSeriesStreamCandidates(serverUrl as string, username as string, password as string, episodeId as integer, containerExt = "" as string, directSource = "" as string, altStreamId = 0 as integer) as object
    primaryList = BuildExactXtreamCandidates("series", serverUrl, username, password, episodeId, containerExt, directSource)
    if altStreamId > 0 and altStreamId <> episodeId then
        altList = BuildExactXtreamCandidates("series", serverUrl, username, password, altStreamId, containerExt, "")
        for each altCand in altList
            alreadyExists = false
            for each exCand in primaryList
                if exCand.url = altCand.url then
                    alreadyExists = true
                    exit for
                end if
            end for
            if not alreadyExists then primaryList.Push(altCand)
        end for
    end if
    return primaryList
end function

' =============================================================================
' REGRAS PURAS DE PROGRESSO E FAVORITOS EM MEMÓRIA (Seguras para Render Thread)
' =============================================================================

' Verifica se a posição atingiu o critério de conclusão (restam <= 45s ou >= 96%)
function IsPlaybackCompleted(positionSecs as integer, durationSecs as integer) as boolean
    if durationSecs <= 0 or positionSecs <= 0 then return false
    remaining = durationSecs - positionSecs
    if remaining <= 45 and durationSecs > 90 then return true
    ratio = positionSecs / durationSecs
    return (ratio >= 0.96)
end function

' Verifica se pode oferecer retomada (assistiu >= 10s e ainda não concluiu)
function CanResumePlayback(positionSecs as integer, durationSecs as integer) as boolean
    if positionSecs < 10 or durationSecs <= 0 then return false
    if IsPlaybackCompleted(positionSecs, durationSecs) then return false
    return true
end function

' Validação unificada para itens de Continuar assistindo (suporta retomada >= 10s e próximo episódio promovido em pos 0)
function IsValidContinueWatchingEntry(entry as dynamic) as boolean
    if entry = invalid or type(entry) <> "roAssociativeArray" then return false
    if SafeToLongMs(entry.manualResetAt, 0.0#) > 0.0# and SafeToInt(entry.positionSecs, 0) = 0 and entry.isNextEpisodeReady <> true then return false
    posSecs = SafeToInt(entry.positionSecs, 0)
    durSecs = SafeToInt(entry.durationSecs, 0)
    if CanResumePlayback(posSecs, durSecs) then return true
    normType = NormalizeMediaTypeKey(SafeToString(entry.itemType, SafeToString(entry.contentType, "movie")))
    if normType = "series" then
        nextEpId = SafeToString(entry.resumeEpisodeId, SafeToString(entry.episodeId, ""))
        lastDone = SafeToString(entry.lastCompletedEpisodeId, "")
        if nextEpId <> "" and posSecs = 0 and (lastDone <> "" or entry.isNextEpisodeReady = true or Instr(1, SafeToString(entry.subtitle, ""), "Próximo episódio") > 0) then
            return true
        end if
    end if
    return false
end function

' Constrói chave canônica composta por tipo de mídia e ID estável da entidade (seriesId para séries, id/streamId para filmes)
function BuildCanonicalProgressKey(item as dynamic) as string
    if item = invalid or type(item) <> "roAssociativeArray" then return ""
    normType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    if normType = "live" then return ""
    if normType = "series" then
        sId = SafeToString(item.seriesId, SafeToString(item.series_id, ""))
        if sId = "" and item.parentItem <> invalid then
            sId = SafeToString(item.parentItem.seriesId, SafeToString(item.parentItem.id, ""))
        end if
        if sId = "" then sId = SafeToString(item.id, "")
        if sId = "" then return ""
        return "series:" + sId
    end if
    mId = ResolveStableMediaId(item, normType)
    if mId = "" then mId = SafeToString(item.id, "")
    if mId = "" then return ""
    return normType + ":" + mId
end function

' Verifica em memória se um item está na lista de favoritos (comparando tipo normalizado + id estável)
' Identificador único e estável para qualquer mídia (Live, VOD ou Série)
function ResolveStableMediaId(item as dynamic, mediaType = "" as string) as string
    if item = invalid then return ""
    if type(item) = "roString" or type(item) = "String" then return item
    if type(item) <> "roAssociativeArray" then return ""

    normType = mediaType
    if normType = "" then
        normType = SafeToString(item.itemType, SafeToString(item.contentType, ""))
    end if
    normType = NormalizeMediaTypeKey(normType)

    ' 1. Se for série, prioriza seriesId ou series_id
    if normType = "series" then
        sId = SafeToString(item.seriesId, SafeToString(item.series_id, ""))
        if sId <> "" and sId <> "0" then return sId
    end if

    ' 2. Se for filme ou canal ao vivo, prioriza streamId ou stream_id
    if normType = "movie" or normType = "live" then
        strId = SafeToString(item.streamId, SafeToString(item.stream_id, ""))
        if strId <> "" and strId <> "0" then return strId
    end if

    ' 3. Id direto do item se for não-vazio e diferente de 0
    rawId = SafeToString(item.id, "")
    if rawId <> "" and rawId <> "0" then return rawId

    ' 4. Fallback numérico
    if item.streamId <> invalid and SafeToInt(item.streamId, 0) > 0 then return item.streamId.ToStr()
    if item.seriesId <> invalid and SafeToInt(item.seriesId, 0) > 0 then return item.seriesId.ToStr()

    return rawId
end function

' Verifica em memória se um item está na lista de favoritos (comparando tipo normalizado + id estável)
function IsItemInFavoritesList(favList as dynamic, itemType as string, itemId as string) as boolean
    if favList = invalid or type(favList) <> "roArray" then return false
    stableTargetId = itemId
    if stableTargetId = "" then return false
    normTargetType = NormalizeMediaTypeKey(itemType)
    for each f in favList
        if type(f) = "roAssociativeArray" then
            fType = NormalizeMediaTypeKey(SafeToString(f.itemType, SafeToString(f.contentType, "live")))
            fId = ResolveStableMediaId(f, fType)
            if fType = normTargetType and fId = stableTargetId then
                return true
            end if
        end if
    end for
    return false
end function

' Recupera em memória a posição salva (em segundos) para um filme ou episódio
function GetPositionFromProgressList(progressList as dynamic, itemType as string, streamId as string) as integer
    if progressList = invalid or type(progressList) <> "roArray" then return 0
    stableTargetId = streamId
    if stableTargetId = "" then return 0
    normTargetType = NormalizeMediaTypeKey(itemType)
    for each item in progressList
        if type(item) = "roAssociativeArray" then
            itType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
            if itType = normTargetType then
                isMatch = false
                if normTargetType = "series" then
                    sId = SafeToString(item.seriesId, SafeToString(item.id, ""))
                    if sId <> "" and sId = stableTargetId then
                        isMatch = true
                    end if
                else
                    itId = ResolveStableMediaId(item, itType)
                    if itId = stableTargetId or SafeToString(item.id, "") = stableTargetId then
                        isMatch = true
                    end if
                end if
                if isMatch then
                    return SafeToInt(item.positionSecs, 0)
                end if
            end if
        end if
    end for
    return 0
end function

' Recupera estado completo de progresso (posicao, duracao, concluido, atual) para um episodio especifico
function GetEpisodeProgressFromList(progressList as dynamic, seriesId as string, episodeId as string) as object
    res = {positionSecs: 0, durationSecs: 0, completed: false, isCurrent: false, syncSource: "", updatedAtMs: 0.0#}
    if progressList = invalid or type(progressList) <> "roArray" then return res
    cleanSeriesId = SafeToString(seriesId, "")
    cleanEpId = SafeToString(episodeId, "")
    if cleanSeriesId = "" then return res
    for each entry in progressList
        if type(entry) = "roAssociativeArray" then
            itType = NormalizeMediaTypeKey(SafeToString(entry.itemType, SafeToString(entry.contentType, "movie")))
            if itType = "series" then
                eSeries = SafeToString(entry.seriesId, SafeToString(entry.id, ""))
                if cleanSeriesId <> "" and eSeries = cleanSeriesId then
                    curEp = SafeToString(entry.resumeEpisodeId, SafeToString(entry.episodeId, ""))
                    res.syncSource = SafeToString(entry.syncSource, "")
                    res.updatedAtMs = SafeToLongMs(entry.updatedAtMs, cdbl(SafeToInt(entry.updatedAt, 0)) * 1000.0#)
                    if cleanEpId <> "" and curEp = cleanEpId then
                        res.isCurrent = true
                        res.positionSecs = SafeToInt(entry.positionSecs, 0)
                        res.durationSecs = SafeToInt(entry.durationSecs, 0)
                        res.completed = (entry.completed = true)
                        return res
                    end if
                    if cleanEpId <> "" and entry.episodeStates <> invalid and type(entry.episodeStates) = "roAssociativeArray" then
                        epSt = entry.episodeStates[cleanEpId]
                        if epSt <> invalid and type(epSt) = "roAssociativeArray" then
                            res.positionSecs = SafeToInt(epSt.positionSecs, SafeToInt(epSt.posSecs, 0))
                            res.durationSecs = SafeToInt(epSt.durationSecs, SafeToInt(epSt.durSecs, 0))
                            res.completed = (epSt.completed = true)
                            return res
                        end if
                    end if
                end if
            end if
        end if
    end for
    return res
end function
function ToggleItemInFavoritesList(scopeKey as string, currentFavs as dynamic, itemObj as object) as object
    favs = []
    if currentFavs <> invalid and type(currentFavs) = "roArray" then
        favs = currentFavs
    end if
    if itemObj = invalid or type(itemObj) <> "roAssociativeArray" then
        return { isAdded: false, favorites: favs }
    end if

    rawType = SafeToString(itemObj.itemType, SafeToString(itemObj.contentType, "live"))
    normType = NormalizeMediaTypeKey(rawType)
    stableId = ResolveStableMediaId(itemObj, normType)
    if stableId = "" or normType = "action_add_m3u" or normType = "action_retry" or normType = "action_select_m3u" then
        return { isAdded: false, favorites: favs }
    end if

    newList = []
    wasFound = false
    for each f in favs
        if type(f) = "roAssociativeArray" then
            fType = NormalizeMediaTypeKey(SafeToString(f.itemType, SafeToString(f.contentType, "live")))
            fId = ResolveStableMediaId(f, fType)
            if fType = normType and fId = stableId then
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
        id: stableId,
        streamId: SafeToInt(itemObj.streamId, SafeToInt(stableId, 0)),
        seriesId: SafeToString(itemObj.seriesId, stableId),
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
function UpsertItemInProgressList(currentProgress as dynamic, mediaItem as object, positionSecs as integer, durationSecs as integer, extraOpts = invalid as dynamic) as object
    currentList = []
    if currentProgress <> invalid and type(currentProgress) = "roArray" then
        currentList = currentProgress
    end if
    allowZero = false
    isManualReset = false
    syncSource = "local"
    customUpdatedMs = 0.0#
    customResetMs = 0.0#
    if extraOpts <> invalid and type(extraOpts) = "roAssociativeArray" then
        allowZero = (extraOpts.allowZero = true)
        isManualReset = (extraOpts.isManualReset = true)
        syncSource = SafeToString(extraOpts.syncSource, "local")
        customUpdatedMs = SafeToLongMs(extraOpts.updatedAtMs, 0.0#)
        customResetMs = SafeToLongMs(extraOpts.manualResetAt, 0.0#)
    end if
    if mediaItem = invalid then return currentList
    if durationSecs <= 0 and not allowZero and not isManualReset then return currentList

    itemId = SafeToString(mediaItem.id, "")
    normType = NormalizeMediaTypeKey(SafeToString(mediaItem.itemType, SafeToString(mediaItem.contentType, "movie")))
    seriesId = SafeToString(mediaItem.seriesId, SafeToString(mediaItem.series_id, ""))
    if seriesId = "" and normType = "series" and mediaItem.episode <> invalid and mediaItem.episode.seriesId <> invalid then
        seriesId = SafeToString(mediaItem.episode.seriesId, "")
    end if
    if seriesId = "" and normType = "series" and mediaItem.parentItem <> invalid then
        seriesId = SafeToString(mediaItem.parentItem.seriesId, SafeToString(mediaItem.parentItem.id, ""))
    end if
    if itemId = "" or normType = "live" then return currentList

    filteredList = []
    previousValidItem = invalid

    ' Uma série possui uma única entrada unificada no histórico (com o episódio mais recente assistido)
    for each existing in currentList
        if type(existing) = "roAssociativeArray" then
            sameEntry = false
            exType = NormalizeMediaTypeKey(SafeToString(existing.itemType, SafeToString(existing.contentType, "")))
            if exType = normType then
                if normType = "series" then
                    exSeriesId = SafeToString(existing.seriesId, "")
                    if seriesId <> "" and exSeriesId <> "" and exSeriesId = seriesId then
                        sameEntry = true
                    else if SafeToString(existing.id, "") = itemId or SafeToString(existing.episodeId, "") = itemId then
                        sameEntry = true
                    end if
                else
                    if SafeToString(existing.id, "") = itemId then
                        sameEntry = true
                    end if
                end if
            end if

            if sameEntry then
                previousValidItem = existing
            else
                filteredList.Push(existing)
            end if
        end if
    end for

    if seriesId = "" and normType = "series" and previousValidItem <> invalid then
        seriesId = SafeToString(previousValidItem.seriesId, "")
    end if

    completed = IsPlaybackCompleted(positionSecs, durationSecs)
    if extraOpts <> invalid and type(extraOpts.completed) = "roBoolean" then completed = extraOpts.completed
    resumable = CanResumePlayback(positionSecs, durationSecs)
    if isManualReset then
        completed = false
        resumable = false
    end if

    ' Proteção contra callbacks atrasados ou inicialização temporária (pos < 10s não autoriza zerar progresso válido)
    dt = CreateObject("roDateTime")
    nowSecs = dt.AsSeconds()
    nowMs = customUpdatedMs
    if nowMs <= 0.0# then nowMs = cdbl(nowSecs) * 1000.0#
    if not allowZero and not isManualReset and not resumable and not completed and previousValidItem <> invalid then
        resumable = true
        positionSecs = SafeToInt(previousValidItem.positionSecs, positionSecs)
        durationSecs = SafeToInt(previousValidItem.durationSecs, durationSecs)
    else if resumable and previousValidItem <> invalid then
        prevPos = SafeToInt(previousValidItem.positionSecs, 0)
        prevUpdated = SafeToInt(previousValidItem.updatedAt, 0)
        ' Se o novo progresso for muito menor mas ocorreu há poucos segundos, protege contra gravação defasada
        if positionSecs < prevPos and (nowSecs - prevUpdated) < 10 then
            positionSecs = prevPos
        end if
    end if

    seasonNum = 1
    episodeNum = 1
    epId = itemId
    epTitleText = SafeToString(mediaItem.episodeTitle, "")
    if mediaItem.episode <> invalid then
        ep = mediaItem.episode
        epId = SafeToString(ep.id, itemId)
        seasonNum = SafeToInt(ep.seasonNumber, 1)
        episodeNum = SafeToInt(ep.episodeNum, 1)
        if epTitleText = "" then epTitleText = SafeToString(ep.title, "")
    else if mediaItem.seasonNumber <> invalid or mediaItem.episodeNum <> invalid or mediaItem.episodeNumber <> invalid then
        seasonNum = SafeToInt(mediaItem.seasonNumber, 1)
        episodeNum = SafeToInt(mediaItem.episodeNumber, SafeToInt(mediaItem.episodeNum, 1))
        if SafeToString(mediaItem.episodeId, "") <> "" then epId = SafeToString(mediaItem.episodeId, itemId)
    else if previousValidItem <> invalid and previousValidItem.episode <> invalid then
        ep = previousValidItem.episode
        epId = SafeToString(ep.id, itemId)
        seasonNum = SafeToInt(ep.seasonNumber, 1)
        episodeNum = SafeToInt(ep.episodeNum, 1)
    end if
    if epTitleText = "" then epTitleText = SafeToString(mediaItem.subtitle, "")

    episodeStates = {}
    if previousValidItem <> invalid and previousValidItem.episodeStates <> invalid and type(previousValidItem.episodeStates) = "roAssociativeArray" then
        for each kState in previousValidItem.episodeStates
            episodeStates[kState] = previousValidItem.episodeStates[kState]
        end for
    end if
    if normType = "series" and epId <> "" then
        if isManualReset then
            episodeStates.Delete(epId)
        else
            episodeStates[epId] = {positionSecs: positionSecs, durationSecs: durationSecs, completed: completed}
        end if
    end if

    episodeMetadata = {
        id: epId,
        seasonNumber: seasonNum,
        episodeNum: episodeNum,
        title: epTitleText,
        containerExtension: SafeToString(mediaItem.containerExtension, "mp4")
    }

    updatedList = []

    ' CONF-03: Se episódio de série foi concluído, avançar para o próximo episódio se disponível
    nextEpObj = invalid
    if normType = "series" and completed then
        if not isManualReset then
            if mediaItem.nextEpisode <> invalid and type(mediaItem.nextEpisode) = "roAssociativeArray" then
                nextEpObj = mediaItem.nextEpisode
            else if previousValidItem <> invalid and previousValidItem.nextEpisode <> invalid then
                nextEpObj = previousValidItem.nextEpisode
            end if
        end if
    end if

    if nextEpObj <> invalid then
        nextEpId = SafeToString(nextEpObj.id, "")
        nextSeason = SafeToInt(nextEpObj.seasonNumber, seasonNum)
        nextEpNum = SafeToInt(nextEpObj.episodeNum, episodeNum + 1)
        nextSub = "T" + nextSeason.ToStr() + " • E" + nextEpNum.ToStr() + " • Próximo episódio"
        nextBadge = "T" + nextSeason.ToStr() + ":E" + nextEpNum.ToStr()
        nextEpMetadata = {
            id: nextEpId,
            seasonNumber: nextSeason,
            episodeNum: nextEpNum,
            title: SafeToString(nextEpObj.title, ""),
            containerExtension: SafeToString(nextEpObj.containerExtension, SafeToString(mediaItem.containerExtension, "mp4"))
        }
        canonicalId = seriesId
        if canonicalId = "" then canonicalId = itemId
        nextEpUrl = SafeToString(nextEpObj.streamUrl, "")
        if mediaItem.sourceMode = "xtream" then nextEpUrl = ""
        advancedEntry = {
            version: 1,
            id: canonicalId,
            seriesId: seriesId,
            episodeId: nextEpId,
            resumeEpisodeId: nextEpId,
            seasonNumber: nextSeason,
            episodeNumber: nextEpNum,
            episodeNum: nextEpNum,
            episodeTitle: SafeToString(nextEpObj.title, ""),
            categoryId: SafeToString(mediaItem.categoryId, ""),
            episode: nextEpMetadata,
            episodeStates: episodeStates,
            itemType: "series",
            contentType: "series",
            title: SafeToString(mediaItem.title, "Série"),
            subtitle: nextSub,
            iconUrl: SafeToString(mediaItem.iconUrl, ""),
            containerExtension: SafeToString(nextEpObj.containerExtension, SafeToString(mediaItem.containerExtension, "mp4")),
            streamFormat: SafeToString(nextEpObj.streamFormat, ""),
            streamUrl: nextEpUrl,
            positionSecs: 0,
            durationSecs: 0,
            progressRatio: 0.0,
            completed: false,
            badge: nextBadge,
            isProgress: true,
            isDemo: (mediaItem.isDemo = true),
            scopeKey: SafeToString(mediaItem.scopeKey, ""),
            isNextEpisodeReady: true,
            lastCompletedEpisodeId: epId,
            syncSource: syncSource,
            updatedAt: nowSecs,
            updatedAtMs: nowMs,
            manualResetAt: customResetMs
        }
        if mediaItem.parentItem <> invalid then
            advancedEntry.parentItem = mediaItem.parentItem
        else if previousValidItem <> invalid and previousValidItem.parentItem <> invalid then
            advancedEntry.parentItem = previousValidItem.parentItem
        end if
        updatedList.Push(advancedEntry)
        print "[PROGRESS][SERIES_ADVANCED_TO_NEXT_EPISODE] series=" + seriesId + " completedEp=" + epId + " nextEp=" + nextEpId
    else if isManualReset then
        resetTs = customResetMs
        if resetTs <= 0.0# then resetTs = nowMs
        canonicalId = itemId
        if normType = "series" and seriesId <> "" then canonicalId = seriesId
        resetEntry = {
            version: 1,
            id: canonicalId,
            episodeId: epId,
            resumeEpisodeId: epId,
            seriesId: seriesId,
            seasonNumber: seasonNum,
            episodeNumber: episodeNum,
            episodeNum: episodeNum,
            episodeTitle: epTitleText,
            categoryId: SafeToString(mediaItem.categoryId, ""),
            episode: episodeMetadata,
            episodeStates: episodeStates,
            itemType: normType,
            contentType: normType,
            title: SafeToString(mediaItem.title, "Sem título"),
            subtitle: SafeToString(mediaItem.subtitle, ""),
            iconUrl: SafeToString(mediaItem.iconUrl, ""),
            containerExtension: SafeToString(mediaItem.containerExtension, "mp4"),
            streamFormat: SafeToString(mediaItem.streamFormat, ""),
            streamUrl: "",
            positionSecs: 0,
            durationSecs: durationSecs,
            progressRatio: 0.0,
            completed: false,
            badge: SafeToString(mediaItem.badge, UCase(normType)),
            isProgress: false,
            isDemo: (mediaItem.isDemo = true),
            scopeKey: SafeToString(mediaItem.scopeKey, ""),
            syncSource: syncSource,
            updatedAt: nowSecs,
            updatedAtMs: nowMs,
            manualResetAt: resetTs
        }
        updatedList.Push(resetEntry)
    else if resumable or (allowZero and (normType = "series" or completed)) then
        ratio = 0.0
        if durationSecs > 0 then ratio = positionSecs / durationSecs
        if ratio > 1.0 then ratio = 1.0
        if completed then ratio = 1.0
        baseSub = SafeToString(mediaItem.subtitle, "")
        bulletIdx = Instr(1, baseSub, " • Em ")
        if bulletIdx > 0 then
            baseSub = Left(baseSub, bulletIdx - 1)
        end if
        if completed then
            subFormatted = "Concluído"
            if baseSub <> "" then subFormatted = baseSub + " • Concluído"
        else if positionSecs = 0 and allowZero and normType = "series" then
            subFormatted = "T" + seasonNum.ToStr() + " • E" + episodeNum.ToStr() + " • Próximo episódio"
        else if baseSub <> "" then
            subFormatted = baseSub + " • Em " + FormatDurationSeconds(positionSecs)
        else
            subFormatted = "Em " + FormatDurationSeconds(positionSecs)
        end if

        savedUrl = SafeToString(mediaItem.streamUrl, "")
        if mediaItem.sourceMode = "xtream" then savedUrl = ""
        canonicalId = itemId
        if normType = "series" and seriesId <> "" then canonicalId = seriesId
        newEntry = {
            version: 1,
            id: canonicalId,
            episodeId: epId,
            resumeEpisodeId: epId,
            seriesId: seriesId,
            seasonNumber: seasonNum,
            episodeNumber: episodeNum,
            episodeNum: episodeNum,
            episodeTitle: epTitleText,
            categoryId: SafeToString(mediaItem.categoryId, ""),
            episode: episodeMetadata,
            episodeStates: episodeStates,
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
            completed: completed,
            badge: SafeToString(mediaItem.badge, UCase(normType)),
            isProgress: true,
            isNextEpisodeReady: (positionSecs = 0 and allowZero and normType = "series" and not completed),
            isDemo: (mediaItem.isDemo = true),
            scopeKey: SafeToString(mediaItem.scopeKey, ""),
            syncSource: syncSource,
            updatedAt: nowSecs,
            updatedAtMs: nowMs,
            manualResetAt: customResetMs
        }
        if mediaItem.parentItem <> invalid then
            newEntry.parentItem = mediaItem.parentItem
        else if previousValidItem <> invalid and previousValidItem.parentItem <> invalid then
            newEntry.parentItem = previousValidItem.parentItem
        end if
        if mediaItem.nextEpisode <> invalid then
            newEntry.nextEpisode = mediaItem.nextEpisode
        else if previousValidItem <> invalid and previousValidItem.nextEpisode <> invalid then
            newEntry.nextEpisode = previousValidItem.nextEpisode
        end if

        updatedList.Push(newEntry)
    else if not completed and previousValidItem <> invalid then
        updatedList.Push(previousValidItem)
    end if

    for each it in filteredList
        if updatedList.Count() >= 30 then exit for
        updatedList.Push(it)
    end for

    return updatedList
end function
function RemoveItemFromProgressList(currentProgress as dynamic, itemOrId as dynamic, itemType = "" as string, seriesId = "" as string) as object
    if currentProgress = invalid or type(currentProgress) <> "roArray" then return []
    cleanId = ""
    cleanType = NormalizeMediaTypeKey(SafeToString(itemType, ""))
    cleanSeriesId = SafeToString(seriesId, "")
    if type(itemOrId) = "roAssociativeArray" then
        if cleanType = "" then cleanType = NormalizeMediaTypeKey(SafeToString(itemOrId.itemType, SafeToString(itemOrId.contentType, "movie")))
        cleanId = SafeToString(itemOrId.id, "")
        if cleanSeriesId = "" then cleanSeriesId = SafeToString(itemOrId.seriesId, "")
        if cleanSeriesId = "" and itemOrId.parentItem <> invalid then
            cleanSeriesId = SafeToString(itemOrId.parentItem.seriesId, SafeToString(itemOrId.parentItem.id, ""))
        end if
    else
        cleanId = SafeToString(itemOrId, "")
        if cleanType = "" then cleanType = "movie"
    end if
    retained = []
    for each item in currentProgress
        if type(item) = "roAssociativeArray" then
            itId = SafeToString(item.id, "")
            itEpId = SafeToString(item.episodeId, SafeToString(item.resumeEpisodeId, ""))
            itType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
            itSeriesId = SafeToString(item.seriesId, "")
            if itSeriesId = "" and item.parentItem <> invalid then
                itSeriesId = SafeToString(item.parentItem.seriesId, SafeToString(item.parentItem.id, ""))
            end if
            isMatch = false
            if itType = cleanType then
                if cleanType = "series" then
                    if cleanSeriesId <> "" and (itSeriesId = cleanSeriesId or itId = cleanSeriesId) then
                        isMatch = true
                    else if cleanId <> "" and (itId = cleanId or itSeriesId = cleanId or itEpId = cleanId) then
                        isMatch = true
                    end if
                else if itId = cleanId then
                    isMatch = true
                end if
            end if
            if not isMatch then retained.Push(item)
        end if
    end for
    return retained
end function

function SeriesResumeLocation(info as object, episodeId as string, fallbackSeason = 0 as integer, fallbackEpNum = 0 as integer) as dynamic
    if info = invalid then return invalid
    targetIdStr = SafeToString(episodeId, "")
    if targetIdStr <> "" and info.episodeLocations <> invalid and info.episodeLocations.DoesExist(targetIdStr) then
        return info.episodeLocations[targetIdStr]
    end if
    if info.seasons <> invalid and type(info.seasons) = "roArray" and info.episodesBySeason <> invalid then
        if targetIdStr <> "" then
            for seasonIndex = 0 to info.seasons.Count() - 1
                season = info.seasons[seasonIndex]
                episodes = info.episodesBySeason[season.seasonNumber.ToStr()]
                if episodes <> invalid and type(episodes) = "roArray" then
                    for index = 0 to episodes.Count() - 1
                        ep = episodes[index]
                        candId = SafeToString(ep.id, "")
                        candStream = SafeToString(ep.streamId, "")
                        candAlt = SafeToString(ep.altStreamId, "")
                        candEp = SafeToString(ep.episode_id, "")
                        if candId = targetIdStr or (candStream <> "" and candStream = targetIdStr) or (candAlt <> "" and candAlt <> "0" and candAlt = targetIdStr) or (candEp <> "" and candEp = targetIdStr) then
                            return {seasonIndex: seasonIndex, episodeIndex: index}
                        end if
                    end for
                end if
            end for
        end if
        if fallbackSeason > 0 and fallbackEpNum > 0 then
            for seasonIndex = 0 to info.seasons.Count() - 1
                season = info.seasons[seasonIndex]
                episodes = info.episodesBySeason[season.seasonNumber.ToStr()]
                if episodes <> invalid and type(episodes) = "roArray" then
                    for index = 0 to episodes.Count() - 1
                        ep = episodes[index]
                        if SafeToInt(ep.seasonNumber, 0) = fallbackSeason and SafeToInt(ep.episodeNum, 0) = fallbackEpNum then
                            return {seasonIndex: seasonIndex, episodeIndex: index}
                        end if
                    end for
                end if
            end for
        end if
    end if
    return invalid
end function
