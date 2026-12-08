' =============================================================================
' SectionPreviewScreen.brs — Navegação D-Pad estilo JessFlix Fire TV
' - Quatro pôsteres verticais por página para Filmes, Séries e Favoritos
' - Lista vertical de oito canais por página; Minha Lista separada por tipo
' =============================================================================
sub init()
    m.categoryExplicit = false
    m.allowGlobal = false
    m.paged = false
    m.pageRequestId = 0
    m.totalItems = 0
    m.pageFavoriteIds = {}
    m.applyingPage = false
    m.liveFocusedItem = invalid
    m.liveEpgEntries = []
    m.liveEpgState = "idle"
    m.livePreviewItemId = ""
    m.livePreviewItemTitle = ""
    m.livePreviewState = "stopped"
    m.epgDebounce = m.top.findNode("epgDebounce")
    m.epgRefresh = m.top.findNode("epgRefresh")
    m.livePreviewGroup = m.top.findNode("livePreviewGroup")
    m.epgDebounce.observeField("fire", "onEpgDebounceFired")
    m.epgRefresh.observeField("fire", "onEpgRefreshFired")
    m.top.observeField("visible", "onSectionVisibilityChanged")
    m.sectionFocusCatcher = m.top.findNode("sectionFocusCatcher")
    m.sectionTitleLabel = m.top.findNode("sectionTitleLabel")
    m.sectionSubtitleLabel = m.top.findNode("sectionSubtitleLabel")
    m.sidebarHeaderLabel = m.top.findNode("sidebarHeaderLabel")
    m.itemsHeaderLabel = m.top.findNode("itemsHeaderLabel")
    m.itemsPageLabel = m.top.findNode("itemsPageLabel")
    m.detailTitleLabel = m.top.findNode("detailTitleLabel")
    m.detailBodyLabel = m.top.findNode("detailBodyLabel")

    m.backPillBorder = m.top.findNode("backPillBorder")
    m.backPillBg = m.top.findNode("backPillBg")
    m.backPillLabel = m.top.findNode("backPillLabel")

    m.searchPillBorder = m.top.findNode("searchPillBorder")
    m.searchPillBg = m.top.findNode("searchPillBg")
    m.searchPillLabel = m.top.findNode("searchPillLabel")

    m.posterGridContainer = m.top.findNode("posterGridContainer")
    m.channelGridContainer = m.top.findNode("channelGridContainer")

    m.catSlots = [
        m.top.findNode("catSlot0"),
        m.top.findNode("catSlot1"),
        m.top.findNode("catSlot2"),
        m.top.findNode("catSlot3"),
        m.top.findNode("catSlot4"),
        m.top.findNode("catSlot5"),
        m.top.findNode("catSlot6"),
        m.top.findNode("catSlot7"),
        m.top.findNode("catSlot8"),
        m.top.findNode("catSlot9"),
        m.top.findNode("catSlot10")
    ]

    m.posterSlots = [
        m.top.findNode("posterSlot0"),
        m.top.findNode("posterSlot1"),
        m.top.findNode("posterSlot2"),
        m.top.findNode("posterSlot3"),
        m.top.findNode("posterSlot4"),
        m.top.findNode("posterSlot5"),
        m.top.findNode("posterSlot6"),
        m.top.findNode("posterSlot7")
    ]

    m.itemSlots = [
        m.top.findNode("itemSlot0"),
        m.top.findNode("itemSlot1"),
        m.top.findNode("itemSlot2"),
        m.top.findNode("itemSlot3"),
        m.top.findNode("itemSlot4"),
        m.top.findNode("itemSlot5"),
        m.top.findNode("itemSlot6"),
        m.top.findNode("itemSlot7")
    ]

    m.focusZone = "sidebar"
    m.topPillIndex = 0
    m.catIndex = 0
    m.catOffset = 0
    m.activeFilterCatObj = { id: "all", name: "Todos", categoryId: "all", categoryName: "Todos" }
    m.gridRow = 0
    m.gridCol = 0
    m.itemPage = 0
    m.usePosterGrid = false
    m.gridColsCount = 2
    m.gridRowsCount = 4

    m.allCategories = []
    m.allItems = []
    m.filteredItems = []
    m.visibleItems = []
    m.favoriteItems = []
    m.sectionScope = ""
    m.currentSectionKey = "live"
    m.isLoadingCatalog = false
    m.isCategoryLoading = false
    m.categoryLoadFailed = false
    m.catalogError = ""

    m.top.observeField("focusedChild", "onTopFocusChanged")
end sub

sub onTopFocusChanged()
    if m.top.hasFocus() and m.sectionFocusCatcher <> invalid then
        m.sectionFocusCatcher.setFocus(true)
    end if
end sub

function isPosterModeSection() as boolean
    if m.paged = true then
        if m.currentSectionKey = "favorites" and SafeToString(m.activeFilterCatObj.id, "all") = "Canais" then return false
        return (m.currentSectionKey = "movies" or m.currentSectionKey = "series" or m.currentSectionKey = "favorites")
    end if
    if m.currentSectionKey = "favorites" and m.filteredItems.Count() > 0 then
        if NormalizeMediaTypeKey(SafeToString(m.filteredItems[0].itemType, "live")) = "live" then return false
    end if
    if m.currentSectionKey = "movies" or m.currentSectionKey = "series" or m.currentSectionKey = "favorites" then
        if m.filteredItems.Count() > 0 then
            firstType = SafeToString(m.filteredItems[0].itemType, "")
            if firstType = "action_retry" or firstType = "action_add_m3u" or firstType = "action_select_m3u" then
                return false
            end if
        end if
        return true
    end if
    return false
end function

sub syncGridModeDimensions()
    m.usePosterGrid = isPosterModeSection()
    if m.usePosterGrid then
        m.gridColsCount = 4
        m.gridRowsCount = 1
    else
        m.gridColsCount = 2
        m.gridRowsCount = 4
    end if
    isLive = (m.currentSectionKey = "live")
    if isLive then
        m.gridColsCount = 1
        m.gridRowsCount = 8
    end if
    if m.top.figmaEnabled = true and m.usePosterGrid then
        m.gridColsCount=4:m.gridRowsCount=2
        if m.currentSectionKey="favorites" then m.gridColsCount=4
    end if
    m.livePreviewGroup.visible = isLive
    for i = 0 to 7
        if isLive then
            m.itemSlots[i].translation = [0, 44 + i * 82]
            m.itemSlots[i].cardWidth = 620
            m.itemSlots[i].cardHeight = 76
        else
            m.itemSlots[i].translation = [(i mod 2) * 716, 44 + Int(i / 2) * 164]
            m.itemSlots[i].cardWidth = 684
            m.itemSlots[i].cardHeight = 148
        end if
    end for
    m.posterGridContainer.visible = m.usePosterGrid
    m.channelGridContainer.visible = (not m.usePosterGrid)
    UiSectionLayout()
end sub

sub onFavoritesChanged()
    if m.paged = true then return
    if m.top.favoriteItems <> invalid and type(m.top.favoriteItems) = "roArray" then
        m.favoriteItems = m.top.favoriteItems
    else
        m.favoriteItems = []
    end if

    if m.allCategories = invalid or m.allCategories.Count() = 0 then return

    if m.currentSectionKey = "favorites" then
        m.allItems = []
        for each favIt in m.favoriteItems
            m.allItems.Push(favIt)
        end for
        m.sectionSubtitleLabel.text = m.allItems.Count().ToStr() + " favorito(s) salvo(s) nesta lista"
        recomputeFilteredItems(false)
        syncGridModeDimensions()
        clampGridFocusAfterChange()
        renderGrid()
        updateVisualFocus()
    else
        curCatId = LCase(SafeToString(m.activeFilterCatObj.id, "all"))
        if curCatId = "favorites" then
            recomputeFilteredItems(false)
            syncGridModeDimensions()
            clampGridFocusAfterChange()
        end if
        renderGrid()
        updateVisualFocus()
    end if
end sub

sub clampGridFocusAfterChange()
    totalFiltered = m.filteredItems.Count()
    if m.paged = true then totalFiltered = m.totalItems
    if totalFiltered = 0 then
        if m.focusZone = "grid" then
            m.focusZone = "sidebar"
        end if
        m.gridRow = 0
        m.gridCol = 0
        m.itemPage = 0
        return
    end if

    pageSize = SectionPageSize()
    totalPages = Int((totalFiltered + pageSize - 1) / pageSize)
    if m.itemPage >= totalPages then m.itemPage = totalPages - 1
    if m.itemPage < 0 then m.itemPage = 0

    startIdx = m.itemPage * pageSize
    remCount = totalFiltered - startIdx
    if remCount > pageSize then remCount = pageSize

    curSlot = (m.gridRow * m.gridColsCount) + m.gridCol
    if curSlot >= remCount then
        lastSlot = remCount - 1
        if lastSlot < 0 then lastSlot = 0
        m.gridRow = Int(lastSlot / m.gridColsCount)
        m.gridCol = lastSlot mod m.gridColsCount
    end if
end sub

function buildDefaultRealCategories(secKey as string) as object
    if secKey = "favorites" then
        return [
            { id: "all", name: "Todos", categoryId: "all", categoryName: "Todos" },
            { id: "Canais", name: "Canais", categoryId: "Canais", categoryName: "Canais" },
            { id: "Filmes", name: "Filmes", categoryId: "Filmes", categoryName: "Filmes" },
            { id: "Séries", name: "Séries", categoryId: "Séries", categoryName: "Séries" }
        ]
    else if secKey = "movies" then
        return [
            { id: "all", name: "Todos os Filmes", categoryId: "all", categoryName: "Todos os Filmes" },
            { id: "favorites", name: "Favoritos", categoryId: "favorites", categoryName: "Favoritos" }
        ]
    else if secKey = "series" then
        return [
            { id: "all", name: "Todas as Séries", categoryId: "all", categoryName: "Todas as Séries" },
            { id: "favorites", name: "Favoritos", categoryId: "favorites", categoryName: "Favoritos" }
        ]
    else if secKey = "playlists" then
        return [
            { id: "all", name: "Minha Lista & Fontes", categoryId: "all", categoryName: "Minha Lista & Fontes" }
        ]
    end if
    return [
        { id: "all", name: "Todos os Canais", categoryId: "all", categoryName: "Todos os Canais" },
        { id: "favorites", name: "Favoritos", categoryId: "favorites", categoryName: "Favoritos" }
    ]
end function

sub onSectionDataChanged()
    data = m.top.sectionData
    if data = invalid then return
    if data.paged = true then
        applyPagedSectionData(data)
        return
    end if
    m.paged = false

    secKey = SafeToString(data.section, "live")
    preservePosition = (m.currentSectionKey = secKey and m.sectionScope = SafeToString(data.scopeKey, ""))
    previousCatId = SafeToString(m.activeFilterCatObj.id, "all")
    m.sectionScope = SafeToString(data.scopeKey, "")
    m.currentSectionKey = secKey
    m.isLoadingCatalog = (data.isLoading = true)
    m.catalogError = SafeToString(data.errorMessage, "")

    m.sectionTitleLabel.text = SafeToString(data.title, "Catálogo")
    m.sectionSubtitleLabel.text = SafeToString(data.subtitle, "")

    m.allCategories = []
    if data.categories <> invalid and data.categories.Count() > 0 then
        for each c in data.categories
            if Type(c) = "roAssociativeArray" then
                cId = SafeToString(c.categoryId, SafeToString(c.id, "all"))
                cName = SafeToString(c.categoryName, SafeToString(c.name, "Categoria"))
                m.allCategories.Push({ id: cId, name: cName, categoryId: cId, categoryName: cName })
            else
                cStr = c.ToStr()
                m.allCategories.Push({ id: cStr, name: cStr, categoryId: cStr, categoryName: cStr })
            end if
        end for
    else
        m.allCategories = buildDefaultRealCategories(secKey)
    end if

    m.allItems = []
    if data.items <> invalid and data.items.Count() > 0 then
        for each it in data.items
            m.allItems.Push(it)
        end for
    else if m.catalogError <> "" and not m.isLoadingCatalog and secKey <> "favorites" then
        m.allItems.Push({
            id: "action_retry_load",
            itemType: "action_retry",
            contentType: "action_retry",
            title: "Tentar Carregar Lista Novamente",
            subtitle: SanitizeErrorMessage(m.catalogError),
            badge: "REPETIR"
        })
        m.allItems.Push({
            id: "m3u_add",
            itemType: "action_add_m3u",
            contentType: "action_add_m3u",
            title: "Revisar Fonte da Lista em Configurações",
            subtitle: "Abrir gerenciador de URL M3U ou servidor Xtream",
            badge: "FONTE"
        })
    end if

    if not preservePosition then
        m.catIndex = 0
        m.catOffset = 0
        m.itemPage = 0
        m.gridRow = 0
        m.gridCol = 0
        m.focusZone = "sidebar"
        if m.allItems.Count() > 0 then m.focusZone = "grid"
    end if
    if m.allCategories.Count() > 0 then
        m.activeFilterCatObj = m.allCategories[0]
        if preservePosition then
            for i = 0 to m.allCategories.Count() - 1
                if m.allCategories[i].id = previousCatId then
                    m.catIndex = i
                    m.activeFilterCatObj = m.allCategories[i]
                end if
            end for
        end if
    end if
    recomputeFilteredItems(false)
    syncGridModeDimensions()
    clampGridFocusAfterChange()

    renderSidebar()
    renderGrid()
    updateVisualFocus()
end sub

sub onCategoryContentChanged()
    if m.paged = true then return
    content = m.top.categoryContent
    if content = invalid then return

    catId = SafeToString(content.categoryId, "")
    activeId = SafeToString(m.activeFilterCatObj.categoryId, SafeToString(m.activeFilterCatObj.id, "all"))

    if catId <> "" and catId <> activeId and activeId <> "all" then return

    catName = SanitizeCategoryDisplayName(SafeToString(m.activeFilterCatObj.categoryName, SafeToString(m.activeFilterCatObj.name, "Categoria")))

    if content.isLoading = true then
        m.itemsHeaderLabel.text = "Sincronizando " + catName + "..."
        m.filteredItems = []
        renderGrid()
        return
    end if

    if content.errorMessage <> invalid and content.errorMessage <> "" then
        m.itemsHeaderLabel.text = "Falha ao carregar " + catName
        m.filteredItems = [
            {
                id: "action_retry_load",
                itemType: "action_retry",
                contentType: "action_retry",
                categoryId: catId,
                title: "Tentar Carregar Novamente",
                subtitle: SanitizeErrorMessage(content.errorMessage),
                badge: "REPETIR"
            }
        ]
        m.itemPage = 0
        renderGrid()
        updateVisualFocus()
        return
    end if

    items = []
    if content.items <> invalid and type(content.items) = "roArray" then
        items = CatalogVisibleItems(content.items, m.allCategories)
    end if

    m.filteredItems = items
    m.itemPage = 0
    m.gridRow = 0
    m.gridCol = 0

    m.itemsHeaderLabel.text = catName + " (" + items.Count().ToStr() + " itens disponíveis)"

    if m.filteredItems.Count() > 0 then
        m.focusZone = "grid"
    else
        m.focusZone = "sidebar"
    end if

    renderGrid()
    updateVisualFocus()
end sub

sub renderSidebar()
    totalCats = m.allCategories.Count()
    m.sidebarHeaderLabel.text = "CATEGORIAS (" + totalCats.ToStr() + ")"

    activeId = SafeToString(m.activeFilterCatObj.id, "all")
    for i = 0 to m.catSlots.Count()-1
        slot = m.catSlots[i]
        catIdx = m.catOffset + i
        if catIdx < totalCats and i < SectionCategoryCapacity() then
            cObj = m.allCategories[catIdx]
            cId = SafeToString(cObj.categoryId, SafeToString(cObj.id, ""))
            slot.visible = true
            slot.iconUri = ""
            slot.titleText = SanitizeCategoryDisplayName(SafeToString(cObj.categoryName, SafeToString(cObj.name, "Categoria")))
            if cId = activeId then
                slot.subtitleText = "● Categoria selecionada"
                slot.accentColor = "0x00E676FF"
            else
                slot.subtitleText = "Pressione OK para filtrar"
                slot.accentColor = "0xEB040BFF"
            end if
            if m.top.figmaEnabled=true then
                slot.subtitleText=""
                slot.isSelected=(cId=activeId)
            end if
            slot.badgeText = ""
        else
            slot.visible = false
        end if
    end for
end sub

sub renderGrid()
    if m.paged = true and not m.applyingPage then
        requestCurrentPage()
        return
    end if
    timer = PerfStart()
    syncGridModeDimensions()
    totalItems = m.filteredItems.Count()
    if m.paged = true then totalItems = m.totalItems
    pageSize = SectionPageSize()
    totalPages = Int((totalItems + pageSize - 1) / pageSize)
    if totalPages < 1 then totalPages = 1
    if m.itemPage >= totalPages then m.itemPage = totalPages - 1
    if m.itemPage < 0 then m.itemPage = 0

    m.itemsPageLabel.text = "Página " + (m.itemPage + 1).ToStr() + " de " + totalPages.ToStr() + " (" + totalItems.ToStr() + " itens)"
    m.visibleItems = []

    startIndex = m.itemPage * pageSize
    for i = 0 to 7
        pSlot = m.posterSlots[i]
        cSlot = m.itemSlots[i]
        idx = startIndex + i
        if m.paged = true then idx = i

        if i < pageSize and idx < m.filteredItems.Count() then
            it = m.filteredItems[idx]
            m.visibleItems.Push(it)

            itemTitle = SafeToString(it.title, SafeToString(it.name, "Sem título"))
            if m.currentSectionKey = "live" then
                chFallback = "Canal"
                if SafeToString(it.id, "") <> "" then chFallback = "Canal #" + SafeToString(it.id, "")
                itemTitle = SanitizeCategoryDisplayName(SafeToString(it.title, SafeToString(it.name, chFallback)), chFallback)
            end if
            itemIcon = SafeToString(it.iconUrl, SafeToString(it.stream_icon, SafeToString(it.cover, "")))
            itemSub = SanitizeCategoryDisplayName(SafeToString(it.subtitle, SafeToString(it.groupTitle, "Catálogo JessFlix")), "Catálogo JessFlix")
            rawType = SafeToString(it.itemType, SafeToString(it.contentType, "live"))
            normType = NormalizeMediaTypeKey(rawType)
            baseBadge = SafeToString(it.badge, "")
            if baseBadge = "" then
                if normType = "live" then
                    baseBadge = "AO VIVO"
                else if normType = "series" then
                    baseBadge = "SÉRIE"
                else
                    baseBadge = "FILME"
                end if
            end if
            if m.paged = true then
                isFav = (m.pageFavoriteIds[normType + ":" + SafeToString(it.id, "")] = true)
            else
                isFav = IsItemInFavoritesList(m.favoriteItems, normType, SafeToString(it.id, ""))
            end if

            if m.usePosterGrid then
                pSlot.visible = true
                cSlot.visible = false
                cSlot.iconUri = ""
                pSlot.titleText = itemTitle
                pSlot.iconUri = itemIcon
                pSlot.metaText = SafeToString(it.year, SafeToString(it.releaseDate,""))
                if it.progressRatio<>invalid then pSlot.progressRatio=it.progressRatio
                pSlot.badgeText = baseBadge
                if isFav then
                    pSlot.ratingText = "FAV"
                else
                    pSlot.ratingText = SafeToString(it.rating, "")
                end if
            else
                cSlot.visible = true
                pSlot.visible = false
                pSlot.iconUri = ""
                cSlot.titleText = itemTitle
                cSlot.iconUri = itemIcon
                cSlot.subtitleText = itemSub
                if m.currentSectionKey = "live" then
                    cSlot.subtitleText = ""
                    number=(m.itemPage*SectionPageSize()+i+1).ToStr()
                    if Len(number)<3 then number=Right("000"+number,3)
                    cSlot.itemNumber=number
                end if
                if isFav then
                    cSlot.badgeText = "FAV - " + baseBadge
                    cSlot.accentColor = "0x00E676FF"
                else
                    cSlot.badgeText = baseBadge
                    cSlot.accentColor = "0xEB040BFF"
                end if
            end if
        else
            pSlot.visible = false
            pSlot.iconUri = ""
            cSlot.visible = false
            cSlot.iconUri = ""
        end if
    end for

    if totalItems = 0 then
        if m.isCategoryLoading = true then
            m.detailTitleLabel.text = "Carregando categoria..."
            m.detailBodyLabel.text = "Aguarde o carregamento dos títulos desta categoria."
        else if m.categoryLoadFailed = true then
            m.detailTitleLabel.text = "Não foi possível carregar esta categoria."
            m.detailBodyLabel.text = "Selecione a categoria à esquerda e pressione OK para tentar novamente."
        else if m.isLoadingCatalog then
            m.detailTitleLabel.text = "Sincronizando conteúdos da sua lista..."
            m.detailBodyLabel.text = "Aguarde alguns instantes enquanto os canais, filmes e séries são organizados."
        else if m.currentSectionKey = "favorites" then
            m.detailTitleLabel.text = "Nenhum favorito salvo nesta categoria"
            if m.top.figmaEnabled=true then m.detailTitleLabel.text="Sua lista está vazia."
            m.detailBodyLabel.text = "Para favoritar qualquer canal, filme ou série, destaque o item e pressione [*] no controle remoto Roku."
        else if m.catalogError <> "" then
            m.detailTitleLabel.text = "Falha ao carregar lista"
            m.detailBodyLabel.text = SanitizeErrorMessage(m.catalogError)
        else
            m.detailTitleLabel.text = "Nenhum item encontrado nesta categoria"
            m.detailBodyLabel.text = "Selecione outra categoria à esquerda ou configure/atualize sua lista em Configurações."
        end if
        if m.detailTitleLabel <> invalid then m.detailTitleLabel.visible = true
        if m.detailBodyLabel <> invalid then m.detailBodyLabel.visible = true
    else
        if m.detailTitleLabel <> invalid then m.detailTitleLabel.visible = false
        if m.detailBodyLabel <> invalid then m.detailBodyLabel.visible = false
    end if
    if m.top.figmaEnabled=true then print "[JESSFLIX_LOG][UI_GRID_PUBLISHED] section="+m.currentSectionKey+" count="+m.visibleItems.Count().ToStr()
    PerfEnd("PERF_PAGE_RENDER", timer)
end sub

sub recomputeFilteredItems(resetPagination = true as boolean)
    if m.paged = true then
        if resetPagination then
            m.itemPage = 0
            m.gridRow = 0
            m.gridCol = 0
        end if
        return
    end if
    catObj = m.activeFilterCatObj
    if catObj = invalid then
        m.filteredItems = m.allItems
        return
    end if

    catName = SafeToString(catObj.categoryName, SafeToString(catObj.name, "Todos"))
    catId = SafeToString(catObj.categoryId, SafeToString(catObj.id, "all"))
    lowerName = LCase(catName)
    lowerId = LCase(catId)

    if lowerId = "all" then
        m.filteredItems = m.allItems
    else if lowerId = "favorites" or (m.currentSectionKey <> "favorites" and Instr(1, lowerName, "favorito") > 0) then
        favFiltered = []
        for each it in m.allItems
            itId = SafeToString(it.id, "")
            itType = NormalizeMediaTypeKey(SafeToString(it.itemType, SafeToString(it.contentType, "live")))
            if IsItemInFavoritesList(m.favoriteItems, itType, itId) then
                favFiltered.Push(it)
            end if
        end for
        m.filteredItems = favFiltered
    else if m.currentSectionKey = "favorites" then
        favByType = []
        for each it in m.allItems
            normT = NormalizeMediaTypeKey(SafeToString(it.itemType, SafeToString(it.contentType, "live")))
            if Instr(1, lowerName, "canais") > 0 and normT = "live" then
                favByType.Push(it)
            else if Instr(1, lowerName, "filmes") > 0 and normT = "movie" then
                favByType.Push(it)
            else if (Instr(1, lowerName, "séries") > 0 or Instr(1, lowerName, "series") > 0) and normT = "series" then
                favByType.Push(it)
            end if
        end for
        m.filteredItems = favByType
    else
        filtered = []
        for each it in m.allItems
            itCatId = SafeToString(it.categoryId, "")
            itGrp = LCase(SafeToString(it.groupTitle, SafeToString(it.group, "")))
            if (itCatId <> "" and (itCatId = catId or LCase(itCatId) = lowerName)) or (itGrp <> "" and itGrp = lowerName) then
                filtered.Push(it)
            end if
        end for
        m.filteredItems = filtered
    end if

    m.itemsHeaderLabel.text = SanitizeCategoryDisplayName(catName, "Todos") + " (" + m.filteredItems.Count().ToStr() + ")"
    if resetPagination then
        m.itemPage = 0
        m.gridRow = 0
        m.gridCol = 0
    end if
end sub

sub applyCategoryFilter(catObj as object)
    if catObj = invalid then return
    if m.paged=true and m.currentSectionKey<>"live" then
        m.categorySelectionSerial=SafeToInt(m.categorySelectionSerial,0)+1
        m.top.categorySelected={section:m.currentSectionKey,categoryId:SafeToString(catObj.categoryId,SafeToString(catObj.id,"all")),categoryName:SafeToString(catObj.categoryName,SafeToString(catObj.name,"Categoria")),selectionId:m.categorySelectionSerial}
        return
    end if
    m.categoryExplicit = true
    m.allowGlobal = false
    timer = PerfStart()
    m.activeFilterCatObj = catObj
    recomputeFilteredItems(true)
    syncGridModeDimensions()
    renderSidebar()
    renderGrid()
    updateVisualFocus()

    catName = SafeToString(catObj.categoryName, SafeToString(catObj.name, "Todas"))
    catId = SafeToString(catObj.categoryId, SafeToString(catObj.id, "all"))
    PerfEnd("PERF_CATEGORY_CHANGE", timer)
    m.top.categorySelected = {
        section: m.currentSectionKey,
        categoryId: catId,
        categoryName: catName
    }
end sub

sub updateVisualFocus()
    if m.top.figmaEnabled=true then m.top.findNode("btnSearch").isFocused=(m.focusZone="top" and m.topPillIndex=1 and m.top.sidebarFocused<>true)
    if m.focusZone = "top" and m.topPillIndex = 0 then
        m.backPillBorder.color = "0xEB040BFF"
        m.backPillBg.color = "0x18314CFF"
        m.backPillLabel.color = "0xFFFFFFFF"
    else
        m.backPillBorder.color = "0x121214FF"
        m.backPillBg.color = "0x121214FF"
        m.backPillLabel.color = "0xF7F7FAFF"
    end if

    if m.focusZone = "top" and m.topPillIndex = 1 then
        m.searchPillBorder.color = "0xEB040BFF"
        m.searchPillBg.color = "0x18314CFF"
        m.searchPillLabel.color = "0xFFFFFFFF"
    else
        m.searchPillBorder.color = "0x121214FF"
        m.searchPillBg.color = "0x121214FF"
        m.searchPillLabel.color = "0xEB040BFF"
    end if

    for i = 0 to m.catSlots.Count()-1
        slotIdx = m.catOffset + i
        m.catSlots[i].isFocused = (m.focusZone = "sidebar" and m.catIndex = slotIdx and m.top.sidebarFocused<>true)
    end for

    activeGridIndex = (m.gridRow * m.gridColsCount) + m.gridCol
    for i = 0 to 7
        isFoc = (m.focusZone = "grid" and activeGridIndex = i and i < m.visibleItems.Count() and m.top.sidebarFocused<>true)
        m.posterSlots[i].isFocused = (m.usePosterGrid and isFoc)
        m.itemSlots[i].isFocused = ((not m.usePosterGrid) and isFoc)

        if isFoc then
            it = m.visibleItems[i]
            if m.currentSectionKey = "live" then scheduleLiveSelection(it)
            tStr = SafeToString(it.title, "Sem título")
            bStr = SafeToString(it.badge, "")
            if bStr <> "" then
                m.detailTitleLabel.text = tStr + "  [" + bStr + "]"
            else
                m.detailTitleLabel.text = tStr
            end if

            if it.plot <> invalid and it.plot <> "" then
                m.detailBodyLabel.text = it.plot
            else
                subInfo = SafeToString(it.subtitle, SafeToString(it.groupTitle, "Catálogo JessFlix"))
                m.detailBodyLabel.text = subInfo + "  •  [OK] Abrir   [*] Alternar Favorito"
            end if
        end if
    end for
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    LogNavKey("section", key)
    if UiSectionKey(key) then return true

    if key = "back" then
        m.top.navigateBack = true
        return true
    end if

    if key = "options" and m.focusZone <> "grid" then
        return true ' Consome a tecla options fora do grid para que não vaze ao MainScene
    end if

    if m.focusZone = "top" then
        if key = "left" then
            m.topPillIndex = 0
            updateVisualFocus()
            return true
        else if key = "right" then
            m.topPillIndex = 1
            updateVisualFocus()
            return true
        else if key = "down" then
            if m.visibleItems.Count() > 0 and m.topPillIndex = 1 then
                m.focusZone = "grid"
            else
                m.focusZone = "sidebar"
            end if
            updateVisualFocus()
            return true
        else if key = "OK" then
            if m.topPillIndex = 0 then
                m.top.navigateBack = true
            else
                m.top.selectedItem = {
                    id: "action_open_search",
                    itemType: "action_open_search",
                    contentType: "action_open_search"
                }
            end if
            return true
        end if
        return true
    else if m.focusZone = "sidebar" then
        totalCats = m.allCategories.Count()
        if key = "up" then
            if m.catIndex > 0 then
                m.catIndex = m.catIndex - 1
                if m.catIndex < m.catOffset then
                    m.catOffset = m.catIndex
                    renderSidebar()
                end if
            else
                m.focusZone = "top"
                m.topPillIndex = 0
            end if
            updateVisualFocus()
            return true
        else if key = "down" then
            if m.catIndex + 1 < totalCats then
                m.catIndex = m.catIndex + 1
                if m.catIndex >= m.catOffset + SectionCategoryCapacity() then
                    m.catOffset = m.catIndex - SectionCategoryCapacity()+1
                    renderSidebar()
                end if
                updateVisualFocus()
            end if
            return true
        else if key = "right" then
            if m.visibleItems.Count() > 0 then
                m.focusZone = "grid"
                m.gridCol = 0
                clampGridFocusAfterChange()
                updateVisualFocus()
            end if
            return true
        else if key = "OK" or key = "play" then
            if m.catIndex < totalCats then
                applyCategoryFilter(m.allCategories[m.catIndex])
                if m.paged <> true or m.currentSectionKey = "live" then
                    if m.visibleItems.Count() > 0 then
                        m.focusZone = "grid"
                        updateVisualFocus()
                    end if
                end if
            end if
            return true
        end if
    else if m.focusZone = "grid" then
        visCount = m.visibleItems.Count()
        totalItems = m.filteredItems.Count()
        if m.paged = true then totalItems = m.totalItems
        pageSize = SectionPageSize()
        totalPages = Int((totalItems + pageSize - 1) / pageSize)
        if totalPages < 1 then totalPages = 1

        if key = "left" then
            if m.gridCol > 0 then
                m.gridCol = m.gridCol - 1
            else
                m.focusZone = "sidebar"
            end if
            updateVisualFocus()
            return true
        else if key = "right" then
            nextIdx = (m.gridRow * m.gridColsCount) + m.gridCol + 1
            if (m.gridCol + 1) < m.gridColsCount and nextIdx < visCount then
                m.gridCol = m.gridCol + 1
                updateVisualFocus()
            end if
            return true
        else if key = "up" then
            if m.gridRow > 0 then
                m.gridRow = m.gridRow - 1
                updateVisualFocus()
            else if m.itemPage > 0 then
                m.itemPage = m.itemPage - 1
                m.gridRow = m.gridRowsCount - 1
                renderGrid()
                clampGridFocusAfterChange()
                updateVisualFocus()
            else
                m.focusZone = "top"
                m.topPillIndex = 1
                updateVisualFocus()
            end if
            return true
        else if key = "down" then
            nextRowIdx = ((m.gridRow + 1) * m.gridColsCount) + m.gridCol
            if (m.gridRow + 1) < m.gridRowsCount and nextRowIdx < visCount then
                m.gridRow = m.gridRow + 1
                updateVisualFocus()
            else if (m.gridRow + 1) < m.gridRowsCount and ((m.gridRow + 1) * m.gridColsCount) < visCount then
                m.gridRow = m.gridRow + 1
                m.gridCol = (visCount - 1) mod m.gridColsCount
                updateVisualFocus()
            else if m.itemPage + 1 < totalPages then
                m.itemPage = m.itemPage + 1
                m.gridRow = 0
                renderGrid()
                clampGridFocusAfterChange()
                updateVisualFocus()
            end if
            return true
        else if key = "fastforward" then
            if m.itemPage + 1 < totalPages then
                m.itemPage = m.itemPage + 1
                m.gridRow = 0
                m.gridCol = 0
                renderGrid()
                updateVisualFocus()
            end if
            return true
        else if key = "rewind" then
            if m.itemPage > 0 then
                m.itemPage = m.itemPage - 1
                m.gridRow = 0
                m.gridCol = 0
                renderGrid()
                updateVisualFocus()
            end if
            return true
        else if key = "options" then
            idx = (m.gridRow * m.gridColsCount) + m.gridCol
            if idx < visCount then
                selected = m.visibleItems[idx]
                rawT = SafeToString(selected.itemType, SafeToString(selected.contentType, "live"))
                if rawT <> "action_add_m3u" and rawT <> "action_retry" and rawT <> "action_select_m3u" then
                    m.top.favoriteAction = selected
                    ' Feedback visual imediato no card focado
                    favKey = NormalizeMediaTypeKey(rawT) + ":" + SafeToString(selected.id, "")
                    wasFav = (m.pageFavoriteIds[favKey] = true)
                    m.pageFavoriteIds[favKey] = not wasFav
                    renderGrid()
                    updateVisualFocus()
                end if
            end if
            return true
        else if key = "play" then
            if m.currentSectionKey = "live" and m.livePreviewItemId <> "" and m.livePreviewState <> "stopped" then
                m.top.expandPreviewRequest = { id: m.livePreviewItemId, item: m.liveFocusedItem }
                return true
            end if
            idx = (m.gridRow * m.gridColsCount) + m.gridCol
            if idx < visCount then
                m.top.selectedItem = m.visibleItems[idx]
            end if
            return true
        else if key = "OK" then
            idx = (m.gridRow * m.gridColsCount) + m.gridCol
            if idx < visCount then
                m.top.selectedItem = m.visibleItems[idx]
            end if
            return true
        end if
    end if

    return false
end function

sub restoreFocus()
    if not m.top.visible or m.sectionFocusCatcher = invalid then return
    m.sectionFocusCatcher.setFocus(true)
    if m.currentSectionKey="favorites" and m.focusZone="sidebar" then m.preserveFilterFocus=true
    if m.focusZone = "epg" then
        m.focusZone = "grid"
        m.top.previewFocused = false
        epgTitleNode = m.top.findNode("epgTitle")
        if epgTitleNode <> invalid then epgTitleNode.color = "0xFAFAFFFF"
    end if
    updateVisualFocus()
    if m.paged = true then requestCurrentPage()
    if m.currentSectionKey = "live" and m.liveFocusedItem <> invalid then
        m.epgDebounce.control = "stop"
        m.epgDebounce.control = "start"
        m.epgRefresh.control = "stop"
        m.epgRefresh.control = "start"
    end if
end sub

sub suspendPreview()
    m.top.previewFocused = false
    if m.focusZone = "epg" then m.focusZone = "grid"
    epgTitleNode = m.top.findNode("epgTitle")
    if epgTitleNode <> invalid then epgTitleNode.color = "0xFAFAFFFF"
    if type(m.posterSlots) = "roArray" then
    for each slot in m.posterSlots
        slot.iconUri = ""
    end for
    end if
    if type(m.itemSlots) = "roArray" then
    for each slot in m.itemSlots
        slot.iconUri = ""
    end for
    end if
    m.epgDebounce.control = "stop"
    m.epgRefresh.control = "stop"
end sub

sub onSectionVisibilityChanged()
    if m.top.visible=false then
        for each card in m.posterSlots
            card.iconUri=""
        end for
        for each card in m.itemSlots
            card.iconUri=""
        end for
    end if
    if not m.top.visible then suspendPreview()
end sub

sub scheduleLiveSelection(item as object)
    nextId = SafeToString(item.id, "")
    if nextId = m.top.focusedLiveId and m.liveEpgState <> "idle" then return
    m.liveFocusedItem = item
    chName = SanitizeCategoryDisplayName(SafeToString(item.title, SafeToString(item.name, "Canal #" + nextId)), "Canal")
    if m.top.figmaEnabled=true then m.top.findNode("liveChannelName").text=chName
    LogFocusChanged("live", nextId)
    m.top.focusedLiveId = nextId
    m.liveEpgEntries = []
    m.liveEpgState = "loading"
    renderLiveEpg()
    m.top.findNode("previewStateLabel").text = "OK: abrir canal selecionado na prévia"
    m.epgDebounce.control = "stop"
    if m.top.visible then
        m.epgDebounce.control = "start"
        m.epgRefresh.control = "start"
    end if
end sub

sub onEpgDebounceFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=SectionPreviewScreen callback=onEpgDebounceFired"
    if m.top.visible and m.currentSectionKey = "live" and m.liveFocusedItem <> invalid then
        m.top.liveFocusRequest = {item: m.liveFocusedItem, refreshOnly: true}
    end if
end sub

sub onEpgRefreshFired()
    if not m.top.visible or m.currentSectionKey <> "live" then return
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=SectionPreviewScreen callback=onEpgRefreshFired"
    renderLiveEpg()
    nowSecs = CreateObject("roDateTime").AsSeconds()
    if m.top.visible and m.currentSectionKey = "live" and m.liveFocusedItem <> invalid then
        if not EpgHasCurrentOrUpcoming(m.liveEpgEntries, nowSecs) then
            m.top.liveFocusRequest = {item: m.liveFocusedItem, refreshOnly: true}
        end if
    end if
end sub

sub onEpgDataChanged()
    if m.top.visible = false then return
    timer = PerfStart()
    data = m.top.epgData
    if data = invalid then return
    if SafeToString(data.id, "") <> m.top.focusedLiveId then return
    m.liveEpgEntries = []
    if data.epg <> invalid then m.liveEpgEntries = data.epg
    if m.liveEpgEntries.Count() > 0 then
        m.liveEpgState = "ready"
    else
        m.liveEpgState = "empty"
    end if
    renderLiveEpg()
    PerfEnd("PERF_EPG_UPDATE", timer)
end sub

sub renderLiveEpg()
    UiEpgRows()
    if m.liveEpgEntries.Count() = 0 and m.liveEpgState = "loading" then
        m.top.findNode("epgCurrentLabel").text = "Carregando programação..."
        m.top.findNode("epgTimeLabel").text = ""
        m.top.findNode("epgNextLabel").text = ""
        m.top.findNode("epgTrack").visible = false
        m.top.findNode("epgProgress").visible = false
        return
    end if
    display = EpgPresentation(m.liveEpgEntries, CreateObject("roDateTime").AsSeconds())
    if m.liveEpgEntries.Count() = 0 and m.liveEpgState = "empty" then
        display.currentTitle = "Sem programação"
        display.timeText = ""
        display.nextTitle = ""
    end if
    m.top.findNode("epgCurrentLabel").text = display.currentTitle
    m.top.findNode("epgTimeLabel").text = display.timeText
    m.top.findNode("epgNextLabel").text = display.nextTitle
    m.top.findNode("epgTrack").visible = (display.progress >= 0)
    m.top.findNode("epgProgress").visible = (display.progress >= 0)
    if display.progress >= 0 then m.top.findNode("epgProgress").width = 720 * display.progress
end sub

sub onPreviewStatusChanged()
    if m.top.visible = false then return
    data = m.top.previewStatus
    if data = invalid then return
    m.livePreviewItemId = SafeToString(data.id, "")
    m.livePreviewState = SafeToString(data.state, "stopped")
    if data.title <> invalid and SafeToString(data.title, "") <> "" then
        m.livePreviewItemTitle = SafeToString(data.title, "")
    end if
    if SafeToString(data.id, "") <> m.top.focusedLiveId then
        if m.livePreviewState <> "stopped" and m.livePreviewItemTitle <> "" then
            m.top.findNode("previewStateLabel").text = "Prévia: " + m.livePreviewItemTitle + " • [Play] ou [▶→OK] Tela cheia"
        else
            m.top.findNode("previewStateLabel").text = "Prévia em outro canal • OK para trocar"
        end if
        return
    end if
    labels = {playing: "AO VIVO • OK ou ▶ para tela cheia", buffering: "Carregando prévia...", error: "Prévia indisponível • OK para tentar novamente", stopped: "Prévia encerrada"}
    label = "Preparando prévia..."
    if labels.DoesExist(data.state) then label = labels[data.state]
    m.top.findNode("previewStateLabel").text = label
end sub

sub applyPagedSectionData(data as object)
    timer = PerfStart()
    same = (m.currentSectionKey = data.section and m.sectionScope = data.scopeKey)
    prevCatCount = 0
    if type(m.allCategories) = "roArray" then prevCatCount = m.allCategories.Count()
    prevCatOffset = SafeToInt(m.catOffset, 0)
    oldCategory = SafeToString(m.activeFilterCatObj.id, "all")
    if m.categoryExplicit <> true and data.defaultCategoryId <> invalid then oldCategory = data.defaultCategoryId
    m.paged = true
    m.currentSectionKey = data.section
    m.sectionScope = data.scopeKey
    m.isLoadingCatalog = data.isLoading
    m.catalogError = data.errorMessage
    m.sectionTitleLabel.text = data.title
    m.sectionSubtitleLabel.text = data.subtitle
    m.allCategories = []
    for each category in data.categories
        id = SafeToString(category.categoryId, SafeToString(category.id, "all"))
        name = SafeToString(category.categoryName, SafeToString(category.name, "Categoria"))
        m.allCategories.Push({id: id, name: name, categoryId: id, categoryName: name})
    end for
    if m.allCategories.Count() = 0 then m.allCategories = buildDefaultRealCategories(m.currentSectionKey)
    m.activeFilterCatObj = m.allCategories[0]
    if not same then
        m.isCategoryLoading = false
        m.categoryLoadFailed = false
        m.lastActivation = ""
        m.categoryExplicit = false
        m.allowGlobal = false
        m.liveFocusedItem = invalid
        m.liveEpgEntries = []
        m.liveEpgState = "idle"
        m.livePreviewItemId = ""
        m.livePreviewItemTitle = ""
        m.livePreviewState = "stopped"
        m.top.focusedLiveId = ""
        suspendPreview()
        for each slots in [m.posterSlots, m.itemSlots]
            for each slot in slots
                slot.visible = false
                slot.iconUri = ""
            end for
        end for
        m.catIndex = 0
        m.catOffset = 0
        m.itemPage = 0
        m.gridRow = 0
        m.gridCol = 0
        m.focusZone = "sidebar"
        if data.defaultCategoryId <> invalid then
            for i = 0 to m.allCategories.Count() - 1
                if m.allCategories[i].id = data.defaultCategoryId then
                    m.catIndex = i
                    m.activeFilterCatObj = m.allCategories[i]
                end if
            end for
        end if
        m.filteredItems = []
        m.visibleItems = []
    else
        m.catIndex = 0
        for i = 0 to m.allCategories.Count() - 1
            if m.allCategories[i].id = oldCategory then
                m.catIndex = i
                m.activeFilterCatObj = m.allCategories[i]
            end if
        end for
        if SafeToString(m.activeFilterCatObj.id, "all") <> oldCategory then
            m.categoryContext = SafeToInt(m.categoryContext, 0) + 1
        end if
    end if
    catCap = SectionCategoryCapacity()
    if same and m.catIndex >= prevCatOffset and m.catIndex < (prevCatOffset + catCap) then
        m.catOffset = prevCatOffset
    else
        m.catOffset = Int(m.catIndex / catCap) * catCap
    end if
    activeCatIdNow = SafeToString(m.activeFilterCatObj.id, "all")
    if not same or activeCatIdNow = "all" or (m.currentSectionKey <> "movies" and m.currentSectionKey <> "series") then
        m.totalItems = data.totalCount
    end if
    syncGridModeDimensions()
    renderSidebar()
    skipRedundantPage = (same and activeCatIdNow = oldCategory and m.allCategories.Count() = prevCatCount and type(m.visibleItems) = "roArray" and m.visibleItems.Count() > 0 and m.isCategoryLoading <> true)
    if not skipRedundantPage then requestCurrentPage()
    PerfEnd("PERF_SECTION_OPEN", timer)
end sub

sub requestCurrentPage()
    if m.paged <> true or not m.top.visible then return
    m.pageRequestId = m.pageRequestId + 1
    if m.currentSectionKey="movies" or m.currentSectionKey="series" then m.firstVisibleClock=PerfStart()
    m.top.pageRequest = {
        requestId: m.pageRequestId, categoryContext:SafeToInt(m.categoryContext,0), allowGlobal: m.allowGlobal = true, kind: m.currentSectionKey,
        categoryId: SafeToString(m.activeFilterCatObj.id, "all"),
        page: m.itemPage, pageSize: SectionPageSize()
    }
    m.allowGlobal = false
    CategoryTrace("CATEGORY_PAGE_REQUEST", m.currentSectionKey, SafeToString(m.activeFilterCatObj.id, "all"), -1, m.pageRequestId)
end sub

sub onPageResponse()
    data = m.top.pageResponse
    if data = invalid or not m.top.visible then return
    currentCategory = SafeToString(m.activeFilterCatObj.id, "all")
    matchesContext = true
    if data.kind <> invalid then matchesContext = data.kind = m.currentSectionKey
    if data.categoryId <> invalid then matchesContext = matchesContext and data.categoryId = currentCategory
    if data.navigationGeneration <> invalid then matchesContext = matchesContext and data.navigationGeneration = m.top.navigationGeneration
    if data.catalogGeneration <> invalid then matchesContext = matchesContext and data.catalogGeneration = m.top.catalogGeneration
    if data.categoryContext<>invalid then matchesContext=matchesContext and data.categoryContext=SafeToInt(m.categoryContext,0)
    if data.requestId <> m.pageRequestId or not matchesContext then
        CategoryTrace("CATEGORY_OLD_RESPONSE_IGNORED",m.currentSectionKey,currentCategory)
        CategoryTrace("CATEGORY_STALE_IGNORED", m.currentSectionKey, currentCategory, -1, SafeToInt(data.requestId, 0))
        print "[JESSFLIX_LOG][STALE_CALLBACK_IGNORED] source=section_page"
        return
    end if
    if m.currentSectionKey="favorites" and data.totalCount<>invalid then
        lastPage=Int((data.totalCount+SectionPageSize()-1)/SectionPageSize())-1
        if lastPage<0 then lastPage=0
        if data.page>lastPage then
            m.itemPage=lastPage
            requestCurrentPage()
            return
        end if
    end if
    m.isLoadingCatalog = (data.isLoading = true)
    m.isCategoryLoading = (data.isLoading = true)
    m.categoryLoadFailed = (data.categoryError = true)
    m.filteredItems = data.items
    m.totalItems = data.totalCount
    m.itemPage = data.page
    m.pageFavoriteIds = data.favoriteIds
    clampGridFocusAfterChange()
    if m.filteredItems.Count() > 0 and m.focusZone = "sidebar" and m.currentSectionKey<>"favorites" and m.preserveFilterFocus<>true and m.top.sidebarFocused<>true then m.focusZone = "grid"
    if m.filteredItems.Count() = 0 and m.focusZone = "grid" then m.focusZone = "sidebar"
    m.preserveFilterFocus=false
    m.itemsHeaderLabel.text = SanitizeCategoryDisplayName(SafeToString(m.activeFilterCatObj.name, "Itens"), "Itens") + " (" + m.totalItems.ToStr() + ")"
    clockNode = PerfStart()
    print "[CATEGORY][NODE_BUILD_BEGIN] kind=" + m.currentSectionKey + " category=" + currentCategory + " count=" + m.filteredItems.Count().ToStr()
    m.applyingPage = true
    renderGrid()
    m.applyingPage = false
    elapsedNode = clockNode.TotalMilliseconds()
    print "[CATEGORY][NODE_BUILD_END] kind=" + m.currentSectionKey + " category=" + currentCategory + " elapsedMs=" + elapsedNode.ToStr()
    if data.requiresSelection = true then
        m.itemsHeaderLabel.text = "Selecione uma categoria à esquerda."
        m.detailTitleLabel.text = "Escolha uma categoria"
        m.detailBodyLabel.text = "Filmes e séries são carregados por categoria para preservar a memória."
    else if data.categoryError = true then
        showCategoryError()
        CategoryTrace("CATEGORY_LOAD_FAILED", m.currentSectionKey, currentCategory, 0, m.pageRequestId)
    else if data.isLoading = true then
        showCategoryLoading()
    else if data.items.Count() = 0 then
        m.itemsHeaderLabel.text = SanitizeCategoryDisplayName(SafeToString(m.activeFilterCatObj.name, "Categoria"), "Categoria") + " (0 itens disponíveis)"
        m.detailTitleLabel.text = "Nenhum item encontrado nesta categoria."
        CategoryTrace("CATEGORY_EMPTY_CONFIRMED", m.currentSectionKey, currentCategory, 0, m.pageRequestId)
    end if
    if data.isLoading <> true and data.categoryError <> true and data.requiresSelection <> true then
        CategoryTrace("CATEGORY_PAGE_PUBLISHED", m.currentSectionKey, currentCategory, m.visibleItems.Count(), m.pageRequestId)
        CategoryTrace("CATEGORY_ITEMS_PUBLISHED", m.currentSectionKey, currentCategory, m.visibleItems.Count(), m.pageRequestId)
    end if
    totalCategoryMs = 0
    if m.categorySelectClock <> invalid then totalCategoryMs = m.categorySelectClock.TotalMilliseconds()
    print "[CATEGORY][PUBLISH] kind=" + m.currentSectionKey + " category=" + currentCategory + " totalElapsedMs=" + totalCategoryMs.ToStr() + " count=" + m.visibleItems.Count().ToStr()
    if m.visibleItems.Count()>0 then CategoryTrace("CATEGORY_VISIBLE",m.currentSectionKey,currentCategory,m.visibleItems.Count(),m.pageRequestId)
    if m.currentSectionKey = "live" then
        CategoryTrace("LIVE_PAGE_PUBLISHED", m.currentSectionKey, currentCategory, m.visibleItems.Count(), m.pageRequestId)
        if m.visibleItems.Count() > 0 and m.liveFocusedItem = invalid then
            scheduleLiveSelection(m.visibleItems[0])
        end if
    end if
    if m.visibleItems.Count()>0 and m.firstVisibleClock<>invalid then
        print "[JESSFLIX_LOG][CATEGORY_FIRST_VISIBLE_MS] ms="+m.firstVisibleClock.TotalMilliseconds().ToStr()
        m.firstVisibleClock=invalid
    end if
    updateVisualFocus()
    CategoryTrace("CATEGORY_FOCUS_RESTORED", m.currentSectionKey, currentCategory, m.visibleItems.Count(), m.pageRequestId)
end sub

sub showCategoryLoading()
    if not m.top.visible then return
    m.isCategoryLoading = true
    m.categoryLoadFailed = false
    m.itemsHeaderLabel.text = "Carregando categoria..."
    m.detailTitleLabel.text = "Carregando categoria..."
    m.detailBodyLabel.text = "Aguarde a página da categoria selecionada."
    m.detailTitleLabel.visible = true
    m.detailBodyLabel.visible = true
end sub

sub showCategoryError()
    if not m.top.visible then return
    m.isCategoryLoading = false
    m.categoryLoadFailed = true
    m.focusZone = "sidebar"
    m.itemsHeaderLabel.text = "Não foi possível carregar esta categoria. Pressione OK para tentar novamente."
    m.detailTitleLabel.text = "Não foi possível carregar esta categoria."
    m.detailBodyLabel.text = "Selecione a categoria à esquerda e pressione OK para tentar novamente."
    m.detailTitleLabel.visible = true
    m.detailBodyLabel.visible = true
    updateVisualFocus()
end sub

function activateSectionCategory(selection as object) as boolean
    if selection.section<>m.currentSectionKey then return false
    target=invalid
    for i=0 to m.allCategories.Count()-1
        candidate=m.allCategories[i]
        if SafeToString(candidate.id,"")=selection.categoryId then
            target=candidate:m.catIndex=i
            exit for
        end if
    end for
    if target=invalid then return false
    key=selection.section+":"+selection.categoryId+":"+SafeToInt(selection.selectionId,0).ToStr()
    if m.lastActivation=key and m.categoryLoadFailed<>true then return false
    m.lastActivation=key
    m.categorySelectClock = PerfStart()
    print "[CATEGORY][SELECT] kind=" + selection.section + " category=" + SafeToString(selection.categoryId, "all") + " reqId=" + SafeToInt(selection.selectionId, 0).ToStr()
    m.categoryContext=SafeToInt(m.categoryContext,0)+1
    m.categoryExplicit=true:m.activeFilterCatObj=target
    m.isCategoryLoading = true
    m.categoryLoadFailed = false
    m.itemPage=0:m.gridRow=0:m.gridCol=0
    m.filteredItems=[]:m.visibleItems=[]:m.totalItems=0
    m.focusZone="sidebar"
    for each slots in [m.posterSlots,m.itemSlots]
        for each slot in slots
            slot.visible=false:slot.iconUri=""
        end for
    end for
    m.catOffset=Int(m.catIndex/SectionCategoryCapacity())*SectionCategoryCapacity()
    renderSidebar():showCategoryLoading():updateVisualFocus()
    CategoryTrace("CATEGORY_ACTIVATE",selection.section,selection.categoryId)
    CategoryTrace("CATEGORY_CONTEXT_CHANGED",selection.section,selection.categoryId,-1,m.categoryContext)
    requestActiveCategoryFirstPage()
    return true
end function

sub requestActiveCategoryFirstPage()
    m.itemPage=0
    requestCurrentPage()
    CategoryTrace("CATEGORY_PAGE_REQUESTED",m.currentSectionKey,SafeToString(m.activeFilterCatObj.id,"all"),-1,m.pageRequestId)
end sub

sub updateFavoriteState(itemObj as object, isAdded as boolean)
    if itemObj = invalid then return
    normType = NormalizeMediaTypeKey(SafeToString(itemObj.itemType, SafeToString(itemObj.contentType, "live")))
    favKey = normType + ":" + SafeToString(itemObj.id, "")
    if m.pageFavoriteIds = invalid then m.pageFavoriteIds = {}
    m.pageFavoriteIds[favKey] = isAdded
    renderGrid()
    updateVisualFocus()
end sub