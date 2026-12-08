sub init()
    m.focus = m.top.findNode("categoryFocus")
    m.tabs = [m.top.findNode("tabLive"), m.top.findNode("tabMovies"), m.top.findNode("tabSeries"), m.top.findNode("restoreCategories")]
    m.rows = [m.top.findNode("categoryRow0"), m.top.findNode("categoryRow1"), m.top.findNode("categoryRow2"), m.top.findNode("categoryRow3"), m.top.findNode("categoryRow4"), m.top.findNode("categoryRow5"), m.top.findNode("categoryRow6"), m.top.findNode("categoryRow7")]
    m.kinds = ["live", "movies", "series"]
    m.kindIndex = 0
    m.tabIndex = 0
    m.rowIndex = 0
    m.offset = 0
    m.zone = "tabs"
    m.categories = []
    m.hidden = {}
    typo = GetTypography()
    UiFont(m.top.findNode("categoryHeaderTitle"), typo.titleCompact, true)
    UiFont(m.top.findNode("categoryCount"), typo.metadata, false)
    UiFont(m.top.findNode("categoryStatus"), typo.metadata, false)
end sub

sub restoreFocus()
    if m.top.visible and m.focus <> invalid then m.focus.setFocus(true)
    renderCategoryRows()
end sub

sub onCategoryDataChanged()
    data = m.top.categoryData
    if data = invalid then return
    m.hidden = data.hidden
    m.categories = data.groups[m.kinds[m.kindIndex]]
    if m.categories = invalid then m.categories = []
    if m.rowIndex >= m.categories.Count() then m.rowIndex = 0
    m.offset = Int(m.rowIndex / 8) * 8
    renderCategoryRows()
end sub

sub renderCategoryRows()
    kind = m.kinds[m.kindIndex]
    preferences = m.hidden[kind]
    if preferences = invalid then preferences = {}
    for i = 0 to 3
        m.tabs[i].isFocused = (m.zone = "tabs" and m.tabIndex = i)
    end for
    for i = 0 to 7
        index = m.offset + i
        row = m.rows[i]
        row.visible = (index < m.categories.Count())
        row.isFocused = (m.zone = "rows" and m.rowIndex = index)
        if row.visible then
            category = m.categories[index]
            id = SafeToString(category.categoryId, SafeToString(category.id, ""))
            row.titleText = SanitizeCategoryDisplayName(SafeToString(category.categoryName, SafeToString(category.name, "Categoria")))
            row.badgeText = "VISÍVEL"
            if preferences[id] = true then row.badgeText = "OCULTA"
        end if
    end for
    m.top.findNode("categoryCount").text = m.categories.Count().ToStr() + " categorias • preferências específicas desta conta"
end sub

sub onStatusChanged()
    m.top.findNode("categoryStatus").text = SanitizeErrorMessage(m.top.statusMessage)
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    LogNavKey("category_manager", key)
    if key = "back" then
        m.top.navigateBack = true
        return true
    end if
    if m.zone = "tabs" then
        if key = "left" and m.tabIndex > 0 then m.tabIndex = m.tabIndex - 1
        if key = "right" and m.tabIndex < 3 then m.tabIndex = m.tabIndex + 1
        if key = "OK" then
            scopeKey = "unconfigured_scope"
            if m.top.categoryData <> invalid then scopeKey = SafeToString(m.top.categoryData.scopeKey, scopeKey)
            if m.tabIndex = 3 then
                m.top.visibilityAction = {action: "restore", scopeKey: scopeKey}
            else
                m.kindIndex = m.tabIndex
                m.rowIndex = 0
                onCategoryDataChanged()
            end if
        end if
        if key = "down" and m.categories.Count() > 0 then m.zone = "rows"
    else
        if key = "up" then
            if m.rowIndex = 0 then
                m.zone = "tabs"
            else
                m.rowIndex = m.rowIndex - 1
            end if
        else if key = "down" and m.rowIndex + 1 < m.categories.Count() then
            m.rowIndex = m.rowIndex + 1
        else if key = "OK" and m.rowIndex < m.categories.Count() then
            category = m.categories[m.rowIndex]
            id = SafeToString(category.categoryId, SafeToString(category.id, ""))
            scopeKey = "unconfigured_scope"
            if m.top.categoryData <> invalid then scopeKey = SafeToString(m.top.categoryData.scopeKey, scopeKey)
            m.top.visibilityAction = {action: "toggle", scopeKey: scopeKey, kind: m.kinds[m.kindIndex], categoryId: id}
        end if
        m.offset = Int(m.rowIndex / 8) * 8
    end if
    renderCategoryRows()
    return true
end function
