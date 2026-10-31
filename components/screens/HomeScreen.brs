' =============================================================================
' HomeScreen.brs — Controlador Cinematográfico do JessFlix Roku TV
' - Billboard Hero dinâmico no topo com atualização ao focar itens
' - Menu superior com 7 seções (Início, TV ao vivo, Filmes, Séries, Buscar, Lista, Config)
' - Trilhos dinâmicos proporcionais, sem bordas pesadas e sem conteúdo fictício
' =============================================================================
sub init()
    m.homeFocusCatcher = m.top.findNode("homeFocusCatcher")
    m.headerBar = m.top.findNode("headerBar")
    m.contentScrollGroup = m.top.findNode("contentScrollGroup")

    m.heroBackdropPoster = m.top.findNode("heroBackdropPoster")
    m.heroBadgeLabel = m.top.findNode("heroBadgeLabel")
    m.heroTitleLabel = m.top.findNode("heroTitleLabel")
    m.heroMetaLabel = m.top.findNode("heroMetaLabel")
    m.heroPlotLabel = m.top.findNode("heroPlotLabel")
    m.heroBtnPill = m.top.findNode("heroBtnPill")
    m.heroBtnBg = m.top.findNode("heroBtnBg")
    m.heroBtnLabel = m.top.findNode("heroBtnLabel")
    m.heroSecPill = m.top.findNode("heroSecPill")
    m.heroSecBg = m.top.findNode("heroSecBg")
    m.heroSecLabel = m.top.findNode("heroSecLabel")

    m.cwRowGroup = m.top.findNode("cwRowGroup")
    m.cwCountLabel = m.top.findNode("cwCountLabel")
    m.cwCards = [
        m.top.findNode("cwCard0"),
        m.top.findNode("cwCard1"),
        m.top.findNode("cwCard2"),
        m.top.findNode("cwCard3")
    ]

    m.favRowGroup = m.top.findNode("favRowGroup")
    m.favRowTitleLabel = m.top.findNode("favRowTitleLabel")
    m.favCards = [
        m.top.findNode("favCard0"),
        m.top.findNode("favCard1"),
        m.top.findNode("favCard2"),
        m.top.findNode("favCard3"),
        m.top.findNode("favCard4"),
        m.top.findNode("favCard5")
    ]

    m.moviesRowGroup = m.top.findNode("moviesRowGroup")
    m.moviesRowTitleLabel = m.top.findNode("moviesRowTitleLabel")
    m.movCards = [
        m.top.findNode("movCard0"),
        m.top.findNode("movCard1"),
        m.top.findNode("movCard2"),
        m.top.findNode("movCard3"),
        m.top.findNode("movCard4"),
        m.top.findNode("movCard5")
    ]

    m.seriesRowGroup = m.top.findNode("seriesRowGroup")
    m.seriesRowTitleLabel = m.top.findNode("seriesRowTitleLabel")
    m.serCards = [
        m.top.findNode("serCard0"),
        m.top.findNode("serCard1"),
        m.top.findNode("serCard2"),
        m.top.findNode("serCard3"),
        m.top.findNode("serCard4"),
        m.top.findNode("serCard5")
    ]

    m.liveRowGroup = m.top.findNode("liveRowGroup")
    m.liveRowTitleLabel = m.top.findNode("liveRowTitleLabel")
    m.liveCards = [
        m.top.findNode("liveCard0"),
        m.top.findNode("liveCard1"),
        m.top.findNode("liveCard2"),
        m.top.findNode("liveCard3"),
        m.top.findNode("liveCard4"),
        m.top.findNode("liveCard5")
    ]

    m.stateBannerGroup = m.top.findNode("stateBannerGroup")
    m.stateBannerHeader = m.top.findNode("stateBannerHeader")
    m.stateCard0 = m.top.findNode("stateCard0")
    m.stateCard1 = m.top.findNode("stateCard1")

    m.sourceMode = "none"
    m.isLoadingCatalog = false
    m.catalogError = ""
    m.dynamicRows = []
    m.heroFeaturedItem = invalid
    m.scrollY = 0

    ' Linhas de foco:
    ' row 0 = HeaderBar (7 botões)
    ' row 1 = Hero Buttons (0 = Assistir, 1 = Minha Lista)
    ' row >= 2 = Trilhos dinâmicos
    m.focusRow = 0
    m.focusCol = 0

    m.top.observeField("focusedChild", "onTopFocusChanged")

    rebuildDynamicRowsLayout()
    refreshFocusVisuals()
end sub

sub onTopFocusChanged()
    if m.top.hasFocus()
        if m.homeFocusCatcher <> invalid then
            m.homeFocusCatcher.setFocus(true)
        end if
        refreshFocusVisuals()
    end if
end sub

sub onHomeDataChanged()
    updateHeaderCounters()
    rebuildDynamicRowsLayout()
    clampCurrentFocus()
    updateHeroSpotlight()
    updateViewportScroll()
    refreshFocusVisuals()
end sub

sub updateHeaderCounters()
    info = m.top.accountInfo
    if info = invalid or type(info) <> "roAssociativeArray" then return

    m.sourceMode = SafeToString(info.activeSourceMode, "none")
    m.isLoadingCatalog = (info.isLoading = true)
    m.catalogError = SafeToString(info.errorMessage, "")

    liveCount = SafeToInt(info.liveCount, 0)
    vodCount = SafeToInt(info.vodCount, 0)
    seriesCount = SafeToInt(info.seriesCount, 0)
    if m.sourceMode = "xtream" then
        print "[JESSFLIX_LOG][HOME_ACCOUNT_STATE_RECEIVED] loading=" + m.isLoadingCatalog.ToStr() + " live=" + liveCount.ToStr() + " vod=" + vodCount.ToStr() + " series=" + seriesCount.ToStr()
    end if

    if m.sourceMode = "m3u" then
        plName = SafeToString(info.playlistName, "Minha Lista")
        m.headerBar.accountLabel = plName
        m.headerBar.isSyncing = m.isLoadingCatalog
        if m.isLoadingCatalog then
            m.headerBar.syncStatusText = "Sincronizando..."
        else if m.catalogError <> "" then
            m.headerBar.syncStatusText = "Erro na lista"
        else
            m.headerBar.syncStatusText = liveCount.ToStr() + " canais • " + vodCount.ToStr() + " filmes"
        end if
    else if m.sourceMode = "xtream" then
        usr = SafeToString(info.username, "Conta Ativa")
        m.headerBar.accountLabel = usr
        m.headerBar.isSyncing = m.isLoadingCatalog
        if m.isLoadingCatalog then
            m.headerBar.syncStatusText = "Sincronizando..."
        else if m.catalogError <> "" then
            m.headerBar.syncStatusText = "Atenção na conexão"
        else
            m.headerBar.syncStatusText = liveCount.ToStr() + " canais • " + vodCount.ToStr() + " filmes • " + seriesCount.ToStr() + " séries"
        end if
    else
        ' Modo none ou aguardando
        if m.isLoadingCatalog then
            usrPending = SafeToString(info.username, "")
            if usrPending <> "" then
                m.headerBar.accountLabel = usrPending
            else
                m.headerBar.accountLabel = "Minha Conta"
            end if
            m.headerBar.isSyncing = true
            m.headerBar.syncStatusText = "Sincronizando..."
        else
            m.headerBar.accountLabel = "Minha Lista"
            m.headerBar.isSyncing = false
            if m.catalogError <> "" then
                m.headerBar.syncStatusText = "Erro na lista"
            else
                m.headerBar.syncStatusText = "Aguardando lista"
            end if
        end if
    end if
end sub

sub updateHeroSpotlight()
    ' Prioriza o item atualmente selecionado em foco, senão o primeiro filme recente, série ou canal
    spotlight = invalid
    if m.focusRow >= 2 then
        dynIdx = m.focusRow - 2
        if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
            rObj = m.dynamicRows[dynIdx]
            if rObj.items <> invalid and m.focusCol < rObj.items.Count() then
                spotlight = rObj.items[m.focusCol]
            end if
        end if
    end if

    if spotlight = invalid then
        if m.top.recentMovies <> invalid and m.top.recentMovies.Count() > 0 then
            spotlight = m.top.recentMovies[0]
        else if m.top.recentSeries <> invalid and m.top.recentSeries.Count() > 0 then
            spotlight = m.top.recentSeries[0]
        else if m.top.liveHighlights <> invalid and m.top.liveHighlights.Count() > 0 then
            spotlight = m.top.liveHighlights[0]
        end if
    end if

    m.heroFeaturedItem = spotlight

    if spotlight <> invalid then
        title = SafeToString(spotlight.title, SafeToString(spotlight.name, "JessFlix"))
        m.heroTitleLabel.text = title

        badge = SafeToString(spotlight.badge, "DESTAQUE")
        m.heroBadgeLabel.text = badge

        meta = []
        rating = SafeToString(spotlight.rating, "")
        if rating <> "" and rating <> "0" then meta.Push("★ " + rating)
        grp = SafeToString(spotlight.groupTitle, SafeToString(spotlight.genre, ""))
        if grp <> "" then meta.Push(grp)
        ext = SafeToString(spotlight.containerExtension, "")
        if ext <> "" then meta.Push(UCase(ext))
        m.heroMetaLabel.text = meta.Join("   •   ")

        plot = SafeToString(spotlight.plot, "")
        if plot = "" then
            plot = "Disponível no catálogo da sua conta ativa com alta definição e reprodução instantânea."
        end if
        m.heroPlotLabel.text = plot

        bgUri = SafeToString(spotlight.cover, SafeToString(spotlight.iconUrl, ""))
        if bgUri <> "" and (Left(LCase(bgUri), 7) = "http://" or Left(LCase(bgUri), 8) = "https://") then
            m.heroBackdropPoster.uri = bgUri
            m.heroBackdropPoster.visible = true
        else
            m.heroBackdropPoster.visible = false
        end if

        if badge = "AO VIVO" then
            m.heroBtnLabel.text = "▶ Assistir Canal"
        else
            m.heroBtnLabel.text = "▶ Assistir Agora"
        end if
    else
        m.heroBadgeLabel.text = "JESSFLIX"
        m.heroTitleLabel.text = "Sua TV & Catálogo de Streaming"
        m.heroMetaLabel.text = "Canais ao Vivo • Filmes • Séries"
        m.heroPlotLabel.text = "Conecte sua lista M3U ou credenciais Xtream Codes para assistir em alta resolução na sua Roku TV."
        m.heroBackdropPoster.visible = false
        m.heroBtnLabel.text = "⚙ Configurar Fonte"
    end if
end sub

sub populatePosterCardsRow(cardsArray as object, sourceArray as dynamic, maxSlots as integer, defaultBadge as string)
    backing = []
    if sourceArray <> invalid and type(sourceArray) = "roArray" then
        for each it in sourceArray
            if backing.Count() >= maxSlots then exit for
            if type(it) = "roAssociativeArray" then backing.Push(it)
        end for
    end if

    for i = 0 to maxSlots - 1
        card = cardsArray[i]
        if i < backing.Count() then
            it = backing[i]
            card.visible = true
            card.titleText = SafeToString(it.title, SafeToString(it.name, "Sem título"))
            card.iconUri = SafeToString(it.iconUrl, SafeToString(it.cover, ""))
            metaTxt = SafeToString(it.groupTitle, SafeToString(it.genre, SafeToString(it.subtitle, "")))
            card.metaText = metaTxt
            card.ratingText = SafeToString(it.rating, "")
            card.badgeText = SafeToString(it.badge, defaultBadge)
        else
            card.visible = false
        end if
    end for
end sub

sub rebuildDynamicRowsLayout()
    m.cwRowGroup.visible = false
    m.favRowGroup.visible = false
    m.moviesRowGroup.visible = false
    m.seriesRowGroup.visible = false
    m.liveRowGroup.visible = false
    m.stateBannerGroup.visible = false

    m.dynamicRows = []
    curY = 320

    ' 1. Continuar Assistindo
    cwSource = m.top.continueWatchingItems
    cwItems = []
    if cwSource <> invalid and type(cwSource) = "roArray" then
        for each cwIt in cwSource
            if cwItems.Count() >= 4 then exit for
            if type(cwIt) = "roAssociativeArray" then cwItems.Push(cwIt)
        end for
    end if

    if cwItems.Count() > 0 then
        m.cwRowGroup.visible = true
        m.cwRowGroup.translation = [72, curY]
        m.cwCountLabel.text = cwSource.Count().ToStr() + " em andamento"
        rowCards = []
        for i = 0 to 3
            cNode = m.cwCards[i]
            if i < cwItems.Count() then
                it = cwItems[i]
                cNode.visible = true
                cNode.titleText = SafeToString(it.title, "Sem título")
                cNode.iconUri = SafeToString(it.iconUrl, "")
                cNode.subtitleText = SafeToString(it.subtitle, "Retomar")
                cNode.badgeText = "RETOMAR"
                if it.progressRatio <> invalid then
                    cNode.progressRatio = it.progressRatio
                else
                    cNode.progressRatio = 0.25
                end if
                rowCards.Push(cNode)
            else
                cNode.visible = false
            end if
        end for
        m.dynamicRows.Push({
            rowKind: "media",
            topY: curY,
            height: 200,
            cards: rowCards,
            items: cwItems
        })
        curY = curY + 230
    end if

    ' 2. Meus Favoritos
    favSource = m.top.favoriteItems
    favSlice = []
    if favSource <> invalid and type(favSource) = "roArray" then
        for each fIt in favSource
            if favSlice.Count() >= 6 then exit for
            if type(fIt) = "roAssociativeArray" then favSlice.Push(fIt)
        end for
    end if

    if favSlice.Count() > 0 then
        m.favRowGroup.visible = true
        m.favRowGroup.translation = [72, curY]
        m.favRowTitleLabel.text = "Minha Lista & Favoritos (" + favSource.Count().ToStr() + ")"
        populatePosterCardsRow(m.favCards, favSlice, 6, "★ SALVO")
        visFavCards = []
        for i = 0 to favSlice.Count() - 1
            visFavCards.Push(m.favCards[i])
        end for
        m.dynamicRows.Push({
            rowKind: "media",
            topY: curY,
            height: 440,
            cards: visFavCards,
            items: favSlice
        })
        curY = curY + 470
    end if

    ' 3. Filmes Adicionados Recentemente
    movSource = m.top.recentMovies
    movSlice = []
    if movSource <> invalid and type(movSource) = "roArray" then
        for each mIt in movSource
            if movSlice.Count() >= 6 then exit for
            if type(mIt) = "roAssociativeArray" then movSlice.Push(mIt)
        end for
    end if

    if movSlice.Count() > 0 then
        m.moviesRowGroup.visible = true
        m.moviesRowGroup.translation = [72, curY]
        populatePosterCardsRow(m.movCards, movSlice, 6, "FILME")
        visMovCards = []
        for i = 0 to movSlice.Count() - 1
            visMovCards.Push(m.movCards[i])
        end for
        m.dynamicRows.Push({
            rowKind: "media",
            topY: curY,
            height: 440,
            cards: visMovCards,
            items: movSlice
        })
        curY = curY + 470
    end if

    ' 4. Séries em Destaque
    serSource = m.top.recentSeries
    serSlice = []
    if serSource <> invalid and type(serSource) = "roArray" then
        for each sIt in serSource
            if serSlice.Count() >= 6 then exit for
            if type(sIt) = "roAssociativeArray" then serSlice.Push(sIt)
        end for
    end if

    if serSlice.Count() > 0 then
        m.seriesRowGroup.visible = true
        m.seriesRowGroup.translation = [72, curY]
        populatePosterCardsRow(m.serCards, serSlice, 6, "SÉRIE")
        visSerCards = []
        for i = 0 to serSlice.Count() - 1
            visSerCards.Push(m.serCards[i])
        end for
        m.dynamicRows.Push({
            rowKind: "media",
            topY: curY,
            height: 440,
            cards: visSerCards,
            items: serSlice
        })
        curY = curY + 470
    end if

    ' 5. Canais ao Vivo em Destaque
    liveSource = m.top.liveHighlights
    liveSlice = []
    if liveSource <> invalid and type(liveSource) = "roArray" then
        for each lIt in liveSource
            if liveSlice.Count() >= 6 then exit for
            if type(lIt) = "roAssociativeArray" then liveSlice.Push(lIt)
        end for
    end if

    if liveSlice.Count() > 0 then
        m.liveRowGroup.visible = true
        m.liveRowGroup.translation = [72, curY]
        populatePosterCardsRow(m.liveCards, liveSlice, 6, "AO VIVO")
        visLiveCards = []
        for i = 0 to liveSlice.Count() - 1
            visLiveCards.Push(m.liveCards[i])
        end for
        m.dynamicRows.Push({
            rowKind: "media",
            topY: curY,
            height: 290,
            cards: visLiveCards,
            items: liveSlice
        })
        curY = curY + 320
    end if

    ' 6. Estado Vazio / Recuperação se nenhum item estiver carregado ainda
    if m.dynamicRows.Count() = 0 then
        m.stateBannerGroup.visible = true
        m.stateBannerGroup.translation = [72, curY]

        if m.isLoadingCatalog then
            m.stateBannerHeader.text = "Sincronizando Catálogo em Segundo Plano..."
            m.stateCard0.visible = true
            m.stateCard0.cardWidth = 876
            m.stateCard0.glyphText = "⟳"
            m.stateCard0.titleText = "Sincronizando conteúdos..."
            m.stateCard0.subtitleText = "Aguarde ou navegue pelas seções no topo (TV, Filmes, Séries, Ajustes)"
            m.stateCard0.badgeText = "ONLINE"
            m.stateCard0.accentColor = "0x00E5FFFF"

            m.stateCard1.visible = true
            m.stateCard1.cardWidth = 876
            m.stateCard1.glyphText = "⚙"
            m.stateCard1.titleText = "Abrir Configurações"
            m.stateCard1.subtitleText = "Gerenciar lista de canais, servidor ou limpar cache"
            m.stateCard1.badgeText = "AJUSTES"
            m.stateCard1.accentColor = "0x3EA6FFFF"

            m.dynamicRows.Push({
                rowKind: "state_loading",
                topY: curY,
                height: 160,
                cards: [m.stateCard0, m.stateCard1],
                items: []
            })
        else if m.catalogError <> "" then
            m.stateBannerHeader.text = "Atenção na Conexão com o Servidor"
            m.stateCard0.visible = true
            m.stateCard0.cardWidth = 876
            m.stateCard0.glyphText = "↻"
            m.stateCard0.titleText = "Tentar Conectar Novamente"
            m.stateCard0.subtitleText = SanitizeErrorMessage(m.catalogError)
            m.stateCard0.badgeText = "REPETIR"
            m.stateCard0.accentColor = "0x00E5FFFF"

            m.stateCard1.visible = true
            m.stateCard1.cardWidth = 876
            m.stateCard1.glyphText = "⚙"
            m.stateCard1.titleText = "Revisar Fonte nas Configurações"
            m.stateCard1.subtitleText = "Verifique o servidor, usuário e senha salvos"
            m.stateCard1.badgeText = "AJUSTES"
            m.stateCard1.accentColor = "0x3EA6FFFF"

            m.dynamicRows.Push({
                rowKind: "state_error",
                topY: curY,
                height: 160,
                cards: [m.stateCard0, m.stateCard1],
                items: []
            })
        else
            m.stateBannerHeader.text = "Bem-vindo ao JessFlix"
            m.stateCard0.visible = true
            m.stateCard0.cardWidth = 876
            m.stateCard0.glyphText = "⚙"
            m.stateCard0.titleText = "Configurar Conta ou Lista"
            m.stateCard0.subtitleText = "Utilizar a mesma conta do Fire TV ou transferir via Wi-Fi"
            m.stateCard0.badgeText = "CONECTAR"
            m.stateCard0.accentColor = "0x00E5FFFF"

            m.stateCard1.visible = true
            m.stateCard1.cardWidth = 876
            m.stateCard1.glyphText = "i"
            m.stateCard1.titleText = "Ver Guia de Rede Local (LAN)"
            m.stateCard1.subtitleText = "Enviar dados do computador para esta TV instantaneamente"
            m.stateCard1.badgeText = "REDE"
            m.stateCard1.accentColor = "0x3EA6FFFF"

            m.dynamicRows.Push({
                rowKind: "state_unconfigured",
                topY: curY,
                height: 160,
                cards: [m.stateCard0, m.stateCard1],
                items: []
            })
        end if
    end if
end sub

function getTotalMaxFocusRow() as integer
    return 1 + m.dynamicRows.Count()
end function

function getMaxColForRow(rowIdx as integer) as integer
    if rowIdx = 0 then return 6 ' HeaderBar: 7 botões
    if rowIdx = 1 then return 1 ' Hero Buttons: Assistir e Minha Lista
    dynIdx = rowIdx - 2
    if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
        rObj = m.dynamicRows[dynIdx]
        if rObj.cards <> invalid and rObj.cards.Count() > 0 then
            return rObj.cards.Count() - 1
        end if
    end if
    return 0
end function

sub clampCurrentFocus()
    maxRow = getTotalMaxFocusRow()
    if m.focusRow > maxRow then m.focusRow = maxRow
    if m.focusRow < 0 then m.focusRow = 1

    maxC = getMaxColForRow(m.focusRow)
    if m.focusCol > maxC then m.focusCol = maxC
    if m.focusCol < 0 then m.focusCol = 0
end sub

sub updateViewportScroll()
    if m.contentScrollGroup = invalid then return

    if m.focusRow <= 1 then
        m.scrollY = 0
    else
        dynIdx = m.focusRow - 2
        if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
            rObj = m.dynamicRows[dynIdx]
            rowTop = rObj.topY
            rowBottom = rObj.topY + rObj.height
            viewportH = 960

            if (rowBottom - m.scrollY) > viewportH then
                m.scrollY = rowBottom - viewportH
            end if
            if (rowTop - m.scrollY) < 40 then
                m.scrollY = rowTop - 40
            end if
            if m.scrollY < 0 then m.scrollY = 0
        end if
    end if

    m.contentScrollGroup.translation = [0, -m.scrollY]
end sub

sub refreshFocusVisuals()
    ' 0. HeaderBar (row = 0)
    if m.focusRow = 0 then
        m.headerBar.focusedButtonIndex = m.focusCol
    else
        m.headerBar.focusedButtonIndex = -1
    end if

    ' 1. Hero Buttons (row = 1)
    if m.focusRow = 1 then
        if m.focusCol = 0 then
            m.heroBtnPill.visible = true
            m.heroBtnBg.color = "0x00E5FFFF"
            m.heroBtnLabel.color = "0x070F18FF"

            m.heroSecPill.visible = false
            m.heroSecBg.color = "0x152233E0"
            m.heroSecLabel.color = "0xF5F8FCFF"
        else
            m.heroBtnPill.visible = false
            m.heroBtnBg.color = "0x0F2236E0"
            m.heroBtnLabel.color = "0x00E5FFFF"

            m.heroSecPill.visible = true
            m.heroSecBg.color = "0x00E5FFFF"
            m.heroSecLabel.color = "0x070F18FF"
        end if
    else
        m.heroBtnPill.visible = false
        m.heroBtnBg.color = "0x00E5FFFF"
        m.heroBtnLabel.color = "0x070F18FF"

        m.heroSecPill.visible = false
        m.heroSecBg.color = "0x152233E0"
        m.heroSecLabel.color = "0xF5F8FCFF"
    end if

    ' 2. Trilhos Dinâmicos (row >= 2)
    for dIdx = 0 to m.dynamicRows.Count() - 1
        rObj = m.dynamicRows[dIdx]
        targetRow = dIdx + 2
        for cIdx = 0 to rObj.cards.Count() - 1
            cardNode = rObj.cards[cIdx]
            cardNode.isFocused = (m.focusRow = targetRow and m.focusCol = cIdx)
        end for
    end for
end sub

sub handleSelectAction()
    action = invalid

    if m.focusRow = 0 then
        ' 0: Início, 1: TV ao vivo, 2: Filmes, 3: Séries, 4: Buscar, 5: Minha Lista, 6: Ajustes
        if m.focusCol = 0 then
            m.focusRow = 1
            m.focusCol = 0
            refreshFocusVisuals()
            return
        else if m.focusCol = 1 then
            action = { type: "open_section", section: "live", title: "TV ao vivo" }
        else if m.focusCol = 2 then
            action = { type: "open_section", section: "movies", title: "Filmes" }
        else if m.focusCol = 3 then
            action = { type: "open_section", section: "series", title: "Séries" }
        else if m.focusCol = 4 then
            action = { type: "open_section", section: "search", title: "Buscar Conteúdos" }
        else if m.focusCol = 5 then
            action = { type: "open_section", section: "playlists", title: "Minha Lista" }
        else if m.focusCol = 6 then
            action = { type: "open_section", section: "settings", title: "Configurações" }
        end if
    else if m.focusRow = 1 then
        if m.focusCol = 0 then
            if m.heroFeaturedItem <> invalid then
                action = {
                    type: "open_item",
                    title: SafeToString(m.heroFeaturedItem.title, ""),
                    item: m.heroFeaturedItem
                }
            else
                action = { type: "open_section", section: "login", title: "Configurar Fonte" }
            end if
        else
            action = { type: "open_section", section: "playlists", title: "Minha Lista" }
        end if
    else if m.focusRow >= 2 then
        dynIdx = m.focusRow - 2
        if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
            rObj = m.dynamicRows[dynIdx]
            if rObj.rowKind = "media" and m.focusCol < rObj.items.Count() then
                itemObj = rObj.items[m.focusCol]
                action = {
                    type: "open_item",
                    title: SafeToString(itemObj.title, ""),
                    item: itemObj
                }
            else if rObj.rowKind = "state_loading" then
                if m.focusCol = 0 then
                    action = { type: "open_section", section: "settings", title: "Configurações" }
                else
                    action = { type: "open_section", section: "settings", title: "Configurações" }
                end if
            else if rObj.rowKind = "state_error" then
                if m.focusCol = 0 then
                    action = { type: "retry_catalog" }
                else
                    action = { type: "open_section", section: "settings", title: "Configurações" }
                end if
            else if rObj.rowKind = "state_unconfigured" then
                if m.focusCol = 0 then
                    action = { type: "open_section", section: "login", title: "Configurar Fonte" }
                else
                    action = { type: "open_section", section: "settings", title: "Configurações" }
                end if
            end if
        end if
    end if

    if action <> invalid then
        m.top.selectedAction = action
    end if
end sub

sub handleFavoriteShortcutOnHome()
    if m.focusRow >= 2 then
        dynIdx = m.focusRow - 2
        if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
            rObj = m.dynamicRows[dynIdx]
            if rObj.rowKind = "media" and m.focusCol < rObj.items.Count() then
                m.top.favoriteAction = rObj.items[m.focusCol]
            end if
        end if
    else if m.focusRow = 1 and m.heroFeaturedItem <> invalid then
        m.top.favoriteAction = m.heroFeaturedItem
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false

    if key = "right" then
        maxCol = getMaxColForRow(m.focusRow)
        if m.focusCol < maxCol then
            m.focusCol = m.focusCol + 1
            updateHeroSpotlight()
            refreshFocusVisuals()
        end if
        return true
    else if key = "left" then
        if m.focusCol > 0 then
            m.focusCol = m.focusCol - 1
            updateHeroSpotlight()
            refreshFocusVisuals()
        end if
        return true
    else if key = "down" then
        maxRow = getTotalMaxFocusRow()
        if m.focusRow < maxRow then
            nextRow = m.focusRow + 1
            maxCol = getMaxColForRow(nextRow)
            if m.focusCol > maxCol then m.focusCol = maxCol
            m.focusRow = nextRow
            updateHeroSpotlight()
            updateViewportScroll()
            refreshFocusVisuals()
            return true
        end if
        return true
    else if key = "up" then
        if m.focusRow > 0 then
            prevRow = m.focusRow - 1
            maxCol = getMaxColForRow(prevRow)
            if m.focusCol > maxCol then m.focusCol = maxCol
            m.focusRow = prevRow
            updateHeroSpotlight()
            updateViewportScroll()
            refreshFocusVisuals()
            return true
        end if
        return true
    else if key = "OK" or key = "play" then
        handleSelectAction()
        return true
    else if key = "options" then
        handleFavoriteShortcutOnHome()
        return true
    end if

    return false
end function
