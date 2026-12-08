' Runs in CatalogIndexTask. Render-thread handlers receive only counts and bounded pages.


function BuildNavigationIndex(request as object) as object
    timer = PerfStart()
    store = {metrics: {itemsVisited: 0, pageReads: 0, searchScans: 0}, revision: request.revision, scopeKey: request.scopeKey, groups: {}, byId: {}, search: [], hidden: request.hidden}
    if store.hidden = invalid then store.hidden = {}
    pools = {live: request.live, movies: request.movies, series: request.series}
    categories = {live: request.liveCategories, movies: request.vodCategories, series: request.seriesCategories}
    for each kind in ["live", "movies", "series"]
        items = pools[kind]
        cats = categories[kind]
        if items = invalid then items = []
        if cats = invalid then cats = []
        adultMap = CatalogCategoryMap(cats)
        group = {items: [], byCategory: {}, categories: [], manageCategories: [], rawCount: items.Count()}
        for each cat in CatalogVisibleCategories(cats)
            id = SafeToString(cat.categoryId, SafeToString(cat.id, "all"))
            if id <> "all" and id <> "favorites" then group.manageCategories.Push(cat)
            if not CategoryIsHidden(store.hidden, kind, id) then group.categories.Push(cat)
        end for
        for each item in items
            store.metrics.itemsVisited = store.metrics.itemsVisited + 1
            if not IsAdultMediaItem(item, adultMap) then
                key = NormalizeMediaTypeKey(SafeToString(item.itemType, "live")) + ":" + SafeToString(item.id, "")
                store.byId[key] = item ' Explicit favorites may bypass manual hiding, never adult policy.
                categoryId = SafeToString(item.categoryId, "0")
                if not CategoryIsHidden(store.hidden, kind, categoryId) then
                    group.items.Push(item)
                    if not group.byCategory.DoesExist(categoryId) then group.byCategory[categoryId] = []
                    group.byCategory[categoryId].Push(item)
                    store.search.Push({
                        item: item,
                        kind: NormalizeMediaTypeKey(SafeToString(item.itemType, "live")),
                        text: LCase(SafeToString(item.title, "") + " " + SafeToString(item.groupTitle, SafeToString(item.subtitle, "")))
                    })
                end if
            end if
        end for
        group.byCategory.all = group.items
        store.groups[kind] = group
    end for
    store.searchCacheKey = invalid
    store.searchCache = []
    store.recentMovies = CatalogRecentItems(store.groups.movies.items, 10)
    store.recentSeries = CatalogRecentItems(store.groups.series.items, 10)
    store.diskEnabled = request.diskEnabled = true
    store.disk = request.diskCatalogs
    store.homeProjection = request.homeProjection
    store.diskAdultMaps = {movies: CatalogCategoryMap(request.vodCategories), series: CatalogCategoryMap(request.seriesCategories)}
    if store.diskEnabled then DiskDecorateStore(store)
    RefreshPersonalIndex(store, request.favorites, request.progress)
    PerfEnd("PERF_INDEX_BUILD", timer)
    return store
end function

sub RefreshPersonalIndex(store as object, favorites as dynamic, progress as dynamic)
    store.personalProgress = progress
    store.favoriteReferenceCount = 0
    if type(favorites) = "roArray" then store.favoriteReferenceCount = favorites.Count()
    store.favorites = []
    store.favoritesByType = {all: [], Canais: [], Filmes: [], "Séries": []}
    store.favoriteIds = {}
    store.favoriteGroups = {live: [], movies: [], series: []}

    ' Favoritos preservados imediatamente a partir dos dados locais sem depender de store.byId
    if type(favorites) = "roArray" then
        for each reference in favorites
            key = NormalizeMediaTypeKey(SafeToString(reference.itemType, "live")) + ":" + SafeToString(reference.id, "")
            store.favoriteIds[key] = true
            item = store.byId[key]
            if item = invalid then
                item = reference
            end if
            if item <> invalid then
                store.favorites.Push(item)
                store.favoritesByType.all.Push(item)
                kind = NormalizeMediaTypeKey(SafeToString(item.itemType, "live"))
                label = "Canais"
                if kind = "movie" then label = "Filmes"
                if kind = "series" then label = "Séries"
                store.favoritesByType[label].Push(item)
                groupKey = kind
                if kind = "movie" then groupKey = "movies"
                if not CategoryIsHidden(store.hidden, groupKey, SafeToString(item.categoryId, "0")) then store.favoriteGroups[groupKey].Push(item)
            end if
        end for
    end if

    ' Histórico de Continuar assistindo nunca é descartado quando parent = invalid (modo disk-backed)
    store.progress = []
    if type(progress) = "roArray" then
        for each record in progress
            if IsValidContinueWatchingEntry(record) then
                kind = NormalizeMediaTypeKey(SafeToString(record.itemType, "movie"))
                id = SafeToString(record.id, "")
                parentId = id
                if kind = "series" and record.seriesId <> invalid and record.seriesId <> "" then parentId = SafeToString(record.seriesId, "")
                parent = store.byId[kind + ":" + parentId]
                copy = {}
                for each key in record
                    copy[key] = record[key]
                end for
                copy.isProgress = true
                if parent <> invalid then
                    copy.categoryId = SafeToString(parent.categoryId, copy.categoryId)
                    if copy.iconUrl = "" then copy.iconUrl = SafeToString(parent.iconUrl, "")
                    copy.parentItem = parent
                end if
                catGroupKey = kind
                if kind = "movie" then catGroupKey = "movies"
                catId = SafeToString(copy.categoryId, "")
                adultMap = invalid
                if store.diskAdultMaps <> invalid then adultMap = store.diskAdultMaps[catGroupKey]
                catMapLoaded = (adultMap <> invalid and type(adultMap) = "roAssociativeArray" and adultMap.Count() > 0)
                isHidden = false
                if catId <> "" and catId <> "0" then isHidden = CategoryIsHidden(store.hidden, catGroupKey, catId)
                isAdult = false
                if catMapLoaded then
                    isAdult = IsAdultMediaItem(copy, adultMap)
                else
                    isAdult = IsAdultMediaItem(copy, invalid)
                end if
                if not isHidden and not isAdult then
                    store.progress.Push(copy)
                end if
            end if
        end for
    end if
    store.progress.SortBy("updatedAt", "r")
end sub

function NavigationSummary(store as object) as object
    summary = {
        counts: {live: store.groups.live.items.Count(), movies: store.groups.movies.items.Count(), series: store.groups.series.items.Count()},
        rawCounts: {live: store.groups.live.rawCount, movies: store.groups.movies.rawCount, series: store.groups.series.rawCount},
        categories: {live: store.groups.live.categories, movies: store.groups.movies.categories, series: store.groups.series.categories},
        manageCategories: {live: store.groups.live.manageCategories, movies: store.groups.movies.manageCategories, series: store.groups.series.manageCategories},
        recentMovies: store.recentMovies, recentSeries: store.recentSeries,
        continueWatching: CatalogPage(store.progress, 0, 4),
        favoritesCount: store.favorites.Count(), historyCount: store.progress.Count()
    }
    if store.diskEnabled then DiskDecorateSummary(store, summary)
    return summary
end function

function NavigationPage(store as object, request as object) as object
    if store.diskEnabled = true then
        if request.kind = "movies" or request.kind = "series" or request.kind = "favorites" then return DiskNavigationPage(store, request)
    end if
    timer = PerfStart()
    store.metrics.pageReads = store.metrics.pageReads + 1
    kind = SafeToString(request.kind, "live")
    categoryId = SafeToString(request.categoryId, "all")
    items = []
    if kind = "favorites" or kind = "playlists" then
        items = store.favoritesByType[categoryId]
    else if store.groups.DoesExist(kind) then
        if categoryId = "favorites" then
            items = store.favoriteGroups[kind]
        else
            items = store.groups[kind].byCategory[categoryId]
        end if
    end if
    if items = invalid then items = []
    page = SafeToInt(request.page, 0)
    pageSize = SafeToInt(request.pageSize, 15)
    if pageSize < 1 or pageSize > 50 then pageSize = 15
    pages = Int((items.Count() + pageSize - 1) / pageSize)
    if page >= pages then page = pages - 1
    if page < 0 then page = 0
    result = {items: CatalogPage(items, page, pageSize), totalCount: items.Count(), page: page, categoryId: categoryId, favoriteIds: {}}
    for each item in result.items
        key = NormalizeMediaTypeKey(SafeToString(item.itemType, "live")) + ":" + SafeToString(item.id, "")
        result.favoriteIds[key] = (store.favoriteIds[key] = true)
    end for
    PerfEnd("PERF_CATEGORY_CHANGE", timer)
    return result
end function

function NavigationSearchPage(store as object, request as object) as object
    if store.diskEnabled = true then return DiskSearchPage(store, request)
    query = LCase(SafeToString(request.query, "").Trim())
    kind = SafeToString(request.filterType, "all")
    key = query + Chr(9) + kind
    if store.searchCacheKey = invalid or store.searchCacheKey <> key then
        store.searchCache = []
        store.metrics.searchScans = store.metrics.searchScans + 1
        for each entry in store.search
            if kind = "all" or kind = entry.kind then
                if query = "" or Instr(1, entry.text, query) > 0 then store.searchCache.Push(entry.item)
            end if
        end for
        store.searchCacheKey = key
    end if
    page = SafeToInt(request.page, 0)
    pages = Int((store.searchCache.Count() + 5) / 6)
    if page >= pages then page = pages - 1
    if page < 0 then page = 0
    return {items: CatalogPage(store.searchCache, page, 6), totalCount: store.searchCache.Count(), page: page}
end function

' Scan resident Live only; keep at most eight output references, never touch VOD disk.
function ResolveLivePage(request as object) as object
    adult = CatalogCategoryMap(request.liveCategories)
    favorites = {}
    if type(request.favorites) = "roArray" then
        for each reference in request.favorites
            favorites[NormalizeMediaTypeKey(SafeToString(reference.itemType, "live")) + ":" + SafeToString(reference.id, "")] = true
        end for
    end if
    size = SafeToInt(request.pageSize, 8)
    if size < 1 or size > 50 then size = 8
    page = SafeToInt(request.page, 0)
    if page < 0 then page = 0
    result = {items: [], totalCount: 0, page: page, favoriteIds: {}}
    category = SafeToString(request.categoryId, "all")
    for each item in request.live
        id = SafeToString(item.categoryId, "0")
        key = "live:" + SafeToString(item.id, "")
        matches = category = "all" or category = id
        if category = "favorites" then matches = favorites[key] = true
        if matches and not IsAdultMediaItem(item, adult) then
            if category = "favorites" or not CategoryIsHidden(request.hidden, "live", id) then
                if result.totalCount >= page * size and result.items.Count() < size then
                    result.items.Push(item)
                    result.favoriteIds[key] = favorites[key] = true
                end if
                result.totalCount = result.totalCount + 1
            end if
        end if
    end for
    last = Int((result.totalCount + size - 1) / size) - 1
    if last < 0 then last = 0
    if page > last then
        request.page = last
        return ResolveLivePage(request)
    end if
    return result
end function
