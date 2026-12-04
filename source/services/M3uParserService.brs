' =============================================================================
' M3uParserService.brs — Parser de Alto Desempenho para Listas M3U/M3U8 Reais
' Suporta #EXTM3U, url-tvg, x-tvg-url, #EXTINF, group-title, tvg-logo, tvg-id,
' tvg-name, #EXTGRP, remoção de BOM UTF-8, títulos com vírgulas, classificação
' automática em Canais ao Vivo / Filmes (VOD) / Séries (com Temporadas e Episódios)
' e execução rápida sem alocação de roRegex por linha em listas grandes na Roku TV.
' =============================================================================

' Extrai valor de atributo em linha #EXTINF ou #EXTM3U sem instanciar roRegex (suporta "", '' e sem aspas)
function ExtractM3uAttribute(lineText as string, attrName as string) as string
    if lineText = invalid or attrName = invalid then return ""
    totalLen = Len(lineText)
    if totalLen = 0 or Len(attrName) = 0 then return ""

    lowerLine = LCase(lineText)
    searchKey = LCase(attrName) + "="
    keyLen = Len(searchKey)

    searchStart = 1
    foundIdx = 0
    while searchStart <= totalLen
        mIdx = Instr(searchStart, lowerLine, searchKey)
        if mIdx <= 0 then exit while

        ' Garante fronteira de atributo (início ou precedido por espaço/tab/dois-pontos)
        isBoundary = (mIdx = 1)
        if not isBoundary then
            prevCh = Mid(lowerLine, mIdx - 1, 1)
            if prevCh = " " or prevCh = Chr(9) or prevCh = ":" or prevCh = ";" then
                isBoundary = true
            end if
        end if

        if isBoundary then
            foundIdx = mIdx
            exit while
        end if
        searchStart = mIdx + 1
    end while

    if foundIdx <= 0 then return ""

    valStart = foundIdx + keyLen
    if valStart > totalLen then return ""

    firstCh = Mid(lineText, valStart, 1)
    if firstCh = Chr(34) then
        closeIdx = Instr(valStart + 1, lineText, Chr(34))
        if closeIdx > valStart then
            return Mid(lineText, valStart + 1, closeIdx - valStart - 1).Trim()
        end if
        return Mid(lineText, valStart + 1).Trim()
    else if firstCh = "'" then
        closeIdx = Instr(valStart + 1, lineText, "'")
        if closeIdx > valStart then
            return Mid(lineText, valStart + 1, closeIdx - valStart - 1).Trim()
        end if
        return Mid(lineText, valStart + 1).Trim()
    else
        endPos = valStart
        while endPos <= totalLen
            curCh = Mid(lineText, endPos, 1)
            if curCh = " " or curCh = Chr(9) or curCh = "," then exit while
            endPos = endPos + 1
        end while
        return Mid(lineText, valStart, endPos - valStart).Trim()
    end if
end function

' Localiza a primeira vírgula fora de aspas na linha #EXTINF para preservar títulos que contenham vírgulas
function ExtractExtInfDisplayTitle(lineText as string) as string
    totalLen = Len(lineText)
    if totalLen <= 8 then return ""

    inDoubleQuotes = false
    commaPos = 0
    for idx = 8 to totalLen
        ch = Mid(lineText, idx, 1)
        if ch = Chr(34) then
            inDoubleQuotes = not inDoubleQuotes
        else if ch = "," and not inDoubleQuotes then
            commaPos = idx
            exit for
        end if
    end for

    if commaPos > 0 and commaPos < totalLen then
        return Mid(lineText, commaPos + 1).Trim()
    end if
    return ""
end function

' Detecta padrão de série/episódio no título (ex: "S01E01", "S01 E02", "T1E04", "S2:E5") sem roRegex
function DetectM3uSeriesEpisode(rawTitle as string) as object
    totalLen = Len(rawTitle)
    if totalLen < 4 then return { isEpisode: false }

    upperT = UCase(rawTitle)
    for idx = 1 to totalLen - 3
        ch = Mid(upperT, idx, 1)
        if ch = "S" or ch = "T" then
            ' Deve estar no início ou precedido por separador
            validPrefix = (idx = 1)
            if not validPrefix then
                prev = Mid(upperT, idx - 1, 1)
                if prev = " " or prev = "-" or prev = "[" or prev = "(" or prev = "." or prev = "_" or prev = "|" then
                    validPrefix = true
                end if
            end if

            if validPrefix then
                cursor = idx + 1
                sDigits = ""
                while cursor <= totalLen and Len(sDigits) < 3
                    dCode = Asc(Mid(upperT, cursor, 1))
                    if dCode >= 48 and dCode <= 57 then
                        sDigits = sDigits + Chr(dCode)
                        cursor = cursor + 1
                    else
                        exit while
                    end if
                end while

                if Len(sDigits) >= 1 and cursor <= totalLen then
                    ' Permite separador opcional entre S01 e E01 (espaço, hífen, ponto, dois-pontos)
                    sepCh = Mid(upperT, cursor, 1)
                    if sepCh = " " or sepCh = "-" or sepCh = "." or sepCh = ":" or sepCh = "_" then
                        cursor = cursor + 1
                    end if

                    if cursor <= totalLen and Mid(upperT, cursor, 1) = "E" then
                        cursor = cursor + 1
                        if cursor <= totalLen and Mid(upperT, cursor, 1) = "P" then
                            cursor = cursor + 1
                        end if

                        eDigits = ""
                        while cursor <= totalLen and Len(eDigits) < 4
                            eCode = Asc(Mid(upperT, cursor, 1))
                            if eCode >= 48 and eCode <= 57 then
                                eDigits = eDigits + Chr(eCode)
                                cursor = cursor + 1
                            else
                                exit while
                            end if
                        end while

                        if Len(eDigits) >= 1 then
                            ' Garante que após os dígitos do episódio não seja parte de outra palavra alfanumérica
                            validSuffix = (cursor > totalLen)
                            if not validSuffix then
                                nextCode = Asc(Mid(upperT, cursor, 1))
                                isNextAlpha = (nextCode >= 65 and nextCode <= 90)
                                isNextNum = (nextCode >= 48 and nextCode <= 57)
                                validSuffix = (not isNextAlpha and not isNextNum)
                            end if

                            if validSuffix then
                                seasonNum = sDigits.ToInt()
                                epNum = eDigits.ToInt()
                                if seasonNum <= 0 then seasonNum = 1
                                if epNum <= 0 then epNum = 1

                                baseSeriesName = ""
                                if idx > 1 then
                                    baseSeriesName = Left(rawTitle, idx - 1).Trim()
                                    ' Remove separadores finais residuais (-, |, [, (, :)
                                    while Len(baseSeriesName) > 1
                                        lastC = Right(baseSeriesName, 1)
                                        if lastC = "-" or lastC = "|" or lastC = "[" or lastC = "(" or lastC = ":" or lastC = "." or lastC = "_" then
                                            baseSeriesName = Left(baseSeriesName, Len(baseSeriesName) - 1).Trim()
                                        else
                                            exit while
                                        end if
                                    end while
                                end if
                                if baseSeriesName = "" then baseSeriesName = rawTitle.Trim()

                                epTitleSuffix = ""
                                if cursor <= totalLen then
                                    epTitleSuffix = Mid(rawTitle, cursor).Trim()
                                    while Len(epTitleSuffix) > 0
                                        firstSuf = Left(epTitleSuffix, 1)
                                        if firstSuf = "-" or firstSuf = "]" or firstSuf = ")" or firstSuf = ":" or firstSuf = "|" or firstSuf = "." then
                                            epTitleSuffix = Mid(epTitleSuffix, 2).Trim()
                                        else
                                            exit while
                                        end if
                                    end while
                                end if

                                return {
                                    isEpisode: true,
                                    seriesTitle: baseSeriesName,
                                    seasonNumber: seasonNum,
                                    episodeNumber: epNum,
                                    episodeExtraTitle: epTitleSuffix
                                }
                            end if
                        end if
                    end if
                end if
            end if
        end if
    end for

    return { isEpisode: false }
end function

' Detecta formato Roku e extensão limpa a partir da URL do stream
function DetectM3uStreamFormatAndExt(streamUrl as string) as object
    lowerU = LCase(streamUrl)
    qIdx = Instr(1, lowerU, "?")
    cleanPath = lowerU
    if qIdx > 1 then cleanPath = Left(lowerU, qIdx - 1)

    if Right(cleanPath, 5) = ".m3u8" or Instr(1, lowerU, "m3u8") > 0 then
        return { streamFormat: "hls", ext: "m3u8", isVodContainer: false }
    else if Right(cleanPath, 4) = ".mp4" or Right(cleanPath, 4) = ".m4v" or Right(cleanPath, 4) = ".mov" then
        return { streamFormat: "mp4", ext: "mp4", isVodContainer: true }
    else if Right(cleanPath, 4) = ".mkv" then
        return { streamFormat: "mkv", ext: "mkv", isVodContainer: true }
    else if Right(cleanPath, 4) = ".avi" then
        return { streamFormat: "mp4", ext: "avi", isVodContainer: true }
    else if Right(cleanPath, 3) = ".ts" or Instr(1, lowerU, "output=ts") > 0 then
        return { streamFormat: "ts", ext: "ts", isVodContainer: false }
    end if

    return { streamFormat: "hls", ext: "", isVodContainer: false }
end function

' Classifica um item M3U real em "live" (Canal ao vivo), "movie" (Filme VOD) ou "series" (Episódio de Série)
function ClassifyM3uEntryKind(titleText as string, groupTitle as string, streamUrl as string, fmtInfo as object, epDetection as object) as string
    lowerUrl = LCase(streamUrl)
    lowerGrp = LCase(groupTitle)

    ' 1. Rotas explícitas na URL (padrão Xtream m3u_plus e servidores VOD)
    if Instr(1, lowerUrl, "/series/") > 0 then return "series"
    if Instr(1, lowerUrl, "/movie/") > 0 or Instr(1, lowerUrl, "/movies/") > 0 or Instr(1, lowerUrl, "/vod/") > 0 then
        if epDetection.isEpisode = true then return "series"
        return "movie"
    end if
    if Instr(1, lowerUrl, "/live/") > 0 then return "live"

    ' 2. Padrão explícito S01E01 / T01E01 no título (exceto canais 24h ao vivo)
    is24hChannel = (Instr(1, lowerGrp, "24h") > 0 or Instr(1, lowerGrp, "24 horas") > 0 or Instr(1, LCase(titleText), "24h") > 0)
    if epDetection.isEpisode = true and not is24hChannel then
        return "series"
    end if

    ' 3. Palavras-chave no group-title
    if not is24hChannel then
        if Instr(1, lowerGrp, "serie") > 0 or Instr(1, lowerGrp, "série") > 0 or Instr(1, lowerGrp, "novela") > 0 or Instr(1, lowerGrp, "dorama") > 0 or Instr(1, lowerGrp, "temporada") > 0 or Instr(1, lowerGrp, "anime") > 0 then
            if Instr(1, lowerGrp, "canais") = 0 and Instr(1, lowerGrp, "tv ") = 0 then
                return "series"
            end if
        end if

        if Instr(1, lowerGrp, "filme") > 0 or Instr(1, lowerGrp, "movie") > 0 or Instr(1, lowerGrp, "cinema") > 0 or Instr(1, lowerGrp, "vod") > 0 or Instr(1, lowerGrp, "lancamento") > 0 or Instr(1, lowerGrp, "lançamento") > 0 or Instr(1, lowerGrp, "coletanea") > 0 or Instr(1, lowerGrp, "coletânea") > 0 then
            if Instr(1, lowerGrp, "canais") = 0 and Instr(1, lowerGrp, "ao vivo") = 0 and fmtInfo.ext <> "ts" then
                return "movie"
            end if
        end if
    end if

    ' 4. Contêiner de arquivo sob demanda (.mp4, .mkv, .avi) sem marcador de canal ao vivo
    if fmtInfo.isVodContainer = true and not is24hChannel then
        return "movie"
    end if

    return "live"
end function

' Faz o parsing completo de uma string M3U/M3U8 em:
' - liveStreams & liveCategories
' - vodStreams & vodCategories
' - seriesList & seriesCategories (agrupando temporadas e episódios reais!)
' - channels & categories (visão geral unificada)
function ParseM3uContent(rawContent as string, maxEntries = 20000 as integer) as object
    emptyResult = {
        isValid: false,
        errorMessage: "O conteúdo da lista M3U está vazio.",
        channels: [],
        categories: [],
        liveStreams: [],
        liveCategories: [],
        vodStreams: [],
        vodCategories: [],
        seriesList: [],
        seriesCategories: [],
        liveCount: 0,
        vodCount: 0,
        seriesCount: 0,
        totalEntries: 0,
        epgUrl: ""
    }

    if rawContent = invalid then return emptyResult

    content = rawContent
    ' Remove UTF-8 BOM se presente
    if Len(content) >= 3 and Left(content, 3) = Chr(&hEF) + Chr(&hBB) + Chr(&hBF) then
        content = Mid(content, 4)
    end if

    if Len(content.Trim()) = 0 then return emptyResult

    ' Rejeita páginas HTML (ex: erro de painel, Cloudflare ou login web retornado com HTTP 200)
    headSample = LCase(Left(content.Trim(), 120))
    if Left(headSample, 14) = "<!doctype html" or Left(headSample, 5) = "<html" then
        emptyResult.errorMessage = "A URL informada retornou uma página HTML em vez de uma lista M3U válida. Verifique o link da lista."
        return emptyResult
    end if

    ' Rejeita respostas de erro em JSON retornadas com status HTTP 200 (ex: painéis IPTV que retornam {"status":"error",...})
    trimmedContent = content.Trim()
    if Left(trimmedContent, 1) = "{" then
        errParsed = ParseJson(trimmedContent)
        if errParsed <> invalid and type(errParsed) = "roAssociativeArray" then
            jsonMsg = ""
            if errParsed.message <> invalid then
                jsonMsg = SafeToString(errParsed.message, "")
            else if errParsed.error <> invalid then
                jsonMsg = SafeToString(errParsed.error, "")
            else if errParsed.msg <> invalid then
                jsonMsg = SafeToString(errParsed.msg, "")
            else if errParsed.status <> invalid then
                jsonMsg = "Status: " + SafeToString(errParsed.status, "")
            end if
            if jsonMsg = "" then jsonMsg = "Resposta de erro JSON da API"
            emptyResult.errorMessage = "O servidor respondeu com mensagem em vez de lista M3U: " + jsonMsg
            return emptyResult
        end if
    end if

    ' Split direto por LF (Chr(10)); .Trim() em cada linha remove CR (Chr(13)) sem regex custoso
    lines = content.Split(Chr(10))
    if lines.Count() = 1 and Instr(1, content, Chr(13)) > 0 then
        lines = content.Split(Chr(13))
    end if

    liveStreams = []
    vodStreams = []
    allOverviewItems = []

    liveGroupsMap = {}
    vodGroupsMap = {}
    seriesGroupsMap = {}
    allGroupsMap = {}

    liveCategories = [
        { id: "all", name: "Todos os Canais" },
        { id: "favorites", name: "Favoritos" }
    ]
    vodCategories = [
        { id: "all", name: "Todos os Filmes" },
        { id: "favorites", name: "Favoritos" }
    ]
    seriesCategories = [
        { id: "all", name: "Todas as Séries" },
        { id: "favorites", name: "Favoritos" }
    ]
    allCategories = [
        { id: "all", name: "Todos os Grupos" },
        { id: "favorites", name: "Favoritos" }
    ]

    ' Mapa de agregação de séries por chave normalizada
    seriesAggMap = {}
    seriesOrderKeys = []

    epgUrl = ""
    currentName = ""
    currentGroup = ""
    currentLogo = ""
    currentTvgId = ""
    currentTvgName = ""
    hasMetadataPending = false
    parsedRawCount = 0

    for each rawLine in lines
        lineText = rawLine.Trim()
        lineLen = Len(lineText)
        if lineLen > 0 then
            firstChar = Left(lineText, 1)
            if firstChar = "#" then
                upperPrefix = UCase(Left(lineText, 8))
                if Left(upperPrefix, 7) = "#EXTM3U" then
                    epgUrl = ExtractM3uAttribute(lineText, "url-tvg")
                    if epgUrl = "" then
                        epgUrl = ExtractM3uAttribute(lineText, "x-tvg-url")
                    end if
                else if upperPrefix = "#EXTINF:" then
                    hasMetadataPending = true
                    currentGroup = ExtractM3uAttribute(lineText, "group-title")
                    currentLogo = ExtractM3uAttribute(lineText, "tvg-logo")
                    currentTvgId = ExtractM3uAttribute(lineText, "tvg-id")
                    currentTvgName = ExtractM3uAttribute(lineText, "tvg-name")

                    extractedTitle = ExtractExtInfDisplayTitle(lineText)
                    if extractedTitle <> "" then
                        currentName = extractedTitle
                    else
                        currentName = currentTvgName
                    end if
                else if upperPrefix = "#EXTGRP:" then
                    grpTag = Mid(lineText, 9).Trim()
                    if grpTag <> "" then
                        currentGroup = grpTag
                    end if
                end if
            else
                ' Linha de URL de mídia (suporta tanto listas com #EXTINF quanto listas M3U simples de URLs diretas)
                lowerScheme = LCase(Left(lineText, 8))
                isHttpUrl = (Left(lowerScheme, 7) = "http://" or lowerScheme = "https://")
                if isHttpUrl or hasMetadataPending then
                    streamUrl = lineText
                    parsedRawCount = parsedRawCount + 1

                    if currentName = "" then
                        currentName = "Item " + parsedRawCount.ToStr()
                    end if
                    if currentGroup = "" then
                        currentGroup = "Geral"
                    end if

                    fmtInfo = DetectM3uStreamFormatAndExt(streamUrl)
                    epDetection = DetectM3uSeriesEpisode(currentName)
                    entryKind = ClassifyM3uEntryKind(currentName, currentGroup, streamUrl, fmtInfo, epDetection)
                    stableId = BuildStableM3uChannelId(currentName, streamUrl, currentTvgId)

                    if not allGroupsMap.DoesExist(currentGroup) then
                        allGroupsMap[currentGroup] = true
                        allCategories.Push({ id: currentGroup, name: currentGroup })
                    end if

                    if entryKind = "series" then
                        sTitle = currentName
                        sNum = 1
                        eNum = 1
                        epExtra = ""
                        if epDetection.isEpisode = true then
                            sTitle = epDetection.seriesTitle
                            sNum = epDetection.seasonNumber
                            eNum = epDetection.episodeNumber
                            epExtra = epDetection.episodeExtraTitle
                        end if

                        seriesMapKey = LCase(sTitle.Trim())
                        if not seriesAggMap.DoesExist(seriesMapKey) then
                            serStableId = BuildStableM3uSeriesId(sTitle, currentGroup)
                            seriesAggMap[seriesMapKey] = {
                                id: serStableId,
                                title: sTitle,
                                name: sTitle,
                                groupTitle: currentGroup,
                                categoryId: currentGroup,
                                iconUrl: currentLogo,
                                cover: currentLogo,
                                rating: "",
                                plot: "Série carregada da sua lista M3U (" + currentGroup + "). Selecione a temporada e o episódio abaixo.",
                                badge: "SÉRIE",
                                itemType: "series",
                                contentType: "series",
                                seasonMap: {},
                                seasonNumbers: [],
                                totalEpisodes: 0
                            }
                            seriesOrderKeys.Push(seriesMapKey)

                            if not seriesGroupsMap.DoesExist(currentGroup) then
                                seriesGroupsMap[currentGroup] = true
                                seriesCategories.Push({ id: currentGroup, name: currentGroup })
                            end if
                        end if

                        serEntry = seriesAggMap[seriesMapKey]
                        if serEntry.iconUrl = "" and currentLogo <> "" then
                            serEntry.iconUrl = currentLogo
                            serEntry.cover = currentLogo
                        end if

                        sKeyStr = sNum.ToStr()
                        if not serEntry.seasonMap.DoesExist(sKeyStr) then
                            serEntry.seasonMap[sKeyStr] = []
                            serEntry.seasonNumbers.Push(sNum)
                        end if

                        ' Se não havia padrão SxxExx explícito, numera sequencialmente dentro da temporada
                        if epDetection.isEpisode <> true then
                            eNum = serEntry.seasonMap[sKeyStr].Count() + 1
                        end if

                        epDisplayTitle = "Episódio " + eNum.ToStr()
                        if epExtra <> "" then
                            epDisplayTitle = epDisplayTitle + " — " + epExtra
                        else if epDetection.isEpisode <> true then
                            epDisplayTitle = currentName
                        end if

                        epExt = fmtInfo.ext
                        if epExt = "" then epExt = "mp4"

                        epObj = {
                            id: stableId,
                            episodeNum: eNum,
                            seasonNumber: sNum,
                            title: epDisplayTitle,
                            streamUrl: streamUrl,
                            streamFormat: fmtInfo.streamFormat,
                            containerExtension: epExt,
                            iconUrl: currentLogo,
                            badge: "T" + sNum.ToStr() + ":E" + eNum.ToStr()
                        }
                        serEntry.seasonMap[sKeyStr].Push(epObj)
                        serEntry.totalEpisodes = serEntry.totalEpisodes + 1
                    else if entryKind = "movie" then
                        vodExt = fmtInfo.ext
                        if vodExt = "" then vodExt = "mp4"
                        vodObj = {
                            id: stableId,
                            title: currentName,
                            name: currentName,
                            subtitle: currentGroup + " • Filme (" + UCase(vodExt) + ")",
                            groupTitle: currentGroup,
                            categoryId: currentGroup,
                            iconUrl: currentLogo,
                            tvgId: currentTvgId,
                            streamUrl: streamUrl,
                            streamFormat: fmtInfo.streamFormat,
                            containerExtension: vodExt,
                            badge: "FILME",
                            itemType: "movie",
                            contentType: "movie"
                        }
                        vodStreams.Push(vodObj)
                        if allOverviewItems.Count() < 1500 then allOverviewItems.Push(vodObj)

                        if not vodGroupsMap.DoesExist(currentGroup) then
                            vodGroupsMap[currentGroup] = true
                            vodCategories.Push({ id: currentGroup, name: currentGroup })
                        end if
                    else
                        liveObj = {
                            id: stableId,
                            title: currentName,
                            name: currentName,
                            subtitle: currentGroup + " • TV ao Vivo",
                            groupTitle: currentGroup,
                            categoryId: currentGroup,
                            iconUrl: currentLogo,
                            tvgId: currentTvgId,
                            tvgName: currentTvgName,
                            streamUrl: streamUrl,
                            streamFormat: fmtInfo.streamFormat,
                            badge: "AO VIVO",
                            itemType: "live",
                            contentType: "live"
                        }
                        liveStreams.Push(liveObj)
                        if allOverviewItems.Count() < 1500 then allOverviewItems.Push(liveObj)

                        if not liveGroupsMap.DoesExist(currentGroup) then
                            liveGroupsMap[currentGroup] = true
                            liveCategories.Push({ id: currentGroup, name: currentGroup })
                        end if
                    end if

                    currentName = ""
                    currentGroup = ""
                    currentLogo = ""
                    currentTvgId = ""
                    currentTvgName = ""
                    hasMetadataPending = false

                    if parsedRawCount >= maxEntries then
                        exit for
                    end if
                end if
            end if
        end if
    end for

    ' Finaliza construção das séries agrupadas ordenando temporadas em ordem crescente
    seriesList = []
    for each sMapKey in seriesOrderKeys
        agg = seriesAggMap[sMapKey]
        sNums = agg.seasonNumbers
        for i = 0 to sNums.Count() - 2
            for j = i + 1 to sNums.Count() - 1
                if sNums[j] < sNums[i] then
                    tmpNum = sNums[i]
                    sNums[i] = sNums[j]
                    sNums[j] = tmpNum
                end if
            end for
        end for

        seasonsArr = []
        for each sNumber in sNums
            sk = sNumber.ToStr()
            epArr = agg.seasonMap[sk]
            for eI = 0 to epArr.Count() - 2
                for eJ = eI + 1 to epArr.Count() - 1
                    if SafeToInt(epArr[eJ].episodeNum, 0) < SafeToInt(epArr[eI].episodeNum, 0) then
                        tmpEp = epArr[eI]
                        epArr[eI] = epArr[eJ]
                        epArr[eJ] = tmpEp
                    end if
                end for
            end for
            seasonsArr.Push({
                seasonNumber: sNumber,
                name: "Temporada " + sNumber.ToStr(),
                episodeCount: epArr.Count()
            })
        end for

        seasonCount = seasonsArr.Count()
        subLabel = seasonCount.ToStr() + " Temporada(s) • " + agg.totalEpisodes.ToStr() + " Episódio(s) • " + agg.groupTitle

        finalSeriesItem = {
            id: agg.id,
            seriesId: agg.id,
            title: agg.title,
            name: agg.name,
            subtitle: subLabel,
            groupTitle: agg.groupTitle,
            categoryId: agg.categoryId,
            iconUrl: agg.iconUrl,
            cover: agg.cover,
            plot: agg.plot,
            rating: "",
            badge: "SÉRIE",
            itemType: "series",
            contentType: "series",
            seasons: seasonsArr,
            episodesBySeason: agg.seasonMap
        }
        seriesList.Push(finalSeriesItem)
        if allOverviewItems.Count() < 1500 then allOverviewItems.Push(finalSeriesItem)
    end for

    if parsedRawCount = 0 then
        emptyResult.errorMessage = "Conteúdo M3U incompatível ou nenhum stream HTTP/HTTPS válido encontrado na lista."
        return emptyResult
    end if

    return {
        isValid: true,
        errorMessage: "",
        channels: allOverviewItems,
        categories: allCategories,
        liveStreams: liveStreams,
        liveCategories: liveCategories,
        vodStreams: vodStreams,
        vodCategories: vodCategories,
        seriesList: seriesList,
        seriesCategories: seriesCategories,
        liveCount: liveStreams.Count(),
        vodCount: vodStreams.Count(),
        seriesCount: seriesList.Count(),
        totalEntries: parsedRawCount,
        epgUrl: epgUrl
    }
end function
