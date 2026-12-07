' =============================================================================
' DetailScreen.brs — Lógica de Detalhes de Filmes/Séries, Favoritos, Paginação
' Completa de Temporadas/Episódios e Reprodução M3U/Xtream
' =============================================================================
sub init()
    m.detailFocusCatcher = m.top.findNode("detailFocusCatcher")
    m.btnBack = m.top.findNode("btnBack")
    m.headerTitleLabel = m.top.findNode("headerTitleLabel")
    m.coverPoster = m.top.findNode("coverPoster")
    m.mainTitleLabel = m.top.findNode("mainTitleLabel")
    m.badgesLabel = m.top.findNode("badgesLabel")
    m.plotLabel = m.top.findNode("plotLabel")
    m.syncStatusLabel = m.top.findNode("syncStatusLabel")

    m.btnPlayPrimary = m.top.findNode("btnPlayPrimary")
    m.btnPlayRestart = m.top.findNode("btnPlayRestart")
    m.btnToggleFav = m.top.findNode("btnToggleFav")

    m.seriesSeasonsGroup = m.top.findNode("seriesSeasonsGroup")
    m.seasonsHeaderLabel = m.top.findNode("seasonsHeaderLabel")
    m.vodTechInfoGroup = m.top.findNode("vodTechInfoGroup")
    m.vodTechDetailsLabel = m.top.findNode("vodTechDetailsLabel")

    m.seasonSlots = [
        m.top.findNode("seasonSlot0"),
        m.top.findNode("seasonSlot1"),
        m.top.findNode("seasonSlot2"),
        m.top.findNode("seasonSlot3")
    ]

    m.epSlots = [
        m.top.findNode("epSlot0"),
        m.top.findNode("epSlot1"),
        m.top.findNode("epSlot2"),
        m.top.findNode("epSlot3"),
        m.top.findNode("epSlot4"),
        m.top.findNode("epSlot5")
    ]

    m.coverPoster.observeField("loadStatus", "onCoverLoadStatusChanged")

    m.focusZone = "actions"
    m.actionIndex = 0
    m.seasonIndex = 0
    m.seasonOffset = 0
    m.epIndex = 0
    m.epPage = 0

    m.isSeries = false
    m.seasonsData = []
    m.episodesMap = {}
    m.currentEpisodes = []
    m.visibleEpisodes = []
    m.savedPositionSecs = 0

    typo = GetTypography()
    UiFont(m.headerTitleLabel, typo.section, true)
    UiFont(m.mainTitleLabel, typo.titleCompact, true)
    UiFont(m.badgesLabel, typo.metadata, true)
    UiFont(m.plotLabel, typo.body, false)
    if m.syncStatusLabel <> invalid then UiFont(m.syncStatusLabel, typo.small, true)
    UiFont(m.seasonsHeaderLabel, typo.body, true)
    UiFont(m.top.findNode("vodTechHeaderLabel"), typo.body, true)
    UiFont(m.vodTechDetailsLabel, typo.card, false)
    m.top.observeField("focusedChild", "onTopFocusChanged")
end sub

sub onTopFocusChanged()
    if m.top.hasFocus() and m.detailFocusCatcher <> invalid then
        m.detailFocusCatcher.setFocus(true)
    end if
end sub

sub onCoverLoadStatusChanged()
    if not m.top.visible then return
    if m.coverPoster.loadStatus = "failed" then
        m.coverPoster.uri = "pkg:/images/jessflix_monogram.png"
    end if
end sub

sub onItemDataChanged()
    item = m.top.itemData
    if item = invalid then return
    m.playbackMetadata = invalid
    m.top.resumeEpisodeId = SafeToString(item.resumeEpisodeId, "")
    m.loadedItemId = SafeToString(item.id, "")

    itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    m.isSeries = (itemType = "series")

    title = SafeToString(item.title, "Sem título")
    m.headerTitleLabel.text = title
    m.mainTitleLabel.text = title

    icon = SafeToString(item.iconUrl, SafeToString(item.cover, ""))
    if icon <> "" and (Left(LCase(icon), 7) = "http://" or Left(LCase(icon), 8) = "https://") then
        m.coverPoster.uri = icon
    else
        m.coverPoster.uri = "pkg:/images/jessflix_monogram.png"
    end if

    rating = SafeToString(item.rating, "")
    badge = SafeToString(item.badge, UCase(itemType))
    badgeParts = [badge]
    if rating <> "" and rating <> "0" then badgeParts.Push("Nota " + rating)
    subStr = SafeToString(item.subtitle, SafeToString(item.groupTitle, ""))
    if subStr <> "" then badgeParts.Push(subStr)
    m.badgesLabel.text = badgeParts.Join("   •   ")

    plot = SafeToString(item.plot, "")
    if plot = "" then
        if m.isSeries then
            plot = "Série disponível na sua lista ativa. Escolha uma temporada à esquerda e um episódio à direita, ou pressione o botão principal acima para reproduzir."
        else
            plot = "Filme disponível sob demanda na sua lista ativa. Suporta controle de reprodução, avanço/retrocesso e retomada automática de posição."
        end if
    end if
    m.plotLabel.text = plot

    itemId = ResolveStableMediaId(item, itemType)
    m.savedPositionSecs = GetPositionFromProgressList(m.top.continueWatchingItems, itemType, itemId)


    refreshPlayButtonState()
    refreshFavoriteButtonState()

    m.seasonsData = []
    m.episodesMap = {}
    m.currentEpisodes = []
    m.visibleEpisodes = []
    m.seasonIndex = 0
    m.seasonOffset = 0
    m.epIndex = 0
    m.epPage = 0
    m.userSelectedSeasonOrEpisode = false

    if m.isSeries then
        m.seriesSeasonsGroup.visible = true
        m.vodTechInfoGroup.visible = false
        if item.seasons <> invalid and item.seasons.Count() > 0 and item.episodesBySeason <> invalid then
            m.seasonsData = item.seasons
            m.episodesMap = item.episodesBySeason
            if m.top.resumeEpisodeId <> "" then
                loc = SeriesResumeLocation(item, m.top.resumeEpisodeId)
                if loc = invalid then
                    loc = SeriesResumeLocation(item, "", SafeToInt(item.resumeSeasonNumber, 0), SafeToInt(item.resumeEpisodeNum, 0))
                end if
                if loc <> invalid then
                    m.seasonIndex = loc.seasonIndex
                    m.seasonOffset = Int(m.seasonIndex / 4) * 4
                    m.epPage = Int(loc.episodeIndex / 6)
                    m.epIndex = loc.episodeIndex mod 6
                end if
            end if
            populateSeasonsAndEpisodesUI()
        else if item.isDemo = true then
            setupDefaultDemoSeries()
        else
            m.seasonsHeaderLabel.text = "TEMPORADAS & EPISÓDIOS — Carregando lista de episódios..."
            populateSeasonsAndEpisodesUI()
        end if
    else
        m.seriesSeasonsGroup.visible = false
        m.vodTechInfoGroup.visible = true
        ext = UCase(SafeToString(item.containerExtension, SafeToString(item.streamFormat, "MP4")))
        grpInfo = SafeToString(item.groupTitle, "VOD")
        m.vodTechDetailsLabel.text = "Formato de Stream: " + ext + "   •   Categoria: " + grpInfo + Chr(10) + "Regras de Progresso: Salva posição automaticamente a partir de 10s assistidos e conclui ao atingir 96%."
    end if

    m.focusZone = "actions"
    m.actionIndex = 0
    updateVisualFocus()
end sub

sub setupDefaultDemoSeries()
    m.seasonsData = [
        { seasonNumber: 1, name: "Temporada 1 [DEMO]", episodeCount: 2 }
    ]
    m.episodesMap = {
        "1": [
            { id: "demo_ep_1", isDemo: true, seasonNumber: 1, episodeNum: 1, title: "[TESTE] Episódio 1", durationSecs: 2700, containerExtension: "m3u8", streamFormat: "hls", badge: "T1:E1" },
            { id: "demo_ep_2", isDemo: true, seasonNumber: 1, episodeNum: 2, title: "[TESTE] Episódio 2", durationSecs: 2640, containerExtension: "m3u8", streamFormat: "hls", badge: "T1:E2" }
        ]
    }
    m.seasonIndex = 0
    m.seasonOffset = 0
    populateSeasonsAndEpisodesUI()
end sub

sub onDetailedInfoChanged()
    if not m.top.visible then return
    info = m.top.detailedInfo
    if info = invalid then return
    item = m.top.itemData
    if item = invalid then return
    expectedId = SafeToInt(item.seriesId, SafeToInt(item.streamId, SafeToInt(item.id, 0)))
    if info.requestTargetId <> invalid and SafeToInt(info.requestTargetId, 0) <> expectedId then return
    m.playbackMetadata = info
    m.top.detailsLoading = false

    if info.plot <> invalid and info.plot <> "" then
        m.plotLabel.text = info.plot
    end if
    if info.cover <> invalid and info.cover <> "" then
        cUri = SafeToString(info.cover, "")
        if Left(LCase(cUri), 7) = "http://" or Left(LCase(cUri), 8) = "https://" then
            m.coverPoster.uri = cUri
        end if
    end if

    if m.isSeries and info.seasons <> invalid and info.seasons.Count() > 0 then
        m.seasonsData = info.seasons
        m.episodesMap = info.episodesBySeason
        m.seasonIndex = 0
        m.seasonOffset = 0
        m.epPage = 0
        m.epIndex = 0
        m.userSelectedSeasonOrEpisode = false
        loc = info.resumeLocation
        if loc = invalid and m.top.resumeEpisodeId <> "" then
            loc = SeriesResumeLocation(info, m.top.resumeEpisodeId)
            if loc = invalid then
                loc = SeriesResumeLocation(info, "", SafeToInt(item.resumeSeasonNumber, 0), SafeToInt(item.resumeEpisodeNum, 0))
            end if
        end if
        if loc <> invalid then
            m.seasonIndex = loc.seasonIndex
            m.seasonOffset = Int(m.seasonIndex / 4) * 4
            m.epPage = Int(loc.episodeIndex / 6)
            m.epIndex = loc.episodeIndex mod 6
        end if
        populateSeasonsAndEpisodesUI()
        updateVisualFocus()
    else if m.isSeries then
        m.seasonsData = []
        m.episodesMap = {}
        m.seasonsHeaderLabel.text = "TEMPORADAS & EPISÓDIOS — Nenhum episódio disponível no servidor."
        populateSeasonsAndEpisodesUI()
        updateVisualFocus()
    else if not m.isSeries then
        ext = UCase(SafeToString(info.containerExtension, "MP4"))
        dur = SafeToString(info.duration, "")
        gen = SafeToString(info.genre, "")
        cast = SafeToString(info.cast, "")
        director = SafeToString(info.director, "")
        rating = SafeToString(info.rating, "")
        releaseDate = SafeToString(info.releaseDate, "")

        extraLine = "Formato do Contêiner: " + ext
        if dur <> "" then extraLine = extraLine + "   •   Duração: " + dur
        if gen <> "" then extraLine = extraLine + "   •   Gênero: " + gen
        if releaseDate <> "" then extraLine = extraLine + "   •   Ano: " + releaseDate
        if rating <> "" then extraLine = extraLine + "   •   Rating: " + rating

        techLine = extraLine
        if cast <> "" then techLine = techLine + Chr(10) + "Cast: " + cast
        if director <> "" then techLine = techLine + "   •   Director: " + director

        m.vodTechDetailsLabel.text = techLine + Chr(10) + "Regras de Progresso: Salva posição automaticamente a partir de 10s assistidos e conclui ao atingir 96%."
    end if
end sub

sub populateSeasonsAndEpisodesUI()
    totalSeasons = m.seasonsData.Count()
    for i = 0 to 3
        slot = m.seasonSlots[i]
        sIdx = m.seasonOffset + i
        if sIdx < totalSeasons then
            sObj = m.seasonsData[sIdx]
            sNumVal = SafeToInt(sObj.seasonNumber, sIdx + 1)
            epCntVal = SafeToInt(sObj.episodeCount, 0)
            slot.visible = true
            slot.iconUri = ""
            slot.titleText = "TP " + sNumVal.ToStr()
            slot.subtitleText = epCntVal.ToStr() + " episódio(s)"
            slot.badgeText = epCntVal.ToStr()
            slot.isSelected = (sIdx = m.seasonIndex)
            if sIdx = m.seasonIndex then
                slot.accentColor = "0x2EE08EFF"
            else
                slot.accentColor = "0x6B46F5FF"
            end if
        else
            slot.visible = false
            slot.isSelected = false
        end if
    end for

    loadEpisodesForSeasonIndex(m.seasonIndex)
end sub

sub loadEpisodesForSeasonIndex(sIdx as integer)
    m.currentEpisodes = []
    if sIdx >= 0 and sIdx < m.seasonsData.Count() then
        sNum = m.seasonsData[sIdx].seasonNumber
        sKey = sNum.ToStr()
        if m.episodesMap <> invalid and m.episodesMap.DoesExist(sKey) then
            m.currentEpisodes = m.episodesMap[sKey]
        end if
    end if
    renderEpisodesPage()
end sub

sub renderEpisodesPage()
    totalEps = m.currentEpisodes.Count()
    totalPages = Int((totalEps + 5) / 6)
    if totalPages < 1 then totalPages = 1
    if m.epPage >= totalPages then m.epPage = totalPages - 1
    if m.epPage < 0 then m.epPage = 0

    if totalEps > 0 then
        m.seasonsHeaderLabel.text = "Episódios • Página " + (m.epPage + 1).ToStr() + "/" + totalPages.ToStr() + " (" + totalEps.ToStr() + ")"
    else if m.seasonsData.Count() = 0 then
        m.seasonsHeaderLabel.text = "Episódios"
    end if

    seriesCover = ""
    if m.playbackMetadata <> invalid then seriesCover = SafeToString(m.playbackMetadata.cover, "")
    if seriesCover = "" and m.top.itemData <> invalid then seriesCover = SafeToString(m.top.itemData.iconUrl, SafeToString(m.top.itemData.cover, ""))
    seasonCover = ""
    if m.seasonIndex >= 0 and m.seasonIndex < m.seasonsData.Count() then
        seasonCover = SafeToString(m.seasonsData[m.seasonIndex].cover, "")
    end if
    curSeriesId = ""
    if m.top.itemData <> invalid then
        curSeriesId = SafeToString(m.top.itemData.seriesId, SafeToString(m.top.itemData.id, ""))
    end if

    m.visibleEpisodes = []
    startIdx = m.epPage * 6
    for i = 0 to 5
        slot = m.epSlots[i]
        idx = startIdx + i
        if idx < totalEps then
            ep = m.currentEpisodes[idx]
            m.visibleEpisodes.Push(ep)
            slot.visible = true
            thumbChain = ResolveEpisodeThumbnailChain(ep, seasonCover, seriesCover)
            slot.fallbackIconUri = thumbChain.fallback
            slot.iconUri = thumbChain.primary
            slot.itemNumber = "E" + SafeToInt(ep.episodeNum, 1).ToStr()
            slot.titleText = SafeToString(ep.title, "Episódio")
            epId = SafeToString(ep.id, "")
            epProg = GetEpisodeProgressFromList(m.top.continueWatchingItems, curSeriesId, epId)
            savedEpSecs = epProg.positionSecs
            if savedEpSecs <= 0 then savedEpSecs = GetPositionFromProgressList(m.top.continueWatchingItems, "series", epId)
            epDur = SafeToInt(ep.durationSecs, 0)
            if epDur <= 0 then epDur = SafeToInt(epProg.durationSecs, 0)
            epDurLabel = ""
            if epDur > 0 then
                epDurLabel = FormatDurationSeconds(epDur)
            else if SafeToString(ep.duration, "") <> "" then
                epDurLabel = SafeToString(ep.duration, "")
            end if
            epNumPad = "EP " + Right("0" + SafeToInt(ep.episodeNum, 1).ToStr(), 2)
            baseSub = "T" + SafeToInt(ep.seasonNumber, 1).ToStr() + " • " + epNumPad
            if epDurLabel <> "" then baseSub = baseSub + " • " + epDurLabel
            if epProg.completed = true then
                baseSub = "Assistido"
                if epDurLabel <> "" then baseSub = baseSub + " • " + epDurLabel
                slot.progressRatio = 1.0
                slot.isCompleted = true
                slot.isSelected = epProg.isCurrent
                slot.badgeText = epNumPad
            else if savedEpSecs >= 10 then
                if epProg.isCurrent then
                    baseSub = "Assistindo agora • Em " + FormatDurationSeconds(savedEpSecs)
                else
                    baseSub = baseSub + " • Em " + FormatDurationSeconds(savedEpSecs)
                end if
                if epDur > 0 then
                    slot.progressRatio = (savedEpSecs / epDur)
                else
                    slot.progressRatio = 0.05
                end if
                slot.isCompleted = false
                slot.isSelected = epProg.isCurrent
                slot.badgeText = epNumPad
            else if epProg.isCurrent then
                baseSub = "Assistindo agora"
                slot.progressRatio = 0.04
                slot.isCompleted = false
                slot.isSelected = true
                slot.badgeText = epNumPad
            else
                slot.progressRatio = -1.0
                slot.isCompleted = false
                slot.isSelected = false
                slot.badgeText = epNumPad
            end if
            slot.subtitleText = baseSub
        else
            slot.visible = false
            slot.fallbackIconUri = ""
            slot.iconUri = ""
            slot.progressRatio = -1.0
            slot.isCompleted = false
            slot.isSelected = false
        end if
    end for
end sub

sub onPersistenceDataChanged()
    if m.top.visible = false then return
    item = m.top.itemData
    if item = invalid then return
    itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    itemId = ResolveStableMediaId(item, itemType)
    if itemId = "" then itemId = SafeToString(item.id, "0")
    posFromList = GetPositionFromProgressList(m.top.continueWatchingItems, itemType, itemId)
    m.savedPositionSecs = posFromList
    if m.syncStatusLabel <> invalid then
        syncNotice = ""
        if type(m.top.continueWatchingItems) = "roArray" then
            canonTarget = itemId
            for each cwItem in m.top.continueWatchingItems
                if type(cwItem) = "roAssociativeArray" then
                    cwType = NormalizeMediaTypeKey(SafeToString(cwItem.itemType, SafeToString(cwItem.contentType, "movie")))
                    if cwType = itemType then
                        cwMatchId = SafeToString(cwItem.id, "")
                        if cwType = "series" then cwMatchId = SafeToString(cwItem.seriesId, cwMatchId)
                        if cwMatchId = canonTarget and SafeToString(cwItem.syncSource, "") = "cloud" then
                            if SafeToInt(cwItem.positionSecs, 0) >= 10 then
                                syncNotice = "Sincronizado • Em " + FormatDurationSeconds(SafeToInt(cwItem.positionSecs, 0))
                            else if cwItem.completed = true then
                                syncNotice = "Sincronizado • Concluído"
                            else if SafeToString(cwItem.resumeEpisodeId, "") <> "" then
                                syncNotice = "Sincronizado • " + SafeToString(cwItem.badge, "Série")
                            end if
                            exit for
                        end if
                    end if
                end if
            end for
        end if
        if syncNotice <> "" then
            m.syncStatusLabel.text = syncNotice
            m.syncStatusLabel.visible = true
        else
            m.syncStatusLabel.text = ""
            m.syncStatusLabel.visible = false
        end if
    end if
    refreshPlayButtonState()
    refreshFavoriteButtonState()
    if m.isSeries and m.currentEpisodes.Count() > 0 then
        renderEpisodesPage()
        updateVisualFocus()
    end if
end sub

sub refreshPlayButtonState()
    if m.btnPlayPrimary = invalid then return
    if m.savedPositionSecs >= 10 then
        m.btnPlayPrimary.titleText = "Continuar em " + FormatDurationSeconds(m.savedPositionSecs)
        m.btnPlayPrimary.subtitleText = "Retomar exatamente do ponto salvo"
        m.btnPlayPrimary.badgeText = "RETOMAR"
    else
        if m.isSeries then
            firstBadge = "T1:E1"
            if m.currentEpisodes <> invalid and m.currentEpisodes.Count() > 0 then
                index = SafeToInt(m.epPage, 0) * 6 + SafeToInt(m.epIndex, 0)
                if index >= m.currentEpisodes.Count() then index = 0
                firstBadge = SafeToString(m.currentEpisodes[index].badge, "EP")
            end if
            m.btnPlayPrimary.titleText = "Assistir " + firstBadge
            m.btnPlayPrimary.subtitleText = "Iniciar episódio da temporada selecionada"
        else
            m.btnPlayPrimary.titleText = "Assistir Filme"
            m.btnPlayPrimary.subtitleText = "Reproduzir em tela cheia"
        end if
        m.btnPlayPrimary.badgeText = "PLAY"
    end if
end sub

sub refreshFavoriteButtonState()
    item = m.top.itemData
    if item = invalid then return

    itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    stableId = ResolveStableMediaId(item, itemType)
    isFav = IsItemInFavoritesList(m.top.favoriteItems, itemType, stableId)
    if isFav then
        m.btnToggleFav.titleText = "Salvo nos Favoritos"
        m.btnToggleFav.subtitleText = "Pressione OK ou [*] para remover"
        m.btnToggleFav.badgeText = "SALVO"
        m.btnToggleFav.accentColor = "0x00E676FF"
    else
        m.btnToggleFav.titleText = "Adicionar aos Favoritos"
        m.btnToggleFav.subtitleText = "Pressione OK ou [*] para salvar"
        m.btnToggleFav.badgeText = "FAVORITO"
        m.btnToggleFav.accentColor = "0xEB040BFF"
    end if
end sub

sub updateVisualFocus()
    if m.isSeries and m.currentEpisodes <> invalid then
        index = m.epPage * 6 + m.epIndex
        if index < m.currentEpisodes.Count() then
            epFocused = m.currentEpisodes[index]
            curSeriesId = ""
            if m.top.itemData <> invalid then curSeriesId = SafeToString(m.top.itemData.seriesId, SafeToString(m.top.itemData.id, ""))
            epProg = GetEpisodeProgressFromList(m.top.continueWatchingItems, curSeriesId, SafeToString(epFocused.id, ""))
            savedEpSecs = SafeToInt(epProg.positionSecs, 0)
            if savedEpSecs <= 0 then savedEpSecs = GetPositionFromProgressList(m.top.continueWatchingItems, "series", epFocused.id)
            m.savedPositionSecs = savedEpSecs
            refreshPlayButtonState()
        end if
    end if
    m.btnPlayPrimary.isFocused = (m.focusZone = "actions" and m.actionIndex = 0)
    m.btnPlayRestart.isFocused = (m.focusZone = "actions" and m.actionIndex = 1)
    m.btnToggleFav.isFocused = (m.focusZone = "actions" and m.actionIndex = 2)
    m.btnBack.isFocused = (m.focusZone = "actions" and m.actionIndex = 3)

    for i = 0 to 3
        sIdx = m.seasonOffset + i
        m.seasonSlots[i].isFocused = (m.focusZone = "seasons" and m.seasonIndex = sIdx)
    end for

    for i = 0 to 5
        m.epSlots[i].isFocused = (m.focusZone = "episodes" and m.epIndex = i and i < m.visibleEpisodes.Count())
    end for
end sub

sub triggerPlayback(startFromZero as boolean, customEpisode = invalid as dynamic)
    if m.top.detailsLoading = true then
        m.plotLabel.text = "Carregando metadados reais de reprodução. Aguarde um instante."
        return
    end if
    item = m.top.itemData
    if item = invalid then return

    resumeSecs = m.savedPositionSecs
    if startFromZero then resumeSecs = 0

    playTitle = SafeToString(item.title, "Reprodução")
    playSubtitle = SafeToString(item.subtitle, "")
    targetIdStr = SafeToString(item.id, "0")
    targetStreamInt = SafeToInt(item.streamId, 0)
    targetStreamUrl = SafeToString(item.streamUrl, "")
    targetStreamFormat = SafeToString(item.streamFormat, "")
    ext = SafeToString(item.containerExtension, "")
    directSource = SafeToString(item.directSource, "")
    if not m.isSeries and m.playbackMetadata <> invalid then
        actualExt = SafeToString(m.playbackMetadata.containerExtension, "")
        if actualExt <> "" then ext = actualExt
        actualDirect = SafeToString(m.playbackMetadata.directSource, "")
        if actualDirect <> "" then directSource = actualDirect
        actualId = SafeToInt(m.playbackMetadata.streamId, 0)
        if actualId > 0 then targetStreamInt = actualId
    end if

    selectedEpisode = customEpisode
    nextEpisodeObj = invalid

    if selectedEpisode = invalid and m.isSeries then
        ' Prioridade máxima: localizar exatamente o episódio de retomada salvo (se o usuário não mudou manualmente temporada/episódio)
        if m.userSelectedSeasonOrEpisode <> true and m.top.resumeEpisodeId <> "" and m.episodesMap <> invalid then
            for each sKey in m.episodesMap
                for each epCandidate in m.episodesMap[sKey]
                    candId = SafeToString(epCandidate.id, "")
                    candStream = SafeToString(epCandidate.streamId, "")
                    candEp = SafeToString(epCandidate.episode_id, "")
                    if SafeToString(epCandidate.id, "") = m.top.resumeEpisodeId or (candStream <> "" and candStream = m.top.resumeEpisodeId) or (candEp <> "" and candEp = m.top.resumeEpisodeId) then
                        selectedEpisode = epCandidate
                        exit for
                    end if
                end for
                if selectedEpisode <> invalid then exit for
            end for
        end if
        if selectedEpisode = invalid and m.currentEpisodes.Count() > 0 then
            selectedIndex = m.epPage * 6 + m.epIndex
            if selectedIndex >= m.currentEpisodes.Count() then selectedIndex = 0
            selectedEpisode = m.currentEpisodes[selectedIndex]
        end if
    end if

    if m.isSeries and selectedEpisode = invalid then
        m.plotLabel.text = "Aguarde os metadados dos episódios antes de reproduzir."
        return
    end if
    epAltStreamId = 0
    epDurSecs = SafeToInt(item.durationSecs, 0)
    epSeasonNum = 1
    epEpNum = 1
    epTitleStr = ""
    if selectedEpisode <> invalid then
        directSource = SafeToString(selectedEpisode.directSource, "")
        epBadge = SafeToString(selectedEpisode.badge, "EP")
        playTitle = SafeToString(item.title, "Série") + " — " + epBadge
        playSubtitle = SafeToString(selectedEpisode.title, "")
        epTitleStr = playSubtitle
        targetIdStr = SafeToString(selectedEpisode.id, targetIdStr)
        targetStreamInt = SafeToInt(selectedEpisode.streamId, SafeToInt(selectedEpisode.id, 0))
        epAltStreamId = SafeToInt(selectedEpisode.altStreamId, 0)
        epDurSecs = SafeToInt(selectedEpisode.durationSecs, epDurSecs)
        epSeasonNum = SafeToInt(selectedEpisode.seasonNumber, 1)
        epEpNum = SafeToInt(selectedEpisode.episodeNum, 1)
        epUrl = SafeToString(selectedEpisode.streamUrl, "")
        if epUrl <> "" then targetStreamUrl = epUrl
        epFmt = SafeToString(selectedEpisode.streamFormat, "")
        if epFmt <> "" then targetStreamFormat = epFmt
        if selectedEpisode.containerExtension <> invalid then
            ext = SafeToString(selectedEpisode.containerExtension, ext)
        end if

        epSeriesKey = SafeToString(item.seriesId, SafeToString(item.id, ""))
        epProg = GetEpisodeProgressFromList(m.top.continueWatchingItems, epSeriesKey, targetIdStr)
        if epProg.completed = true then
            resumeSecs = 0
        else if epProg.positionSecs >= 10 then
            resumeSecs = epProg.positionSecs
        else
            resumeSecs = GetPositionFromProgressList(m.top.continueWatchingItems, "series", targetIdStr)
        end if
        if startFromZero then resumeSecs = 0
        nextEpisodeObj = FindNextSeriesEpisode({ seasons: m.seasonsData, episodesBySeason: m.episodesMap }, epSeasonNum, targetIdStr)
    end if

    itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    isDemoFlag = (item.isDemo = true)
    if selectedEpisode <> invalid and selectedEpisode.isDemo = true then isDemoFlag = true

    m.top.playAction = {
        id: targetIdStr,
        streamId: targetStreamInt,
        altStreamId: epAltStreamId,
        seriesId: SafeToString(item.seriesId, SafeToString(item.id, "")),
        seriesTitle: SafeToString(item.title, ""),
        itemType: itemType,
        contentType: itemType,
        title: playTitle,
        subtitle: playSubtitle,
        iconUrl: SafeToString(item.iconUrl, ""),
        categoryId: SafeToString(item.categoryId, ""),
        directSource: directSource,
        containerExtension: ext,
        streamFormat: targetStreamFormat,
        streamUrl: targetStreamUrl,
        initialPositionSecs: resumeSecs,
        durationSecs: epDurSecs,
        seasonNumber: epSeasonNum,
        episodeNum: epEpNum,
        episodeTitle: epTitleStr,
        isManualReset: (startFromZero = true),
        isDemo: isDemoFlag,
        episode: selectedEpisode,
        nextEpisode: nextEpisodeObj
    }
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    LogNavKey("detail", key)

    if key = "back" then
        m.top.navigateBack = true
        return true
    else if key = "options" then
        m.top.favoriteChanged = true
        return true
    end if

    if m.focusZone = "actions" then
        if key = "right" then
            if m.actionIndex < 2 then
                m.actionIndex = m.actionIndex + 1
                updateVisualFocus()
            end if
            return true
        else if key = "left" then
            if m.actionIndex > 0 and m.actionIndex <= 2 then
                m.actionIndex = m.actionIndex - 1
                updateVisualFocus()
            end if
            return true
        else if key = "up" then
            m.actionIndex = 3
            updateVisualFocus()
            return true
        else if key = "down" then
            if m.actionIndex = 3 then
                m.actionIndex = 0
                updateVisualFocus()
            else if m.isSeries and m.seasonsData.Count() > 0 then
                m.focusZone = "seasons"
                updateVisualFocus()
            end if
            return true
        else if key = "OK" or key = "play" then
            if m.actionIndex = 0 then
                triggerPlayback(false, invalid)
            else if m.actionIndex = 1 then
                triggerPlayback(true, invalid)
            else if m.actionIndex = 2 then
                m.top.favoriteChanged = true
            else if m.actionIndex = 3 then
                m.top.navigateBack = true
            end if
            return true
        end if
    else if m.focusZone = "seasons" then
        totalSeasons = m.seasonsData.Count()
        if key = "up" then
            if m.seasonIndex > 0 then
                m.seasonIndex = m.seasonIndex - 1
                if m.seasonIndex < m.seasonOffset then
                    m.seasonOffset = m.seasonIndex
                end if
                m.epPage = 0
                m.epIndex = 0
                m.userSelectedSeasonOrEpisode = true
                populateSeasonsAndEpisodesUI()
            else
                m.focusZone = "actions"
                m.actionIndex = 0
            end if
            updateVisualFocus()
            return true
        else if key = "down" then
            if m.seasonIndex + 1 < totalSeasons then
                m.seasonIndex = m.seasonIndex + 1
                if m.seasonIndex >= m.seasonOffset + 4 then
                    m.seasonOffset = m.seasonIndex - 3
                end if
                m.epPage = 0
                m.epIndex = 0
                m.userSelectedSeasonOrEpisode = true
                populateSeasonsAndEpisodesUI()
                updateVisualFocus()
            end if
            return true
        else if key = "right" or key = "OK" or key = "play" then
            if m.visibleEpisodes.Count() > 0 then
                m.focusZone = "episodes"
                m.epIndex = 0
                m.userSelectedSeasonOrEpisode = true
                updateVisualFocus()
            end if
            return true
        end if
    else if m.focusZone = "episodes" then
        visEps = m.visibleEpisodes.Count()
        totalEps = m.currentEpisodes.Count()
        totalPages = Int((totalEps + 5) / 6)
        if totalPages < 1 then totalPages = 1

        if key = "left" then
            if (m.epIndex mod 2) = 1 then
                m.epIndex = m.epIndex - 1
                m.userSelectedSeasonOrEpisode = true
            else
                m.focusZone = "seasons"
            end if
            updateVisualFocus()
            return true
        else if key = "right" then
            if (m.epIndex mod 2) = 0 and (m.epIndex + 1) < visEps then
                m.epIndex = m.epIndex + 1
                m.userSelectedSeasonOrEpisode = true
                updateVisualFocus()
            end if
            return true
        else if key = "up" then
            if m.epIndex >= 2 then
                m.epIndex = m.epIndex - 2
                m.userSelectedSeasonOrEpisode = true
                updateVisualFocus()
            else if m.epPage > 0 then
                m.epPage = m.epPage - 1
                m.userSelectedSeasonOrEpisode = true
                renderEpisodesPage()
                m.epIndex = m.visibleEpisodes.Count() - 1
                if m.epIndex < 0 then m.epIndex = 0
                updateVisualFocus()
            else
                m.focusZone = "actions"
                m.actionIndex = 0
                updateVisualFocus()
            end if
            return true
        else if key = "down" then
            if (m.epIndex + 2) < visEps then
                m.epIndex = m.epIndex + 2
                m.userSelectedSeasonOrEpisode = true
                updateVisualFocus()
            else if m.epPage + 1 < totalPages then
                m.epPage = m.epPage + 1
                m.epIndex = 0
                m.userSelectedSeasonOrEpisode = true
                renderEpisodesPage()
                updateVisualFocus()
            end if
            return true
        else if key = "fastforward" then
            if m.epPage + 1 < totalPages then
                m.epPage = m.epPage + 1
                m.epIndex = 0
                m.userSelectedSeasonOrEpisode = true
                renderEpisodesPage()
                updateVisualFocus()
            end if
            return true
        else if key = "rewind" then
            if m.epPage > 0 then
                m.epPage = m.epPage - 1
                m.epIndex = 0
                m.userSelectedSeasonOrEpisode = true
                renderEpisodesPage()
                updateVisualFocus()
            end if
            return true
        else if key = "OK" or key = "play" then
            if m.epIndex < visEps then
                epObj = m.visibleEpisodes[m.epIndex]
                triggerPlayback(false, epObj)
            end if
            return true
        end if
    end if

    return false
end function

sub restoreFocus()
    if not m.top.visible then return
    if m.detailFocusCatcher = invalid then return
    if m.isSeries and m.top.resumeEpisodeId <> "" then
        seriesSource = m.playbackMetadata
        if seriesSource = invalid and m.seasonsData.Count() > 0 then
            seriesSource = { seasons: m.seasonsData, episodesBySeason: m.episodesMap }
        end if
        if seriesSource <> invalid then
            location = SeriesResumeLocation(seriesSource, m.top.resumeEpisodeId)
            if location <> invalid then
                m.seasonIndex = location.seasonIndex
                m.seasonOffset = Int(m.seasonIndex / 4) * 4
                m.epPage = Int(location.episodeIndex / 6)
                m.epIndex = location.episodeIndex mod 6
                m.userSelectedSeasonOrEpisode = false
                populateSeasonsAndEpisodesUI()
            end if
        end if
    end if
    if m.coverPoster <> invalid and m.coverPoster.uri = "" then
        restoredIcon = ""
        if m.playbackMetadata <> invalid then restoredIcon = SafeToString(m.playbackMetadata.cover, "")
        if restoredIcon = "" and m.top.itemData <> invalid then
            restoredIcon = SafeToString(m.top.itemData.iconUrl, SafeToString(m.top.itemData.cover, ""))
        end if
        if restoredIcon <> "" and (Left(LCase(restoredIcon), 7) = "http://" or Left(LCase(restoredIcon), 8) = "https://") then
            m.coverPoster.uri = restoredIcon
        else
            m.coverPoster.uri = "pkg:/images/jessflix_monogram.png"
        end if
    end if
    onPersistenceDataChanged()
    updateVisualFocus()
    m.detailFocusCatcher.setFocus(true)
    print "[JESSFLIX_LOG][FOCUS_RESTORE] view=detail"
end sub

sub suspendDetails()
    ' Libera texturas de episodios fora de visao ao abrir o player e evita mutacoes concorrentes
    if m.coverPoster <> invalid then m.coverPoster.uri = ""
    if m.epSlots <> invalid then
        for each slot in m.epSlots
            if slot <> invalid then
                slot.fallbackIconUri = ""
                slot.iconUri = ""
            end if
        end for
    end if
end sub

sub onDetailStatusChanged()
    if m.top.visible and m.plotLabel <> invalid then m.plotLabel.text = SanitizeErrorMessage(m.top.statusMessage)
end sub

sub releaseDetails()
    suspendDetails()
    m.playbackMetadata = invalid
    m.seasonsData = []
    m.episodesMap = {}
    m.currentEpisodes = []
    m.visibleEpisodes = []
    m.top.detailedInfo = invalid
    m.top.itemData = invalid
    m.coverPoster.uri = ""
    if m.syncStatusLabel <> invalid then
        m.syncStatusLabel.text = ""
        m.syncStatusLabel.visible = false
    end if
end sub
