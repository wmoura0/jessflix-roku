sub init()
    m.top.functionName = "executeIndexOperation"
    m.store = invalid
end sub

sub executeIndexOperation()
    request = m.top.request
    if request = invalid then return
    response = {requestId: request.requestId, revision: request.revision, navEpoch: request.navEpoch, mode: request.mode, scopeKey: request.scopeKey, isSuccess: true}
    if request.liveDirect = true then
        CategoryTrace("LIVE_PAGE_RESOLVE_START", "live", request.categoryId, -1, request.requestId)
        response.page = ResolveLivePage(request)
    else if request.mode = "build" then
        m.store = invalid ' Release obsolete index before allocating its replacement.
        m.store = BuildNavigationIndex(request)
        response.summary = NavigationSummary(m.store)
    else if m.store = invalid then
        response.isSuccess = false
        response.stale = true
    else if m.store.scopeKey <> request.scopeKey or m.store.revision <> request.revision then
        response.isSuccess = false
        response.stale = true
    else if request.mode = "personal" then
        RefreshPersonalIndex(m.store, request.favorites, request.progress)
        response.summary = NavigationSummary(m.store)
    else if request.mode = "page" then
        CategoryTrace("CATEGORY_PAGE_READ", SafeToString(request.kind, "live"), SafeToString(request.categoryId, "all"), -1, SafeToInt(request.requestId, 0))
        response.page = NavigationPage(m.store, request)
    else if request.mode = "search" then
        response.page = NavigationSearchPage(m.store, request)
    end if
    m.top.response = response
end sub
