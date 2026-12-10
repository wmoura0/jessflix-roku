' =============================================================================
' HomeScreen.brs — Nova Home Cinematográfica R3 (JessFlix Roku TV)
' Menu superior integrado (Início, Ao vivo, Filmes, Séries, Futebol*, Buscar, Favoritos, Ajustes),
' Hero Banner principal com carrossel de destaques e trilhos horizontais com carga sob demanda.
' =============================================================================
sub init()
    m.homeFocusCatcher = m.top.findNode("homeFocusCatcher")
    m.headerBar = {}
    m.scrollViewportGroup = m.top.findNode("scrollViewportGroup")
    m.contentScrollGroup = m.top.findNode("contentScrollGroup")
    m.topNavScrim = m.top.findNode("topNavScrim")
    m.topStatusLabel = m.top.findNode("topStatusLabel")
    m.topClockLabel = m.top.findNode("topClockLabel")

    m.topNavBtns = []
    m.topNavBorders = []
    m.topNavBgs = []
    m.topNavLbls = []
    m.topNavBars = []
    for i = 0 to 7
        sIdx = i.ToStr()
        m.topNavBtns.Push(m.top.findNode("topNavBtn" + sIdx))
        m.topNavBorders.Push(m.top.findNode("topNavBorder" + sIdx))
        m.topNavBgs.Push(m.top.findNode("topNavBg" + sIdx))
        m.topNavLbls.Push(m.top.findNode("topNavLbl" + sIdx))
        m.topNavBars.Push(m.top.findNode("topNavBar" + sIdx))
    end for

    m.heroBannerGroup = m.top.findNode("heroBannerGroup")
    m.heroBackdrop = m.top.findNode("heroBackdrop")
    m.heroTagLabel = m.top.findNode("heroTagLabel")
    m.heroMetaLabel = m.top.findNode("heroMetaLabel")
    m.heroRatingGroup = m.top.findNode("heroRatingGroup")
    m.heroRatingLabel = m.top.findNode("heroRatingLabel")
    m.heroTitleLabel = m.top.findNode("heroTitleLabel")
    m.heroDescLabel = m.top.findNode("heroDescLabel")
    m.heroBtnPlayBorder = m.top.findNode("heroBtnPlayBorder")
    m.heroBtnPlayLbl = m.top.findNode("heroBtnPlayLbl")
    m.heroBtnFavBorder = m.top.findNode("heroBtnFavBorder")
    m.heroBtnFavLbl = m.top.findNode("heroBtnFavLbl")
    m.heroBtnInfoBorder = m.top.findNode("heroBtnInfoBorder")
    m.heroDots = []
    for d = 0 to 7
        m.heroDots.Push(m.top.findNode("heroDot" + d.ToStr()))
    end for
    m.heroRotateTimer = m.top.findNode("heroRotateTimer")
    if m.heroRotateTimer <> invalid then m.heroRotateTimer.observeField("fire", "onHeroRotateTimerFired")

    m.releasesRowGroup = m.top.findNode("releasesRowGroup")
    m.releasesRowTitleLabel = m.top.findNode("releasesRowTitleLabel")
    m.relCards = collectRailCards("relCard", 5)

    m.cwRowGroup = m.top.findNode("cwRowGroup")
    m.cwCountLabel = m.top.findNode("cwCountLabel")
    m.cwCards = collectRailCards("cwCard", 5)

    m.mostWatchedRowGroup = m.top.findNode("mostWatchedRowGroup")
    m.mostWatchedTitleLabel = m.top.findNode("mostWatchedTitleLabel")
    m.mwCards = collectRailCards("mwCard", 5)

    m.moviesRowGroup = m.top.findNode("moviesRowGroup")
    m.moviesRowTitleLabel = m.top.findNode("moviesRowTitleLabel")
    m.movCards = collectRailCards("movCard", 5)

    m.seriesRowGroup = m.top.findNode("seriesRowGroup")
    m.seriesRowTitleLabel = m.top.findNode("seriesRowTitleLabel")
    m.serCards = collectRailCards("serCard", 5)

    m.favoritesRowGroup = m.top.findNode("favoritesRowGroup")
    m.favoritesRowTitleLabel = m.top.findNode("favoritesRowTitleLabel")
    m.favCards = collectRailCards("favCard", 5)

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

    m.model = {recentMovies: [], recentSeries: [], continueWatching: [], releases: [], mostWatched: [], favorites: [], heroItems: [], futebolCategory: invalid}
    m.modelPending = false
    m.sourceMode = "none"
    m.isLoadingCatalog = false
    m.catalogError = ""
    m.dynamicRows = []
    m.visibleNavIndices = [0, 1, 2, 3, 5, 6, 7]
    m.futebolCat = invalid
    m.heroItems = []
    m.heroIndex = 0
    m.favoriteIdLookup = {}
    m.scrollY = 0

    ' row 0 = Top Menu, row 1 = Hero Actions, row >= 2 = Trilhos horizontais
    m.focusRow = 1
    m.focusCol = 0

    m.top.observeField("focusedChild", "onTopFocusChanged")
    m.top.observeField("visible", "onHomeVisibilityChanged")
    m.top.observeField("favoriteItems", "onFavoriteItemsChanged")

    typo = GetTypography()
    if m.heroTitleLabel <> invalid then UiFont(m.heroTitleLabel, 50, true)
    if m.heroDescLabel <> invalid then UiFont(m.heroDescLabel, typo.metadata, false)
    if m.heroTagLabel <> invalid then UiFont(m.heroTagLabel, 24, true)
    if m.heroMetaLabel <> invalid then UiFont(m.heroMetaLabel, 24, true)
    if m.heroRatingLabel <> invalid then UiFont(m.heroRatingLabel, 24, true)
    if m.heroBtnPlayLbl <> invalid then UiFont(m.heroBtnPlayLbl, typo.card, true)
    if m.heroBtnFavLbl <> invalid then UiFont(m.heroBtnFavLbl, typo.card, true)
    if m.topStatusLabel <> invalid then UiFont(m.topStatusLabel, 24, true)
    if m.topClockLabel <> invalid then UiFont(m.topClockLabel, typo.cardLarge, true)
    for ti = 0 to 4
        if m.topNavLbls[ti] <> invalid then UiFont(m.topNavLbls[ti], typo.card, true)
    end for

    updateClockText()
    rebuildTopNavLayout()
    rebuildDynamicRowsLayout()
    refreshHeroContent()
    refreshFocusVisuals()
end sub

function collectRailCards(prefix as string, maxIdx as integer) as object
    arr = []
    for i = 0 to maxIdx
        arr.Push(m.top.findNode(prefix + i.ToStr()))
    end for
    return arr
end function

sub onTopFocusChanged()
    if m.top.hasFocus()
        if m.homeFocusCatcher <> invalid then
            m.homeFocusCatcher.setFocus(true)
        end if
        refreshFocusVisuals()
    end if
end sub

sub onFavoriteItemsChanged()
    m.favoriteIdLookup = {}
    favs = m.top.favoriteItems
    if type(favs) = "roArray" then
        for each fItem in favs
            k = NormalizeMediaTypeKey(SafeToString(fItem.itemType, "movie")) + ":" + SafeToString(fItem.id, "")
            m.favoriteIdLookup[k] = true
        end for
    end if
    refreshHeroFavoriteLabel()
end sub

sub onHomeDataChanged()
    updateHeaderCounters()
    syncModelHelpers()
    rebuildTopNavLayout()
    rebuildDynamicRowsLayout()
    refreshHeroContent()
    clampCurrentFocus()
    updateViewportScroll()
    refreshFocusVisuals()
end sub

sub syncModelHelpers()
    if type(m.model) <> "roAssociativeArray" then return
    m.futebolCat = m.model.futebolCategory
    if type(m.model.heroItems) = "roArray" and m.model.heroItems.Count() > 0 then
        trimmedHero = []
        for each hCand in m.model.heroItems
            if trimmedHero.Count() < 6 then trimmedHero.Push(hCand)
        end for
        m.heroItems = trimmedHero
    else
        builtHero = []
        for each srcList in [m.model.releases, m.model.recentMovies, m.model.recentSeries, m.model.continueWatching]
            if type(srcList) = "roArray" then
                for each cand in srcList
                    if builtHero.Count() < 6 then builtHero.Push(cand)
                end for
            end if
        end for
        m.heroItems = builtHero
    end if
    if m.heroIndex >= m.heroItems.Count() then m.heroIndex = 0
    if m.heroIndex < 0 then m.heroIndex = 0
end sub

sub updateClockText()
    if m.topClockLabel = invalid then return
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    m.topClockLabel.text = Right("0" + dt.GetHours().ToStr(), 2) + ":" + Right("0" + dt.GetMinutes().ToStr(), 2)
end sub

sub rebuildTopNavLayout()
    hasFut = (m.futebolCat <> invalid and type(m.futebolCat) = "roAssociativeArray" and SafeToString(m.futebolCat.id, "") <> "")
    if hasFut then
        m.visibleNavIndices = [0, 1, 2, 3, 4, 5, 6, 7]
    else
        m.visibleNavIndices = [0, 1, 2, 3, 5, 6, 7]
    end if
    widths = [106, 118, 108, 104, 118]
    curX = 268
    for i = 0 to 4
        btn = m.topNavBtns[i]
        if btn <> invalid then
            showBtn = (i <> 4 or hasFut)
            btn.visible = showBtn
            if showBtn then
                btn.translation = [curX, 20]
                curX = curX + widths[i] + 20
            end if
        end if
    end for
end sub

sub updateHeaderCounters()
    updateClockText()
    info = m.top.accountInfo
    if info = invalid or type(info) <> "roAssociativeArray" then return

    m.sourceMode = SafeToString(info.activeSourceMode, "none")
    m.isLoadingCatalog = (info.isLoading = true)
    m.catalogError = SafeToString(info.errorMessage, "")

    liveCount = SafeToInt(info.liveCount, -1)
    vodCount = SafeToInt(info.vodCount, -1)
    seriesCount = SafeToInt(info.seriesCount, -1)
    liveStr = "..."
    if liveCount >= 0 then liveStr = liveCount.ToStr()
    vodStr = "..."
    if vodCount >= 0 then vodStr = vodCount.ToStr()
    seriesStr = "..."
    if seriesCount >= 0 then seriesStr = seriesCount.ToStr()
    if m.sourceMode = "xtream" then
        print "[JESSFLIX_LOG][HOME_ACCOUNT_STATE_RECEIVED] loading=" + m.isLoadingCatalog.ToStr() + " live=" + liveStr + " vod=" + vodStr + " series=" + seriesStr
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
            m.headerBar.syncStatusText = liveStr + " canais • " + vodStr + " filmes"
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
            expDateStr = SafeToString(info.expirationDateFormatted, "").Trim()
            if expDateStr <> "" and LCase(expDateStr) <> "ilimitado" and LCase(expDateStr) <> "indisponível" then
                shortExp = expDateStr
                if Len(shortExp) >= 5 then shortExp = Left(shortExp, 5)
                m.headerBar.syncStatusText = "Ativo até " + shortExp
            else
                m.headerBar.syncStatusText = "Ativo"
                if liveCount > 0 then m.headerBar.syncStatusText = liveCount.ToStr() + " canais"
            end if
        end if
    else
        if m.isLoadingCatalog then
            usrPending = SafeToString(info.username, "")
            if usrPending <> "" then m.headerBar.accountLabel = usrPending else m.headerBar.accountLabel = "Minha Conta"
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
        PARTIAL_READY: "Catálogo pronto • atualizando"
    }
    if m.isLoadingCatalog and labels.DoesExist(state) then m.headerBar.syncStatusText = labels[state]
    if not m.isLoadingCatalog and state = "ERROR" then m.headerBar.syncStatusText = "Catálogo indisponível"
    if m.topStatusLabel <> invalid then m.topStatusLabel.text = SafeToString(m.headerBar.syncStatusText, "JessFlix")
end sub

function extractSafePosterUrl(rawUrl as dynamic, isBackdrop = false as boolean) as string
    u = SafeToString(rawUrl, "").Trim()
    if u = "" then return ""
    lu = LCase(u)
    if Left(lu, 7) <> "http://" and Left(lu, 8) <> "https://" then return ""
    if SanitizeUrl(u) <> u then return ""
    return OptimizeTmdbImageUrl(u, isBackdrop)
end function

sub refreshHeroContent()
    if m.heroBannerGroup = invalid then return
    hasHero = (type(m.heroItems) = "roArray" and m.heroItems.Count() > 0)
    if not hasHero then
        if m.heroTitleLabel <> invalid then m.heroTitleLabel.text = "JESSFLIX ROKU TV"
        if m.heroTagLabel <> invalid then m.heroTagLabel.text = "CATÁLOGO"
        if m.heroMetaLabel <> invalid then
            if m.isLoadingCatalog then
                m.heroMetaLabel.text = "Sincronizando filmes, séries e canais ao vivo..."
            else
                m.heroMetaLabel.text = "Configure ou sincronize sua lista para começar"
            end if
        end if
        if m.heroDescLabel <> invalid then m.heroDescLabel.text = "Navegue pelas categorias no menu superior para explorar seu acervo."
        if m.heroBackdrop <> invalid then m.heroBackdrop.uri = ""
        updateHeroDots(0, 0)
        return
    end if

    if m.heroIndex >= m.heroItems.Count() then m.heroIndex = 0
    if m.heroIndex < 0 then m.heroIndex = 0
    item = m.heroItems[m.heroIndex]
    normType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
    typeStr = "Filme"
    if normType = "series" then typeStr = "Série"
    if normType = "live" then typeStr = "Ao vivo"

    tagStr = "DESTAQUE"
    if m.heroIndex > 0 then tagStr = "TOP " + (m.heroIndex + 1).ToStr()
    if item.isProgress = true or SafeToInt(item.positionSecs, 0) >= 10 then
        tagStr = "CONTINUAR"
    end if
    if m.heroTagLabel <> invalid then m.heroTagLabel.text = tagStr

    metaParts = [typeStr]
    yr = SafeToString(item.year, SafeToString(item.releaseDate, "")).Trim()
    if Len(yr) >= 4 then metaParts.Push(Left(yr, 4))
    catTxt = SanitizeCategoryDisplayName(SafeToString(item.groupTitle, SafeToString(item.genre, "")), "")
    if catTxt <> "" and Len(catTxt) <= 28 then metaParts.Push(catTxt)
    if m.heroMetaLabel <> invalid then m.heroMetaLabel.text = metaParts.Join("  ·  ")
    rat = SafeToString(item.rating, "").Trim()
    if m.heroRatingGroup <> invalid and m.heroRatingLabel <> invalid then
        if rat <> "" and rat <> "0" and rat <> "0.0" then
            m.heroRatingLabel.text = rat
            m.heroRatingGroup.visible = true
        else
            m.heroRatingGroup.visible = false
        end if
    end if

    rawTitle = SafeToString(item.title, SafeToString(item.name, "JessFlix")).Trim()
    if m.heroTitleLabel <> invalid then
        titleUpper = UCase(rawTitle)
        tLen = Len(titleUpper)
        heroFontSize = 50
        if tLen > 42 then
            heroFontSize = 28
        else if tLen > 28 then
            heroFontSize = 34
        else if tLen > 18 then
            heroFontSize = 42
        end if
        UiFont(m.heroTitleLabel, heroFontSize, true)
        m.heroTitleLabel.text = titleUpper
    end if

    descTxt = SafeToString(item.plot, SafeToString(item.subtitle, "")).Trim()
    if descTxt = "" then descTxt = "Disponível no catálogo completo JessFlix em alta definição na sua Roku TV."
    if m.heroDescLabel <> invalid then m.heroDescLabel.text = descTxt

    if m.heroBackdrop <> invalid then
        if m.top.visible then
            bUrl = extractSafePosterUrl(item.backdropPath, true)
            if bUrl = "" then bUrl = extractSafePosterUrl(item.iconUrl, true)
            if bUrl = "" then bUrl = extractSafePosterUrl(item.cover, true)
            m.heroBackdrop.uri = bUrl
        else
            m.heroBackdrop.uri = ""
        end if
    end if
    refreshHeroFavoriteLabel()
    updateHeroDots(m.heroItems.Count(), m.heroIndex)
end sub

sub refreshHeroFavoriteLabel()
    if m.heroBtnFavLbl = invalid then return
    isFav = false
    if type(m.heroItems) = "roArray" and m.heroIndex >= 0 and m.heroIndex < m.heroItems.Count() then
        item = m.heroItems[m.heroIndex]
        k = NormalizeMediaTypeKey(SafeToString(item.itemType, "movie")) + ":" + SafeToString(item.id, "")
        isFav = (m.favoriteIdLookup[k] = true)
    end if
    if isFav then
        m.heroBtnFavLbl.text = "Favoritado"
    else
        m.heroBtnFavLbl.text = "Favoritar"
    end if
end sub

sub updateHeroDots(totalCount as integer, activeIdx as integer)
    if m.heroDots = invalid then return
    curX = 0
    for i = 0 to m.heroDots.Count() - 1
        dot = m.heroDots[i]
        if dot <> invalid then
            showDot = (i < totalCount and totalCount > 1)
            dot.visible = showDot
            if showDot then
                dot.translation = [curX, 0]
                if i = activeIdx then
                    dot.width = 28
                    dot.uri = "pkg:/images/ui/badge_new.9.png"
                    curX = curX + 36
                else
                    dot.width = 8
                    dot.uri = "pkg:/images/ui/pill_glass.9.png"
                    curX = curX + 16
                end if
            end if
        end if
    end for
end sub

sub onHeroRotateTimerFired()
    if not m.top.visible or m.focusRow = 1 then return
    if type(m.heroItems) <> "roArray" or m.heroItems.Count() <= 1 then return
    m.heroIndex = (m.heroIndex + 1) mod m.heroItems.Count()
    refreshHeroContent()
end sub

sub populatePosterRail(cards as object, items as object, badgeLabel as string, isCw as boolean, loadImages as boolean)
    if cards = invalid then return
    for i = 0 to cards.Count() - 1
        card = cards[i]
        if card <> invalid then
            if i < 6 and i < items.Count() then
                item = items[i]
                card.visible = true
                card.titleText = SafeToString(item.title, SafeToString(item.name, "Título"))
                if loadImages then
                    card.iconUri = extractSafePosterUrl(SafeToString(item.iconUrl, SafeToString(item.cover, "")))
                else
                    card.iconUri = ""
                end if
                normT = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
                itemBadge = badgeLabel
                if itemBadge = "" and normT = "live" then itemBadge = "AO VIVO"
                card.badgeText = itemBadge
                card.ratingText = SafeToString(item.rating, "")
                if isCw then
                    posSecs = SafeToInt(item.positionSecs, 0)
                    durSecs = SafeToInt(item.durationSecs, 0)
                    epTag = SafeToString(item.episodeBadge, "")
                    if epTag <> "" then
                        card.metaText = epTag + " · " + FormatDurationSeconds(posSecs)
                    else if SafeToString(item.subtitle, "") <> "" then
                        card.metaText = SafeToString(item.subtitle, "")
                    else
                        card.metaText = "Parou em " + FormatDurationSeconds(posSecs)
                    end if
                    if durSecs > 0 then card.progressRatio = posSecs / durSecs else card.progressRatio = 0.05
                else
                    yrTxt = SafeToString(item.year, SafeToString(item.releaseDate, "")).Trim()
                    if Len(yrTxt) >= 4 then yrTxt = Left(yrTxt, 4) else yrTxt = ""
                    card.metaText = yrTxt
                    card.progressRatio = -1.0
                end if
            else
                card.visible = false
                card.iconUri = ""
                card.progressRatio = -1.0
            end if
        end if
    end for
end sub

sub rebuildDynamicRowsLayout()
    m.dynamicRows = []
    curY = 0

    rels = []
    if type(m.model.releases) = "roArray" then rels = m.model.releases
    cws = []
    if type(m.model.continueWatching) = "roArray" then cws = m.model.continueWatching
    mws = []
    if type(m.model.mostWatched) = "roArray" then mws = m.model.mostWatched
    movs = []
    if type(m.model.recentMovies) = "roArray" then movs = m.model.recentMovies
    sers = []
    if type(m.model.recentSeries) = "roArray" then sers = m.model.recentSeries
    favs = []
    if type(m.model.favorites) = "roArray" then favs = m.model.favorites

    totalContent = rels.Count() + cws.Count() + mws.Count() + movs.Count() + sers.Count() + favs.Count()

    railSpecs = [
        {kind: "releases", group: m.releasesRowGroup, cards: m.relCards, items: rels, badge: "", cw: false, h: 568},
        {kind: "cw", group: m.cwRowGroup, cards: m.cwCards, items: cws, badge: "", cw: true, h: 568},
        {kind: "most_watched", group: m.mostWatchedRowGroup, cards: m.mwCards, items: mws, badge: "", cw: false, h: 568},
        {kind: "movies", group: m.moviesRowGroup, cards: m.movCards, items: movs, badge: "", cw: false, h: 568},
        {kind: "series", group: m.seriesRowGroup, cards: m.serCards, items: sers, badge: "", cw: false, h: 568},
        {kind: "favorites", group: m.favoritesRowGroup, cards: m.favCards, items: favs, badge: "", cw: false, h: 568}
    ]

    for each spec in railSpecs
        if spec.group <> invalid then
            if spec.items.Count() > 0 then
                spec.group.visible = true
                spec.group.translation = [64, curY]
                m.dynamicRows.Push({kind: spec.kind, group: spec.group, cards: spec.cards, items: spec.items, badge: spec.badge, cw: spec.cw, topY: 526 + curY, height: spec.h})
                curY = curY + spec.h
            else
                spec.group.visible = false
                populatePosterRail(spec.cards, [], spec.badge, spec.cw, false)
            end if
        end if
    end for

    if m.cwCountLabel <> invalid then
        if cws.Count() > 0 then
            m.cwCountLabel.text = "[OK] Retomar • [*] Opções"
        else
            m.cwCountLabel.text = ""
        end if
    end if

    if totalContent = 0 then
        m.stateBannerGroup.visible = true
        m.stateBannerGroup.translation = [64, curY]
        if m.isLoadingCatalog then
            m.stateBannerHeader.text = "Sincronizando seu catálogo de filmes, séries e canais ao vivo..."
            m.stateCard0.titleText = "Sincronizando..."
        else if m.catalogError <> "" then
            m.stateBannerHeader.text = "Falha temporária: " + SanitizeErrorMessage(m.catalogError)
            m.stateCard0.titleText = "Tentar Novamente"
        else
            m.stateBannerHeader.text = "Configure ou sincronize uma lista para começar."
            m.stateCard0.titleText = "Configurar Lista"
        end if
        m.stateCard1.titleText = "Configurações"
        m.dynamicRows.Push({kind: "state", items: [{}, {}], cards: invalid, topY: 526 + curY, height: 180})
    else
        m.stateBannerGroup.visible = false
    end if

    applyVisibleRowImages()
end sub

' P4: Carrega apenas pôsteres visíveis no viewport atual (+1 trilho adjacente) para economizar RAM
sub applyVisibleRowImages()
    if not m.top.visible then return
    viewTop = -m.scrollY - 120
    viewBottom = -m.scrollY + 1180
    for each rowObj in m.dynamicRows
        if rowObj.cards <> invalid then
            rTop = SafeToInt(rowObj.topY, 0)
            rBottom = rTop + SafeToInt(rowObj.height, 444)
            isVisibleInViewport = (rBottom >= viewTop and rTop <= viewBottom)
            populatePosterRail(rowObj.cards, rowObj.items, SafeToString(rowObj.badge, ""), (rowObj.cw = true), isVisibleInViewport)
        end if
    end for
end sub

sub updateViewportScroll()
    nextScrollY = 0
    if m.focusRow >= 3 and m.dynamicRows.Count() > 0 then
        dynIdx = m.focusRow - 2
        if dynIdx >= m.dynamicRows.Count() then dynIdx = m.dynamicRows.Count() - 1
        if dynIdx >= 1 then
            rowTop = SafeToInt(m.dynamicRows[dynIdx].topY, 526)
            nextScrollY = -(rowTop - 128)
            if nextScrollY > 0 then nextScrollY = 0
        end if
    end if
    if nextScrollY <> m.scrollY then
        m.scrollY = nextScrollY
        if m.scrollViewportGroup <> invalid then
            m.scrollViewportGroup.translation = [0, m.scrollY]
        end if
        applyVisibleRowImages()
    end if
end sub

function getTotalMaxFocusRow() as integer
    if m.dynamicRows.Count() = 0 then return 1
    return 1 + m.dynamicRows.Count()
end function

function getMaxColForRow(rowIdx as integer) as integer
    if rowIdx = 0 then return m.visibleNavIndices.Count() - 1
    if rowIdx = 1 then return 2
    dynIdx = rowIdx - 2
    if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
        cnt = m.dynamicRows[dynIdx].items.Count()
        if cnt > 6 then cnt = 6
        if cnt > 0 then return cnt - 1
    end if
    return 0
end function

sub clampCurrentFocus()
    maxRow = getTotalMaxFocusRow()
    if m.focusRow > maxRow then m.focusRow = maxRow
    if m.focusRow < 0 then m.focusRow = 0
    maxCol = getMaxColForRow(m.focusRow)
    if m.focusCol > maxCol then m.focusCol = maxCol
    if m.focusCol < 0 then m.focusCol = 0
end sub

sub restoreFocus()
    if m.homeFocusCatcher <> invalid then m.homeFocusCatcher.setFocus(true)
    refreshFocusVisuals()
end sub

sub refreshFocusVisuals()
    sidebarTaken = (m.top.sidebarFocused = true)

    ' Row 0: Topo limpo (5 itens texto com barra fina 3px + 3 ícones circulares à direita)
    for vIdx = 0 to m.visibleNavIndices.Count() - 1
        realIdx = m.visibleNavIndices[vIdx]
        isFocusedBtn = (not sidebarTaken and m.focusRow = 0 and m.focusCol = vIdx)
        isCurrentTab = (realIdx = 0)
        bNode = m.topNavBorders[realIdx]
        bgNode = m.topNavBgs[realIdx]
        lbl = m.topNavLbls[realIdx]
        bar = m.topNavBars[realIdx]
        if realIdx <= 4 then
            if bgNode <> invalid then bgNode.visible = false
            if lbl <> invalid then
                if isFocusedBtn or isCurrentTab then lbl.color = "0xFFFFFFFF" else lbl.color = "0x9BA3B4FF"
            end if
            if bar <> invalid then
                bar.visible = (isFocusedBtn or isCurrentTab)
                if isFocusedBtn then bar.color = "0xE2E8F0FF" else bar.color = "0xE54858FF"
            end if
        else
            if bgNode <> invalid then bgNode.visible = isFocusedBtn
            if bNode <> invalid then bNode.visible = isFocusedBtn
        end if
    end for

    ' Row 1: Hero Buttons (.9.png focus rings)
    if m.heroBtnPlayBorder <> invalid then m.heroBtnPlayBorder.visible = (not sidebarTaken and m.focusRow = 1 and m.focusCol = 0)
    if m.heroBtnFavBorder <> invalid then m.heroBtnFavBorder.visible = (not sidebarTaken and m.focusRow = 1 and m.focusCol = 1)
    if m.heroBtnInfoBorder <> invalid then m.heroBtnInfoBorder.visible = (not sidebarTaken and m.focusRow = 1 and m.focusCol = 2)

    ' Row >= 2: Trilhos horizontais
    for dIdx = 0 to m.dynamicRows.Count() - 1
        rowObj = m.dynamicRows[dIdx]
        rowNum = 2 + dIdx
        if rowObj.kind = "state" then
            if m.stateCard0 <> invalid then m.stateCard0.isFocused = (not sidebarTaken and m.focusRow = rowNum and m.focusCol = 0)
            if m.stateCard1 <> invalid then m.stateCard1.isFocused = (not sidebarTaken and m.focusRow = rowNum and m.focusCol = 1)
        else if rowObj.cards <> invalid then
            for i = 0 to rowObj.cards.Count() - 1
                if rowObj.cards[i] <> invalid then
                    rowObj.cards[i].isFocused = (not sidebarTaken and m.focusRow = rowNum and m.focusCol = i)
                end if
            end for
        end if
    end for
end sub

function getFocusedHomeItem() as dynamic
    if m.focusRow = 1 then
        if type(m.heroItems) = "roArray" and m.heroIndex >= 0 and m.heroIndex < m.heroItems.Count() then
            return m.heroItems[m.heroIndex]
        end if
        return invalid
    end if
    dynIdx = m.focusRow - 2
    if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
        rowObj = m.dynamicRows[dynIdx]
        if rowObj.kind <> "state" and m.focusCol >= 0 and m.focusCol < rowObj.items.Count() then
            return rowObj.items[m.focusCol]
        end if
    end if
    return invalid
end function

sub handleFavoriteShortcutOnHome()
    if m.focusRow < 1 then return
    dynIdx = m.focusRow - 2
    if dynIdx >= 0 and dynIdx < m.dynamicRows.Count() then
        rowObj = m.dynamicRows[dynIdx]
        if rowObj.kind = "cw" and m.focusCol >= 0 and m.focusCol < rowObj.items.Count() then
            item = rowObj.items[m.focusCol]
            showCwContextMenu(item)
            return
        end if
    end if
    favCandidate = getFocusedHomeItem()
    if favCandidate <> invalid then m.top.favoriteAction = favCandidate
end sub

sub triggerTopNavAction(realIdx as integer)
    if realIdx = 0 then
        m.focusRow = 1
        m.focusCol = 0
        updateViewportScroll()
        refreshFocusVisuals()
    else if realIdx = 1 then
        m.top.selectedAction = {type: "open_section", section: "live", title: "TV ao vivo"}
    else if realIdx = 2 then
        m.top.selectedAction = {type: "open_section", section: "movies", title: "Filmes"}
    else if realIdx = 3 then
        m.top.selectedAction = {type: "open_section", section: "series", title: "Séries"}
    else if realIdx = 4 and m.futebolCat <> invalid then
        m.top.selectedAction = {type: "open_section", section: "live", title: "Futebol • Ao vivo", categoryId: SafeToString(m.futebolCat.id, "all")}
    else if realIdx = 5 then
        m.top.selectedAction = {type: "open_section", section: "search", title: "Busca Global"}
    else if realIdx = 6 then
        m.top.selectedAction = {type: "open_section", section: "favorites", title: "Favoritos"}
    else if realIdx = 7 then
        m.top.selectedAction = {type: "open_section", section: "settings", title: "Configurações"}
    end if
end sub

sub executeFocusedAction()
    if m.focusRow = 0 then
        if m.focusCol >= 0 and m.focusCol < m.visibleNavIndices.Count() then
            triggerTopNavAction(m.visibleNavIndices[m.focusCol])
        end if
        return
    end if

    if m.focusRow = 1 then
        if type(m.heroItems) <> "roArray" or m.heroItems.Count() = 0 then
            if m.focusCol = 0 then
                m.top.selectedAction = {type: "retry_catalog"}
            else
                m.top.selectedAction = {type: "open_section", section: "settings", title: "Configurações"}
            end if
            return
        end if
        heroItem = m.heroItems[m.heroIndex]
        if m.focusCol = 0 or m.focusCol = 2 then
            m.top.selectedAction = {type: "open_item", item: heroItem}
        else if m.focusCol = 1 then
            m.top.favoriteAction = heroItem
        end if
        return
    end if

    dynIdx = m.focusRow - 2
    if dynIdx < 0 or dynIdx >= m.dynamicRows.Count() then return
    rowObj = m.dynamicRows[dynIdx]
    if rowObj.kind = "state" then
        if m.focusCol = 0 then
            if m.catalogError <> "" then
                m.top.selectedAction = {type: "retry_catalog"}
            else
                m.top.selectedAction = {type: "open_section", section: "login", title: "Gerenciar Lista / Login"}
            end if
        else
            m.top.selectedAction = {type: "open_section", section: "settings", title: "Configurações"}
        end if
        return
    end if

    if m.focusCol >= 0 and m.focusCol < rowObj.items.Count() then
        m.top.selectedAction = {type: "open_item", item: rowObj.items[m.focusCol]}
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if not m.top.isInFocusChain() then return false
    LogNavKey("home", key)

    if m.cwContextMenuGroup <> invalid and m.cwContextMenuGroup.visible then
        if key = "up" or key = "down" then
            m.cwContextBtnIndex = 1 - m.cwContextBtnIndex
            updateCwContextMenuVisuals()
        else if key = "OK" then
            if m.cwContextBtnIndex = 0 and m.selectedCwItem <> invalid then
                m.top.removeContinueWatching = m.selectedCwItem
            end if
            hideCwContextMenu()
        else if key = "back" or key = "options" then
            hideCwContextMenu()
        end if
        return true
    end if

    if key = "options" then
        handleFavoriteShortcutOnHome()
        return true
    end if

    if key = "fastforward" and m.focusRow = 1 and m.heroItems.Count() > 1 then
        m.heroIndex = (m.heroIndex + 1) mod m.heroItems.Count()
        refreshHeroContent()
        return true
    else if key = "rewind" and m.focusRow = 1 and m.heroItems.Count() > 1 then
        m.heroIndex = (m.heroIndex - 1 + m.heroItems.Count()) mod m.heroItems.Count()
        refreshHeroContent()
        return true
    end if

    if key = "right" then
        maxCol = getMaxColForRow(m.focusRow)
        if m.focusCol < maxCol then
            m.focusCol = m.focusCol + 1
            refreshFocusVisuals()
        else if m.focusRow = 1 and m.heroItems.Count() > 1 then
            m.heroIndex = (m.heroIndex + 1) mod m.heroItems.Count()
            refreshHeroContent()
        end if
        return true
    else if key = "left" then
        if m.focusCol > 0 then
            m.focusCol = m.focusCol - 1
            refreshFocusVisuals()
        else if m.focusRow = 1 and m.heroItems.Count() > 1 then
            m.heroIndex = (m.heroIndex - 1 + m.heroItems.Count()) mod m.heroItems.Count()
            refreshHeroContent()
        end if
        return true
    else if key = "down" then
        maxRow = getTotalMaxFocusRow()
        if m.focusRow < maxRow then
            m.focusRow = m.focusRow + 1
            maxCol = getMaxColForRow(m.focusRow)
            if m.focusCol > maxCol then m.focusCol = maxCol
            updateViewportScroll()
            refreshFocusVisuals()
        end if
        return true
    else if key = "up" then
        if m.focusRow > 0 then
            m.focusRow = m.focusRow - 1
            maxCol = getMaxColForRow(m.focusRow)
            if m.focusCol > maxCol then m.focusCol = maxCol
            updateViewportScroll()
            refreshFocusVisuals()
        end if
        return true
    else if key = "OK" or key = "play" then
        executeFocusedAction()
        return true
    end if

    return false
end function

sub onHomeModelChanged()
    if m.top.homeModel = invalid then return
    if not m.top.visible then
        m.model = m.top.homeModel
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
        if m.heroRotateTimer <> invalid then m.heroRotateTimer.control = "start"
    else
        if m.heroRotateTimer <> invalid then m.heroRotateTimer.control = "stop"
        hideCwContextMenu()
        if m.heroBackdrop <> invalid then m.heroBackdrop.uri = ""
        for each cards in [m.relCards, m.cwCards, m.mwCards, m.movCards, m.serCards, m.favCards]
            if cards <> invalid then
                for each card in cards
                    if card <> invalid then card.iconUri = ""
                end for
            end if
        end for
    end if
end sub

sub updateCwContextMenuVisuals()
    if m.cwBtnRemoveBg = invalid or m.cwBtnCancelBg = invalid then return
    if m.cwContextBtnIndex = 0 then
        m.cwBtnRemoveBg.uri = "pkg:/images/ui/pill_primary.9.png"
        m.cwBtnCancelBg.uri = "pkg:/images/ui/pill_glass.9.png"
    else
        m.cwBtnRemoveBg.uri = "pkg:/images/ui/pill_glass.9.png"
        m.cwBtnCancelBg.uri = "pkg:/images/ui/pill_primary.9.png"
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
