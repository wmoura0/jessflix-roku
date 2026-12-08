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
    if m.top.figmaEnabled = true and size > 8 then size = 8
    return size
end function

function SectionCategoryCapacity() as integer
    if m.top.figmaEnabled <> true then return 8
    if m.currentSectionKey = "favorites" then return 4
    return 10
end function

sub UiSectionLayout()
    if m.top.figmaEnabled <> true then return
    typo = GetTypography()
    isLive = (m.currentSectionKey = "live")
    cats = m.top.findNode("categoryContainer")
    items = m.top.findNode("itemsContainer")
    catPanel = m.top.findNode("categoryPanel")
    chanPanel = m.top.findNode("channelsPanel")

    catPanel.visible = true
    catPanel.panelWidth = 376
    catPanel.panelHeight = 864
    chanPanel.visible = isLive
    m.sidebarHeaderLabel.visible = true
    m.sidebarHeaderLabel.translation = [20, 16]
    m.sidebarHeaderLabel.width = 336
    m.sidebarHeaderLabel.height = 40

    subtitles = {
        live: "Assista aos seus canais favoritos em tempo real",
        movies: "Um catálogo completo com os melhores filmes",
        series: "Suas séries favoritas, completas e atualizadas",
        favorites: "Seus favoritos em um só lugar"
    }
    if subtitles.DoesExist(m.currentSectionKey) then m.sectionSubtitleLabel.text = subtitles[m.currentSectionKey]

    cats.translation = [30, 155]
    if isLive then
        items.translation = [420, 155]
    else
        items.translation = [424, 155]
    end if

    if isLive then
        m.sidebarHeaderLabel.text = "Categorias"
        m.itemsHeaderLabel.text = "Canais (" + SafeToInt(m.totalItems, 0).ToStr() + ")"
        chanPanel.panelWidth = 680
        chanPanel.panelHeight = 864
        m.itemsHeaderLabel.translation = [22, 16]
        m.itemsHeaderLabel.width = 636
        m.itemsHeaderLabel.height = 40
        m.itemsPageLabel.translation = [22, 800]
        m.itemsPageLabel.width = 636
        m.itemsPageLabel.height = 38
        m.itemsPageLabel.horizAlign = "left"
        m.posterGridContainer.translation = [0, 0]
        m.channelGridContainer.translation = [0, 0]
    else
        m.itemsHeaderLabel.translation = [0, 0]
        m.itemsHeaderLabel.width = 880
        m.itemsHeaderLabel.height = 40
        m.itemsPageLabel.translation = [884, 2]
        m.itemsPageLabel.width = 540
        m.itemsPageLabel.height = 38
        m.itemsPageLabel.horizAlign = "right"
        m.posterGridContainer.translation = [0, 46]
        m.channelGridContainer.translation = [0, 48]
    end if

    m.sectionSubtitleLabel.visible = (m.currentSectionKey <> "favorites")
    m.sectionTitleLabel.translation = [45, 30]
    m.sectionTitleLabel.width = 1140
    m.sectionTitleLabel.height = 62
    m.sectionSubtitleLabel.translation = [47, 94]
    m.sectionSubtitleLabel.width = 1240
    m.sectionSubtitleLabel.height = 38
    m.sectionSubtitleLabel.color = "0xCFCFD9FF"
    m.itemsPageLabel.color = "0xCFCFD9FF"
    showDetailNotice = (m.visibleItems = invalid or m.visibleItems.Count() = 0)
    m.top.findNode("detailTitleLabel").visible = showDetailNotice
    m.top.findNode("detailBodyLabel").visible = showDetailNotice
    m.top.findNode("btnSearch").visible = false

    for i = 0 to m.catSlots.Count() - 1
        m.catSlots[i].translation = [12, 70 + i * 78]
        m.catSlots[i].cardWidth = 352
        m.catSlots[i].cardHeight = 68
        m.catSlots[i].figmaStyle = "category"
        if i >= SectionCategoryCapacity() then m.catSlots[i].visible = false

        if i < 8 then
            if isLive then
                m.itemSlots[i].translation = [12, 68 + i * 78]
                m.itemSlots[i].cardWidth = 656
                m.itemSlots[i].cardHeight = 68
                m.itemSlots[i].figmaStyle = "channel"
            else
                m.itemSlots[i].translation = [(i mod 2) * 736, Int(i / 2) * 188]
                m.itemSlots[i].cardWidth = 704
                m.itemSlots[i].cardHeight = 166
                m.itemSlots[i].figmaStyle = "channel"
            end if

            cols = 4 : w = 296 : h = 404 : gap = 376 : rowGap = 416
            m.posterSlots[i].translation = [(i mod cols) * gap, Int(i / cols) * rowGap]
            m.posterSlots[i].cardWidth = w
            m.posterSlots[i].cardHeight = h
            m.posterSlots[i].figmaStyle = "poster"
        end if
    end for

    UiFont(m.sectionTitleLabel, typo.title, true)
    UiFont(m.sectionSubtitleLabel, typo.metadata, false)
    UiFont(m.sidebarHeaderLabel, typo.cardLarge, true)
    if isLive then
        UiFont(m.itemsHeaderLabel, typo.cardLarge, true)
    else
        UiFont(m.itemsHeaderLabel, typo.sectionCompact, true)
    end if
    UiFont(m.itemsPageLabel, typo.metadata, true)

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
        row.translation = [42, 640 + i * 48]
        row.width = 172
        row.height = 36
        show.translation = [220, 640 + i * 48]
        show.width = 396
        show.height = 36
        row.text = ""
        show.text = ""
        row.color = "0xCFCFD9FF"
        show.color = "0xFAFAFFFF"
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
                m.top.findNode("epgCurrentRow").translation = [28, 636 + i * 48]
                m.top.findNode("epgNowPanel").visible = true
                m.top.findNode("epgNowLabel").visible = true
                m.top.findNode("epgNowPanel").translation = [620, 640 + i * 48]
                m.top.findNode("epgNowLabel").translation = [620, 640 + i * 48]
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
    UiCardSurface(w, h, color, showOutline)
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

    if style = "button" or style = "pill" then
        m.titleLabel.translation = [14, Int((h - 40) / 2)]
        m.titleLabel.width = w - 28
        m.titleLabel.height = 40
        m.titleLabel.horizAlign = "center"
        if not focused and not selected and m.top.isPrimary <> true then m.titleLabel.color = "0xDCDCE8FF"
        UiFont(m.titleLabel, typo.cardLarge, true)
    else if style = "category" or style = "season_pill" then
        catCountBadge = ""
        if m.top.badgeText <> invalid then catCountBadge = m.top.badgeText.Trim()
        m.titleLabel.translation = [22, Int((h - 40) / 2)]
        m.titleLabel.height = 40
        isBoldCat = (focused or selected or style = "season_pill")
        if isBoldCat then
            m.titleLabel.color = "0xFFFFFFFF"
            if style = "season_pill" then UiFont(m.titleLabel, typo.card, true) else UiFont(m.titleLabel, typo.cardLarge, true)
        else
            m.titleLabel.color = "0xDCDCE8FF"
            UiFont(m.titleLabel, typo.body, false)
        end if
        if catCountBadge <> "" then
            m.titleLabel.width = w - 88
            m.badgeBg.visible = true
            m.badgeBg.width = 48
            m.badgeBg.height = 30
            m.badgeBg.translation = [w - 62, Int((h - 30) / 2)]
            if style = "season_pill" then m.badgeBg.color = "0x1A133499" else m.badgeBg.color = "0x262152E0"
            m.badgeLabel.width = 48
            m.badgeLabel.height = 30
            m.badgeLabel.text = catCountBadge
            m.badgeLabel.color = "0xE6E7F5FF"
            UiFont(m.badgeLabel, typo.small, true)
        else
            m.titleLabel.width = w - 40
        end if
    else if style = "channel" then
        iconSize = 46
        iconY = Int((h - iconSize) / 2)
        m.titleLabel.translation = [138, Int((h - 40) / 2)]
        m.titleLabel.width = w - 202
        m.titleLabel.height = 40
        UiFont(m.titleLabel, typo.card, true)
        m.iconPoster.translation = [80, iconY]
        m.iconPoster.width = iconSize
        m.iconPoster.height = iconSize
        m.iconPoster.visible = (m.top.iconUri <> "" and m.posterFailed <> true)
        m.iconPoster.loadWidth = iconSize
        m.iconPoster.loadHeight = iconSize
        m.glyphBox.visible = not m.iconPoster.visible
        m.glyphBox.translation = [80, iconY]
        m.glyphBox.width = iconSize
        m.glyphBox.height = iconSize
        m.glyphBox.color = "0x261216FF"
        m.glyphLabel.width = iconSize
        m.glyphLabel.height = iconSize
        glyphTitle = m.top.titleText.Trim()
        if Len(glyphTitle) >= 2 then
            m.glyphLabel.text = UCase(Left(glyphTitle, 2))
        else
            m.glyphLabel.text = "TV"
        end if
        m.glyphLabel.color = "0xFAFAFFFF"
        UiFont(m.glyphLabel, typo.small, true)
        m.badgeBg.visible = (Instr(1, m.top.badgeText, "FAV") > 0)
        m.badgeBg.translation = [w - 62, Int((h - 34) / 2)]
        m.badgeBg.width = 52
        m.badgeBg.height = 34
        m.badgeLabel.text = "FAV"
        m.badgeLabel.width = 52
        m.badgeLabel.height = 34
        m.badgeLabel.color = "0xEB040BFF"
        UiFont(m.badgeLabel, typo.small, true)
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
    showBar = ((style = "landscape" or style = "episode") and m.top.progressRatio >= 0)
    track.visible = showBar
    fill.visible = showBar
    trackW = w
    if style = "episode" then
        textStart = 226
        track.translation = [textStart, h - 18]
        trackW = w - textStart - 18
        track.width = trackW
        track.color = "0xFFFFFF2E"
        fill.color = "0x6C5CE7FF"
        if selected or m.top.isCompleted = true then fill.color = "0x2EE08EFF"
    else
        track.translation = [0, artH - 6]
        track.width = w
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
    landscape = (m.top.figmaStyle = "landscape")
    UiCardSurface(w, h, "0x110F22FF", m.top.isFocused)
    outlineNode = m.top.findNode("figmaOutline")
    surfaceNode = m.top.findNode("figmaSurface")
    if surfaceNode <> invalid then surfaceNode.radius = 16
    if outlineNode <> invalid then
        outlineNode.radius = 19
        outlineNode.fillColor = "0xE83B48FF"
    end if
    m.bgRect.visible = false
    m.scrimPoster.visible = false
    m.focusFrame.visible = false
    m.scrimPoster.uri = ""
    m.focusFrame.uri = ""

    artwork = m.top.findNode("figmaArtwork")
    imageH = Int(w * 1.44)
    if h - imageH < 76 then imageH = h - 76
    if landscape then imageH = h - 72
    if imageH < 60 then imageH = 60
    artwork.visible = true
    artwork.translation = [4, 4]
    artwork.width = w - 8
    artwork.height = imageH - 4
    artwork.color = "0x141018FF"

    m.coverPoster.translation = [4, 4]
    m.coverPoster.width = w - 8
    m.coverPoster.height = imageH - 4
    m.coverPoster.loadWidth = Int(w - 8)
    m.coverPoster.loadHeight = Int(imageH - 4)
    if landscape then
        m.coverPoster.loadDisplayMode = "scaleToFit"
    else
        m.coverPoster.loadDisplayMode = "scaleToZoom"
    end if

    m.placeholderGlyph.visible = (not m.coverPoster.visible)
    m.placeholderGlyph.translation = [0, 0]
    m.placeholderGlyph.width = w
    m.placeholderGlyph.height = imageH
    m.placeholderGlyph.color = "0xCFCFD9FF"
    UiFont(m.placeholderGlyph, typo.section, true)

    m.titleLabel.translation = [8, imageH + 5]
    m.titleLabel.width = w - 16
    m.titleLabel.height = 68
    m.titleLabel.wrap = true
    m.titleLabel.vertAlign = "top"
    m.titleLabel.maxLines = 2
    if m.top.isFocused then
        m.titleLabel.color = "0xFFFFFFFF"
    else
        m.titleLabel.color = "0xFAFAFFFF"
    end if
    UiFont(m.titleLabel, typo.card, true)

    m.metaLabel.visible = false
    m.metaLabel.translation = [8, imageH + 72]
    m.metaLabel.height = 32
    m.metaLabel.color = "0xCFCFD9FF"
    UiFont(m.metaLabel, typo.small, false)

    m.badgeRect.visible = false
    favorite = (m.top.ratingText = "FAV" or m.top.ratingText = "Favorito")
    m.ratingBg.visible = favorite
    m.ratingBg.translation = [w - 58, 12]
    m.ratingBg.width = 46
    m.ratingBg.height = 46
    m.ratingBg.color = "0x00000000"
    m.ratingLabel.text = "FAV"
    m.ratingLabel.color = "0xFFFFFFFF"
    m.ratingLabel.width = 46
    m.ratingLabel.height = 46
    UiFont(m.ratingLabel, typo.small, true)

    circle = m.top.findNode("figmaHeartCircle")
    circle.visible = favorite
    circle.panelWidth = 46
    circle.panelHeight = 46
    circle.radius = 23
    circle.translation = [w - 58, 12]

    track = m.top.findNode("figmaProgressTrack")
    fill = m.top.findNode("figmaProgressFill")
    track.visible = (m.top.progressRatio >= 0)
    fill.visible = track.visible
    track.translation = [0, imageH - 6]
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
