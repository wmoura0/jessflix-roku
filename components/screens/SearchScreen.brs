' =============================================================================
' SearchScreen.brs — Pesquisa Global Unificada com montagem/desmontagem dinâmica
' do <Keyboard> e restauração determinística de foco folha (searchFocusCatcher).
' =============================================================================
sub init()
    m.searchDebounce=m.top.findNode("searchDebounce")
    m.searchDebounce.observeField("fire","requestSearchPage")
    m.queryGeneration = 0
    m.remoteSearch = true
    m.searchRequestId = 0
    m.totalResultsKnown = 0
    m.applyingSearchPage = false
    m.searchFocusCatcher = m.top.findNode("searchFocusCatcher")
    m.kbSearchButtonsFocusCatcher = m.top.findNode("kbSearchButtonsFocusCatcher")
    m.searchKeyboardMount = m.top.findNode("searchKeyboardMount")

    m.btnBack = m.top.findNode("btnBack")
    m.searchInputCard = m.top.findNode("searchInputCard")
    m.btnClearQuery = m.top.findNode("btnClearQuery")
    m.resultsStatusLabel = m.top.findNode("resultsStatusLabel")

    m.tabs = [
        m.top.findNode("tabAll"),
        m.top.findNode("tabLive"),
        m.top.findNode("tabMovies"),
        m.top.findNode("tabSeries")
    ]
    m.tabTypes = ["all", "live", "movie", "series"]

    m.resSlots = [
        m.top.findNode("resSlot0"),
        m.top.findNode("resSlot1"),
        m.top.findNode("resSlot2"),
        m.top.findNode("resSlot3"),
        m.top.findNode("resSlot4"),
        m.top.findNode("resSlot5")
    ]

    for i=6 to 17
        m.resSlots.Push(m.top.findNode("resSlot"+i.ToStr()))
    end for
    m.sourcePages={live:0,movies:0,series:0}
    m.groupedSearch=false
    m.keyboardOverlay = m.top.findNode("keyboardOverlay")
    m.kbBtnSearch = m.top.findNode("kbBtnSearch")
    m.kbBtnCancelSearch = m.top.findNode("kbBtnCancelSearch")

    m.focusZone = "top"
    m.topIndex = 1
    m.tabIndex = 0
    m.selectedFilterTab = 0
    m.resIndex = 0
    m.resPage = 0
    m.isKeyboardOpen = false
    m.activeSearchKeyboard = invalid
    m.kbFocusZone = "keyboard"
    m.kbBtnIndex = 0

    m.queryText = ""
    m.allCatalogPool = []
    m.filteredItems = []
    m.visibleResults = []

    m.top.observeField("focusedChild", "onTopFocusChanged")

    applySearchFilter()
    updateVisualFocus()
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

    m.keyboardInitialQuery=m.queryText
    m.isKeyboardOpen = true
    m.kbFocusZone = "keyboard"
    m.kbBtnIndex = 0

    kbNode = CreateObject("roSGNode", "Keyboard")
    if kbNode <> invalid and m.searchKeyboardMount <> invalid then
        kbNode.showTextEditBox = true
        kbNode.text = m.queryText
        m.searchKeyboardMount.appendChild(kbNode)
        m.activeSearchKeyboard = kbNode
        kbNode.observeField("text","onSearchDraftChanged")
    end if

    m.keyboardOverlay.visible = true
    updateVisualFocus()

    if m.activeSearchKeyboard <> invalid then
        m.activeSearchKeyboard.setFocus(true)
    else if m.kbSearchButtonsFocusCatcher <> invalid then
        m.kbFocusZone = "buttons"
        m.kbSearchButtonsFocusCatcher.setFocus(true)
        updateVisualFocus()
    end if
end sub

sub closeSearchKeyboard(applyChanges as boolean)
    nextQuery = m.queryText
    if applyChanges and m.activeSearchKeyboard <> invalid then
        nextQuery = m.activeSearchKeyboard.text.Trim()
    end if

    destroySearchKeyboardNode()
    m.keyboardOverlay.visible = false
    m.isKeyboardOpen = false
    m.kbFocusZone = "keyboard"
    m.kbBtnIndex = 0

    if applyChanges then
        m.queryText = nextQuery
    else
        m.queryText=SafeToString(m.keyboardInitialQuery,m.queryText)
    end if
    applySearchFilter()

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
    applySearchFilter()
    updateVisualFocus()
end sub

sub applySearchFilter()
    m.queryGeneration = SafeToInt(m.queryGeneration, 0) + 1
    m.searchRequestId=m.searchRequestId+1
    m.sourcePages={live:0,movies:0,series:0}
    q = LCase(m.queryText.Trim())
    activeType = m.tabTypes[m.selectedFilterTab]

    for tIdx = 0 to 3
        if tIdx = m.selectedFilterTab then
            m.tabs[tIdx].accentColor = "0x00E676FF"
        else
            m.tabs[tIdx].accentColor = "0xEB040BFF"
        end if
    end for

    if m.remoteSearch = true then
        m.resPage = 0
        m.resIndex = 0
        if m.top.figmaEnabled=true then
            m.searchDebounce.control="stop"
            m.searchDebounce.control="start"
        else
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
                grpLower = LCase(SafeToString(item.groupTitle, SafeToString(item.subtitle, "")))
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
    if m.remoteSearch <> true and m.allCatalogPool.Count() = 0 then
        m.searchInputCard.titleText = "Digite para buscar canais, filmes ou séries..."
        m.resultsStatusLabel.text = "Sua lista ainda não possui itens carregados. Configure ou atualize a fonte em Configurações."
    else if q = "" then
        m.searchInputCard.titleText = "Digite para buscar canais, filmes ou séries..."
        m.resultsStatusLabel.text = "Exibindo itens do catálogo (" + totalRes.ToStr() + " listados) • Página " + (m.resPage + 1).ToStr() + "/" + totalPages.ToStr()
    else
        m.searchInputCard.titleText = "Busca: """ + q + """"
        m.resultsStatusLabel.text = totalRes.ToStr() + " resultado(s) para """ + q + """ • Página " + (m.resPage + 1).ToStr() + "/" + totalPages.ToStr()
    end if

    m.visibleResults = []
    startIdx = m.resPage * 6
    for i = 0 to 5
        slot = m.resSlots[i]
        slot.cardWidth=265:slot.cardHeight=165
        idx = startIdx + i
        if m.remoteSearch = true then idx = i
        if idx < m.filteredItems.Count() then
            it = m.filteredItems[idx]
            m.visibleResults.Push(it)
            slot.visible = true
            slot.titleText = SafeToString(it.title, "Sem título")
            slot.subtitleText = SafeToString(it.subtitle, SafeToString(it.groupTitle, ""))
            slot.badgeText = SafeToString(it.badge, "ITEM")
            slot.iconUri = SafeToString(it.iconUrl, SafeToString(it.cover, ""))
        else
            slot.visible = false
        end if
    end for
end sub

sub updateVisualFocus()
    if m.groupedSearch=true then
        updateGroupedFocus()
        return
    end if
    if m.top.figmaEnabled=true then
        for i=0 to 5
            col=i
            if m.resIndex=5 then col=i-1
            m.resSlots[i].translation=[380+col*290,495]
            m.resSlots[i].visible=(i<m.visibleResults.Count() and col>=0 and col<5)
        end for
        UiFont(m.top.findNode("searchTitle"),46,true)
        UiFont(m.top.findNode("searchSubtitle"),21)
        UiFont(m.resultsStatusLabel,28,true)
        UiFont(m.top.findNode("searchFilterTitle"),28,true)
    end if
    m.btnBack.isFocused = (m.focusZone = "top" and m.topIndex = 0 and not m.isKeyboardOpen and m.top.sidebarFocused<>true)
    m.searchInputCard.isFocused = (m.focusZone = "top" and m.topIndex = 1 and not m.isKeyboardOpen and m.top.sidebarFocused<>true)
    m.btnClearQuery.isFocused = (m.focusZone = "top" and m.topIndex = 2 and not m.isKeyboardOpen and m.top.sidebarFocused<>true)

    for i = 0 to 3
        m.tabs[i].isFocused = (m.focusZone = "tabs" and m.tabIndex = i and not m.isKeyboardOpen and m.top.sidebarFocused<>true)
    end for

    for i = 0 to 5
        m.resSlots[i].isFocused = (m.focusZone = "results" and m.resIndex = i and i < m.visibleResults.Count() and not m.isKeyboardOpen and m.top.sidebarFocused<>true)
    end for

    if m.isKeyboardOpen then
        m.kbBtnSearch.isFocused = (m.kbFocusZone = "buttons" and m.kbBtnIndex = 0)
        m.kbBtnCancelSearch.isFocused = (m.kbFocusZone = "buttons" and m.kbBtnIndex = 1)
    else
        m.kbBtnSearch.isFocused = false
        m.kbBtnCancelSearch.isFocused = false
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.groupedSearch=true and not m.isKeyboardOpen and m.focusZone="results" then
        if groupedSearchKey(key) then return true
    end if
    if m.top.figmaEnabled=true and not m.isKeyboardOpen then
        if key="left" and (m.focusZone="top" or (m.focusZone="tabs" and m.tabIndex=0) or (m.focusZone="results" and m.resIndex=0)) then
            m.top.globalSidebarRequest=true
            return true
        end if
    end if
    LogNavKey("search", key)
    if m.top.figmaEnabled=true and not m.isKeyboardOpen and m.focusZone="results" then
        if key="up" then
            m.focusZone="tabs":updateVisualFocus():return true
        else if key="down" then
            pages=Int((m.totalResultsKnown+5)/6)
            if m.resPage+1<pages then
                m.resPage=m.resPage+1:m.resIndex=0:renderSearchResultsPage()
            end if
            updateVisualFocus():return true
        end if
    end if
    if m.top.figmaEnabled=true and not m.isKeyboardOpen and m.focusZone="results" and (key="left" or key="right") then
        if key="left" and m.resIndex>0 then m.resIndex=m.resIndex-1
        if key="right" and m.resIndex+1<m.visibleResults.Count() then m.resIndex=m.resIndex+1
        updateVisualFocus()
        return true
    end if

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

    if m.focusZone = "top" then
        if key = "left" and m.topIndex > 0 then
            m.topIndex = m.topIndex - 1
            updateVisualFocus()
            return true
        else if key = "right" and m.topIndex < 2 then
            m.topIndex = m.topIndex + 1
            updateVisualFocus()
            return true
        else if key = "down" then
            m.focusZone = "tabs"
            updateVisualFocus()
            return true
        else if key = "OK" then
            if m.topIndex = 0 then
                m.top.navigateBack = true
            else if m.topIndex = 1 then
                openSearchKeyboardModal()
            else if m.topIndex = 2 then
                m.queryText = ""
                applySearchFilter()
                updateVisualFocus()
            end if
            return true
        end if
    else if m.focusZone = "tabs" then
        if key = "left" and m.tabIndex > 0 then
            m.tabIndex = m.tabIndex - 1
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
            m.selectedFilterTab = m.tabIndex
            applySearchFilter()
            if m.visibleResults.Count() > 0 then
                m.focusZone = "results"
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

        if key = "left" and (m.resIndex mod 2) = 1 then
            m.resIndex = m.resIndex - 1
            updateVisualFocus()
            return true
        else if key = "right" and (m.resIndex mod 2) = 0 and (m.resIndex + 1) < visCount then
            m.resIndex = m.resIndex + 1
            updateVisualFocus()
            return true
        else if key = "up" then
            if m.resIndex >= 2 then
                m.resIndex = m.resIndex - 2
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
            if (m.resIndex + 2) < visCount then
                m.resIndex = m.resIndex + 2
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
    m.top.searchRequest = {
        requestId: m.searchRequestId, queryGeneration: m.queryGeneration, query: m.queryText,
        filterType: m.tabTypes[m.selectedFilterTab], page: m.resPage,sourcePages:m.sourcePages
    }
end sub

sub onSearchResponse()
    response = m.top.searchResponse
    if response = invalid or m.top.visible = false then return
    if response.requestId <> m.searchRequestId then return
    previousItem=invalid
    if m.focusZone="results" and m.resIndex<m.visibleResults.Count() then previousItem=m.visibleResults[m.resIndex]
    m.filteredItems = response.items
    m.totalResultsKnown = response.totalCount
    m.resPage = response.page
    m.applyingSearchPage = true
    m.groupedSearch=(response.groups<>invalid and m.selectedFilterTab=0)
    if m.groupedSearch then
        m.searchGroups=response.groups:m.sourceTotals=response.sourceTotals
        renderSearchGroups()
    else
        for i=6 to 17
            m.resSlots[i].visible=false:m.resSlots[i].iconUri=""
        end for
        for i=0 to 2
            m.top.findNode("sourceTitle"+i.ToStr()).visible=false
        end for
        renderSearchResultsPage()
    end if
    m.applyingSearchPage = false
    if response.localOnly = true then m.resultsStatusLabel.text = "Busca no catálogo disponível neste dispositivo • " + response.totalCount.ToStr() + " resultados"
    if response.partial = true then m.resultsStatusLabel.text = "Buscando nos arquivos locais... " + response.totalCount.ToStr() + " encontrados"
    if response.pendingNetwork = true then m.resultsStatusLabel.text = "Preparando busca completa... resultados disponíveis em atualização."
    if response.indexPending="series" then
        m.resultsStatusLabel.text="Preparando busca de séries..."
    else if response.indexPending="movies" then
        m.resultsStatusLabel.text="Preparando busca de filmes..."
    else if response.partial=true then
        m.resultsStatusLabel.text="Buscando no catálogo..."
    else if response.searchFailed=true then
        m.resultsStatusLabel.text="Não foi possível preparar a busca. Verifique a conexão ou atualize a fonte."
    else if response.totalCount=0 and m.queryText<>"" then
        m.resultsStatusLabel.text="Nenhum resultado encontrado."
    end if
    if m.groupedSearch and response.allSourcesComplete<>true and response.searchFailed<>true then m.resultsStatusLabel.text="Buscando também em Filmes e Séries..."
    if previousItem<>invalid then
        for i=0 to m.visibleResults.Count()-1
            candidate=m.visibleResults[i]
            if candidate.id=previousItem.id and candidate.itemType=previousItem.itemType then m.resIndex=i
        end for
    end if
    if m.queryText="" then m.resultsStatusLabel.text="Digite um título para buscar no catálogo."
    if m.resIndex >= m.visibleResults.Count() then m.resIndex = 0
    updateVisualFocus()
end sub

sub suspendSearch()
    if m.isKeyboardOpen then m.queryText=SafeToString(m.keyboardInitialQuery,m.queryText)
    m.searchDebounce.control="stop"
    destroySearchKeyboardNode()
    m.isKeyboardOpen = false
    m.keyboardOverlay.visible = false
    for each slot in m.resSlots
        slot.iconUri=""
    end for
end sub

sub onSearchStatusChanged()
    if m.top.visible then m.resultsStatusLabel.text = SanitizeErrorMessage(m.top.statusMessage)
end sub

' Observer belongs only to the mounted Keyboard, and is removed on destruction.
sub onSearchDraftChanged()
    if not m.isKeyboardOpen or not m.top.visible or m.activeSearchKeyboard=invalid then return
    m.searchRequestId=m.searchRequestId+1
    m.sourcePages={live:0,movies:0,series:0}
    m.queryText=m.activeSearchKeyboard.text.Trim()
    m.queryGeneration=SafeToInt(m.queryGeneration,0)+1
    m.resPage=0:m.resIndex=0
    m.searchDebounce.control="stop"
    m.searchDebounce.control="start"
end sub

sub renderSearchGroups()
    m.visibleResults=[]:m.resultCoordinates=[]:m.groupRows=[]
    names={live:"Canais",movies:"Filmes",series:"Séries"}
    for each slot in m.resSlots
        slot.visible=false
    end for
    for i=0 to 2
        m.top.findNode("sourceTitle"+i.ToStr()).visible=false
    end for
    for each kind in ["live","movies","series"]
        items=m.searchGroups[kind]
        if items.Count()>0 then
            row=m.groupRows.Count():start=m.visibleResults.Count()
            label=m.top.findNode("sourceTitle"+row.ToStr())
            label.visible=true:label.text=names[kind]:label.translation=[380,450+row*200]
            m.groupRows.Push({kind:kind,start:start,count:items.Count()})
            for col=0 to items.Count()-1
                item=items[col]:slot=m.resSlots[m.visibleResults.Count()]
                slot.cardWidth=220:slot.cardHeight=150:slot.translation=[380+col*240,490+row*200]
                slot.titleText=SafeToString(item.title,""):slot.iconUri=SafeToString(item.iconUrl,"")
                slot.visible=true
                m.visibleResults.Push(item):m.resultCoordinates.Push({row:row,col:col})
            end for
        end if
    end for
    for i=m.visibleResults.Count() to 17
        m.resSlots[i].iconUri=""
    end for
    if m.resIndex>=m.visibleResults.Count() then m.resIndex=0
end sub

sub updateGroupedFocus()
    m.btnBack.isFocused=false
    m.searchInputCard.isFocused=(m.focusZone="top" and m.topIndex=1 and not m.isKeyboardOpen)
    m.btnClearQuery.isFocused=(m.focusZone="top" and m.topIndex=2 and not m.isKeyboardOpen)
    for i=0 to 3
        m.tabs[i].isFocused=(m.focusZone="tabs" and m.tabIndex=i and not m.isKeyboardOpen)
    end for
    for i=0 to 17
        m.resSlots[i].isFocused=(m.focusZone="results" and m.resIndex=i and i<m.visibleResults.Count() and not m.isKeyboardOpen)
    end for
    UiFont(m.resultsStatusLabel,22,true)
end sub

function groupedSearchKey(key as string) as boolean
    if m.visibleResults.Count()=0 then
        m.focusZone="tabs":updateVisualFocus():return true
    end if
    coordinate=m.resultCoordinates[m.resIndex]:row=m.groupRows[coordinate.row]
    if key="up" or key="down" then
        nextRow=coordinate.row-1
        if key="down" then nextRow=coordinate.row+1
        if nextRow<0 then
            m.focusZone="tabs"
        else if nextRow<m.groupRows.Count() then
            target=m.groupRows[nextRow]:col=coordinate.col
            if col>=target.count then col=target.count-1
            m.resIndex=target.start+col
        end if
    else if key="left" or key="right" then
        nextCol=coordinate.col-1
        if key="right" then nextCol=coordinate.col+1
        if nextCol<0 then
            m.focusZone="tabs"
        else if nextCol<row.count then
            m.resIndex=row.start+nextCol
        end if
    else if key="fastforward" or key="rewind" then
        page=m.sourcePages[row.kind]
        if key="rewind" and page>0 then page=page-1
        if key="fastforward" and (page+1)*6<m.sourceTotals[row.kind] then page=page+1
        m.sourcePages[row.kind]=page:requestSearchPage()
    else if key="OK" or key="play" then
        m.top.selectedResult=m.visibleResults[m.resIndex]
    else if key="options" then
        m.top.favoriteAction=m.visibleResults[m.resIndex]
    else
        return false
    end if
    updateVisualFocus()
    return true
end function
