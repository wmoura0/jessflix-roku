sub init()
    m.top.functionName = "executeIndexOperation"
    m.store = invalid
    m.searchTaskCache = SearchNewTaskCache()
end sub

sub executeIndexOperation()
    request = m.top.request
    if request = invalid then return
    if m.searchTaskCache = invalid then m.searchTaskCache = SearchNewTaskCache()
    response = {kind:request.kind,categoryId:request.categoryId,categoryContext:request.categoryContext,requestId: request.requestId, revision: request.revision, navEpoch: request.navEpoch, mode: request.mode, scopeKey: request.scopeKey, isSuccess: true}
    if request.mode = "sidx_warm" then
        response.sidxWarm = SearchIndexWarmInspect(SafeToString(request.scopeKey, ""))
    else if request.localDirect = true then
        if request.mode="search" then
            searchRes = DiskResolveSearch(request, m.searchTaskCache)
            if searchRes.needLivePool = true then
                response.needLivePool = true
                response.queryGeneration = searchRes.queryGeneration
            else
                response.page = searchRes
                response.liveCachedRev = m.searchTaskCache.liveRev
            end if
        else
            response.page = DiskResolveLocal(request)
        end if
    else if request.liveDirect = true then
        CategoryTrace("LIVE_PAGE_RESOLVE_START", "live", request.categoryId, -1, request.requestId)
        if type(request.live) = "roArray" then
            m.searchTaskCache.scopeKey = SafeToString(request.scopeKey, "")
            m.searchTaskCache.liveRows = SearchBuildLivePoolRows(request.live)
            m.searchTaskCache.liveRev = SafeToInt(request.liveRevision, 0)
            response.liveCachedRev = m.searchTaskCache.liveRev
        end if
        response.page = ResolveLivePage(request)
    else if request.diskDirect = true then
        CategoryTrace("DISK_PAGE_RESOLVE_START", request.kind, request.categoryId, -1, request.requestId)
        response.page = DiskResolvePage(request)
    else if request.mode = "build" then
        m.store = invalid ' Release obsolete index before allocating its replacement.
        if type(request.live) = "roArray" then
            m.searchTaskCache.scopeKey = SafeToString(request.scopeKey, "")
            m.searchTaskCache.liveRows = SearchBuildLivePoolRows(request.live)
            m.searchTaskCache.liveRev = SafeToInt(request.liveRevision, 0)
            response.liveCachedRev = m.searchTaskCache.liveRev
        end if
        m.store = BuildNavigationIndex(request)
        response.summary = NavigationSummary(m.store)
    else if request.mode = "personal" then
        ' v3.2.3 Item 8: Task RUN reseta m.store; reconstrói a partir do payload completo em vez de falhar com store_invalid
        if m.store = invalid or m.store.scopeKey <> request.scopeKey or m.store.revision <> request.revision then
            m.store = BuildNavigationIndex(request)
        else
            RefreshPersonalIndex(m.store, request.favorites, request.progress)
        end if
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
    else if request.mode = "page" then
        CategoryTrace("CATEGORY_PAGE_READ", SafeToString(request.kind, "live"), SafeToString(request.categoryId, "all"), -1, SafeToInt(request.requestId, 0))
        response.page = NavigationPage(m.store, request)
    else if request.mode = "search" then
        response.page = NavigationSearchPage(m.store, request)
    end if
    if response.stale = true then CatalogStoreStaleTrace(response.staleReason, request, m.store)
    m.top.response = response
end sub
