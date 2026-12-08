' JessFlix Roku TV — Geometria e Escala Tipográfica 10-foot FHD v1.7.5 (1920x1080)
' Piso tipográfico aprovado: 24px (escala operacional 26px..52px em GetTypography).
' Zero I/O de catálogo ou rede na Render Thread.

sub UiFont(label as dynamic, size as integer, bold = false as boolean)
    if label = invalid then return
    effectiveSize = size
    if effectiveSize < 24 then effectiveSize = 24
    label.font = "font:SmallSystemFont"
    if bold then label.font = "font:SmallBoldSystemFont"
    if type(label.font) = "roSGNode" then label.font.size = effectiveSize
end sub

function SectionPageSize() as integer
    size = m.gridColsCount * m.gridRowsCount
    if m.top.figmaEnabled = true then
        if m.usePosterGrid = true then
            if size > 10 then size = 10
        else
            if size > 8 then size = 8
        end if
    end if
    return size
end function

function SectionCategoryCapacity() as integer
    if m.top.figmaEnabled <> true then return 8
    if m.currentSectionKey = "favorites" then return 4
    return 13
end function

sub UiSectionLayout()
    if m.top.figmaEnabled <> true then return
    typo = GetTypography()
    isLive = (m.currentSectionKey = "live")
    cats = m.top.findNode("categoryContainer")
    items = m.top.findNode("itemsContainer")
    catPanelBg = m.top.findNode("categoryPanelBg")
    catPanel = m.top.findNode("categoryPanel")
    chanPanelBg = m.top.findNode("channelsPanelBg")
    chanPanel = m.top.findNode("channelsPanel")

    if catPanelBg <> invalid then catPanelBg.visible = true
    if catPanel <> invalid then catPanel.visible = false
    if chanPanelBg <> invalid then chanPanelBg.visible = isLive
    if chanPanel <> invalid then chanPanel.visible = false

    m.sidebarHeaderLabel.visible = true
    m.sidebarHeaderLabel.translation = [24, 74]
    m.sidebarHeaderLabel.width = 320
    m.sidebarHeaderLabel.height = 32
    m.sidebarHeaderLabel.color = "0x8B95A5FF"

    subtitles = {
        live: "Assista aos seus canais favoritos em tempo real",
        movies: "Um catálogo completo com os melhores filmes",
        series: "Suas séries favoritas, completas e atualizadas",
        favorites: "Seus favoritos em um só lugar"
    }
    if subtitles.DoesExist(m.currentSectionKey) then m.sectionSubtitleLabel.text = subtitles[m.currentSectionKey]

    cats.translation = [24, 24]
    if isLive then
        items.translation = [416, 155]
    else
        items.translation = [416, 108]
    end if

    if isLive then
        m.sidebarHeaderLabel.text = "CATEGORIAS"
        m.itemsHeaderLabel.text = "Canais (" + SafeToInt(m.totalItems, 0).ToStr() + ")"
        m.itemsHeaderLabel.translation = [20, 18]
        m.itemsHeaderLabel.width = 416
        m.itemsHeaderLabel.height = 38
        m.itemsPageLabel.translation = [440, 20]
        m.itemsPageLabel.width = 230
        m.itemsPageLabel.height = 34
        m.itemsPageLabel.horizAlign = "right"
        m.posterGridContainer.translation = [0, 0]
        m.channelGridContainer.translation = [0, 0]
    else
        m.itemsHeaderLabel.translation = [0, 0]
        m.itemsHeaderLabel.width = 960
        m.itemsHeaderLabel.height = 38
        m.itemsPageLabel.translation = [960, 2]
        m.itemsPageLabel.width = 496
        m.itemsPageLabel.height = 36
        m.itemsPageLabel.horizAlign = "right"
        m.posterGridContainer.translation = [0, 44]
        m.channelGridContainer.translation = [0, 48]
    end if

    m.sectionSubtitleLabel.visible = (m.currentSectionKey <> "favorites")
    m.sectionTitleLabel.translation = [416, 26]
    m.sectionTitleLabel.width = 980
    m.sectionTitleLabel.height = 54
    m.sectionTitleLabel.color = "0xF1F5F9FF"
    m.sectionSubtitleLabel.translation = [416, 80]
    m.sectionSubtitleLabel.width = 1020
    m.sectionSubtitleLabel.height = 32
    m.sectionSubtitleLabel.color = "0x8B95A5FF"
    m.itemsPageLabel.color = "0x8B95A5FF"
    showDetailNotice = (m.visibleItems = invalid or m.visibleItems.Count() = 0)
    m.top.findNode("detailTitleLabel").visible = showDetailNotice
    m.top.findNode("detailBodyLabel").visible = showDetailNotice
    m.top.findNode("btnSearch").visible = false

    for i = 0 to m.catSlots.Count() - 1
        m.catSlots[i].translation = [12, 114 + i * 68]
        m.catSlots[i].cardWidth = 344
        m.catSlots[i].cardHeight = 62
        m.catSlots[i].figmaStyle = "category"
        if i >= SectionCategoryCapacity() then m.catSlots[i].visible = false
    end for

    for i = 0 to m.itemSlots.Count() - 1
        if isLive then
            m.itemSlots[i].translation = [14, 68 + i * 92]
            m.itemSlots[i].cardWidth = 658
            m.itemSlots[i].cardHeight = 84
            m.itemSlots[i].figmaStyle = "channel"
        else
            m.itemSlots[i].translation = [(i mod 2) * 736, Int(i / 2) * 188]
            m.itemSlots[i].cardWidth = 704
            m.itemSlots[i].cardHeight = 166
            m.itemSlots[i].figmaStyle = "channel"
        end if
    end for

    cols = 5 : w = 268 : h = 428 : gap = 298 : rowGap = 442
    for i = 0 to m.posterSlots.Count() - 1
        m.posterSlots[i].translation = [(i mod cols) * gap, Int(i / cols) * rowGap]
        m.posterSlots[i].cardWidth = w
        m.posterSlots[i].cardHeight = h
    end for

    UiFont(m.sectionTitleLabel, typo.section, true)
    UiFont(m.sectionSubtitleLabel, typo.small, false)
    UiFont(m.sidebarHeaderLabel, typo.small, true)
    if isLive then
        UiFont(m.itemsHeaderLabel, typo.cardLarge, true)
    else
        UiFont(m.itemsHeaderLabel, typo.sectionCompact, true)
    end if
    UiFont(m.itemsPageLabel, typo.small, true)

    if isLive then
        UiFont(m.top.findNode("liveChannelName"), typo.sectionCompact, true)
        UiFont(m.top.findNode("liveBadge"), typo.small, true)
        UiFont(m.top.findNode("previewStateLabel"), typo.card, true)
        UiFont(m.top.findNode("epgCurrentLabel"), typo.sectionCompact, true)
        UiFont(m.top.findNode("epgTimeLabel"), typo.metadata, false)
        UiFont(m.top.findNode("epgNextLabel"), typo.card, false)
        UiFont(m.top.findNode("epgTitle"), typo.cardLarge, true)
        UiFont(m.top.findNode("epgDate"), typo.small, false)
        UiFont(m.top.findNode("epgNowLabel"), typo.small, true)
    end if
    print "[JESSFLIX_LOG][UI_SECTION_RENDER] section=" + m.currentSectionKey
end sub

function UiSectionKey(key as string) as boolean
    if m.top.figmaEnabled <> true then return false
    if m.focusZone = "top" then m.focusZone = "sidebar"
    if m.focusZone = "grid" and key = "up" and m.gridRow = 0 and m.itemPage = 0 then
        m.focusZone = "sidebar"
        updateVisualFocus()
        return true
    end if
    if m.focusZone = "sidebar" and (key = "left" or (key = "up" and m.catIndex = 0)) then return true
    if m.currentSectionKey = "live" and m.focusZone = "grid" and key = "right" then
        m.focusZone = "epg"
        m.top.previewFocused = true
        updateVisualFocus()
        m.top.findNode("epgTitle").color = "0xEB040BFF"
        return true
    end if
    if m.focusZone = "epg" then
        if key = "back" then
            m.focusZone = "grid"
            m.top.previewFocused = false
            updateVisualFocus()
            m.top.findNode("epgTitle").color = "0xFAFAFFFF"
            return true
        end if
        if key = "left" or key = "up" or key = "down" then
            m.focusZone = "grid"
            m.top.previewFocused = false
            updateVisualFocus()
            m.top.findNode("epgTitle").color = "0xFAFAFFFF"
        else if key = "OK" or key = "play" then
            if SafeToString(m.livePreviewItemId, "") <> "" then
                m.top.expandPreviewRequest = { id: m.livePreviewItemId, item: m.liveFocusedItem }
            else if m.liveFocusedItem <> invalid then
                m.top.selectedItem = m.liveFocusedItem
            end if
        end if
        return true
    end if
    return false
end function

sub UiHomeLayout()
    if m.top.figmaEnabled <> true then return
    typo = GetTypography()
    m.moviesRowTitleLabel.text = "Novos Filmes"
    m.seriesRowTitleLabel.text = "Séries em Destaque"
    nextY = 104
    for each row in m.dynamicRows
        y = nextY
        isContinue = false
        if row.cards.Count() > 0 then isContinue = (row.cards[0].id = "cwCard0")
        row.topY = y
        row.height = 504
        if isContinue then row.height = 314
        for i = 0 to row.cards.Count() - 1
            card = row.cards[i]
            card.figmaStyle = "poster"
            card.cardWidth = 276
            card.cardHeight = 448
            card.translation = [i * 298, 54]
            if isContinue then
                card.cardWidth = 352
                card.figmaStyle = "landscape"
                card.cardHeight = 258
                card.translation = [i * 372, 54]
            end if
        end for
        if row.cards.Count() > 0 then
            if row.cards[0].id = "cwCard0" then m.cwRowGroup.translation = [384, y]
            if row.cards[0].id = "movCard0" then m.moviesRowGroup.translation = [384, y]
            if row.cards[0].id = "serCard0" then m.seriesRowGroup.translation = [384, y]
        end if
        nextY = y + row.height + 26
        if isContinue then nextY = y + row.height + 20
    end for
    m.top.findNode("viewportContainer").translation = [0, 0]
    UiFont(m.top.findNode("homeTitle"), typo.title, true)
    UiFont(m.top.findNode("cwTitle"), typo.section, true)
    UiFont(m.moviesRowTitleLabel, typo.section, true)
    UiFont(m.seriesRowTitleLabel, typo.section, true)
    UiFont(m.top.findNode("stateBannerHeader"), typo.cardLarge, false)
end sub

function UiHomeKey(key as string) as boolean
    if m.top.figmaEnabled <> true then return false
    if m.focusRow < 2 then m.focusRow = 2
    if (key = "left" and m.focusCol = 0) or (key = "up" and m.focusRow = 2) then
        m.top.globalSidebarRequest = true
        return true
    end if
    return false
end function

sub UiEpgRows()
    if m.top.figmaEnabled <> true then return
    typo = GetTypography()
    nowSecs = CreateObject("roDateTime").AsSeconds()
    dtLocal = CreateObject("roDateTime")
    dtLocal.ToLocalTime()
    m.top.findNode("epgDate").text = "Hoje, " + Right("0" + dtLocal.GetDayOfMonth().ToStr(), 2) + "/" + Right("0" + dtLocal.GetMonth().ToStr(), 2)
    m.top.findNode("epgDate").color = "0xCFCFD9FF"
    m.top.findNode("epgCurrentRow").visible = false
    m.top.findNode("epgNowPanel").visible = false
    m.top.findNode("epgNowLabel").visible = false
    UiFont(m.top.findNode("epgDate"), typo.small, false)
    UiFont(m.top.findNode("epgNowLabel"), typo.small, true)

    m.top.findNode("epgRow4").visible = false
    m.top.findNode("epgShow4").visible = false

    for i = 0 to 3
        row = m.top.findNode("epgRow" + i.ToStr())
        show = m.top.findNode("epgShow" + i.ToStr())
        row.visible = true
        show.visible = true
        row.translation = [42, 636 + i * 48]
        row.width = 172
        row.height = 36
        show.translation = [220, 636 + i * 48]
        show.width = 396
        show.height = 36
        row.text = ""
        show.text = ""
        row.color = "0x8B95A5FF"
        show.color = "0xF1F5F9FF"
        UiFont(row, typo.small, false)
        UiFont(show, typo.metadata, false)
    end for

    if m.liveEpgEntries.Count() = 0 then
        if m.liveEpgState = "loading" or m.liveEpgState = "idle" then
            m.top.findNode("epgRow0").text = "Carregando programação..."
        else
            m.top.findNode("epgRow0").text = "Sem programação"
        end if
        m.top.findNode("epgRow0").width = 660
        UiFont(m.top.findNode("epgRow0"), typo.metadata, false)
        return
    end if

    startIdx = 0
    for i = 0 to m.liveEpgEntries.Count() - 1
        entry = m.liveEpgEntries[i]
        if entry.start <= nowSecs and entry.finish > nowSecs then
            startIdx = i - 1
            if startIdx < 0 then startIdx = 0
            exit for
        end if
    end for

    for i = 0 to 3
        if startIdx + i < m.liveEpgEntries.Count() then
            entry = m.liveEpgEntries[startIdx + i]
            row = m.top.findNode("epgRow" + i.ToStr())
            show = m.top.findNode("epgShow" + i.ToStr())
            row.text = EpgWindow(entry.start, entry.finish)
            show.text = entry.title
            if entry.start <= nowSecs and entry.finish > nowSecs then
                row.color = "0xFFFFFFFF"
                show.color = "0xFFFFFFFF"
                UiFont(row, typo.metadata, true)
                UiFont(show, typo.card, true)
                m.top.findNode("epgCurrentRow").visible = true
                m.top.findNode("epgCurrentRow").translation = [28, 632 + i * 48]
                m.top.findNode("epgNowPanel").visible = true
                m.top.findNode("epgNowLabel").visible = true
                m.top.findNode("epgNowPanel").translation = [622, 636 + i * 48]
                m.top.findNode("epgNowLabel").translation = [622, 636 + i * 48]
            end if
        end if
    end for
end sub

sub UiCardSurface(w as float, h as float, color as string, focused as boolean)
    outline = m.top.findNode("figmaOutline")
    surface = m.top.findNode("figmaSurface")
    outline.visible = focused
    surface.visible = true
    outline.translation = [-3, -3]
    outline.panelWidth = w + 6
    outline.panelHeight = h + 6
    surface.panelWidth = w
    surface.panelHeight = h
    surface.fillColor = color
end sub

sub UiFocusableLayout()
    typo = GetTypography()
    w = m.top.cardWidth
    h = m.top.cardHeight
    style = m.top.figmaStyle
    focused = m.top.isFocused
    selected = (m.top.isSelected = true)
    color = "0x121214FF"
    if style = "category" or style = "channel" or style = "search" then color = "0x0B0B0EFF"
    if style = "channel" and focused then color = "0x610306FF"
    if m.top.isPrimary = true then color = "0xEB040BFF"
    if style = "landscape" then color = "0x0E0A0DFF"
    if style = "season_pill" then
        color = "0x4B2EB8CC"
        if selected then color = "0x241B44EE"
        if focused then color = "0x6B46F5FF"
    end if
    if style = "episode" then color = "0x171434DD"
    if style = "episode" and focused then color = "0x241F52EE"
    if style = "settings" then color = "0x0B0B0EFF"
    if selected then
        if style = "episode" then
            color = "0x134F36EE"
        else if style <> "season_pill" then
            color = "0xEB040BFF"
        end if
    end if
    if focused and (style = "pill" or style = "category" or style = "button") then color = "0xEB040BFF"
    showOutline = focused or (style = "episode" and selected)
    outline = m.top.findNode("figmaOutline")
    surface = m.top.findNode("figmaSurface")
    npBg = m.top.findNode("ninePatchBg")
    npFoc = m.top.findNode("ninePatchFocus")
    rowIcon = m.top.findNode("rowIconPoster")
    chLogoBg = m.top.findNode("channelLogoBg")
    qBadgeBg = m.top.findNode("qualityBadgeBg")
    qBadgeLbl = m.top.findNode("qualityBadgeLabel")
    if npBg <> invalid then npBg.visible = false
    if npFoc <> invalid then npFoc.visible = false
    if rowIcon <> invalid then rowIcon.visible = false
    if chLogoBg <> invalid then chLogoBg.visible = false
    if qBadgeBg <> invalid then qBadgeBg.visible = false
    if qBadgeLbl <> invalid then qBadgeLbl.visible = false
    useNinePatch = (style = "category" or style = "channel" or style = "pill" or style = "button" or style = "search" or style = "key" or style = "landscape")
    if useNinePatch then
        if outline <> invalid then outline.visible = false
        if surface <> invalid then surface.visible = false
        if npBg <> invalid then
            npBg.translation = [0, 0]
            npBg.width = w
            npBg.height = h
            if style = "category" then
                if focused then
                    npBg.uri = "pkg:/images/ui/sidebar_focus.9.png"
                    npBg.visible = true
                else if selected then
                    npBg.uri = "pkg:/images/ui/card_dark.9.png"
                    npBg.visible = true
                end if
            else if style = "channel" then
                if focused then
                    npBg.uri = "pkg:/images/ui/channel_row_focus.9.png"
                    npBg.visible = true
                else
                    npBg.uri = "pkg:/images/ui/card_dark.9.png"
                    npBg.visible = true
                end if
            else if style = "key" then
                if focused then npBg.uri = "pkg:/images/ui/key_focus.9.png" else npBg.uri = "pkg:/images/ui/key_idle.9.png"
                npBg.visible = true
            else if style = "pill" or style = "button" then
                if m.top.isPrimary = true or selected then
                    npBg.uri = "pkg:/images/ui/pill_primary.9.png"
                else if focused then
                    npBg.uri = "pkg:/images/ui/sidebar_focus.9.png"
                else
                    npBg.uri = "pkg:/images/ui/pill_glass.9.png"
                end if
                npBg.visible = true
            else
                npBg.uri = "pkg:/images/ui/card_dark.9.png"
                npBg.visible = true
            end if
        end if
        if npFoc <> invalid and focused and (style = "search" or style = "landscape" or m.top.isPrimary = true) then
            npFoc.translation = [-5, -5]
            npFoc.width = w + 10
            npFoc.height = h + 10
            if style = "pill" or style = "button" then npFoc.uri = "pkg:/images/ui/pill_focus.9.png" else npFoc.uri = "pkg:/images/ui/poster_focus_ring.9.png"
            npFoc.visible = true
        end if
    else
        UiCardSurface(w, h, color, showOutline)
    end if
    m.top.findNode("figmaOutline").fillColor = "0xEB040BFF"
    if style = "episode" and selected then
        m.top.findNode("figmaOutline").fillColor = "0x2EE08EFF"
    else if style = "episode" and focused then
        m.top.findNode("figmaOutline").fillColor = "0x7B68EEFF"
    else if m.top.isPrimary = true or (focused and (style = "pill" or style = "category" or style = "button" or style = "season_pill")) then
        m.top.findNode("figmaOutline").fillColor = "0xFFFFFFFF"
    end if
    radius = 12
    if style = "search" or style = "episode" then radius = 16
    if style = "season_pill" or style = "pill" then radius = Int(h / 2)
    m.top.findNode("figmaSurface").radius = radius
    m.top.findNode("figmaOutline").radius = radius + 3

    chevron = m.top.findNode("figmaChevron")
    chevron.visible = (style = "settings")
    chevron.translation = [w - 64, Int((h - 46) / 2)]
    chevron.color = "0xDCDCE8FF"
    UiFont(chevron, 38, false)
    if style = "settings" and not focused then m.top.findNode("figmaSurface").visible = false

    artwork = m.top.findNode("figmaArtwork")
    artwork.visible = (style = "landscape")
    artH = h - 74
    if h <= 170 then artH = h - 68
    if artH < 40 then artH = 40
    artwork.width = w
    artwork.height = artH
    artwork.color = "0x1D0B10FF"

    number = m.top.findNode("figmaChannelNumber")
    number.visible = (style = "channel")
    number.text = m.top.itemNumber
    number.translation = [14, Int((h - 34) / 2)]
    number.width = 62
    number.height = 34
    number.color = "0xCFCFD9FF"
    UiFont(number, typo.small, true)

    m.glowRect.visible = false
    m.borderRect.visible = false
    m.surfaceRect.visible = false
    m.accentStripe.visible = false
    m.glyphBox.visible = false
    m.iconFrame.visible = false
    m.liveDot.visible = false
    m.badgeBg.visible = false

    m.titleLabel.translation = [18, Int((h - 40) / 2)]
    m.titleLabel.width = w - 36
    m.titleLabel.height = 40
    m.titleLabel.vertAlign = "center"
    m.titleLabel.horizAlign = "left"
    m.subtitleLabel.vertAlign = "top"
    m.titleLabel.color = "0xFAFAFFFF"
    if focused or selected or m.top.isPrimary = true then m.titleLabel.color = "0xFFFFFFFF"
    m.titleLabel.wrap = false
    if m.top.isEnabled = false then m.titleLabel.color = "0x8A8A96FF"
    m.subtitleLabel.visible = false
    m.iconPoster.visible = false
    m.progressTrack.visible = false
    UiFont(m.titleLabel, typo.card, true)

    if style = "button" or style = "pill" or style = "key" then
        m.titleLabel.translation = [10, Int((h - 38) / 2)]
        m.titleLabel.width = w - 20
        m.titleLabel.height = 38
        m.titleLabel.horizAlign = "center"
        if style = "key" then
            if focused then m.titleLabel.color = "0x111318FF" else m.titleLabel.color = "0xE2E8F0FF"
            UiFont(m.titleLabel, typo.card, true)
        else
            if focused and m.top.isPrimary <> true and not selected then
                m.titleLabel.color = "0x111318FF"
            else if focused or selected or m.top.isPrimary = true then
                m.titleLabel.color = "0xFFFFFFFF"
            else
                m.titleLabel.color = "0xE2E8F0FF"
            end if
            UiFont(m.titleLabel, typo.card, true)
        end if
    else if style = "category" or style = "season_pill" then
        isBoldCat = (focused or selected or style = "season_pill")
        if style = "category" and focused then
            m.titleLabel.color = "0x111318FF"
            UiFont(m.titleLabel, typo.card, true)
        else if isBoldCat then
            m.titleLabel.color = "0xFFFFFFFF"
            if style = "season_pill" then UiFont(m.titleLabel, typo.card, true) else UiFont(m.titleLabel, typo.cardLarge, true)
        else
            m.titleLabel.color = "0xC6CDD8FF"
            UiFont(m.titleLabel, typo.body, false)
        end if
        catCountBadge = ""
        if m.top.badgeText <> invalid then catCountBadge = m.top.badgeText.Trim()
        hasLeftIcon = (rowIcon <> invalid and m.top.rowIconUri <> invalid and m.top.rowIconUri <> "")
        titleStartX = 18
        if hasLeftIcon then
            rowIcon.uri = m.top.rowIconUri
            rowIcon.translation = [16, Int((h - 24) / 2)]
            rowIcon.width = 24
            rowIcon.height = 24
            if focused and style = "category" then rowIcon.blendColor = "0x111318FF" else rowIcon.blendColor = "0xE2E8F0FF"
            rowIcon.visible = true
            titleStartX = 50
        end if
        m.titleLabel.translation = [titleStartX, Int((h - 38) / 2)]
        m.titleLabel.height = 38
        if catCountBadge <> "" then
            m.titleLabel.width = w - titleStartX - 78
            m.badgeBg.visible = true
            m.badgeBg.width = 68
            m.badgeBg.height = 30
            m.badgeBg.translation = [w - 76, Int((h - 30) / 2)]
            if style = "season_pill" then
                m.badgeBg.color = "0x1A133499"
                m.badgeLabel.color = "0xE6E7F5FF"
            else if focused then
                m.badgeBg.color = "0x00000000"
                m.badgeLabel.color = "0x333B48FF"
            else
                m.badgeBg.color = "0x00000000"
                m.badgeLabel.color = "0x8B95A5FF"
            end if
            m.badgeLabel.width = 68
            m.badgeLabel.height = 30
            m.badgeLabel.horizAlign = "right"
            m.badgeLabel.text = catCountBadge
            UiFont(m.badgeLabel, typo.small, false)
        else
            m.titleLabel.width = w - titleStartX - 16
        end if
    else if style = "channel" then
        logoW = 60 : logoH = 44
        logoY = Int((h - logoH) / 2)
        if number <> invalid then
            number.visible = (not focused)
            number.color = "0x7B8698FF"
            number.translation = [12, Int((h - 30) / 2)]
            number.width = 52
            number.height = 30
        end if
        if focused and rowIcon <> invalid then
            rowIcon.uri = "pkg:/images/ui/ic_live_eq.png"
            rowIcon.translation = [20, Int((h - 24) / 2)]
            rowIcon.width = 24
            rowIcon.height = 24
            rowIcon.blendColor = "0xE54858FF"
            rowIcon.visible = true
        end if
        if chLogoBg <> invalid then
            chLogoBg.visible = true
            chLogoBg.translation = [68, logoY]
            chLogoBg.width = logoW
            chLogoBg.height = logoH
        end if
        m.iconPoster.translation = [74, logoY + 4]
        m.iconPoster.width = logoW - 12
        m.iconPoster.height = logoH - 8
        m.iconPoster.visible = (m.top.iconUri <> "" and m.posterFailed <> true)
        m.iconPoster.loadWidth = logoW
        m.iconPoster.loadHeight = logoH
        m.iconPoster.loadDisplayMode = "scaleToFit"
        m.glyphBox.visible = not m.iconPoster.visible
        m.glyphBox.translation = [68, logoY]
        m.glyphBox.width = logoW
        m.glyphBox.height = logoH
        m.glyphBox.color = "0x00000000"
        m.glyphLabel.width = logoW
        m.glyphLabel.height = logoH
        glyphTitle = m.top.titleText.Trim()
        if Len(glyphTitle) >= 2 then m.glyphLabel.text = UCase(Left(glyphTitle, 2)) else m.glyphLabel.text = "TV"
        m.glyphLabel.color = "0xE2E8F0FF"
        UiFont(m.glyphLabel, typo.small, true)

        ' Extrai badge de qualidade (4K / FHD / HD / SD) do nome do canal
        qTag = ""
        uTitle = UCase(glyphTitle)
        if Instr(1, uTitle, "4K") > 0 or Instr(1, uTitle, "UHD") > 0 then
            qTag = "4K"
        else if Instr(1, uTitle, "FHD") > 0 then
            qTag = "FHD"
        else if Instr(1, uTitle, " HD") > 0 or Right(uTitle, 2) = "HD" then
            qTag = "HD"
        else if Instr(1, uTitle, " SD") > 0 or Right(uTitle, 2) = "SD" then
            qTag = "SD"
        end if
        rightReserve = 24
        if qTag <> "" and qBadgeBg <> invalid and qBadgeLbl <> invalid then
            qBadgeBg.visible = true
            qBadgeBg.translation = [w - 72, Int((h - 28) / 2)]
            qBadgeBg.width = 58
            qBadgeBg.height = 28
            qBadgeLbl.visible = true
            qBadgeLbl.translation = [w - 72, Int((h - 28) / 2)]
            qBadgeLbl.width = 58
            qBadgeLbl.height = 28
            qBadgeLbl.text = qTag
            qBadgeLbl.color = "0xE2E8F0FF"
            UiFont(qBadgeLbl, 24, true)
            rightReserve = 86
        end if
        hasChSub = (m.top.subtitleText <> invalid and m.top.subtitleText.Trim() <> "")
        if hasChSub then
            m.titleLabel.translation = [140, 6]
            m.titleLabel.height = 32
            m.subtitleLabel.visible = true
            m.subtitleLabel.translation = [140, 38]
            m.subtitleLabel.width = w - 140 - rightReserve
            m.subtitleLabel.height = 28
            if focused then m.subtitleLabel.color = "0x334155FF" else m.subtitleLabel.color = "0x8B95A5FF"
            UiFont(m.subtitleLabel, 24, false)
        else
            m.titleLabel.translation = [140, Int((h - 36) / 2)]
            m.titleLabel.height = 36
        end if
        m.titleLabel.width = w - 140 - rightReserve
        if focused then m.titleLabel.color = "0x111318FF" else m.titleLabel.color = "0xF1F5F9FF"
        UiFont(m.titleLabel, typo.card, true)
        m.badgeBg.visible = false
    else if style = "settings" then
        titleSz = typo.sectionCompact
        if w < 520 then titleSz = typo.cardLarge
        m.titleLabel.translation = [28, 22]
        m.titleLabel.width = w - 84
        m.titleLabel.height = 42
        m.titleLabel.vertAlign = "top"
        UiFont(m.titleLabel, titleSz, true)
        m.subtitleLabel.visible = true
        m.subtitleLabel.translation = [28, 70]
        m.subtitleLabel.width = w - 84
        m.subtitleLabel.height = 38
        m.subtitleLabel.color = "0xCFCFD9FF"
        UiFont(m.subtitleLabel, typo.metadata, false)
    else if style = "search" then
        m.titleLabel.translation = [32, Int((h - 44) / 2)]
        m.titleLabel.width = w - 64
        m.titleLabel.height = 44
        m.titleLabel.color = "0xFAFAFFFF"
        UiFont(m.titleLabel, typo.searchField, false)
    else if style = "landscape" then
        textBoxH = 68
        fontSz = typo.card
        if h <= 170 then
            textBoxH = 64
            fontSz = typo.metadata
        end if
        m.titleLabel.translation = [10, h - textBoxH - 3]
        m.titleLabel.width = w - 20
        m.titleLabel.height = textBoxH
        m.titleLabel.vertAlign = "top"
        m.titleLabel.wrap = true
        m.titleLabel.maxLines = 2
        UiFont(m.titleLabel, fontSz, true)
        m.iconPoster.translation = [0, 0]
        m.iconPoster.width = w
        m.iconPoster.height = artH
        m.iconPoster.visible = (m.top.iconUri <> "" and m.posterFailed <> true)
        m.iconPoster.loadWidth = Int(w)
        m.iconPoster.loadHeight = Int(artH)
        m.iconPoster.loadDisplayMode = "scaleToZoom"
        if not m.iconPoster.visible then
            m.glyphBox.visible = true
            m.glyphBox.translation = [0, 0]
            m.glyphBox.width = w
            m.glyphBox.height = artH
            m.glyphBox.color = "0x00000000"
            m.glyphLabel.width = w
            m.glyphLabel.height = artH
            glyphTxt = m.top.titleText.Trim()
            if Len(glyphTxt) >= 2 then
                m.glyphLabel.text = UCase(Left(glyphTxt, 2))
            else
                m.glyphLabel.text = "JF"
            end if
            m.glyphLabel.color = "0xCFCFD9FF"
            UiFont(m.glyphLabel, typo.sectionCompact, true)
        end if
    else if style = "episode" then
        thumbW = 196
        thumbH = h - 26
        if thumbH < 64 then thumbH = 64
        thumbX = 14
        thumbY = Int((h - thumbH) / 2)
        m.iconFrame.visible = true
        m.iconFrame.translation = [thumbX, thumbY]
        m.iconFrame.width = thumbW
        m.iconFrame.height = thumbH
        m.iconFrame.color = "0x161E2DFF"

        posterUri = m.iconPoster.uri
        hasEpPoster = (posterUri <> invalid and posterUri <> "" and m.posterFailed <> true)
        m.iconPoster.translation = [thumbX, thumbY]
        m.iconPoster.width = thumbW
        m.iconPoster.height = thumbH
        m.iconPoster.loadWidth = 240
        m.iconPoster.loadHeight = 135
        m.iconPoster.loadDisplayMode = "scaleToFill"
        m.iconPoster.visible = hasEpPoster

        if not hasEpPoster then
            m.glyphBox.visible = true
            m.glyphBox.translation = [thumbX, thumbY]
            m.glyphBox.width = thumbW
            m.glyphBox.height = thumbH
            m.glyphBox.color = "0x182234FF"
            m.glyphLabel.width = thumbW
            m.glyphLabel.height = thumbH
            epNumLabel = m.top.itemNumber
            if epNumLabel = invalid or epNumLabel = "" then epNumLabel = "EP"
            m.glyphLabel.text = epNumLabel
            m.glyphLabel.color = "0x9EB0CFFF"
            UiFont(m.glyphLabel, typo.cardLarge, true)
        end if

        epBadge = m.top.badgeText
        if epBadge <> invalid and epBadge <> "" then
            epBadgeW = 116
            m.badgeBg.visible = true
            m.badgeBg.width = epBadgeW
            m.badgeBg.height = 28
            m.badgeBg.translation = [w - epBadgeW - 14, 12]
            m.badgeLabel.width = epBadgeW
            m.badgeLabel.height = 28
            m.badgeLabel.text = epBadge
            if m.top.isCompleted = true then
                m.badgeBg.color = "0x155E42EE"
                m.badgeLabel.color = "0x7AF2BDFF"
            else if selected then
                m.badgeBg.color = "0x207554EE"
                m.badgeLabel.color = "0xC4FFE2FF"
            else
                m.badgeBg.color = "0x4B3AB2EE"
                m.badgeLabel.color = "0xF0F1FAFF"
            end if
            UiFont(m.badgeLabel, typo.small, true)
        end if

        textX = thumbX + thumbW + 16
        titleRightPad = 14
        if m.badgeBg.visible then titleRightPad = 138
        m.titleLabel.translation = [textX, 14]
        m.titleLabel.width = w - textX - titleRightPad
        m.titleLabel.height = 46
        m.titleLabel.vertAlign = "top"
        m.titleLabel.wrap = true
        m.titleLabel.maxLines = 2
        UiFont(m.titleLabel, typo.card, true)

        if m.top.subtitleText <> "" then
            m.subtitleLabel.visible = true
            m.subtitleLabel.translation = [textX, 66]
            m.subtitleLabel.width = w - textX - 16
            m.subtitleLabel.height = 34
            if selected then
                m.subtitleLabel.color = "0x8AF5C4FF"
            else
                m.subtitleLabel.color = "0xB8C0D9FF"
            end if
            UiFont(m.subtitleLabel, typo.small, false)
        end if
    end if

    track = m.top.findNode("figmaProgressTrack")
    fill = m.top.findNode("figmaProgressFill")
    showBar = ((style = "landscape" or style = "episode" or style = "channel") and m.top.progressRatio >= 0)
    track.visible = showBar
    fill.visible = showBar
    trackW = w
    if style = "episode" then
        textStart = 226
        track.translation = [textStart, h - 18]
        trackW = w - textStart - 18
        track.width = trackW
        track.height = 6
        fill.height = 6
        track.color = "0xFFFFFF2E"
        fill.color = "0x6C5CE7FF"
        if selected or m.top.isCompleted = true then fill.color = "0x2EE08EFF"
    else if style = "channel" then
        track.translation = [140, h - 10]
        trackW = w - 236
        if trackW < 80 then trackW = 80
        track.width = trackW
        track.height = 4
        fill.height = 4
        if focused then track.color = "0x94A3B866" else track.color = "0x262D3BFF"
        fill.color = "0xE54858FF"
    else
        track.translation = [0, artH - 6]
        track.width = w
        track.height = 6
        fill.height = 6
        fill.color = "0xEB040BFF"
    end if
    fill.translation = track.translation
    ratio = m.top.progressRatio
    if ratio < 0 then ratio = 0
    if ratio > 1 then ratio = 1
    fill.width = trackW * ratio
end sub

sub UiPosterLayout()
    typo = GetTypography()
    w = m.top.cardWidth
    h = m.top.cardHeight
    if w <= 0 then w = 276
    if h <= 0 then h = 440
    landscape = (m.top.figmaStyle = "landscape" or m.top.figmaStyle = "live_fav")
    isLiveFav = (m.top.figmaStyle = "live_fav" or Instr(1, UCase(m.top.badgeText), "VIVO") > 0 or Instr(1, UCase(m.top.badgeText), "CANAL") > 0)

    outlineNode = m.top.findNode("figmaOutline")
    surfaceNode = m.top.findNode("figmaSurface")
    if outlineNode <> invalid then outlineNode.visible = false
    if surfaceNode <> invalid then surfaceNode.visible = false
    m.bgRect.visible = false
    m.scrimPoster.visible = false
    m.scrimPoster.uri = ""

    artwork = m.top.findNode("figmaArtwork")
    if artwork <> invalid then
        artwork.visible = false
        artwork.color = "0x141018FF"
    end if

    ' Proporcao 2:3 para posters verticais ou 16:9 para cards wide / canais favoritos (98px reservados para titulo 2 linhas + metadado sem sobreposicao)
    imageH = Int(w * 1.42)
    if h - imageH < 98 then imageH = h - 98
    if landscape then imageH = h - 98
    if imageH < 64 then imageH = 64

    maskNode = m.top.findNode("posterMask")
    cardBg = m.top.findNode("posterCardBg")
    if maskNode <> invalid then
        if landscape then
            maskNode.maskUri = "pkg:/images/ui/mask_card_wide.png"
        else
            maskNode.maskUri = "pkg:/images/ui/mask_poster_rounded.png"
        end if
        maskNode.maskSize = [Int(w), Int(imageH)]
        maskNode.translation = [0, 0]
    end if
    if cardBg <> invalid then
        cardBg.width = w
        cardBg.height = imageH
    end if

    if isLiveFav or landscape then
        m.coverPoster.translation = [18, 16]
        m.coverPoster.width = w - 36
        m.coverPoster.height = imageH - 32
        m.coverPoster.loadWidth = Int(w - 36)
        m.coverPoster.loadHeight = Int(imageH - 32)
        m.coverPoster.loadDisplayMode = "scaleToFit"
    else
        m.coverPoster.translation = [0, 0]
        m.coverPoster.width = w
        m.coverPoster.height = imageH
        m.coverPoster.loadWidth = Int(w)
        m.coverPoster.loadHeight = Int(imageH)
        m.coverPoster.loadDisplayMode = "scaleToZoom"
    end if

    m.placeholderGlyph.visible = (not m.coverPoster.visible)
    m.placeholderGlyph.translation = [0, 0]
    m.placeholderGlyph.width = w
    m.placeholderGlyph.height = imageH
    m.placeholderGlyph.color = "0x647084FF"
    UiFont(m.placeholderGlyph, typo.section, true)

    ' Anel de foco 9-patch claro (#E2E8F0) + escala suave 1.04x
    m.focusFrame.uri = "pkg:/images/ui/poster_focus_ring.9.png"
    m.focusFrame.translation = [-8, -8]
    m.focusFrame.width = w + 16
    m.focusFrame.height = imageH + 16
    m.focusFrame.visible = (m.top.isFocused = true)
    m.top.scaleRotateCenter = [w * 0.5, imageH * 0.5]
    if m.top.isFocused = true then
        m.top.scale = [1.04, 1.04]
    else
        m.top.scale = [1.0, 1.0]
    end if

    m.titleLabel.translation = [4, imageH + 6]
    m.titleLabel.width = w - 8
    m.titleLabel.height = 68
    m.titleLabel.wrap = true
    m.titleLabel.vertAlign = "top"
    m.titleLabel.maxLines = 2
    if m.top.isFocused then m.titleLabel.color = "0xFFFFFFFF" else m.titleLabel.color = "0xE2E8F0FF"
    UiFont(m.titleLabel, 24, true)

    hasMeta = (m.top.metaText <> invalid and m.top.metaText.Trim() <> "")
    m.metaLabel.visible = hasMeta
    m.metaLabel.translation = [4, imageH + 74]
    m.metaLabel.width = w - 8
    m.metaLabel.height = 24
    m.metaLabel.color = "0x8B95A5FF"
    UiFont(m.metaLabel, 24, false)

    ' Badge NOVO em 9-patch branco arredondado
    newBadgeGrp = m.top.findNode("newBadgeGroup")
    newBadgeLbl = m.top.findNode("newBadgeLabel")
    showNew = (UCase(m.top.badgeText.Trim()) = "NOVO")
    if newBadgeGrp <> invalid then newBadgeGrp.visible = showNew
    if newBadgeLbl <> invalid then UiFont(newBadgeLbl, 24, true)

    m.badgeRect.visible = false
    m.ratingBg.visible = false
    circle = m.top.findNode("figmaHeartCircle")
    if circle <> invalid then circle.visible = false

    favGrp = m.top.findNode("favBadgeGroup")
    favorite = (m.top.ratingText = "FAV" or m.top.ratingText = "Favorito")
    if favGrp <> invalid then
        favGrp.visible = favorite
        favGrp.translation = [w - 52, 10]
    end if

    track = m.top.findNode("figmaProgressTrack")
    fill = m.top.findNode("figmaProgressFill")
    track.visible = (m.top.progressRatio >= 0)
    fill.visible = track.visible
    track.translation = [0, imageH - 5]
    track.width = w
    fill.translation = track.translation
    ratio = m.top.progressRatio
    if ratio < 0 then ratio = 0
    if ratio > 1 then ratio = 1
    fill.width = w * ratio
end sub

sub UiSettingsMain()
    typo = GetTypography()
    m.top.findNode("settingsDivider0").visible = true
    m.top.findNode("settingsDivider1").visible = true
    div2 = m.top.findNode("settingsDivider2")
    if div2 <> invalid then div2.visible = true
    m.top.findNode("settingsDivider0").translation = [408, 276]
    m.top.findNode("settingsDivider1").translation = [408, 400]
    m.inFigmaDetails = false
    m.top.findNode("settingsDetailPanel").visible = false
    for each card in m.options
        if card <> invalid then card.visible = false
    end for
    ids = ["optManageConnection", "optManageCategories", "optCloudSyncGroup", "optClearTempCache"]
    titles = ["Conta", "Categorias ocultas", "Sincronização", "Diagnóstico"]
    descriptions = [
        "Dados da conta e status da conexão",
        "Escolha categorias para ocultar em TV, Filmes e Séries",
        "Sincronizar Continuar Assistindo entre Celular, Fire TV e Roku",
        "Status do catálogo, versão e informações técnicas"
    ]
    for i = 0 to 3
        card = m.top.findNode(ids[i])
        if card <> invalid then
            card.translation = [384, 156 + i * 124]
            card.cardWidth = 1080
            card.cardHeight = 116
            card.titleText = titles[i]
            card.subtitleText = descriptions[i]
            card.visible = true
            card.isFocused = (m.figmaGroup = i and m.top.sidebarFocused <> true)
        end if
    end for
    m.top.findNode("optExitApp").visible = true
    m.top.findNode("optExitApp").translation = [1490, 820]
    m.top.findNode("optExitApp").cardWidth = 360
    m.top.findNode("optExitApp").cardHeight = 78
    m.top.findNode("optExitApp").titleText = "Sair do aplicativo"
    m.top.findNode("optExitApp").isFocused = (m.figmaGroup = 4 and m.top.sidebarFocused <> true)
    UiFont(m.top.findNode("settingsTitle"), typo.title, true)
    UiFont(m.top.findNode("settingsSubtitle"), typo.metadata, false)
    UiFont(m.feedbackBannerLabel, typo.metadata, false)
end sub

sub UiSettingsDetails()
    typo = GetTypography()
    m.confirmClearPending = false
    m.confirmUnpairPending = false
    m.top.findNode("settingsDivider0").visible = false
    m.top.findNode("settingsDivider1").visible = false
    div2 = m.top.findNode("settingsDivider2")
    if div2 <> invalid then div2.visible = false
    if m.optCloudSyncGroup <> invalid then m.optCloudSyncGroup.visible = false
    m.inFigmaDetails = true
    m.top.findNode("settingsDetailPanel").visible = true
    for each card in m.options
        if card <> invalid then card.visible = false
    end for
    m.detailOptions = []
    if m.figmaGroup = 0 then m.detailOptions = [0, 2, 4, 5]
    if m.figmaGroup = 2 then m.detailOptions = [7, 8, 9, 10]
    if m.figmaGroup = 3 then m.detailOptions = [1, 3]
    titles = [
        "Configurar conta / fonte",
        "Atualizar catálogo",
        "Transferência na rede",
        "Limpar cache temporário",
        "Desconectar",
        "Sair do aplicativo",
        "Categorias ocultas",
        "Gerar código de pareamento",
        "Inserir código de pareamento",
        "Sincronizar agora",
        "Desconectar sincronização"
    ]
    for i = 0 to m.detailOptions.Count() - 1
        index = m.detailOptions[i]
        card = m.options[index]
        card.visible = true
        card.translation = [408, 232 + i * 136]
        card.cardWidth = 448
        card.cardHeight = 122
        card.isPrimary = false
        card.figmaStyle = "card"
        card.titleText = titles[index]
        card.subtitleText = "Pressione OK"
        card.isFocused = (i = 0)
    end for
    m.detailCursor = 0
    if m.detailOptions.Count() > 0 then m.focusIndex = m.detailOptions[0]
    refreshDiagnosticPanel()
    m.panelTitleLabel.translation = [408, 174]
    m.panelTitleLabel.width = 1020
    m.panelTitleLabel.height = 46
    m.panelBodyLabel.translation = [880, 232]
    m.panelBodyLabel.width = 564
    m.panelBodyLabel.height = 664
    UiFont(m.panelTitleLabel, typo.section, true)
    UiFont(m.panelBodyLabel, typo.metadata, false)
    UiFont(m.feedbackBannerLabel, typo.metadata, false)
end sub

function UiSettingsKey(key as string) as boolean
    if m.top.figmaEnabled <> true then return false
    if m.figmaGroup = invalid then m.figmaGroup = 0
    if m.inFigmaDetails = true then
        if key = "back" then
            UiSettingsMain()
            return true
        else if key = "up" or key = "down" then
            m.confirmClearPending = false
            m.confirmUnpairPending = false
            if key = "up" and m.detailCursor > 0 then m.detailCursor = m.detailCursor - 1
            if key = "down" and m.detailCursor + 1 < m.detailOptions.Count() then m.detailCursor = m.detailCursor + 1
            if m.detailOptions.Count() > 0 then
                m.focusIndex = m.detailOptions[m.detailCursor]
                updateVisualFocus()
            end if
            return true
        else if key = "OK" then
            if m.detailOptions.Count() > 0 then executeSelectedOption()
            return true
        end if
    else
        if key = "left" then
            m.top.globalSidebarRequest = true
            return true
        else if key = "up" or key = "down" then
            if key = "up" and m.figmaGroup > 0 then m.figmaGroup = m.figmaGroup - 1
            if key = "down" and m.figmaGroup < 4 then m.figmaGroup = m.figmaGroup + 1
            UiSettingsMain()
            return true
        else if key = "OK" then
            if m.figmaGroup = 1 then
                m.top.settingsAction = {action: "manage_categories"}
            else if m.figmaGroup = 4 then
                m.top.settingsAction = {action: "exit_app"}
            else
                UiSettingsDetails()
            end if
            return true
        end if
    end if
    return false
end function

sub onSidebarFocusChanged()
    view = m.top.figmaView
    if view = "home" then
        refreshFocusVisuals()
    else if view = "section" or view = "search" then
        updateVisualFocus()
    else if view = "settings" then
        if m.inFigmaDetails = true then
            updateVisualFocus()
        else
            UiSettingsMain()
        end if
    end if
end sub
