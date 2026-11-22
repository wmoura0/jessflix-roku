sub init()
    m.cursor = 0
    m.top.clippingRect = [0, 0, 356, 1080]
    typo = GetTypography()
    for each id in ["logoJess", "logoFlix"]
        logo = m.top.findNode(id)
        UiFont(logo, typo.hero, true)
    end for
    m.top.observeField("focusedChild", "renderSidebar")
    renderSidebar()
end sub

sub restoreSidebarFocus()
    m.cursor = m.top.activeIndex
    m.top.setFocus(true)
    renderSidebar()
end sub

sub renderSidebar()
    typo = GetTypography()
    focused = m.top.isInFocusChain()
    index = m.top.activeIndex
    if focused then index = m.cursor
    pillY = 164 + index * 108
    m.top.findNode("activePill").translation = [22, pillY]
    m.top.findNode("focusLine").visible = focused
    m.top.findNode("focusLine").translation = [22, pillY]
    for i = 0 to 6
        label = m.top.findNode("nav" + i.ToStr())
        isCurrent = (i = index)
        label.color = "0xDCDCE8FF"
        if isCurrent then label.color = "0xFFFFFFFF"
        iconNode = m.top.findNode("navIcon" + i.ToStr())
        if isCurrent then
            iconNode.fillColor = "0xFFFFFFFF"
            UiFont(label, typo.cardLarge + 1, true)
        else
            iconNode.fillColor = "0xB8B8C6FF"
            UiFont(label, typo.cardLarge, false)
        end if
    end for
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "up" then
        if m.cursor > 0 then m.cursor = m.cursor - 1
    else if key = "down" then
        if m.cursor < 6 then m.cursor = m.cursor + 1
    else if key = "OK" then
        m.top.selectedIndex = m.cursor
    else if key = "back" and m.top.myListMode = true then
        m.top.backRequested = true
    else if key = "right" or key = "back" then
        m.top.dismiss = true
    else
        return false
    end if
    renderSidebar()
    print "[JESSFLIX_LOG][UI_FOCUS_CHANGED] area=global_sidebar index=" + m.cursor.ToStr()
    return true
end function
