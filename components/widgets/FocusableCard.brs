' =============================================================================
' FocusableCard.brs — Layout adaptativo, brilho ciano D-Pad (#00E5FF) e ícones
' =============================================================================
sub init()
    m.glowRect = m.top.findNode("glowRect")
    m.borderRect = m.top.findNode("borderRect")
    m.surfaceRect = m.top.findNode("surfaceRect")
    m.accentStripe = m.top.findNode("accentStripe")
    m.glyphBox = m.top.findNode("glyphBox")
    m.glyphLabel = m.top.findNode("glyphLabel")
    m.iconFrame = m.top.findNode("iconFrame")
    m.iconPoster = m.top.findNode("iconPoster")
    m.badgeBg = m.top.findNode("badgeBg")
    m.badgeLabel = m.top.findNode("badgeLabel")
    m.liveDot = m.top.findNode("liveDot")
    m.titleLabel = m.top.findNode("titleLabel")
    m.subtitleLabel = m.top.findNode("subtitleLabel")
    m.progressTrack = m.top.findNode("progressTrack")
    m.progressFill = m.top.findNode("progressFill")

    m.posterFailed = false
    m.fallbackAttempted = false
    m.lastUri = ""
    m.lastFallbackUri = ""
    m.iconPoster.observeField("loadStatus", "onPosterLoadStatusChanged")

    onLayoutChanged()
    onContentChanged()
    onFocusVisualChanged()
end sub

sub onPosterLoadStatusChanged()
    st = m.iconPoster.loadStatus
    if st = "failed" then
        fb = m.top.fallbackIconUri
        if fb <> invalid then fb = fb.Trim() else fb = ""
        if not m.fallbackAttempted and fb <> "" and fb <> m.iconPoster.uri then
            fbLow = LCase(fb)
            if Left(fbLow, 7) = "http://" or Left(fbLow, 8) = "https://" or Left(fbLow, 5) = "pkg:/" then
                m.fallbackAttempted = true
                m.posterFailed = false
                m.iconPoster.uri = fb
                return
            end if
        end if
        m.posterFailed = true
        m.iconPoster.uri = ""
        onLayoutChanged()
    else if st = "ready" then
        m.posterFailed = false
        onLayoutChanged()
    end if
end sub

function hasDisplayableIcon() as boolean
    if m.top.cardHeight < 76 or m.top.cardWidth < 380 then return false
    u = m.iconPoster.uri
    if u = invalid or u = "" then u = m.top.iconUri
    if u = invalid or u = "" then return false
    lu = LCase(u.Trim())
    if Left(lu, 7) <> "http://" and Left(lu, 8) <> "https://" and Left(lu, 5) <> "pkg:/" then return false
    if m.posterFailed then return false
    return true
end function

sub onLayoutChanged()
    w = m.top.cardWidth
    h = m.top.cardHeight
    if w <= 0 then w = 360
    if h <= 0 then h = 140

    borderThickness = 2
    if m.top.isFocused then borderThickness = 4

    m.iconPoster.loadWidth=Int(w)
    m.iconPoster.loadHeight=Int(h)
    m.glowRect.width = w + 8
    m.glowRect.height = h + 8

    m.borderRect.width = w
    m.borderRect.height = h

    m.surfaceRect.translation = [borderThickness, borderThickness]
    m.surfaceRect.width = w - (borderThickness * 2)
    m.surfaceRect.height = h - (borderThickness * 2)

    m.accentStripe.translation = [borderThickness, borderThickness]
    m.accentStripe.height = h - (borderThickness * 2)

    badgeW = 124
    m.badgeBg.width = badgeW
    m.badgeBg.translation = [w - badgeW - 18, 16]

    showIcon = hasDisplayableIcon()
    glyphTxt = m.top.glyphText
    hasGlyph = (glyphTxt <> invalid and glyphTxt <> "" and not showIcon)

    textLeftX = 24
    if showIcon then
        m.glyphBox.visible = false
        boxSize = 80
        if h >= 156 then
            boxSize = 100
        else if h < 126 then
            boxSize = h - 28
        end if
        boxY = (h - boxSize) / 2
        m.iconFrame.visible = true
        m.iconFrame.translation = [18, boxY]
        m.iconFrame.width = boxSize
        m.iconFrame.height = boxSize

        m.iconPoster.visible = true
        m.iconPoster.translation = [22, boxY + 4]
        m.iconPoster.width = boxSize - 8
        m.iconPoster.height = boxSize - 8
        textLeftX = 18 + boxSize + 18
    else if hasGlyph then
        m.iconFrame.visible = false
        m.iconPoster.visible = false
        gSize = 50
        if h < 100 then gSize = 42
        gY = (h - gSize) / 2
        m.glyphBox.visible = true
        m.glyphBox.translation = [20, gY]
        m.glyphBox.width = gSize
        m.glyphBox.height = gSize
        m.glyphLabel.width = gSize
        m.glyphLabel.height = gSize
        m.glyphLabel.text = glyphTxt
        textLeftX = 20 + gSize + 16
    else
        m.iconFrame.visible = false
        m.iconPoster.visible = false
        m.glyphBox.visible = false
    end if

    badgeReserve = 24
    if m.top.badgeText <> "" then badgeReserve = badgeW + 28

    titleAvailW = w - textLeftX - badgeReserve
    if titleAvailW < 90 then titleAvailW = w - textLeftX - 24
    subAvailW = w - textLeftX - 22

    m.titleLabel.width = titleAvailW
    m.subtitleLabel.width = subAvailW

    m.liveDot.visible = false
    m.badgeLabel.translation = [0, 0]
    m.badgeLabel.width = badgeW
    m.badgeBg.color = "0x0C1A2BFF"
    m.badgeLabel.color = "0xEB040BFF"

    typo = GetTypography()
    UiFont(m.badgeLabel, typo.small, true)
    if m.top.subtitleText = "" and h <= 84 then
        m.titleLabel.height = 38
        UiFont(m.titleLabel, typo.cardLarge, true)
        m.titleLabel.translation = [textLeftX, Int((h - 38) / 2)]
        m.subtitleLabel.visible = false
        m.subtitleLabel.translation = [textLeftX, h]
    else if h < 112 then
        m.titleLabel.height = 40
        m.subtitleLabel.height = 36
        m.subtitleLabel.visible = (m.top.subtitleText <> "")
        UiFont(m.titleLabel, typo.cardLarge, true)
        UiFont(m.subtitleLabel, typo.small, false)
        m.titleLabel.translation = [textLeftX, 12]
        m.subtitleLabel.translation = [textLeftX, 50]
    else
        m.titleLabel.height = 40
        m.subtitleLabel.height = 38
        m.subtitleLabel.visible = (m.top.subtitleText <> "")
        UiFont(m.titleLabel, typo.sectionCompact, true)
        UiFont(m.subtitleLabel, typo.metadata, false)
        m.titleLabel.translation = [textLeftX, 18]
        m.subtitleLabel.translation = [textLeftX, 64]
    end if

    m.progressTrack.translation = [textLeftX, h - 16]
    m.progressTrack.width = w - textLeftX - 22
    updateProgressBar()
    if m.top.figmaStyle<>"" then UiFocusableLayout()
end sub

sub onContentChanged()
    m.titleLabel.text = m.top.titleText
    m.subtitleLabel.text = m.top.subtitleText

    u = m.top.iconUri
    fb = m.top.fallbackIconUri
    if u = invalid then u = ""
    if fb = invalid then fb = ""
    if u <> m.lastUri or fb <> m.lastFallbackUri then
        m.lastUri = u
        m.lastFallbackUri = fb
        m.posterFailed = false
        m.fallbackAttempted = false
        uTrim = u.Trim()
        lu = LCase(uTrim)
        if uTrim <> "" and (Left(lu, 7) = "http://" or Left(lu, 8) = "https://" or Left(lu, 5) = "pkg:/") then
            if Left(lu, 4) = "http" then uTrim = OptimizeTmdbImageUrl(uTrim, false)
            m.iconPoster.uri = uTrim
        else
            fbTrim = fb.Trim()
            lfb = LCase(fbTrim)
            if fbTrim <> "" and (Left(lfb, 7) = "http://" or Left(lfb, 8) = "https://" or Left(lfb, 5) = "pkg:/") then
                if Left(lfb, 4) = "http" then fbTrim = OptimizeTmdbImageUrl(fbTrim, false)
                m.fallbackAttempted = true
                m.iconPoster.uri = fbTrim
            else
                m.iconPoster.uri = ""
                m.iconPoster.visible = false
            end if
        end if
    end if

    badge = m.top.badgeText
    if badge <> "" then
        m.badgeBg.visible = true
        m.badgeLabel.text = badge
    else
        m.badgeBg.visible = false
    end if

    onLayoutChanged()
    onFocusVisualChanged()
end sub

sub updateProgressBar()
    ratio = m.top.progressRatio
    if ratio >= 0.0 and ratio <= 1.0 then
        m.progressTrack.visible = true
        trackW = m.progressTrack.width
        fillW = trackW * ratio
        if fillW < 6 and ratio > 0 then fillW = 6
        m.progressFill.width = fillW
    else
        m.progressTrack.visible = false
    end if
end sub

sub onFocusVisualChanged()
    focused = m.top.isFocused
    w = m.top.cardWidth
    h = m.top.cardHeight
    if w <= 0 then w = 360
    if h <= 0 then h = 140

    if focused then
        m.glowRect.visible = true
        m.borderRect.color = "0xEB040BFF"
        m.surfaceRect.color = "0x1A2633FF"
        m.accentStripe.color = "0xEB040BFF"
        m.glyphBox.color = "0xEB040B30"
        m.glyphLabel.color = "0xEB040BFF"
        m.titleLabel.color = "0xFFFFFFFF"
        m.subtitleLabel.color = "0xCEE8FAFF"
        m.surfaceRect.translation = [4, 4]
        m.surfaceRect.width = w - 8
        m.surfaceRect.height = h - 8
        m.accentStripe.translation = [4, 4]
        m.accentStripe.height = h - 8
    else
        m.glowRect.visible = false
        m.borderRect.color = "0x121214FF"
        m.surfaceRect.color = "0x121214FF"
        m.accentStripe.color = m.top.accentColor
        m.glyphBox.color = "0xEB040B22"
        m.glyphLabel.color = m.top.accentColor
        m.titleLabel.color = "0xF7F7FAFF"
        m.subtitleLabel.color = "0xCFCFD9FF"
        m.surfaceRect.translation = [2, 2]
        m.surfaceRect.width = w - 4
        m.surfaceRect.height = h - 4
        m.accentStripe.translation = [2, 2]
        m.accentStripe.height = h - 4
    end if
    if m.top.figmaStyle <> "" then UiFocusableLayout()
end sub
