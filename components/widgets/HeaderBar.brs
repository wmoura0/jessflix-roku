' =============================================================================
' HeaderBar.brs — Menu Superior estilo Fire TV/Streaming e Relógio
' =============================================================================
sub init()
    m.clockTimeLabel = m.top.findNode("clockTimeLabel")
    m.clockDateLabel = m.top.findNode("clockDateLabel")
    m.clockTimer = m.top.findNode("clockTimer")
    m.syncDot = m.top.findNode("syncDot")
    m.brandTagline = m.top.findNode("brandTagline")

    m.navPills = [
        m.top.findNode("navPill0"),
        m.top.findNode("navPill1"),
        m.top.findNode("navPill2"),
        m.top.findNode("navPill3"),
        m.top.findNode("navPill4"),
        m.top.findNode("navPill5"),
        m.top.findNode("navPill6")
    ]
    m.navLabels = [
        m.top.findNode("navLabel0"),
        m.top.findNode("navLabel1"),
        m.top.findNode("navLabel2"),
        m.top.findNode("navLabel3"),
        m.top.findNode("navLabel4"),
        m.top.findNode("navLabel5"),
        m.top.findNode("navLabel6")
    ]

    m.clockTimer.observeField("fire", "updateClock")
    m.top.observeField("visible", "onHeaderVisibilityChanged")
    onHeaderVisibilityChanged()
    updateClock()
    onSyncStatusChanged()
    onFocusIndexChanged()
end sub

sub updateClock()
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()

    hh = Right("0" + dt.GetHours().ToStr(), 2)
    mm = Right("0" + dt.GetMinutes().ToStr(), 2)
    m.clockTimeLabel.text = hh + ":" + mm

    weekdays = ["Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb"]
    months = ["Jan", "Fev", "Mar", "Abr", "Mai", "Jun", "Jul", "Ago", "Set", "Out", "Nov", "Dez"]

    dayOfWeekIdx = dt.GetDayOfWeek()
    monthIdx = dt.GetMonth() - 1

    wName = "Hoje"
    if dayOfWeekIdx >= 0 and dayOfWeekIdx <= 6 then wName = weekdays[dayOfWeekIdx]
    mName = ""
    if monthIdx >= 0 and monthIdx <= 11 then mName = months[monthIdx]

    m.clockDateLabel.text = wName + ", " + dt.GetDayOfMonth().ToStr() + " " + mName
end sub

sub onAccountLabelChanged()
    ' Minha Lista is a navigation destination, never an account label.
    if m.navLabels[5] <> invalid then m.navLabels[5].text = "Minha Lista"
end sub

sub onSyncStatusChanged()
    if m.brandTagline = invalid or m.syncDot = invalid then return
    statusTxt = m.top.syncStatusText
    if m.top.isSyncing then
        m.syncDot.color = "0xEB040BFF"
        m.brandTagline.color = "0xEB040BFF"
        if statusTxt <> "" then
            m.brandTagline.text = statusTxt
        else
            m.brandTagline.text = "Sincronizando catálogo..."
        end if
    else if statusTxt <> "" then
        m.syncDot.color = "0x00E676FF"
        m.brandTagline.color = "0x9E9EA8FF"
        m.brandTagline.text = statusTxt
    else
        m.syncDot.color = "0x777780FF"
        m.brandTagline.color = "0x9E9EA8FF"
        m.brandTagline.text = "Sua TV & Streaming"
    end if
end sub

sub onFocusIndexChanged()
    idx = m.top.focusedButtonIndex
    for i = 0 to 6
        if i = idx then
            m.navPills[i].visible = true
            m.navLabels[i].color = "0xEB040BFF"
        else
            m.navPills[i].visible = false
            if i = 0 then
                m.navLabels[i].color = "0xFFFFFFFF"
            else
                m.navLabels[i].color = "0x9E9EA8FF"
            end if
        end if
    end for
end sub

sub onHeaderVisibilityChanged()
    m.clockTimer.control="stop"
    if m.top.visible then m.clockTimer.control="start"
    if type(m.clockTimeLabel.font)="roSGNode" then m.clockTimeLabel.font.size=28
    if type(m.clockDateLabel.font)="roSGNode" then m.clockDateLabel.font.size=16
    if type(m.top.findNode("searchGlyph").font)="roSGNode" then m.top.findNode("searchGlyph").font.size=42
    if type(m.top.findNode("profileGlyph").font)="roSGNode" then m.top.findNode("profileGlyph").font.size=42
end sub
