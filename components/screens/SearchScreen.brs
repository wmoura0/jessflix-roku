' =============================================================================
' SearchScreen.brs — Pesquisa Global Unificada v1.7.5 com Debounce 350ms,
' queryGeneration monotônico, cursor do teclado posicionado sempre ao final do
' texto existente, preservação de query/foco e layout 10-foot de largura total.
' =============================================================================
sub init()
    m.searchDebounce = m.top.findNode("searchDebounce")
    m.searchDebounce.observeField("fire", "onSearchDebounceFired")
    m.kbCursorTimer = m.top.findNode("kbCursorTimer")
    if m.kbCursorTimer <> invalid then
        m.kbCursorTimer.observeField("fire", "onKbCursorTimerFired")
    end if
    m.queryGeneration = 0
    m.debouncePending = false
    m.remoteSearch = true
    m.searchRequestId = 0
    m.totalResultsKnown = 0
    m.applyingSearchPage = false
    m.queryStartClock = invalid
    m.firstResultLoggedGen = -1
    m.queryEndLoggedGen = -1
    m.lastSelectedResultKey = ""

    m.searchFocusCatcher = m.top.findNode("searchFocusCatcher")
    m.kbSearchButtonsFocusCatcher = m.top.findNode("kbSearchButtonsFocusCatcher")
    m.searchKeyboardMount = m.top.findNode("searchKeyboardMount")

    m.btnBack = m.top.findNode("btnBack")
    m.searchInputCard = m.top.findNode("searchInputCard")
    m.btnClearQuery = m.top.findNode("btnClearQuery")
    m.resultsStatusLabel = m.top.findNode("resultsStatusLabel")
    m.indexStatusLabel = m.top.findNode("indexStatusLabel")

    m.tabs = [
        m.top.findNode("tabAll"),
        m.top.findNode("tabLive"),
        m.top.findNode("tabMovies"),
        m.top.findNode("tabSeries")
    ]
    m.tabTypes = ["all", "live", "movie", "series"]
    m.tabBaseTitles = ["Todos", "Ao vivo", "Filmes", "Séries"]

    m.kbKeys = []
    m.kbKeyChars = [
        "A","B","C","D","E","F",
        "G","H","I","J","K","L",
        "M","N","O","P","Q","R",
        "S","T","U","V","W","X",
        "Y","Z","1","2","3","4",
        "5","6","7","8","9","0"
    ]
    for i = 0 to 35
        m.kbKeys.Push(m.top.findNode("kbKey" + i.ToStr()))
    end for
    m.kbActionButtons = [
        m.top.findNode("kbActionSpace"),
        m.top.findNode("kbActionBackspace"),
        m.top.findNode("kbActionClear")
    ]
    m.recentSlots = []
    for i = 0 to 4
        m.recentSlots.Push(m.top.findNode("recentSlot" + i.ToStr()))
    end for
    m.recentSearchesHeader = m.top.findNode("recentSearchesHeader")
    m.recentSearchesEmptyLabel = m.top.findNode("recentSearchesEmptyLabel")
    m.searchEmptyStateGroup = m.top.findNode("searchEmptyStateGroup")
    m.searchEmptyTitle = m.top.findNode("searchEmptyTitle")
    m.searchEmptySubtitle = m.top.findNode("searchEmptySubtitle")
    m.recentSearches = []
    m.kbGridRow = 0
    m.kbGridCol = 0
    m.recentIndex = 0

    m.resSlots = []
    for i = 0 to 17
        m.resSlots.Push(m.top.findNode("resSlot" + i.ToStr()))
    end for
    m.sourcePages = {live: 0, movies: 0, series: 0}
    m.sourceTotals = {live: 0, movies: 0, series: 0}
    m.sourceStates = {live: "ready", movies: "ready", series: "ready"}
    m.allSourcesComplete = true
    m.groupedSearch = false
    m.keyboardOverlay = m.top.findNode("keyboardOverlay")
    m.kbBtnSearch = m.top.findNode("kbBtnSearch")
    m.kbBtnCancelSearch = m.top.findNode("kbBtnCancelSearch")

    m.focusZone = "keyboard"
    m.topIndex = 1
    m.tabIndex = 0
    m.selectedFilterTab = 0
    m.resIndex = 0
    m.resPage = 0
    m.isKeyboardOpen = false
    m.activeSearchKeyboard = invalid
    m.kbFocusZone = "keyboard"
    m.kbBtnIndex = 0
    m.keyboardInitialQuery = ""

    m.queryText = ""
    m.allCatalogPool = []
    m.filteredItems = []
    m.visibleResults = []

    m.top.observeField("focusedChild", "onTopFocusChanged")

    applySearchTypography()
    renderRecentSearches()
    updateFilterTabLabels(false)
    applySearchFilter()
    updateVisualFocus()
end sub

sub applySearchTypography()
    typo = GetTypography()
    UiFont(m.top.findNode("searchTitle"), typo.title, true)
    UiFont(m.top.findNode("searchSubtitle"), typo.small, false)
    UiFont(m.top.findNode("searchFilterTitle"), typo.cardLarge, true)
    UiFont(m.resultsStatusLabel, typo.card, true)
    UiFont(m.indexStatusLabel, typo.small, false)
    UiFont(m.recentSearchesHeader, typo.small, true)
    UiFont(m.recentSearchesEmptyLabel, typo.small, false)
    if m.searchEmptyTitle <> invalid then UiFont(m.searchEmptyTitle, typo.section, true)
    if m.searchEmptySubtitle <> invalid then UiFont(m.searchEmptySubtitle, typo.metadata, false)
    for idx = 0 to 2
        UiFont(m.top.findNode("sourceTitle" + idx.ToStr()), typo.cardLarge, true)
    end for
end sub

sub recordRecentSearch(qRaw as string)
    q = qRaw.Trim()
    if Len(q) < 2 then return
    if m.recentSearches = invalid then m.recentSearches = []
    qLow = LCase(q)
    nextList = [q]
    for each prev in m.recentSearches
        if LCase(SafeToString(prev, "")) <> qLow and nextList.Count() < 5 then
            nextList.Push(prev)
        end if
    end for
    m.recentSearches = nextList
    renderRecentSearches()
end sub

sub renderRecentSearches()
    if m.recentSlots = invalid then return
    hasAny = (type(m.recentSearches) = "roArray" and m.recentSearches.Count() > 0)
    if m.recentSearchesEmptyLabel <> invalid then m.recentSearchesEmptyLabel.visible = (not hasAny)
    for i = 0 to m.recentSlots.Count() - 1
        slot = m.recentSlots[i]
        if slot <> invalid then
            if hasAny and i < m.recentSearches.Count() then
                slot.visible = true
                slot.titleText = SafeToString(m.recentSearches[i], "")
                slot.badgeText = ""
            else
                slot.visible = false
                slot.titleText = ""
            end if
        end if
    end for
end sub

function trimLeadingOnly(rawText as string) as string
    if rawText = "" then return ""
    if rawText.Trim() = "" then return ""
    idx = 1
    totalLen = Len(rawText)
    while idx <= totalLen
        ch = Mid(rawText, idx, 1)
        if ch <> " " and ch <> Chr(9) then exit while
        idx = idx + 1
    end while
    return Mid(rawText, idx)
end function

sub syncKeyboardCursorToEnd(kbNode as object)
    if kbNode = invalid then return
    currentLen = Len(SafeToString(kbNode.text, ""))
    editBox = kbNode.textEditBox
    if editBox = invalid then editBox = kbNode.findNode("textEditBox")
    if editBox <> invalid then
        if editBox.hasField("maxTextLength") and SafeToInt(editBox.maxTextLength, 0) < 80 then
            editBox.maxTextLength = 80
        end if
        editBox.cursorPosition = currentLen
    end if
end sub

sub onKbCursorTimerFired()
    if not m.isKeyboardOpen or m.activeSearchKeyboard = invalid then return
    if SafeToString(m.activeSearchKeyboard.text, "") = SafeToString(m.keyboardInitialQuery, "") then
        syncKeyboardCursorToEnd(m.activeSearchKeyboard)
    end if
end sub

function formatSearchTabCount(baseTitle as string, count as integer, isUpdating as boolean) as string
    if isUpdating then
        if count <= 0 then return baseTitle + " (...)"
        return baseTitle + " (" + count.ToStr() + "+)"
    end if
    return baseTitle + " (" + count.ToStr() + ")"
end function

sub updateFilterTabLabels(withCounts as boolean)
    if not withCounts or m.queryText.Trim() = "" then
        for i = 0 to 3
            m.tabs[i].titleText = m.tabBaseTitles[i]
        end for
        return
    end if
    liveCount = SafeToInt(m.sourceTotals.live, 0)
    moviesCount = SafeToInt(m.sourceTotals.movies, 0)
    seriesCount = SafeToInt(m.sourceTotals.series, 0)
    allCount = liveCount + moviesCount + seriesCount
    globalUpdating = (m.allSourcesComplete <> true or m.top.indexUpdating = true)
    moviesUpdating = globalUpdating or (type(m.sourceStates) = "roAssociativeArray" and SafeToString(m.sourceStates.movies, "ready") = "indexing")
    seriesUpdating = globalUpdating or (type(m.sourceStates) = "roAssociativeArray" and SafeToString(m.sourceStates.series, "ready") = "indexing")
    anyUpdating = (globalUpdating or moviesUpdating or seriesUpdating)
    m.tabs[0].titleText = formatSearchTabCount("Todos", allCount, anyUpdating)
    m.tabs[1].titleText = "Ao vivo (" + liveCount.ToStr() + ")"
    m.tabs[2].titleText = formatSearchTabCount("Filmes", moviesCount, moviesUpdating)
    m.tabs[3].titleText = formatSearchTabCount("Séries", seriesCount, seriesUpdating)
end sub

sub onIndexUpdatingChanged()
    refreshIndexStatusBadge()
    if m.top.visible and m.queryText.Trim() <> "" then
        updateFilterTabLabels(true)
        if m.top.indexUpdating <> true then refreshProgressiveQuery()
    end if
end sub

sub onIndexProgressTextChanged()
    refreshIndexStatusBadge()
end sub

sub refreshIndexStatusBadge()
    if m.indexStatusLabel = invalid then return
    updating = (m.top.indexUpdating = true)
    progTxt = SafeToString(m.top.indexProgressText, "").Trim()
    if updating or progTxt <> "" then
        if progTxt = "" then progTxt = "Indexando catálogo..."
        m.indexStatusLabel.text = progTxt
        m.indexStatusLabel.visible = true
    else
        m.indexStatusLabel.text = ""
        m.indexStatusLabel.visible = false
    end if
end sub

sub onTopFocusChanged()
    if m.isKeyboardOpen then return
    if m.top.hasFocus() and m.searchFocusCatcher <> invalid then
        m.searchFocusCatcher.setFocus(true)
    end if
end sub

sub restoreSearchLeafFocus()
    if m.top.visible = false then return
    if m.searchFocusCatcher <> invalid then
        m.searchFocusCatcher.setFocus(true)
    else
        m.top.setFocus(true)
    end if
end sub

sub destroySearchKeyboardNode()
    if m.kbCursorTimer <> invalid then
        m.kbCursorTimer.control = "stop"
    end if
    if m.activeSearchKeyboard <> invalid then
        m.activeSearchKeyboard.unobserveField("text")
        m.activeSearchKeyboard.setFocus(false)
        m.activeSearchKeyboard = invalid
    end if
    if m.searchKeyboardMount <> invalid then
        while m.searchKeyboardMount.getChildCount() > 0
            m.searchKeyboardMount.removeChildIndex(0)
        end while
    end if
end sub

sub openSearchKeyboardModal()
    destroySearchKeyboardNode()

    m.keyboardInitialQuery = m.queryText
    m.isKeyboardOpen = true
    m.kbFocusZone = "keyboard"
    m.kbBtnIndex = 0

    kbNode = CreateObject("roSGNode", "Keyboard")
    if kbNode <> invalid and m.searchKeyboardMount <> invalid then
        kbNode.showTextEditBox = true
        kbNode.text = m.queryText
        m.searchKeyboardMount.appendChild(kbNode)
        syncKeyboardCursorToEnd(kbNode)
        m.activeSearchKeyboard = kbNode
        kbNode.observeField("text", "onSearchDraftChanged")
    end if

    m.keyboardOverlay.visible = true
    updateVisualFocus()

    if m.activeSearchKeyboard <> invalid then
        m.activeSearchKeyboard.setFocus(true)
        syncKeyboardCursorToEnd(m.activeSearchKeyboard)
        if m.kbCursorTimer <> invalid then
            m.kbCursorTimer.control = "stop"
            m.kbCursorTimer.control = "start"
        end if
    else if m.kbSearchButtonsFocusCatcher <> invalid then
        m.kbFocusZone = "buttons"
        m.kbSearchButtonsFocusCatcher.setFocus(true)
        updateVisualFocus()
    end if
end sub

sub closeSearchKeyboard(applyChanges as boolean)
    nextQuery = m.queryText
    if applyChanges and m.activeSearchKeyboard <> invalid then
        nextQuery = trimLeadingOnly(SafeToString(m.activeSearchKeyboard.text, ""))
    end if

    destroySearchKeyboardNode()
    m.keyboardOverlay.visible = false
    m.isKeyboardOpen = false
    m.kbFocusZone = "keyboard"
    m.kbBtnIndex = 0

    if applyChanges then
        if nextQuery <> m.queryText then
            m.queryText = nextQuery
            applySearchFilter(true)
        else if m.debouncePending = true then
            m.searchDebounce.control = "stop"
            m.debouncePending = false
            requestSearchPage()
        end if
    else
        restored = SafeToString(m.keyboardInitialQuery, m.queryText)
        if restored <> m.queryText then
            m.queryText = restored
            applySearchFilter(true)
        end if
    end if

    restoreSearchLeafFocus()
    updateVisualFocus()
end sub

sub onSearchableItemsChanged()
    customPool = m.top.searchableItems
    if customPool <> invalid and type(customPool) = "roArray" then
        m.allCatalogPool = customPool
    else
        m.allCatalogPool = []
    end if
    m.resPage = 0
    m.resIndex = 0
    applySearchFilter(true)
    updateVisualFocus()
end sub

sub startQueryTelemetryWindow(cleanQuery as string)
    if cleanQuery = "" then
        m.queryStartClock = invalid
        return
    end if
    m.queryStartClock = PerfStart()
    m.firstResultLoggedGen = -1
    m.queryEndLoggedGen = -1
    print "[SEARCH][QUERY_START] queryGen=" + m.queryGeneration.ToStr() + " filter=" + m.tabTypes[m.selectedFilterTab] + " qlen=" + Len(cleanQuery).ToStr()
end sub

sub applySearchFilter(immediate = false as boolean)
    m.queryGeneration = SafeToInt(m.queryGeneration, 0) + 1
    m.searchRequestId = m.searchRequestId + 1
    m.sourcePages = {live: 0, movies: 0, series: 0}
    qTrim = m.queryText.Trim()
    q = LCase(qTrim)
    activeType = m.tabTypes[m.selectedFilterTab]
    m.top.activeFilterType = activeType

    for tIdx = 0 to 3
        if tIdx = m.selectedFilterTab then
            m.tabs[tIdx].accentColor = "0x00E676FF"
        else
            m.tabs[tIdx].accentColor = "0xEB040BFF"
        end if
    end for

    if q = "" then
        m.lastSelectedResultKey = ""
        m.sourceTotals = {live: 0, movies: 0, series: 0}
        updateFilterTabLabels(false)
        m.searchInputCard.titleText = "Filme, série ou canal..."
        if m.searchEmptyStateGroup <> invalid then m.searchEmptyStateGroup.visible = true
    else
        m.searchInputCard.titleText = "Busca: """ + qTrim + """"
        if m.searchEmptyStateGroup <> invalid then m.searchEmptyStateGroup.visible = false
    end if
    startQueryTelemetryWindow(qTrim)

    if m.remoteSearch = true then
        m.resPage = 0
        m.resIndex = 0
        if m.top.figmaEnabled = true and not immediate and q <> "" then
            m.debouncePending = true
            m.searchDebounce.control = "stop"
            m.searchDebounce.control = "start"
            print "[SEARCH][DEBOUNCE] queryGen=" + m.queryGeneration.ToStr() + " qlen=" + Len(q).ToStr() + " delayMs=350"
        else
            m.searchDebounce.control = "stop"
            m.debouncePending = false
            requestSearchPage()
        end if
        return
    end if

    m.filteredItems = []
    for each item in m.allCatalogPool
        normType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "live")))
        typeMatches = (activeType = "all" or normType = activeType)
        if typeMatches then
            if q = "" then
                m.filteredItems.Push(item)
            else
                titleLower = LCase(SafeToString(item.title, ""))
                grpLower = LCase(SafeToString(item.subtitle, SafeToString(item.groupTitle, "")))
                if Instr(1, titleLower, q) > 0 or Instr(1, grpLower, q) > 0 then
                    m.filteredItems.Push(item)
                end if
            end if
        end if
    end for

    m.resPage = 0
    m.resIndex = 0
    renderSearchResultsPage()
end sub

sub onSearchDebounceFired()
    m.debouncePending = false
    requestSearchPage()
end sub

sub refreshProgressiveQuery()
    if m.top.visible = false then return
    if m.debouncePending = true then return
    if m.queryText.Trim() = "" then
        refreshIndexStatusBadge()
        return
    end if
    requestSearchPage()
end sub

sub renderSearchResultsPage()
    if m.remoteSearch = true and not m.applyingSearchPage then
        requestSearchPage()
        return
    end if
    totalRes = m.filteredItems.Count()
    if m.remoteSearch = true then totalRes = m.totalResultsKnown
    totalPages = Int((totalRes + 5) / 6)
    if totalPages < 1 then totalPages = 1
    if m.resPage >= totalPages then m.resPage = totalPages - 1
    if m.resPage < 0 then m.resPage = 0

    q = m.queryText.Trim()
    if m.searchEmptyStateGroup <> invalid then m.searchEmptyStateGroup.visible = (q = "")
    if m.remoteSearch <> true and m.allCatalogPool.Count() = 0 then
        m.searchInputCard.titleText = "Filme, série ou canal..."
        m.resultsStatusLabel.text = "Sua lista ainda não possui itens carregados. Configure ou atualize a fonte em Configurações."
    else if q = "" then
        m.searchInputCard.titleText = "Filme, série ou canal..."
        m.resultsStatusLabel.text = "Digite um título para buscar no catálogo."
    else if totalRes = 0 then
        m.searchInputCard.titleText = "Busca: """ + q + """"
        m.resultsStatusLabel.text = "Nenhum resultado encontrado para """ + q + """."
    else
        m.searchInputCard.titleText = "Busca: """ + q + """"
        m.resultsStatusLabel.text = totalRes.ToStr() + " resultado(s) para """ + q + """ • Página " + (m.resPage + 1).ToStr() + "/" + totalPages.ToStr()
    end if

    m.visibleResults = []
    startIdx = m.resPage * 6
    for i = 0 to 5
        slot = m.resSlots[i]
        gridCol = i mod 3
        gridRow = Int(i / 3)
        slot.cardWidth = 352
        slot.cardHeight = 380
        slot.translation = [768 + gridCol * 376, 248 + gridRow * 396]
        idx = startIdx + i
        if m.remoteSearch = true then idx = i
        if q <> "" and idx < m.filteredItems.Count() then
            it = m.filteredItems[idx]
            m.visibleResults.Push(it)
            slot.visible = true
            slot.titleText = SafeToString(it.title, "Sem título")
            slot.subtitleText = SanitizeCategoryDisplayName(SafeToString(it.subtitle, SafeToString(it.groupTitle, "")), "")
            slot.badgeText = SafeToString(it.badge, "ITEM")
            slot.iconUri = SafeToString(it.iconUrl, SafeToString(it.cover, ""))
        else
            slot.visible = false
            slot.iconUri = ""
        end if
    end for
end sub

sub updateEmbeddedKeyboardAndRecentsFocus()
    activeKb = (m.focusZone = "keyboard" and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    if m.kbKeys <> invalid then
        for i = 0 to m.kbKeys.Count() - 1
            if m.kbKeys[i] <> invalid then
                kRow = Int(i / 6)
                kCol = i mod 6
                m.kbKeys[i].isFocused = (activeKb and m.kbGridRow = kRow and m.kbGridCol = kCol)
            end if
        end for
    end if
    if m.kbActionButtons <> invalid then
        for j = 0 to m.kbActionButtons.Count() - 1
            if m.kbActionButtons[j] <> invalid then
                m.kbActionButtons[j].isFocused = (activeKb and m.kbGridRow = 6 and m.kbGridCol = j)
            end if
        end for
    end if
    activeRec = (m.focusZone = "recents" and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    if m.recentSlots <> invalid then
        for r = 0 to m.recentSlots.Count() - 1
            if m.recentSlots[r] <> invalid then
                m.recentSlots[r].isFocused = (activeRec and m.recentIndex = r and r < m.recentSearches.Count())
            end if
        end for
    end if
end sub

sub updateVisualFocus()
    applySearchTypography()
    refreshIndexStatusBadge()
    updateEmbeddedKeyboardAndRecentsFocus()
    if m.groupedSearch = true then
        updateGroupedFocus()
        return
    end if
    m.btnBack.isFocused = (m.focusZone = "top" and m.topIndex = 0 and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    m.searchInputCard.isFocused = (m.focusZone = "top" and m.topIndex = 1 and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    m.btnClearQuery.isFocused = (m.focusZone = "top" and m.topIndex = 2 and not m.isKeyboardOpen and m.top.sidebarFocused <> true)

    for i = 0 to 3
        m.tabs[i].isSelected = (m.selectedFilterTab = i)
        m.tabs[i].isFocused = (m.focusZone = "tabs" and m.tabIndex = i and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    end for

    for i = 0 to 5
        m.resSlots[i].isFocused = (m.focusZone = "results" and m.resIndex = i and i < m.visibleResults.Count() and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    end for

    if m.isKeyboardOpen then
        m.kbBtnSearch.isFocused = (m.kbFocusZone = "buttons" and m.kbBtnIndex = 0)
        m.kbBtnCancelSearch.isFocused = (m.kbFocusZone = "buttons" and m.kbBtnIndex = 1)
    else
        m.kbBtnSearch.isFocused = false
        m.kbBtnCancelSearch.isFocused = false
    end if
end sub

sub rememberSelectedResult(item as object)
    if type(item) <> "roAssociativeArray" then return
    normType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "live")))
    m.lastSelectedResultKey = normType + ":" + SafeToString(item.id, "")
    if m.queryText.Trim() <> "" then recordRecentSearch(m.queryText)
end sub

sub clearSearchQueryNow()
    m.queryText = ""
    m.lastSelectedResultKey = ""
    m.resPage = 0
    m.resIndex = 0
    m.totalResultsKnown = 0
    m.filteredItems = []
    m.searchGroups = invalid
    m.groupedSearch = false
    m.sourcePages = {live: 0, movies: 0, series: 0}
    applySearchFilter(true)
    updateVisualFocus()
end sub

function handleEmbeddedKeyboardKey(key as string) as boolean
    if key = "left" then
        if m.kbGridCol > 0 then
            m.kbGridCol = m.kbGridCol - 1
            updateVisualFocus()
        end if
        return true
    else if key = "right" then
        maxCol = 5
        if m.kbGridRow = 6 then maxCol = 2
        if m.kbGridCol < maxCol then
            m.kbGridCol = m.kbGridCol + 1
        else
            if m.visibleResults.Count() > 0 then
                m.focusZone = "results"
                m.resIndex = 0
            else
                m.focusZone = "tabs"
                m.tabIndex = 0
            end if
        end if
        updateVisualFocus()
        return true
    else if key = "up" then
        if m.kbGridRow > 0 then
            if m.kbGridRow = 6 then
                if m.kbGridCol = 0 then m.kbGridCol = 0
                if m.kbGridCol = 1 then m.kbGridCol = 2
                if m.kbGridCol = 2 then m.kbGridCol = 4
            end if
            m.kbGridRow = m.kbGridRow - 1
        else
            m.focusZone = "top"
            m.topIndex = 1
        end if
        updateVisualFocus()
        return true
    else if key = "down" then
        if m.kbGridRow < 5 then
            m.kbGridRow = m.kbGridRow + 1
        else if m.kbGridRow = 5 then
            m.kbGridRow = 6
            if m.kbGridCol <= 1 then
                m.kbGridCol = 0
            else if m.kbGridCol <= 3 then
                m.kbGridCol = 1
            else
                m.kbGridCol = 2
            end if
        else
            if type(m.recentSearches) = "roArray" and m.recentSearches.Count() > 0 then
                m.focusZone = "recents"
                m.recentIndex = 0
            end if
        end if
        updateVisualFocus()
        return true
    else if key = "OK" or key = "play" then
        if m.kbGridRow < 6 then
            kIdx = (m.kbGridRow * 6) + m.kbGridCol
            if kIdx >= 0 and kIdx < m.kbKeyChars.Count() and Len(m.queryText) < 60 then
                m.queryText = m.queryText + LCase(m.kbKeyChars[kIdx])
                applySearchFilter(false)
                updateVisualFocus()
            end if
        else if m.kbGridCol = 0 then
            if m.queryText <> "" and Right(m.queryText, 1) <> " " and Len(m.queryText) < 60 then
                m.queryText = m.queryText + " "
                applySearchFilter(false)
                updateVisualFocus()
            end if
        else if m.kbGridCol = 1 then
            if Len(m.queryText) > 0 then
                m.queryText = Left(m.queryText, Len(m.queryText) - 1)
                applySearchFilter(m.queryText = "")
                updateVisualFocus()
            end if
        else
            clearSearchQueryNow()
        end if
        return true
    end if
    return false
end function

function handleRecentSearchesKey(key as string) as boolean
    recCount = 0
    if type(m.recentSearches) = "roArray" then recCount = m.recentSearches.Count()
    if recCount = 0 then
        m.focusZone = "keyboard"
        m.kbGridRow = 6
        updateVisualFocus()
        return true
    end if
    if key = "up" then
        if m.recentIndex > 0 then
            m.recentIndex = m.recentIndex - 1
        else
            m.focusZone = "keyboard"
            m.kbGridRow = 6
        end if
        updateVisualFocus()
        return true
    else if key = "down" then
        if m.recentIndex + 1 < recCount then
            m.recentIndex = m.recentIndex + 1
            updateVisualFocus()
        end if
        return true
    else if key = "right" then
        if m.visibleResults.Count() > 0 then
            m.focusZone = "results"
            m.resIndex = 0
        else
            m.focusZone = "tabs"
            m.tabIndex = 0
        end if
        updateVisualFocus()
        return true
    else if key = "OK" or key = "play" then
        if m.recentIndex >= 0 and m.recentIndex < recCount then
            m.queryText = SafeToString(m.recentSearches[m.recentIndex], "")
            applySearchFilter(true)
            updateVisualFocus()
        end if
        return true
    end if
    return true
end function

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.groupedSearch = true and not m.isKeyboardOpen and m.focusZone = "results" then
        if groupedSearchKey(key) then return true
    end if
    LogNavKey("search", key)

    if m.isKeyboardOpen then
        if key = "play" then
            closeSearchKeyboard(true)
            return true
        else if key = "back" then
            closeSearchKeyboard(false)
            return true
        end if

        if m.kbFocusZone = "keyboard" then
            if key = "down" then
                m.kbFocusZone = "buttons"
                m.kbBtnIndex = 0
                if m.kbSearchButtonsFocusCatcher <> invalid then
                    m.kbSearchButtonsFocusCatcher.setFocus(true)
                end if
                updateVisualFocus()
                return true
            end if
            return false
        else
            if key = "up" then
                m.kbFocusZone = "keyboard"
                updateVisualFocus()
                if m.activeSearchKeyboard <> invalid then
                    m.activeSearchKeyboard.setFocus(true)
                    editBox = m.activeSearchKeyboard.textEditBox
                    if editBox <> invalid and SafeToInt(editBox.cursorPosition, 0) <= 0 and Len(SafeToString(m.activeSearchKeyboard.text, "")) > 0 then
                        syncKeyboardCursorToEnd(m.activeSearchKeyboard)
                    end if
                end if
                return true
            else if key = "left" then
                m.kbBtnIndex = 0
                updateVisualFocus()
                return true
            else if key = "right" then
                m.kbBtnIndex = 1
                updateVisualFocus()
                return true
            else if key = "OK" then
                closeSearchKeyboard(m.kbBtnIndex = 0)
                return true
            end if
            return true
        end if
    end if

    if key = "back" then
        m.top.navigateBack = true
        return true
    end if

    if m.focusZone = "keyboard" then
        return handleEmbeddedKeyboardKey(key)
    else if m.focusZone = "recents" then
        return handleRecentSearchesKey(key)
    else if m.focusZone = "top" then
        if key = "left" and m.topIndex > 1 then
            m.topIndex = m.topIndex - 1
            updateVisualFocus()
            return true
        else if key = "right" then
            if m.topIndex < 2 then
                m.topIndex = m.topIndex + 1
            else
                m.focusZone = "tabs"
                m.tabIndex = 0
            end if
            updateVisualFocus()
            return true
        else if key = "down" then
            m.focusZone = "keyboard"
            m.kbGridRow = 0
            updateVisualFocus()
            return true
        else if key = "OK" then
            if m.topIndex = 0 then
                m.top.navigateBack = true
            else if m.topIndex = 1 then
                openSearchKeyboardModal()
            else if m.topIndex = 2 then
                m.queryText = ""
                m.lastSelectedResultKey = ""
                m.resPage = 0
                m.resIndex = 0
                m.totalResultsKnown = 0
                m.filteredItems = []
                m.searchGroups = invalid
                m.groupedSearch = false
                m.sourcePages = {live: 0, movies: 0, series: 0}
                applySearchFilter(true)
                updateVisualFocus()
            end if
            return true
        end if
    else if m.focusZone = "tabs" then
        if key = "left" then
            if m.tabIndex > 0 then
                m.tabIndex = m.tabIndex - 1
            else
                m.focusZone = "keyboard"
                m.kbGridRow = 0
                m.kbGridCol = 5
            end if
            updateVisualFocus()
            return true
        else if key = "right" and m.tabIndex < 3 then
            m.tabIndex = m.tabIndex + 1
            updateVisualFocus()
            return true
        else if key = "up" then
            m.focusZone = "top"
            m.topIndex = 1
            updateVisualFocus()
            return true
        else if key = "down" then
            if m.visibleResults.Count() > 0 then
                m.focusZone = "results"
                m.resIndex = 0
                updateVisualFocus()
            end if
            return true
        else if key = "OK" or key = "play" then
            if m.selectedFilterTab <> m.tabIndex then
                m.selectedFilterTab = m.tabIndex
                applySearchFilter(true)
            end if
            updateVisualFocus()
            return true
        end if
    else if m.focusZone = "results" then
        visCount = m.visibleResults.Count()
        resultCount = m.filteredItems.Count()
        if m.remoteSearch = true then resultCount = m.totalResultsKnown
        totalPages = Int((resultCount + 5) / 6)
        if totalPages < 1 then totalPages = 1

        if key = "left" then
            if (m.resIndex mod 3) > 0 then
                m.resIndex = m.resIndex - 1
            else
                m.focusZone = "keyboard"
                m.kbGridCol = 5
            end if
            updateVisualFocus()
            return true
        else if key = "right" and (m.resIndex mod 3) < 2 and (m.resIndex + 1) < visCount then
            m.resIndex = m.resIndex + 1
            updateVisualFocus()
            return true
        else if key = "up" then
            if m.resIndex >= 3 then
                m.resIndex = m.resIndex - 3
                updateVisualFocus()
            else if m.resPage > 0 then
                m.resPage = m.resPage - 1
                renderSearchResultsPage()
                m.resIndex = m.visibleResults.Count() - 1
                if m.resIndex < 0 then m.resIndex = 0
                updateVisualFocus()
            else
                m.focusZone = "tabs"
                updateVisualFocus()
            end if
            return true
        else if key = "down" then
            if (m.resIndex + 3) < visCount then
                m.resIndex = m.resIndex + 3
                updateVisualFocus()
            else if m.resPage + 1 < totalPages then
                m.resPage = m.resPage + 1
                m.resIndex = 0
                renderSearchResultsPage()
                updateVisualFocus()
            end if
            return true
        else if key = "fastforward" and m.resPage + 1 < totalPages then
            m.resPage = m.resPage + 1
            m.resIndex = 0
            renderSearchResultsPage()
            updateVisualFocus()
            return true
        else if key = "rewind" and m.resPage > 0 then
            m.resPage = m.resPage - 1
            m.resIndex = 0
            renderSearchResultsPage()
            updateVisualFocus()
            return true
        else if key = "OK" or key = "play" then
            if m.resIndex < visCount then
                rememberSelectedResult(m.visibleResults[m.resIndex])
                m.top.selectedResult = m.visibleResults[m.resIndex]
            end if
            return true
        else if key = "options" then
            if m.resIndex < visCount then
                m.top.favoriteAction = m.visibleResults[m.resIndex]
            end if
            return true
        end if
    end if

    return false
end function

sub requestSearchPage()
    if m.top.visible = false then return
    m.searchRequestId = m.searchRequestId + 1
    cleanQ = SanitizeErrorMessage(m.queryText.Trim())
    if cleanQ <> "" then
        print "[SEARCH][QUERY] queryGen=" + m.queryGeneration.ToStr() + " filter=" + m.tabTypes[m.selectedFilterTab] + " q=" + cleanQ
    end if
    m.top.searchRequest = {
        requestId: m.searchRequestId,
        queryGeneration: m.queryGeneration,
        query: m.queryText,
        filterType: m.tabTypes[m.selectedFilterTab],
        page: m.resPage,
        sourcePages: m.sourcePages
    }
end sub

sub onSearchResponse()
    response = m.top.searchResponse
    if response = invalid or m.top.visible = false then return
    if response.queryGeneration <> invalid and SafeToInt(response.queryGeneration, -1) <> m.queryGeneration then
        print "[JESSFLIX_LOG][SEARCH_STALE_IGNORED] reason=query_generation"
        return
    end if
    if response.requestId <> m.searchRequestId then return

    if m.queryStartClock <> invalid then
        qElapsedMs = m.queryStartClock.TotalMilliseconds()
        print "[SEARCH][QUERY_MS] queryGen=" + m.queryGeneration.ToStr() + " elapsedMs=" + qElapsedMs.ToStr()
        print "[PERF][SEARCH_RESPONSE] ms=" + qElapsedMs.ToStr()
        if SafeToInt(response.totalCount, 0) > 0 and m.firstResultLoggedGen <> m.queryGeneration then
            m.firstResultLoggedGen = m.queryGeneration
            print "[SEARCH][FIRST_RESULT_MS] queryGen=" + m.queryGeneration.ToStr() + " elapsedMs=" + qElapsedMs.ToStr() + " count=" + SafeToString(response.totalCount, "0")
        end if
    end if

    previousItem = invalid
    if m.focusZone = "results" and m.resIndex < m.visibleResults.Count() then previousItem = m.visibleResults[m.resIndex]

    m.filteredItems = response.items
    m.totalResultsKnown = SafeToInt(response.totalCount, 0)
    m.resPage = SafeToInt(response.page, 0)
    if type(response.sourceTotals) = "roAssociativeArray" then
        m.sourceTotals = response.sourceTotals
    end if
    if type(response.sourceStates) = "roAssociativeArray" then
        m.sourceStates = response.sourceStates
    else
        m.sourceStates = {live: "ready", movies: "ready", series: "ready"}
    end if
    m.allSourcesComplete = (response.allSourcesComplete = true)
    updateFilterTabLabels(m.queryText.Trim() <> "")

    m.applyingSearchPage = true
    qTrim = m.queryText.Trim()
    if m.searchEmptyStateGroup <> invalid then m.searchEmptyStateGroup.visible = (qTrim = "")
    m.groupedSearch = (response.groups <> invalid and m.selectedFilterTab = 0 and qTrim <> "")
    if m.groupedSearch then
        m.searchGroups = response.groups
        renderSearchGroups()
    else
        for i = 6 to 17
            m.resSlots[i].visible = false
            m.resSlots[i].iconUri = ""
        end for
        for i = 0 to 2
            m.top.findNode("sourceTitle" + i.ToStr()).visible = false
        end for
        renderSearchResultsPage()
    end if
    m.applyingSearchPage = false

    grandTotal = SafeToInt(response.grandTotal, m.totalResultsKnown)
    if qTrim = "" then
        m.resultsStatusLabel.text = "Digite um título para buscar no catálogo."
    else if response.searchFailed = true and grandTotal = 0 then
        m.resultsStatusLabel.text = "Falha de rede ao preparar a pesquisa. Verifique a conexão ou atualize a fonte."
    else if m.selectedFilterTab = 0 then
        if grandTotal = 0 then
            if response.allSourcesComplete <> true or m.top.indexUpdating = true then
                m.resultsStatusLabel.text = "Buscando... Catálogo ainda carregando para """ + qTrim + """."
            else
                m.resultsStatusLabel.text = "Nenhum resultado encontrado para """ + qTrim + """."
            end if
        else
            if response.allSourcesComplete <> true or m.top.indexUpdating = true then
                m.resultsStatusLabel.text = grandTotal.ToStr() + "+ resultado(s) parciais para """ + qTrim + """ (Pesquisa incompleta — atualizando catálogo...)"
            else
                m.resultsStatusLabel.text = grandTotal.ToStr() + " resultado(s) para """ + qTrim + """"
            end if
        end if
    else if m.totalResultsKnown = 0 then
        if response.allSourcesComplete <> true or m.top.indexUpdating = true then
            m.resultsStatusLabel.text = "Buscando... Catálogo ainda carregando nesta aba para """ + qTrim + """."
        else
            m.resultsStatusLabel.text = "Nenhum resultado encontrado para """ + qTrim + """."
        end if
    else
        if response.allSourcesComplete <> true or m.top.indexUpdating = true then
            m.resultsStatusLabel.text = m.totalResultsKnown.ToStr() + "+ resultado(s) parciais nesta aba (Pesquisa incompleta — atualizando catálogo...)"
        else
            m.resultsStatusLabel.text = m.totalResultsKnown.ToStr() + " resultado(s) nesta aba para """ + qTrim + """"
        end if
    end if

    if response.allSourcesComplete <> true and qTrim <> "" then
        if m.indexStatusLabel <> invalid then
            m.indexStatusLabel.text = "Atualizando catálogo..."
            m.indexStatusLabel.visible = true
        end if
    else
        refreshIndexStatusBadge()
    end if

    matchedPrevious = false
    if previousItem <> invalid then
        for i = 0 to m.visibleResults.Count() - 1
            candidate = m.visibleResults[i]
            if candidate.id = previousItem.id and candidate.itemType = previousItem.itemType then
                m.resIndex = i
                matchedPrevious = true
                exit for
            end if
        end for
    end if
    if not matchedPrevious and m.lastSelectedResultKey <> "" then
        for i = 0 to m.visibleResults.Count() - 1
            candidate = m.visibleResults[i]
            candKey = NormalizeMediaTypeKey(SafeToString(candidate.itemType, "live")) + ":" + SafeToString(candidate.id, "")
            if candKey = m.lastSelectedResultKey then
                m.resIndex = i
                exit for
            end if
        end for
    end if
    if m.resIndex >= m.visibleResults.Count() then m.resIndex = 0
    if m.focusZone = "results" and m.visibleResults.Count() = 0 then m.focusZone = "tabs"

    if qTrim <> "" then
        elapsedMs = 0
        if m.queryStartClock <> invalid then elapsedMs = m.queryStartClock.TotalMilliseconds()
        if grandTotal > 0 and m.firstResultLoggedGen <> m.queryGeneration then
            m.firstResultLoggedGen = m.queryGeneration
            print "[SEARCH][FIRST_RESULT_MS] queryGen=" + m.queryGeneration.ToStr() + " ms=" + elapsedMs.ToStr() + " total=" + grandTotal.ToStr()
        end if
        print "[SEARCH][RESULTS_PUBLISH] queryGen=" + m.queryGeneration.ToStr() + " total=" + grandTotal.ToStr() + " visible=" + m.visibleResults.Count().ToStr() + " mode=" + SafeToString(response.scanMode, "full_scan")
        if response.allSourcesComplete = true and m.queryEndLoggedGen <> m.queryGeneration then
            m.queryEndLoggedGen = m.queryGeneration
            print "[SEARCH][QUERY_END] queryGen=" + m.queryGeneration.ToStr() + " ms=" + elapsedMs.ToStr() + " total=" + grandTotal.ToStr()
        end if
    end if
    updateVisualFocus()
end sub

sub suspendSearch()
    if m.isKeyboardOpen then m.queryText = SafeToString(m.keyboardInitialQuery, m.queryText)
    m.searchDebounce.control = "stop"
    m.debouncePending = false
    destroySearchKeyboardNode()
    m.isKeyboardOpen = false
    m.keyboardOverlay.visible = false
    for each slot in m.resSlots
        slot.iconUri = ""
    end for
end sub

sub onSearchStatusChanged()
    if m.top.visible and m.top.statusMessage <> "" then
        m.resultsStatusLabel.text = SanitizeErrorMessage(m.top.statusMessage)
    end if
end sub

' Observer belongs only to the mounted Keyboard, and is removed on destruction.
sub onSearchDraftChanged()
    if not m.isKeyboardOpen or not m.top.visible or m.activeSearchKeyboard = invalid then return
    nextDraft = trimLeadingOnly(SafeToString(m.activeSearchKeyboard.text, ""))
    if nextDraft = m.queryText then return
    m.searchRequestId = m.searchRequestId + 1
    m.sourcePages = {live: 0, movies: 0, series: 0}
    m.queryText = nextDraft
    m.queryGeneration = SafeToInt(m.queryGeneration, 0) + 1
    m.resPage = 0
    m.resIndex = 0
    qDisplay = m.queryText.Trim()
    startQueryTelemetryWindow(qDisplay)
    if qDisplay = "" then
        m.lastSelectedResultKey = ""
        m.searchDebounce.control = "stop"
        m.debouncePending = false
        m.sourceTotals = {live: 0, movies: 0, series: 0}
        updateFilterTabLabels(false)
        m.searchInputCard.titleText = "Filme, série ou canal..."
        if m.searchEmptyStateGroup <> invalid then m.searchEmptyStateGroup.visible = true
        requestSearchPage()
    else
        m.searchInputCard.titleText = "Busca: """ + qDisplay + """"
        m.debouncePending = true
        m.searchDebounce.control = "stop"
        m.searchDebounce.control = "start"
        print "[SEARCH][DEBOUNCE] queryGen=" + m.queryGeneration.ToStr() + " qlen=" + Len(qDisplay).ToStr() + " delayMs=350"
    end if
end sub

sub renderSearchGroups()
    m.visibleResults = []
    m.resultCoordinates = []
    m.groupRows = []
    names = {live: "Ao vivo", movies: "Filmes", series: "Séries"}
    for each slot in m.resSlots
        slot.visible = false
    end for
    for i = 0 to 2
        m.top.findNode("sourceTitle" + i.ToStr()).visible = false
    end for
    for each kind in ["live", "movies", "series"]
        items = m.searchGroups[kind]
        if type(items) = "roArray" and items.Count() > 0 then
            row = m.groupRows.Count()
            startIdx = m.visibleResults.Count()
            label = m.top.findNode("sourceTitle" + row.ToStr())
            kindTotal = SafeToInt(m.sourceTotals[kind], items.Count())
            label.visible = true
            isKindUpdating = (kind <> "live" and ((type(m.sourceStates) = "roAssociativeArray" and SafeToString(m.sourceStates[kind], "ready") = "indexing") or (m.allSourcesComplete <> true or m.top.indexUpdating = true)))
            if isKindUpdating then
                label.text = names[kind] + " (" + kindTotal.ToStr() + "+ • parcial)"
            else
                label.text = names[kind] + " (" + kindTotal.ToStr() + ")"
            end if
            label.translation = [768, 204 + row * 276]
            maxCols = items.Count()
            if maxCols > 4 then maxCols = 4
            m.groupRows.Push({kind: kind, start: startIdx, count: maxCols})
            for col = 0 to maxCols - 1
                item = items[col]
                slot = m.resSlots[m.visibleResults.Count()]
                slot.cardWidth = 264
                slot.cardHeight = 220
                slot.translation = [768 + col * 280, 244 + row * 276]
                slot.titleText = SafeToString(item.title, "")
                slot.iconUri = SafeToString(item.iconUrl, "")
                slot.visible = true
                m.visibleResults.Push(item)
                m.resultCoordinates.Push({row: row, col: col})
            end for
        end if
    end for
    for i = m.visibleResults.Count() to 17
        m.resSlots[i].iconUri = ""
    end for
    if m.resIndex >= m.visibleResults.Count() then m.resIndex = 0
end sub

sub updateGroupedFocus()
    m.btnBack.isFocused = false
    m.searchInputCard.isFocused = (m.focusZone = "top" and m.topIndex = 1 and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    m.btnClearQuery.isFocused = (m.focusZone = "top" and m.topIndex = 2 and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    for i = 0 to 3
        m.tabs[i].isSelected = (m.selectedFilterTab = i)
        m.tabs[i].isFocused = (m.focusZone = "tabs" and m.tabIndex = i and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    end for
    for i = 0 to 17
        m.resSlots[i].isFocused = (m.focusZone = "results" and m.resIndex = i and i < m.visibleResults.Count() and not m.isKeyboardOpen and m.top.sidebarFocused <> true)
    end for
end sub

function groupedSearchKey(key as string) as boolean
    if m.visibleResults.Count() = 0 then
        m.focusZone = "tabs"
        updateVisualFocus()
        return true
    end if
    coordinate = m.resultCoordinates[m.resIndex]
    row = m.groupRows[coordinate.row]
    if key = "up" or key = "down" then
        nextRow = coordinate.row - 1
        if key = "down" then nextRow = coordinate.row + 1
        if nextRow < 0 then
            m.focusZone = "tabs"
        else if nextRow < m.groupRows.Count() then
            target = m.groupRows[nextRow]
            col = coordinate.col
            if col >= target.count then col = target.count - 1
            m.resIndex = target.start + col
        end if
    else if key = "left" or key = "right" then
        nextCol = coordinate.col - 1
        if key = "right" then nextCol = coordinate.col + 1
        if nextCol < 0 then
            m.focusZone = "keyboard"
            m.kbGridCol = 5
            updateVisualFocus()
            return true
        else if nextCol < row.count then
            m.resIndex = row.start + nextCol
        end if
    else if key = "fastforward" or key = "rewind" then
        page = m.sourcePages[row.kind]
        if key = "rewind" and page > 0 then page = page - 1
        if key = "fastforward" and (page + 1) * 4 < m.sourceTotals[row.kind] then page = page + 1
        m.sourcePages[row.kind] = page
        requestSearchPage()
    else if key = "OK" or key = "play" then
        rememberSelectedResult(m.visibleResults[m.resIndex])
        m.top.selectedResult = m.visibleResults[m.resIndex]
    else if key = "options" then
        m.top.favoriteAction = m.visibleResults[m.resIndex]
    else
        return false
    end if
    updateVisualFocus()
    return true
end function
