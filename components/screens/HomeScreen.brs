' =============================================================================
' HomeScreen.brs — Controlador Cinematográfico do JessFlix Roku TV
' - Menu superior com 7 seções (Início, TV ao vivo, Filmes, Séries, Buscar, Lista, Config)
' - Trilhos dinâmicos proporcionais, sem bordas pesadas e sem conteúdo fictício
' =============================================================================
sub init()
    m.homeFocusCatcher = m.top.findNode("homeFocusCatcher")
    m.headerBar = {}
    m.contentScrollGroup = m.top.findNode("contentScrollGroup")


    m.cwRowGroup = m.top.findNode("cwRowGroup")
    m.cwCountLabel = m.top.findNode("cwCountLabel")
    m.cwCards = [
        m.top.findNode("cwCard0"),
        m.top.findNode("cwCard1"),
        m.top.findNode("cwCard2"),
        m.top.findNode("cwCard3")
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


    m.stateBannerGroup = m.top.findNode("stateBannerGroup")
    m.stateBannerHeader = m.top.findNode("stateBannerHeader")
    m.stateCard0 = m.top.findNode("stateCard0")
    m.stateCard1 = m.top.findNode("stateCard1")

        m.cwContextMenuGroup = m.top.findNode("cwContextMenuGroup")
    m.cwItemTitleLabel = m.top.findNode("cwItemTitleLabel")
    m.cwBtnRemoveBg = m.top.findNode("cwBtnRemoveBg")
    m.cwBtnCancelBg = m.top.findNode("cwBtnCancelBg")
    m.cwContextBtnIndex = 0
    m.selectedCwItem = invalid

    m.model = {recentMovies: [], recentSeries: [], continueWatching: []}
    m.modelPending = false
    m.sourceMode = "none"
    m.isLoadingCatalog = false
    m.catalogError = ""
    m.dynamicRows = []
    m.scrollY = 0

    ' Linhas de foco:
    ' row 0 = HeaderBar (7 botões)
    ' row 1 reservado; navegação salta diretamente para os trilhos
    ' row >= 2 = Trilhos dinâmicos
    m.focusRow = 0
    if m.top.figmaEnabled=true then m.focusRow=2
    m.focusCol = 0

    m.top.observeField("focusedChild", "onTopFocusChanged")
    m.top.observeField("visible", "onHomeVisibilityChanged")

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
            if info.catalogOnDemand = true then m.headerBar.syncStatusText = liveCount.ToStr() + " canais • filmes e séries sob demanda"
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
    state = SafeToString(info.bootstrapState, "")
    labels = {
        RESTORING_CREDENTIALS: "Restaurando conta...",
        AUTHENTICATING: "Autenticando...",
        SYNCING_CATEGORIES: "Organizando categorias...",
        SYNCING_CATALOG: "Carregando catálogo...",
        PARTIAL_READY: "Catálogo disponível • atualização em andamento"
    }
    if m.isLoadingCatalog and labels.DoesExist(state) then m.headerBar.syncStatusText = labels[state]
    if not m.isLoadingCatalog and state = "ERROR" then m.headerBar.syncStatusText = "Catálogo indisponível • abra Configurações"

end sub

' One handler owns identity, artwork, metadata and actions. No image-only updates.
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
            if m.top.figmaEnabled<>true then card.iconUri = SafeToString(it.iconUrl, SafeToString(it.cover, ""))
            metaTxt = SafeToString(it.groupTitle, SafeToString(it.genre, SafeToString(it.subtitle, "")))
            card.metaText = metaTxt
            card.ratingText = SafeToString(it.rating, "")
            card.badgeText = SafeToString(it.badge, defaultBadge)
        else
            card.visible = false
            card.iconUri = ""
        end if
    end for
end sub

sub rebuildDynamicRowsLayout()
    m.moviesRowTitleLabel.text = "Filmes — Lançamentos"
    m.seriesRowTitleLabel.text = "Séries — Lançamentos"
    if m.model.onDemand = true then
        if m.model.moviesComplete <> true then m.moviesRowTitleLabel.text = "Filmes — Lançamentos (categorias consultadas)"
        if m.model.seriesComplete <> true then m.seriesRowTitleLabel.text = "Séries — Lançamentos (categorias consultadas)"
    end if
    m.cwRowGroup.visible = false
    m.moviesRowGroup.visible = false
    m.seriesRowGroup.visible = false
    m.stateBannerGroup.visible = false

    m.dynamicRows = []
    curY = 320

    history = m.model.continueWatching
    if history <> invalid and history.Count() > 0 then
        m.cwRowGroup.visible = true
        m.cwRowGroup.translation = [72, curY]
        m.cwCountLabel.text = "Filmes e episódios em andamento"
        cards = []
        items = []
        for i = 0 to 3
            card = m.cwCards[i]
            card.visible = (i < history.Count())
            if card.visible then
                item = history[i]
                card.titleText = SafeToString(item.title, "Continuar")
                if SafeToInt(item.positionSecs, 0) >= 10 then
                    card.subtitleText = "Continuar em " + FormatDurationSeconds(SafeToInt(item.positionSecs, 0))
                    card.badgeText = "RETOMAR"
                else if SafeToString(item.subtitle, "") <> "" then
                    card.subtitleText = SafeToString(item.subtitle, "")
                    card.badgeText = SafeToString(item.badge, "PRÓXIMO")
                else
                    card.subtitleText = "Próximo episódio"
                    card.badgeText = SafeToString(item.badge, "PRÓXIMO")
                end if
                if m.top.figmaEnabled<>true then card.iconUri = SafeToString(item.iconUrl, "")
                card.progressRatio = item.progressRatio
                cards.Push(card)
                items.Push(item)
            else
                card.iconUri = ""
            end if
        end for
        m.dynamicRows.Push({rowKind: "media", topY: curY, height: 200, cards: cards, items: items})
        curY = curY + 230
    end if

    ' 3. Filmes Adicionados Recentemente
    movSource = m.model.recentMovies
    movSlice = []
    if movSource <> invalid and type(movSource) = "roArray" then
        for each mIt in movSource
            if movSlice.Count() >= 5 then exit for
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
    serSource = m.model.recentSeries
    serSlice = []
    if serSource <> invalid and type(serSource) = "roArray" then
        for each sIt in serSource
            if serSlice.Count() >= 5 then exit for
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
    else if m.isLoadingCatalog then
        m.seriesRowGroup.visible = true
        m.seriesRowGroup.translation = [72, curY]
        ' Placeholder discreto para Novas Séries enquanto o catálogo é sincronizado
        for i = 0 to 5
            card = m.serCards[i]
            if i = 0 then
                card.visible = true
                card.titleText = "Novas Séries"
                card.metaText = "Carregando catálogo..."
                card.badgeText = "SÉRIE"
                card.iconUri = ""
            else
                card.visible = false
                card.iconUri = ""
            end if
        end for
        m.dynamicRows.Push({
            rowKind: "media",
            topY: curY,
            height: 440,
            cards: [m.serCards[0]],
            items: [{ title: "Novas Séries", placeholder: true }]
        })
        curY = curY + 470
    else
        m.seriesRowGroup.visible = false
        for i = 0 to 5
            m.serCards[i].visible = false
            m.serCards[i].iconUri = ""
        end for
    end if

    if m.dynamicRows.Count() = 0 then
        m.stateBannerGroup.visible = true
        m.stateCard0.visible = false
        m.stateCard1.visible = false
        m.stateBannerHeader.text = "Nenhum conteúdo disponível nas categorias visíveis."
        if m.model.onDemand = true then m.stateBannerHeader.text = "Selecione Filmes ou Séries para explorar suas categorias."
        if m.isLoadingCatalog then m.stateBannerHeader.text = "Sincronizando catálogo..."
    end if

    UiHomeLayout()
end sub

function getTotalMaxFocusRow() as integer
    if m.top.figmaEnabled=true and m.dynamicRows.Count()=0 then return 2
    if m.dynamicRows.Count() = 0 then return 0
    return 1 + m.dynamicRows.Count()
end function

function getMaxColForRow(rowIdx as integer) as integer
    if rowIdx = 0 then return 6 ' HeaderBar: 7 botões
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
    if m.top.figmaEnabled=true and m.focusRow<2 then m.focusRow=2
    if m.focusRow<0 then m.focusRow=0
    if m.focusRow=1 and m.top.figmaEnabled<>true then m.focusRow=0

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
    if m.top.figmaEnabled=true then
        for each row in m.dynamicRows
            inWindow = m.top.visible and row.topY+row.height > m.scrollY and row.topY < m.scrollY+1080
            for i=0 to row.cards.Count()-1
                uri=""
                if inWindow then uri=SafeToString(row.items[i].iconUrl, SafeToString(row.items[i].cover, ""))
                row.cards[i].iconUri=uri
            end for
        end for
    end if
end sub

sub refreshFocusVisuals()
    ' 0. HeaderBar (row = 0)
    if m.focusRow = 0 then
        m.headerBar.focusedButtonIndex = m.focusCol
    else
        m.headerBar.focusedButtonIndex = -1
    end if

    ' 2. Trilhos Dinâmicos (row >= 2)
    for dIdx = 0 to m.dynamicRows.Count() - 1
        rObj = m.dynamicRows[dIdx]
        targetRow = dIdx + 2
        for cIdx = 0 to rObj.cards.Count() - 1
            cardNode = rObj.cards[cIdx]
            cardNode.isFocused = (m.focusRow = targetRow and m.focusCol = cIdx and m.top.sidebarFocused<>true)
        end for
    end for
end sub

sub handleSelectAction()
    action = invalid

    if m.focusRow = 0 then
        ' 0: Início, 1: TV ao vivo, 2: Filmes, 3: Séries, 4: Buscar, 5: Minha Lista, 6: Ajustes
        if m.focusCol = 0 then
            m.focusRow = 0
            if m.dynamicRows.Count() > 0 then m.focusRow = 2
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
    else if m.focusRow >= 2 then
        dynIdx = m.focusRow - 2
        if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
            rObj = m.dynamicRows[dynIdx]
            if rObj.rowKind = "media" and m.focusCol < rObj.items.Count() then
                itemObj = rObj.items[m.focusCol]
                if itemObj <> invalid and itemObj.placeholder = true then return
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
                item = rObj.items[m.focusCol]
                isCwRow = (rObj.cards <> invalid and rObj.cards.Count() > 0 and rObj.cards[0].id = "cwCard0")
                if isCwRow or (item <> invalid and item.isProgress = true) then
                    showCwContextMenu(item)
                else
                    m.top.favoriteAction = item
                end if
            end if
        end if
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if not m.top.isInFocusChain() then return false

    ' Tratamento prioritário do Menu Contextual de Continuar assistindo
    if m.cwContextMenuGroup <> invalid and m.cwContextMenuGroup.visible = true then
        if key = "back" or key = "options" then
            hideCwContextMenu()
            return true
        else if key = "up" or key = "down" then
            if m.cwContextBtnIndex = 0 then
                m.cwContextBtnIndex = 1
            else
                m.cwContextBtnIndex = 0
            end if
            updateCwContextMenuVisuals()
            return true
        else if key = "OK" then
            if m.cwContextBtnIndex = 0 and m.selectedCwItem <> invalid then
                remItem = m.selectedCwItem
                hideCwContextMenu()
                m.top.removeContinueWatching = { item: remItem }
            else
                hideCwContextMenu()
            end if
            return true
        end if
        return true
    end if
    LogNavKey("home", key)
    if UiHomeKey(key) then return true

    if key = "right" then
        maxCol = getMaxColForRow(m.focusRow)
        if m.focusCol < maxCol then
            m.focusCol = m.focusCol + 1
            refreshFocusVisuals()
        end if
        return true
    else if key = "left" then
        if m.focusCol > 0 then
            m.focusCol = m.focusCol - 1
            refreshFocusVisuals()
        end if
        return true
    else if key = "down" then
        maxRow = getTotalMaxFocusRow()
        if m.focusRow < maxRow then
            nextRow = m.focusRow + 1
            if nextRow = 1 then nextRow = 2
            maxCol = getMaxColForRow(nextRow)
            if m.focusCol > maxCol then m.focusCol = maxCol
            m.focusRow = nextRow
            updateViewportScroll()
            refreshFocusVisuals()
            return true
        end if
        return true
    else if key = "up" then
        if m.focusRow > 0 then
            prevRow = m.focusRow - 1
            if prevRow = 1 and m.top.figmaEnabled<>true then prevRow = 0
            maxCol = getMaxColForRow(prevRow)
            if m.focusCol > maxCol then m.focusCol = maxCol
            m.focusRow = prevRow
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

sub restoreFocus()
    if not m.top.visible or m.homeFocusCatcher = invalid then return
    if m.modelPending then onHomeModelChanged()
    clampCurrentFocus()
    if m.top.figmaEnabled=true and m.focusRow<2 then m.focusRow=2
    m.homeFocusCatcher.setFocus(true)
    refreshFocusVisuals()
end sub

sub onHomeModelChanged()
    if m.top.homeModel = invalid then return
    if not m.top.visible then
        m.modelPending = true
        return
    end if
    timer = PerfStart()
    m.model = m.top.homeModel
    m.modelPending = false
    onHomeDataChanged()
    PerfEnd("PERF_HOME_RENDER", timer)
end sub

sub onHomeVisibilityChanged()
    if m.top.visible then
        if m.modelPending then
            onHomeModelChanged()
        else
            onHomeDataChanged()
        end if
    else
        hideCwContextMenu()
        for each cards in [m.cwCards,m.movCards,m.serCards]
            for each card in cards
                card.iconUri=""
            end for
        end for
    end if
end sub

sub updateCwContextMenuVisuals()
    if m.cwBtnRemoveBg = invalid or m.cwBtnCancelBg = invalid then return
    if m.cwContextBtnIndex = 0 then
        m.cwBtnRemoveBg.color = "0xEB040BFF"
        m.cwBtnCancelBg.color = "0x222028FF"
    else
        m.cwBtnRemoveBg.color = "0x331018FF"
        m.cwBtnCancelBg.color = "0xEB040BFF"
    end if
end sub

sub showCwContextMenu(item as object)
    if m.cwContextMenuGroup = invalid or item = invalid then return
    m.selectedCwItem = item
    m.cwContextBtnIndex = 0
    if m.cwItemTitleLabel <> invalid then
        m.cwItemTitleLabel.text = SafeToString(item.title, SafeToString(item.name, "Item selecionado"))
    end if
    updateCwContextMenuVisuals()
    m.cwContextMenuGroup.visible = true
end sub

sub hideCwContextMenu()
    if m.cwContextMenuGroup <> invalid then
        m.cwContextMenuGroup.visible = false
    end if
    m.selectedCwItem = invalid
end sub