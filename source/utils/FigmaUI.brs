' Original Figma geometry with v1.7.0 navigation/card overrides requested after physical QA.
' Keep the existing 1920x1080 logical space (2/3 scale at 1280x720).
' Roku scales the whole scene proportionally for HD; no Render-thread catalog IO.
sub UiFont(label as dynamic, size as integer, bold = false as boolean)
    if label = invalid then return
    label.font = "font:SmallSystemFont"
    if bold then label.font = "font:SmallBoldSystemFont"
    if type(label.font) = "roSGNode" then label.font.size = size
end sub

function SectionPageSize() as integer
    size = m.gridColsCount * m.gridRowsCount
    if m.top.figmaEnabled = true and size > 8 then size = 8
    return size
end function

function SectionCategoryCapacity() as integer
    if m.top.figmaEnabled <> true then return 8
    if m.currentSectionKey = "favorites" then return 4
    return 11
end function

sub UiSectionLayout()
    if m.top.figmaEnabled <> true then return
    isLive = m.currentSectionKey = "live"
    cats = m.top.findNode("categoryContainer")
    items = m.top.findNode("itemsContainer")
    vertical = m.currentSectionKey <> "favorites"
    m.top.findNode("categoryPanel").visible = vertical
    m.top.findNode("categoryPanel").panelWidth = 360
    m.top.findNode("channelsPanel").visible = isLive
    m.sidebarHeaderLabel.visible = vertical
    subtitles={live:"Assista aos seus canais favoritos em tempo real",movies:"Um catálogo completo com os melhores filmes",series:"Suas séries favoritas, completas e atualizadas",favorites:"Seus favoritos em um só lugar"}
    if subtitles.DoesExist(m.currentSectionKey) then m.sectionSubtitleLabel.text=subtitles[m.currentSectionKey]
    if isLive then
        m.sidebarHeaderLabel.text="☷  Categorias"
        m.itemsHeaderLabel.text="☷  Canais ("+SafeToInt(m.totalItems,0).ToStr()+")"
    end if
    m.top.findNode("detailTitleLabel").visible = not isLive
    m.top.findNode("detailBodyLabel").visible = not isLive
    if isLive then
        cats.translation = [30,155]
        items.translation = [420,155]
        m.top.findNode("channelsPanel").panelWidth=675
        m.itemsHeaderLabel.translation = [22,18]
        m.itemsHeaderLabel.height=33
        m.itemsPageLabel.translation = [0,810]
    else
        cats.translation = [30,155]
        items.translation = [420,155]
        m.itemsHeaderLabel.translation = [0,900]
        m.itemsHeaderLabel.height=24
        m.itemsPageLabel.translation = [900,900]
        if m.currentSectionKey = "favorites" then
            cats.translation=[380,140]
            items.translation=[380,210]
            m.itemsHeaderLabel.translation=[0,850]
            m.itemsPageLabel.translation=[900,850]
            m.sectionSubtitleLabel.visible=false
        end if
    end if
    m.sectionSubtitleLabel.visible=m.currentSectionKey<>"favorites"
    m.sectionTitleLabel.translation=[45,42]
    if m.currentSectionKey="favorites" then m.sectionTitleLabel.translation=[380,42]
    m.sectionSubtitleLabel.translation=[47,98]
    m.top.findNode("detailTitleLabel").visible=false
    m.top.findNode("detailBodyLabel").visible=false
    m.top.findNode("btnSearch").visible=false
    for i = 0 to m.catSlots.Count()-1
        m.catSlots[i].figmaStyle = "pill"
        if vertical then
            m.catSlots[i].translation = [12,86+i*66]
            m.catSlots[i].cardWidth = 336
            m.catSlots[i].cardHeight = 54
            m.catSlots[i].figmaStyle = "category"
        else
            w = 145 : gap = 165
            if m.currentSectionKey = "series" then
                w = 170 : gap = 190
            else if m.currentSectionKey = "favorites" then
                w = 160 : gap = 180
            end if
            m.catSlots[i].translation = [i*gap,0]
            m.catSlots[i].cardWidth = w
            m.catSlots[i].cardHeight = 48
        end if
        if i < 8 then
        if isLive then
            m.itemSlots[i].translation = [12,86+i*69]
            m.itemSlots[i].cardWidth = 651
            m.itemSlots[i].cardHeight = 58
            m.itemSlots[i].figmaStyle = "channel"
        end if
        cols = 4 : w = 255 : h = 445 : gap = 365 : rowGap = 450
        if m.currentSectionKey = "favorites" then
            cols = 4 : w = 240 : h = 420 : gap = 360 : rowGap = 425
        end if
        m.posterSlots[i].translation = [(i mod cols)*gap,Int(i/cols)*rowGap]
        m.posterSlots[i].cardWidth = w
        m.posterSlots[i].cardHeight = h
        m.posterSlots[i].figmaStyle = "poster"
        end if
    end for
    UiFont(m.sectionTitleLabel,46,true)
    UiFont(m.sectionSubtitleLabel,21)
    UiFont(m.sidebarHeaderLabel,27,true)
    UiFont(m.itemsHeaderLabel,27,true)
    if not isLive then UiFont(m.itemsHeaderLabel,18,true)
    UiFont(m.itemsPageLabel,18)
    print "[JESSFLIX_LOG][UI_SECTION_RENDER] section=" + m.currentSectionKey
end sub

function UiSectionKey(key as string) as boolean
    if m.top.figmaEnabled <> true then return false
    if m.focusZone="top" then m.focusZone="sidebar"
    if m.currentSectionKey="favorites" and key="left" and m.focusZone="sidebar" and m.catIndex=0 then
        m.top.globalSidebarRequest=true
        return true
    end if
    if m.currentSectionKey="favorites" and m.focusZone="sidebar" then
        if key="left" or key="right" then
            if key="left" and m.catIndex>0 then m.catIndex=m.catIndex-1
            if key="right" and m.catIndex+1<m.allCategories.Count() then m.catIndex=m.catIndex+1
            renderSidebar():updateVisualFocus():return true
        else if key="down" then
            if m.visibleItems.Count()>0 then m.focusZone="grid"
            updateVisualFocus():return true
        else if key="up" then
            return true
        end if
    end if
    if m.focusZone="grid" and key="up" and m.gridRow=0 and m.itemPage=0 then
        m.focusZone="sidebar"
        updateVisualFocus()
        return true
    end if
    if m.currentSectionKey <> "favorites" then
        ' Vertical category navigation is handled by the bounded Section controller.
        if m.focusZone="sidebar" and (key="left" or (key="up" and m.catIndex=0)) then return true
    end if
    if m.currentSectionKey = "live" and m.focusZone = "grid" and key = "right" then
        m.focusZone = "epg"
        updateVisualFocus()
        m.top.findNode("epgTitle").color = "0xEB040BFF"
        return true
    end if
    if m.focusZone = "epg" then
        if key = "back" then return false
        if key = "left" then
            m.focusZone = "grid"
            updateVisualFocus()
            m.top.findNode("epgTitle").color = "0xF7F7FAFF"
        end if
        return true
    end if
    return false
end function

sub UiHomeLayout()
    if m.top.figmaEnabled <> true then return
    m.moviesRowTitleLabel.text = "Novos Filmes"
    m.seriesRowTitleLabel.text = "Séries em Destaque"
    nextY=525
    for each row in m.dynamicRows
        y=nextY
        isContinue=false
        if row.cards.Count()>0 then isContinue=(row.cards[0].id="cwCard0")
        row.topY = y
        row.height = 470
        if isContinue then row.height=270
        for i = 0 to row.cards.Count()-1
            card = row.cards[i]
            card.figmaStyle = "poster"
            card.cardWidth = 240
            card.cardHeight = 420
            card.translation = [i*280,50]
            if isContinue then
                card.cardWidth = 340
                card.figmaStyle = "landscape"
                card.cardHeight = 230
                card.translation = [i*370,50]
            end if
        end for
        if row.cards.Count()>0 then
            if row.cards[0].id="cwCard0" then m.cwRowGroup.translation=[365,y]
            if row.cards[0].id="movCard0" then m.moviesRowGroup.translation=[365,y]
            if row.cards[0].id="serCard0" then m.seriesRowGroup.translation=[365,y]
        end if
        nextY=y+row.height+30
        if isContinue then nextY=y+row.height+15
    end for
    m.top.findNode("viewportContainer").translation = [0,0]
    UiFont(m.heroTitleLabel,56,true)
    UiFont(m.heroBadgeLabel,18,true)
    UiFont(m.heroMetaLabel,20)
    UiFont(m.heroPlotLabel,21)
    UiFont(m.moviesRowTitleLabel,28,true)
    UiFont(m.seriesRowTitleLabel,28,true)
end sub

function UiHomeKey(key as string) as boolean
    if m.top.figmaEnabled <> true then return false
    if m.focusRow = 0 then m.focusRow = 1
    if key = "left" and m.focusCol = 0 then
        m.top.globalSidebarRequest = true
        return true
    end if
    if m.focusRow = 1 then
        if key = "up" then
            m.top.globalSidebarRequest = true
        else if key = "left" then
            m.focusCol = 0
        else if key = "right" then
            m.focusCol = 1
        else if key = "down" then
            if m.dynamicRows.Count() > 0 then m.focusRow = 2
            m.focusCol = 0
        else if key = "OK" or key = "play" then
            if m.heroFeaturedItem <> invalid then
                actionType="open_item"
                if m.focusCol=0 then actionType="play_item"
                m.top.selectedAction = {type:actionType,item:m.heroFeaturedItem,title:SafeToString(m.heroFeaturedItem.title,"")}
            end if
        else
            return false
        end if
        refreshFocusVisuals()
        updateViewportScroll()
        return true
    end if
    return false
end function

sub UiEpgRows()
    if m.top.figmaEnabled <> true then return
    now = CreateObject("roDateTime").AsSeconds()
    date=CreateObject("roDateTime"):date.ToLocalTime()
    m.top.findNode("epgDate").text="Hoje, "+Right("0"+date.GetDayOfMonth().ToStr(),2)+"/"+Right("0"+date.GetMonth().ToStr(),2)
    m.top.findNode("epgCurrentRow").visible=false
    m.top.findNode("epgNowPanel").visible=false
    m.top.findNode("epgNowLabel").visible=false
    for i=0 to 4
        row=m.top.findNode("epgRow"+i.ToStr())
        show=m.top.findNode("epgShow"+i.ToStr())
        row.text="":show.text=""
        row.color="0x9E9EA8FF":show.color="0xF7F7FAFF"
        UiFont(row,16):UiFont(show,16)
    end for
    if m.liveEpgEntries.Count()=0 then
        m.top.findNode("epgRow0").text="Programação indisponível"
        m.top.findNode("epgRow0").width=650
        return
    end if
    m.top.findNode("epgRow0").width=150
    start=0
    for i=0 to m.liveEpgEntries.Count()-1
        entry=m.liveEpgEntries[i]
        if entry.start<=now and entry.finish>now then
            start=i-1
            if start<0 then start=0
            exit for
        end if
    end for
    for i=0 to 4
        if start+i<m.liveEpgEntries.Count() then
            entry=m.liveEpgEntries[start+i]
            row=m.top.findNode("epgRow"+i.ToStr())
            show=m.top.findNode("epgShow"+i.ToStr())
            row.text=EpgWindow(entry.start,entry.finish)
            show.text=entry.title
            if entry.start<=now and entry.finish>now then
                row.color="0xF7F7FAFF"
                m.top.findNode("epgCurrentRow").visible=true
                m.top.findNode("epgCurrentRow").translation=[28,647+i*36]
                m.top.findNode("epgNowPanel").visible=true:m.top.findNode("epgNowLabel").visible=true
                m.top.findNode("epgNowPanel").translation=[628,651+i*36]
                m.top.findNode("epgNowLabel").translation=[628,651+i*36]
            end if
        end if
    end for
end sub

sub UiCardSurface(w as float,h as float,color as string,focused as boolean)
    outline=m.top.findNode("figmaOutline")
    surface=m.top.findNode("figmaSurface")
    outline.visible=focused:surface.visible=true
    outline.translation=[-3,-3]:outline.panelWidth=w+6:outline.panelHeight=h+6
    surface.panelWidth=w:surface.panelHeight=h:surface.fillColor=color
end sub

sub UiFocusableLayout()
    w=m.top.cardWidth:h=m.top.cardHeight:style=m.top.figmaStyle
    focused=m.top.isFocused
    color="0x121214FF"
    if style="category" or style="channel" or style="search" then color="0x09090BFF"
    if style="channel" and focused then color="0x610306FF"
    if m.top.isPrimary=true then color="0xEB040BFF"
    if style="landscape" then color="0x0E0A0DFF"
    if style="settings" then color="0x09090BFF"
    if m.top.isSelected=true then color="0xEB040BFF"
    if focused and (style="pill" or style="category" or style="button") then color="0xEB040BFF"
    UiCardSurface(w,h,color,focused)
    m.top.findNode("figmaOutline").fillColor="0xEB040BFF"
    if m.top.isPrimary=true then m.top.findNode("figmaOutline").fillColor="0xF7F7FAFF"
    radius=12
    if style="search" then radius=16
    m.top.findNode("figmaSurface").radius=radius
    m.top.findNode("figmaOutline").radius=radius+3
    chevron=m.top.findNode("figmaChevron")
    chevron.visible=(style="settings")
    chevron.translation=[w-70,46]
    UiFont(chevron,34)
    if style="settings" and not focused then m.top.findNode("figmaSurface").visible=false
    artwork=m.top.findNode("figmaArtwork")
    artwork.visible=(style="landscape")
    artwork.width=w:artwork.height=h-62:artwork.color="0x260B0EFF"
    number=m.top.findNode("figmaChannelNumber")
    number.visible=(style="channel"):number.text=m.top.itemNumber
    UiFont(number,17)
    m.glowRect.visible=false:m.borderRect.visible=false:m.surfaceRect.visible=false
    m.accentStripe.visible=false:m.glyphBox.visible=false:m.iconFrame.visible=false
    m.liveDot.visible=false:m.badgeBg.visible=false:m.heroFooterLabel.visible=false
    m.titleLabel.translation=[18,9]:m.titleLabel.width=w-36:m.titleLabel.height=24
    m.titleLabel.vertAlign="top":m.subtitleLabel.vertAlign="top"
    m.titleLabel.color="0xF7F7FAFF":m.titleLabel.wrap=false
    if m.top.isEnabled=false then m.titleLabel.color="0x777780FF"
    m.subtitleLabel.visible=false:m.iconPoster.visible=false
    m.progressTrack.visible=false
    UiFont(m.titleLabel,20,true)
    if style="button" then
        y=Int((h-24)/2)
        if h=72 then y=21
        m.titleLabel.translation=[18,y]:m.titleLabel.height=24
    else if style="category" then
        m.titleLabel.translation=[13,13]:m.titleLabel.width=w-26:m.titleLabel.height=22:UiFont(m.titleLabel,18)
    else if style="channel" then
        m.titleLabel.translation=[123,15]:m.titleLabel.width=w-186:m.titleLabel.height=23:UiFont(m.titleLabel,19,true)
        m.iconPoster.translation=[68,10]:m.iconPoster.width=38:m.iconPoster.height=38
        m.iconPoster.visible=(m.top.iconUri<>"" and m.posterFailed<>true)
        m.iconPoster.loadWidth=38:m.iconPoster.loadHeight=38
        m.glyphBox.visible=not m.iconPoster.visible:m.glyphBox.translation=[68,10]:m.glyphBox.width=38:m.glyphBox.height=38
        m.glyphLabel.width=38:m.glyphLabel.height=38:m.glyphLabel.text=Left(m.top.titleText,2):m.glyphLabel.color="0xF7F7FAFF"
        m.badgeBg.visible=(Instr(1,m.top.badgeText,"★")>0)
        m.badgeBg.translation=[w-46,10]:m.badgeBg.width=35:m.badgeBg.height=30
        m.badgeLabel.text="♥":m.badgeLabel.width=35:m.badgeLabel.color="0xEB040BFF"
    else if style="settings" then
        m.titleLabel.translation=[28,28]:m.titleLabel.width=w-70:m.titleLabel.height=29:UiFont(m.titleLabel,24,true)
        m.subtitleLabel.visible=true:m.subtitleLabel.translation=[28,68]:m.subtitleLabel.width=w-70:m.subtitleLabel.height=22
        m.subtitleLabel.color="0x9E9EA8FF":UiFont(m.subtitleLabel,18)
    else if style="search" then
        m.titleLabel.translation=[78,18]:m.titleLabel.height=27:UiFont(m.titleLabel,22)
    else if style="landscape" then
        m.titleLabel.translation=[8,h-54]:m.titleLabel.width=w-16:m.titleLabel.height=48:m.titleLabel.wrap=true:m.titleLabel.maxLines=2:UiFont(m.titleLabel,21,true)
        m.iconPoster.translation=[0,0]:m.iconPoster.width=w:m.iconPoster.height=h-62
        m.iconPoster.visible=(m.top.iconUri<>"" and m.posterFailed<>true)
        m.iconPoster.loadWidth=Int(w):m.iconPoster.loadHeight=Int(h-62)
        m.iconPoster.loadDisplayMode="scaleToZoom"
    end if
    track=m.top.findNode("figmaProgressTrack"):fill=m.top.findNode("figmaProgressFill")
    track.visible=(style="landscape" and m.top.progressRatio>=0)
    fill.visible=track.visible
    track.translation=[0,h-66]:track.width=w
    fill.translation=track.translation
    ratio=m.top.progressRatio
    if ratio<0 then ratio=0
    if ratio>1 then ratio=1
    fill.width=w*ratio
end sub

sub UiPosterLayout()
    w=m.top.cardWidth:h=m.top.cardHeight
    landscape=m.top.figmaStyle="landscape"
    UiCardSurface(w,h,"0x0E0A11FF",m.top.isFocused)
    m.bgRect.visible=false:m.scrimPoster.visible=false:m.focusFrame.visible=false
    m.scrimPoster.uri="":m.focusFrame.uri=""
    artwork=m.top.findNode("figmaArtwork")
    imageH=Int(w*1.5)
    if landscape then imageH=h-62
    artwork.visible=true:artwork.width=w:artwork.height=imageH:artwork.color="0x121214FF"
    m.placeholderGlyph.visible=false
    m.coverPoster.translation=[0,0]:m.coverPoster.width=w:m.coverPoster.height=imageH
    m.coverPoster.loadWidth=Int(w):m.coverPoster.loadHeight=imageH
    m.coverPoster.loadDisplayMode="scaleToZoom"
    m.titleLabel.translation=[4,imageH+8]
    m.titleLabel.width=w-8:m.titleLabel.height=48:m.titleLabel.wrap=true
    m.titleLabel.vertAlign="top":m.titleLabel.maxLines=2
    m.titleLabel.color="0xF7F7FAFF":UiFont(m.titleLabel,21,true)
    m.metaLabel.visible=false:m.metaLabel.translation=[4,imageH+58]
    m.metaLabel.color="0x9E9EA8FF":UiFont(m.metaLabel,15)
    m.badgeRect.visible=false
    favorite=(m.top.ratingText="★" or m.top.ratingText="♥")
    m.ratingBg.visible=favorite:m.ratingBg.translation=[w-50,12]:m.ratingBg.width=38:m.ratingBg.height=38
    m.ratingBg.color="0x00000000":m.ratingLabel.text="♥":m.ratingLabel.color="0xF7F7FAFF":m.ratingLabel.width=38
    circle=m.top.findNode("figmaHeartCircle")
    circle.visible=favorite:circle.translation=[w-50,12]
    track=m.top.findNode("figmaProgressTrack"):fill=m.top.findNode("figmaProgressFill")
    track.visible=(m.top.progressRatio>=0):fill.visible=track.visible
    track.translation=[0,imageH-6]:track.width=w:fill.translation=track.translation
    ratio=m.top.progressRatio
    if ratio<0 then ratio=0
    if ratio>1 then ratio=1
    fill.width=w*ratio
end sub

sub UiSettingsMain()
    m.top.findNode("settingsDivider0").visible=true
    m.top.findNode("settingsDivider1").visible=true
    m.inFigmaDetails=false
    m.top.findNode("settingsDetailPanel").visible=false
    m.top.findNode("optLogout").visible=false
    ids=["optManageConnection","optManageCategories","optClearTempCache"]
    m.top.findNode("optSyncCatalog").visible=false
    m.top.findNode("optLanTransfer").visible=false
    titles=["Conta","Categorias ocultas","Diagnóstico"]
    descriptions=["Dados da conta e status da conexão","Escolha categorias para ocultar em TV, Filmes e Séries","Status do catálogo e informações técnicas"]
    for i=0 to 2
        card=m.top.findNode(ids[i])
        card.translation=[380,160+i*132]:card.cardWidth=1100:card.cardHeight=132
        card.titleText=titles[i]:card.subtitleText=descriptions[i]:card.visible=true
        card.isFocused=(m.figmaGroup=i and m.top.sidebarFocused<>true)
    end for
    m.top.findNode("optExitApp").visible=false
    m.top.findNode("optExitApp").translation=[1510,820]
    m.top.findNode("optExitApp").cardWidth=320:m.top.findNode("optExitApp").cardHeight=72
    m.top.findNode("optExitApp").titleText="Sair do aplicativo"
    m.top.findNode("optExitApp").isFocused=(m.figmaGroup=3 and m.top.sidebarFocused<>true)
    UiFont(m.top.findNode("settingsTitle"),46,true)
    UiFont(m.top.findNode("settingsSubtitle"),21)
end sub

sub UiSettingsDetails()
    m.confirmClearPending=false
    m.top.findNode("settingsDivider0").visible=false
    m.top.findNode("settingsDivider1").visible=false
    m.inFigmaDetails=true
    m.top.findNode("settingsDetailPanel").visible=true
    for each card in m.options
        card.visible=false
    end for
    m.detailOptions=[]
    if m.figmaGroup=0 then m.detailOptions=[0,2,4,5]
    if m.figmaGroup=2 then m.detailOptions=[1,3]
    titles=["Configurar conta / fonte","Atualizar catálogo","Transferência pela rede local","Limpar cache temporário","Desconectar","Sair do aplicativo","Categorias ocultas"]
    for i=0 to m.detailOptions.Count()-1
        index=m.detailOptions[i]:card=m.options[index]
        card.visible=true:card.translation=[408,220+i*130]:card.cardWidth=440:card.cardHeight=110
        card.titleText=titles[index]:card.subtitleText="Pressione OK":card.isFocused=(i=0)
    end for
    m.detailCursor=0
    if m.detailOptions.Count()>0 then m.focusIndex=m.detailOptions[0]
    refreshDiagnosticPanel()
    m.panelTitleLabel.translation=[408,188]:m.panelTitleLabel.width=1000
    m.panelBodyLabel.translation=[880,248]:m.panelBodyLabel.width=560

end sub

function UiSettingsKey(key as string) as boolean
    if m.top.figmaEnabled<>true then return false
    if m.figmaGroup=invalid then m.figmaGroup=0
    if m.inFigmaDetails=true then
        if key="back" then
            UiSettingsMain():return true
        else if key="up" or key="down" then
            m.confirmClearPending=false
            if key="up" and m.detailCursor>0 then m.detailCursor=m.detailCursor-1
            if key="down" and m.detailCursor+1<m.detailOptions.Count() then m.detailCursor=m.detailCursor+1
            if m.detailOptions.Count()>0 then
                m.focusIndex=m.detailOptions[m.detailCursor]
                updateVisualFocus()
            end if
            return true
        else if key="OK" then
            if m.detailOptions.Count()>0 then executeSelectedOption()
            return true
        end if
    else
        if key="left" then
            m.top.globalSidebarRequest=true:return true
        else if key="up" or key="down" then
            if key="up" and m.figmaGroup>0 then m.figmaGroup=m.figmaGroup-1
            if key="down" and m.figmaGroup<2 then m.figmaGroup=m.figmaGroup+1
            UiSettingsMain():return true
        else if key="OK" then
            if m.figmaGroup=1 then
                m.top.settingsAction={action:"manage_categories"}
            else if m.figmaGroup=3 then
                m.top.settingsAction={action:"exit_app"}
            else
                UiSettingsDetails()
            end if
            return true
        end if
    end if
    return false
end function

sub onSidebarFocusChanged()
    view=m.top.figmaView
    if view="home" then
        refreshFocusVisuals()
    else if view="section" or view="search" then
        updateVisualFocus()
    else if view="settings" then
        if m.inFigmaDetails=true then
            updateVisualFocus()
        else
            UiSettingsMain()
        end if
    end if
end sub
