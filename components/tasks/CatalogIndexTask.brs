sub init()
    m.top.functionName = "executeIndexOperation"
    m.store = invalid
end sub

sub executeIndexOperation()
    request = m.top.request
    if request = invalid then return
    response = {kind:request.kind,categoryId:request.categoryId,categoryContext:request.categoryContext,requestId: request.requestId, revision: request.revision, navEpoch: request.navEpoch, mode: request.mode, scopeKey: request.scopeKey, isSuccess: true}
    if request.localDirect = true then
        if request.mode="search" then
            response.page=DiskResolveSearch(request)
        else
            response.page = DiskResolveLocal(request)
        end if
    else if request.liveDirect = true then
        CategoryTrace("LIVE_PAGE_RESOLVE_START", "live", request.categoryId, -1, request.requestId)
        response.page = ResolveLivePage(request)
    else if request.diskDirect = true then
        CategoryTrace("DISK_PAGE_RESOLVE_START", request.kind, request.categoryId, -1, request.requestId)
        response.page = DiskResolvePage(request)
    else if request.mode = "build" then
        m.store = invalid ' Release obsolete index before allocating its replacement.
        m.store = BuildNavigationIndex(request)
        response.summary = NavigationSummary(m.store)
    else if m.store = invalid then
        response.isSuccess = false
        response.stale = true
        response.staleReason = "store_invalid"
    else if m.store.scopeKey <> request.scopeKey then
        response.isSuccess = false
        response.stale = true
        response.staleReason = "scope_mismatch"
    else if m.store.revision <> request.revision then
        response.isSuccess = false
        response.stale = true
        response.staleReason = "revision_mismatch"
    else if request.mode = "personal" then
        RefreshPersonalIndex(m.store, request.favorites, request.progress)
        response.summary = NavigationSummary(m.store)
    else if request.mode = "page" then
        CategoryTrace("CATEGORY_PAGE_READ", SafeToString(request.kind, "live"), SafeToString(request.categoryId, "all"), -1, SafeToInt(request.requestId, 0))
        response.page = NavigationPage(m.store, request)
    else if request.mode = "search" then
        response.page = NavigationSearchPage(m.store, request)
    end if
    if response.stale = true then CatalogStoreStaleTrace(response.staleReason, request, m.store)
    m.top.response = response
end sub
