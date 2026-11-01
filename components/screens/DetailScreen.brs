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
    if rating <> "" and rating <> "0" then badgeParts.Push("★ " + rating)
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

    itemId = SafeToString(item.id, "0")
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

    if m.isSeries then
        m.seriesSeasonsGroup.visible = true
        m.vodTechInfoGroup.visible = false
        if item.seasons <> invalid and item.seasons.Count() > 0 and item.episodesBySeason <> invalid then
            m.seasonsData = item.seasons
            m.episodesMap = item.episodesBySeason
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
        if info.resumeLocation <> invalid then
            m.seasonIndex = info.resumeLocation.seasonIndex
            m.seasonOffset = Int(m.seasonIndex / 4) * 4
            m.epPage = Int(info.resumeLocation.episodeIndex / 6)
            m.epIndex = info.resumeLocation.episodeIndex mod 6
        end if
        populateSeasonsAndEpisodesUI()
        updateVisualFocus()
    else if not m.isSeries then
        ext = UCase(SafeToString(info.containerExtension, "MP4"))
        dur = SafeToString(info.duration, "")
        gen = SafeToString(info.genre, "")
        extraLine = "Formato do Contêiner: " + ext
        if dur <> "" then extraLine = extraLine + "   •   Duração: " + dur
        if gen <> "" then extraLine = extraLine + "   •   Gênero: " + gen
        m.vodTechDetailsLabel.text = extraLine + Chr(10) + "Regras de Progresso: Salva posição automaticamente a partir de 10s assistidos e conclui ao atingir 96%."
    end if
    if m.top.autoPlayMovie=true then onAutoPlayMovieChanged()
end sub

sub populateSeasonsAndEpisodesUI()
    totalSeasons = m.seasonsData.Count()
    for i = 0 to 3
        slot = m.seasonSlots[i]
        sIdx = m.seasonOffset + i
        if sIdx < totalSeasons then
            sObj = m.seasonsData[sIdx]
            slot.visible = true
            slot.iconUri = ""
            slot.titleText = SafeToString(sObj.name, "Temporada")
            slot.subtitleText = SafeToInt(sObj.episodeCount, 0).ToStr() + " episódio(s)"
            slot.badgeText = "T" + SafeToInt(sObj.seasonNumber, 1).ToStr()
            if sIdx = m.seasonIndex then
                slot.accentColor = "0x00E676FF"
            else
                slot.accentColor = "0xEB040BFF"
            end if
        else
            slot.visible = false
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
        m.seasonsHeaderLabel.text = "TEMPORADAS (" + m.seasonsData.Count().ToStr() + ") & EPISÓDIOS — Página " + (m.epPage + 1).ToStr() + " de " + totalPages.ToStr() + " (" + totalEps.ToStr() + " episódios)"
    else if m.seasonsData.Count() = 0 then
        m.seasonsHeaderLabel.text = "TEMPORADAS & EPISÓDIOS"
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
            slot.iconUri = ""
            slot.titleText = SafeToString(ep.title, "Episódio")
            savedEpSecs = GetPositionFromProgressList(m.top.continueWatchingItems, "series", SafeToString(ep.id, ""))
            baseSub = "Temporada " + SafeToInt(ep.seasonNumber, 1).ToStr() + " • Episódio " + SafeToInt(ep.episodeNum, 1).ToStr()
            if savedEpSecs >= 10 then
                baseSub = baseSub + " • Retomar em " + FormatDurationSeconds(savedEpSecs)
            end if
            slot.subtitleText = baseSub
            slot.badgeText = SafeToString(ep.badge, "EP")
        else
            slot.visible = false
        end if
    end for
end sub

sub onPersistenceDataChanged()
    if m.top.visible = false then return
    item = m.top.itemData
    if item = invalid then return
    itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    itemId = SafeToString(item.id, "0")
    posFromList = GetPositionFromProgressList(m.top.continueWatchingItems, itemType, itemId)
    m.savedPositionSecs = posFromList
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
        m.btnPlayPrimary.titleText = "▶ Continuar em " + FormatDurationSeconds(m.savedPositionSecs)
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
            m.btnPlayPrimary.titleText = "▶ Assistir " + firstBadge
            m.btnPlayPrimary.subtitleText = "Iniciar episódio da temporada selecionada"
        else
            m.btnPlayPrimary.titleText = "▶ Assistir Filme"
            m.btnPlayPrimary.subtitleText = "Reproduzir em tela cheia"
        end if
        m.btnPlayPrimary.badgeText = "PLAY"
    end if
end sub

sub refreshFavoriteButtonState()
    item = m.top.itemData
    if item = invalid then return

    itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    isFav = IsItemInFavoritesList(m.top.favoriteItems, itemType, SafeToString(item.id, "0"))
    if isFav then
        m.btnToggleFav.titleText = "★ Nos Meus Favoritos"
        m.btnToggleFav.subtitleText = "Pressione OK ou [*] para remover"
        m.btnToggleFav.badgeText = "SALVO"
        m.btnToggleFav.accentColor = "0x00E676FF"
    else
        m.btnToggleFav.titleText = "☆ Adicionar aos Favoritos"
        m.btnToggleFav.subtitleText = "Pressione OK ou [*] para salvar"
        m.btnToggleFav.badgeText = "FAVORITO"
        m.btnToggleFav.accentColor = "0xEB040BFF"
    end if
end sub

sub updateVisualFocus()
    if m.isSeries and m.currentEpisodes <> invalid then
        index = m.epPage * 6 + m.epIndex
        if index < m.currentEpisodes.Count() then
            m.savedPositionSecs = GetPositionFromProgressList(m.top.continueWatchingItems, "series", m.currentEpisodes[index].id)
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

    if selectedEpisode = invalid and m.isSeries and m.currentEpisodes.Count() > 0 then
        selectedIndex = m.epPage * 6 + m.epIndex
        if selectedIndex >= m.currentEpisodes.Count() then selectedIndex = 0
        selectedEpisode = m.currentEpisodes[selectedIndex]
    end if

    if m.isSeries and selectedEpisode = invalid then
        m.plotLabel.text = "Aguarde os metadados dos episódios antes de reproduzir."
        return
    end if
    if selectedEpisode <> invalid then
        directSource = SafeToString(selectedEpisode.directSource, "")
        epBadge = SafeToString(selectedEpisode.badge, "EP")
        playTitle = SafeToString(item.title, "Série") + " — " + epBadge
        playSubtitle = SafeToString(selectedEpisode.title, "")
        targetIdStr = SafeToString(selectedEpisode.id, targetIdStr)
        targetStreamInt = SafeToInt(selectedEpisode.streamId, SafeToInt(selectedEpisode.id, 0))
        epUrl = SafeToString(selectedEpisode.streamUrl, "")
        if epUrl <> "" then targetStreamUrl = epUrl
        epFmt = SafeToString(selectedEpisode.streamFormat, "")
        if epFmt <> "" then targetStreamFormat = epFmt
        if selectedEpisode.containerExtension <> invalid then
            ext = SafeToString(selectedEpisode.containerExtension, ext)
        end if

        resumeSecs = GetPositionFromProgressList(m.top.continueWatchingItems, "series", targetIdStr)
        if startFromZero then resumeSecs = 0
        nextEpisodeObj = FindNextSeriesEpisode({ seasons: m.seasonsData, episodesBySeason: m.episodesMap }, SafeToInt(selectedEpisode.seasonNumber, 1), targetIdStr)
    end if

    itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    isDemoFlag = (item.isDemo = true)
    if selectedEpisode <> invalid and selectedEpisode.isDemo = true then isDemoFlag = true

    m.top.playAction = {
        id: targetIdStr,
        streamId: targetStreamInt,
        seriesId: SafeToString(item.id, ""),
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
                populateSeasonsAndEpisodesUI()
                updateVisualFocus()
            end if
            return true
        else if key = "right" or key = "OK" or key = "play" then
            if m.visibleEpisodes.Count() > 0 then
                m.focusZone = "episodes"
                m.epIndex = 0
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
            else
                m.focusZone = "seasons"
            end if
            updateVisualFocus()
            return true
        else if key = "right" then
            if (m.epIndex mod 2) = 0 and (m.epIndex + 1) < visEps then
                m.epIndex = m.epIndex + 1
                updateVisualFocus()
            end if
            return true
        else if key = "up" then
            if m.epIndex >= 2 then
                m.epIndex = m.epIndex - 2
                updateVisualFocus()
            else if m.epPage > 0 then
                m.epPage = m.epPage - 1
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
                updateVisualFocus()
            else if m.epPage + 1 < totalPages then
                m.epPage = m.epPage + 1
                m.epIndex = 0
                renderEpisodesPage()
                updateVisualFocus()
            end if
            return true
        else if key = "fastforward" then
            if m.epPage + 1 < totalPages then
                m.epPage = m.epPage + 1
                m.epIndex = 0
                renderEpisodesPage()
                updateVisualFocus()
            end if
            return true
        else if key = "rewind" then
            if m.epPage > 0 then
                m.epPage = m.epPage - 1
                m.epIndex = 0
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
    if m.isSeries and m.playbackMetadata <> invalid and m.top.resumeEpisodeId <> "" then
        location = SeriesResumeLocation(m.playbackMetadata, m.top.resumeEpisodeId)
        if location <> invalid then
            m.seasonIndex = location.seasonIndex
            m.seasonOffset = Int(m.seasonIndex / 4) * 4
            m.epPage = Int(location.episodeIndex / 6)
            m.epIndex = location.episodeIndex mod 6
            populateSeasonsAndEpisodesUI()
        end if
    end if
    onPersistenceDataChanged()
    updateVisualFocus()
    m.detailFocusCatcher.setFocus(true)
    print "[JESSFLIX_LOG][FOCUS_RESTORE] view=detail"
end sub

sub suspendDetails()
    m.top.autoPlayMovie=false
    ' No network callbacks may mutate hidden details; MainScene also validates target/epoch.
end sub

sub onDetailStatusChanged()
    if m.top.visible and m.plotLabel <> invalid then m.plotLabel.text = SanitizeErrorMessage(m.top.statusMessage)
end sub

sub releaseDetails()
    m.top.autoPlayMovie=false
    m.playbackMetadata = invalid
    m.seasonsData = []
    m.episodesMap = {}
    m.currentEpisodes = []
    m.visibleEpisodes = []
    m.top.detailedInfo = invalid
    m.top.itemData = invalid
    m.coverPoster.uri = ""
end sub

' The Hero's watch button reuses the same validated/resume-aware detail playback path.
sub onAutoPlayMovieChanged()
    if m.top.autoPlayMovie<>true or not m.top.visible then return
    item=m.top.itemData
    if item=invalid then return
    if NormalizeMediaTypeKey(SafeToString(item.itemType,"movie"))<>"movie" then return
    if m.top.detailsLoading=true and SafeToString(item.containerExtension,"")="" then return
    m.top.autoPlayMovie=false
    m.top.detailsLoading=false
    triggerPlayback(false)
end sub
