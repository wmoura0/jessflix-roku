' =============================================================================
' PosterItemCard.brs — Renderização de pôster cinematográfico sem bordas pesadas
' Halo suave com card_focus_ring.png e suporte a aspect ratio dinâmico
' =============================================================================
sub init()
    m.bgRect = m.top.findNode("bgRect")
    m.placeholderGlyph = m.top.findNode("placeholderGlyph")
    m.coverPoster = m.top.findNode("coverPoster")
    m.scrimPoster = m.top.findNode("scrimPoster")
    m.badgeRect = m.top.findNode("badgeRect")
    m.badgeLabel = m.top.findNode("badgeLabel")
    m.ratingBg = m.top.findNode("ratingBg")
    m.ratingLabel = m.top.findNode("ratingLabel")
    m.titleLabel = m.top.findNode("titleLabel")
    m.metaLabel = m.top.findNode("metaLabel")
    m.focusFrame = m.top.findNode("focusFrame")

    m.lastUri = ""
    m.coverPoster.observeField("loadStatus", "onCoverLoadStatus")
    m.posterCardBg = m.top.findNode("posterCardBg")
    if m.posterCardBg <> invalid then m.posterCardBg.observeField("loadStatus", "onUiAssetLoadStatus")
    if m.focusFrame <> invalid then m.focusFrame.observeField("loadStatus", "onUiAssetLoadStatus")

    onCardChanged()
    onFocusChanged()
end sub

sub onUiAssetLoadStatus(evt as object)
    if evt = invalid then return
    node = evt.getRoSGNode()
    if node <> invalid and node.loadStatus = "failed" then
        print "[UI_ASSET_ERR] component=PosterItemCard id=" + node.id + " uri=" + node.uri
    end if
end sub

sub onCoverLoadStatus()
    st = m.coverPoster.loadStatus
    if st = "failed" then
        m.coverPoster.visible = false
        m.placeholderGlyph.visible = true
    else if st = "ready" then
        m.coverPoster.visible = true
        m.placeholderGlyph.visible = false
    end if
end sub

sub onCardChanged()
    w = m.top.cardWidth
    h = m.top.cardHeight
    if w <= 0 then w = 276
    if h <= 0 then h = 390

    m.coverPoster.loadWidth=Int(w)
    m.coverPoster.loadHeight=Int(h)
    m.bgRect.width = w
    m.bgRect.height = h

    m.placeholderGlyph.width = w
    m.placeholderGlyph.height = h - 80

    ' Para canais ao vivo (AO VIVO / CANAL), preserva logos usando scaleToFit com padding
    bUpper = UCase(m.top.badgeText)
    if Instr(1, bUpper, "VIVO") > 0 or Instr(1, bUpper, "CANAL") > 0 or h < 260 then
        m.coverPoster.loadDisplayMode = "scaleToFit"
        m.coverPoster.translation = [16, 16]
        m.coverPoster.width = w - 32
        m.coverPoster.height = h - 88
    else
        m.coverPoster.loadDisplayMode = "scaleToZoom"
        m.coverPoster.translation = [0, 0]
        m.coverPoster.width = w
        m.coverPoster.height = h
    end if

    scrimH = h * 0.45
    if scrimH < 120 then scrimH = 120
    m.scrimPoster.translation = [0, h - scrimH]
    m.scrimPoster.width = w
    m.scrimPoster.height = scrimH

    typo = GetTypography()
    m.ratingBg.translation = [w - 108, 12]
    m.titleLabel.translation = [12, h - 88]
    m.titleLabel.width = w - 24
    m.titleLabel.height = 68
    m.metaLabel.translation = [12, h - 32]
    m.metaLabel.width = w - 24
    m.metaLabel.height = 28
    UiFont(m.titleLabel, typo.card, true)
    UiFont(m.metaLabel, typo.small, false)
    UiFont(m.badgeLabel, typo.small, true)
    UiFont(m.ratingLabel, typo.small, true)

    m.focusFrame.translation = [-6, -6]
    m.focusFrame.width = w + 12
    m.focusFrame.height = h + 12

    u = m.top.iconUri
    if u <> m.lastUri then
        m.lastUri = u
        if u <> invalid and (Left(LCase(u.Trim()), 7) = "http://" or Left(LCase(u.Trim()), 8) = "https://") then
            m.coverPoster.uri = OptimizeTmdbImageUrl(u.Trim(), false)
            m.coverPoster.visible = true
            m.placeholderGlyph.visible = false
        else
            m.coverPoster.uri = ""
            m.coverPoster.visible = false
            m.placeholderGlyph.visible = true
        end if
    else if u = invalid or u = "" then
        m.coverPoster.visible = false
        m.placeholderGlyph.visible = true
    end if

    tStr = m.top.titleText
    m.titleLabel.text = tStr
    m.metaLabel.text = m.top.metaText

    if tStr <> invalid and Len(tStr.Trim()) >= 2 then
        m.placeholderGlyph.text = UCase(Left(tStr.Trim(), 2))
    else
        m.placeholderGlyph.text = "JF"
    end if

    if m.top.badgeText <> "" then
        m.badgeRect.visible = true
        m.badgeLabel.text = m.top.badgeText
    else
        m.badgeRect.visible = false
    end if

    if m.top.ratingText <> "" and m.top.ratingText <> "0" then
        m.ratingBg.visible = true
        if Instr(1, m.top.ratingText, "Nota") > 0 or Instr(1, m.top.ratingText, "FAV") > 0 then
            m.ratingLabel.text = m.top.ratingText
        else
            m.ratingLabel.text = m.top.ratingText
        end if
    else
        m.ratingBg.visible = false
        m.ratingLabel.text = ""
    end if

    onFocusChanged()
end sub

sub onFocusChanged()
    m.metaLabel.visible = m.top.isFocused
    m.badgeRect.visible = (m.top.isFocused and m.top.badgeText <> "")
    m.ratingBg.visible = (m.top.isFocused and m.top.ratingText <> "" and m.top.ratingText <> "0")
    if m.top.isFocused then
        m.focusFrame.visible = true
        m.titleLabel.color = "0xFFFFFFFF"
        m.metaLabel.color = "0xEB040BFF"
        m.badgeLabel.color = "0xEB040BFF"
    else
        m.focusFrame.visible = false
        m.titleLabel.color = "0xF7F7FAFF"
        m.metaLabel.color = "0xCFCFD9FF"
        m.badgeLabel.color = "0xCFCFD9FF"
    end if
    if m.top.figmaStyle <> "" then UiPosterLayout()
end sub
