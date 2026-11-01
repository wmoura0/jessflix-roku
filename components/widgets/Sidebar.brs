sub init()
    m.cursor=0
    m.top.clippingRect=[0,0,330,1080]
    for each id in ["logoJess","logoFlix"]
        logo=m.top.findNode(id)
        if type(logo.font)="roSGNode" then logo.font.size=46
    end for
    m.top.observeField("focusedChild","renderSidebar")
    renderSidebar()
end sub
sub restoreSidebarFocus()
    m.cursor=m.top.activeIndex
    m.top.setFocus(true)
    renderSidebar()
end sub
sub renderSidebar()
    focused=m.top.isInFocusChain()
    index=m.top.activeIndex
    if focused then index=m.cursor
    m.top.findNode("activePill").translation=[24,170+index*72]
    m.top.findNode("focusLine").visible=focused
    m.top.findNode("focusLine").translation=[24,170+index*72]
    for i=0 to 6
        label=m.top.findNode("nav"+i.ToStr())
        label.color="0x9E9EA8FF"
        if i=index then label.color="0xF7F7FAFF"
        m.top.findNode("navIcon"+i.ToStr()).fillColor=label.color
        if type(label.font)="roSGNode" then label.font.size=24
    end for
end sub
function onKeyEvent(key as string,press as boolean) as boolean
    if not press then return false
    if key="up" then
        if m.cursor>0 then m.cursor=m.cursor-1
    else if key="down" then
        if m.cursor<6 then m.cursor=m.cursor+1
    else if key="OK" then
        m.top.selectedIndex=m.cursor
    else if key="back" and m.top.myListMode=true then
        m.top.backRequested=true
    else if key="right" or key="back" then
        m.top.dismiss=true
    else
        return false
    end if
    renderSidebar()
    print "[JESSFLIX_LOG][UI_FOCUS_CHANGED] area=global_sidebar index="+m.cursor.ToStr()
    return true
end function
