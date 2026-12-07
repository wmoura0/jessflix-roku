' Logical metadata only. Video nodes/posters and authenticated URLs are created on demand.
function ParseCompleteXtreamCatalog(rawItems as object, requestType as string) as object
    items = []
    for each rawItem in rawItems
        parsedItem = invalid
        if requestType = "live_streams" then
            parsedItem = ParseXtreamLiveStream(rawItem)
        else if requestType = "vod_streams" then
            parsedItem = ParseXtreamVodStream(rawItem)
        else if requestType = "series_list" then
            parsedItem = ParseXtreamSeriesItem(rawItem)
        end if
        if parsedItem <> invalid then items.Push(parsedItem)
    end for
    return items
end function

function CatalogCategoryMap(categories as object) as object
    result = CreateObject("roAssociativeArray")
    result.SetModeCaseSensitive()
    if type(categories) <> "roArray" then return result
    for each c in categories
        id = NormalizeCategoryId(c.categoryId, NormalizeCategoryId(c.id, ""))
        if id <> "" and id <> "all" and id <> "favorites" then
            name = SafeToString(c.categoryName, SafeToString(c.name, ""))
            if c.isAdult = true then name = "ADULT " + name
            result[id] = IsAdultCategoryText(name)
        end if
    end for
    return result
end function

function DetectFutebolCategory(categories as object) as dynamic
    if type(categories) <> "roArray" then return invalid
    for each c in categories
        if type(c) = "roAssociativeArray" then
            id = NormalizeCategoryId(c.categoryId, NormalizeCategoryId(c.id, ""))
            if id <> "" and id <> "all" and id <> "favorites" and id <> "0" then
                name = SafeToString(c.categoryName, SafeToString(c.name, ""))
                low = LCase(name)
                if Instr(1, low, "futebol") > 0 or Instr(1, low, "esporte") > 0 or Instr(1, low, "soccer") > 0 or Instr(1, low, "sport") > 0 or Instr(1, low, "campeonat") > 0 or Instr(1, low, "brasileir") > 0 or Instr(1, low, "premiere") > 0 then
                    if not IsAdultCategoryText(name) and c.isAdult <> true then
                        return {id: id, name: name}
                    end if
                end if
            end if
        end if
    end for
    return invalid
end function

function CatalogVisibleItems(items as object, categories as object) as object
    lookup = CatalogCategoryMap(categories)
    result = []
    for each item in items
        if not IsAdultMediaItem(item, lookup) then result.Push(item)
    end for
    return result
end function

function CatalogVisibleCategories(categories as object) as object
    result = []
    for each c in categories
        name = SafeToString(c.categoryName, SafeToString(c.name, ""))
        if c.isAdult <> true and not IsAdultCategoryText(name) then result.Push(c)
    end for
    return result
end function

' Bounded, stable top-N: timestamp descending, stable ID ascending on ties.
function CatalogRecentBefore(leftItem as object, rightItem as object) as boolean
    leftStamp = SafeToInt(leftItem.addedTimestamp, 0)
    rightStamp = SafeToInt(rightItem.addedTimestamp, 0)
    if leftStamp <> rightStamp then return leftStamp > rightStamp
    return SafeToString(leftItem.id, "") < SafeToString(rightItem.id, "")
end function

sub CatalogInsertRecent(result as object, item as object, limit as integer)
    if limit < 1 then return
    for i = 0 to result.Count() - 1
        existing = result[i]
        if SafeToString(existing.id, "") = SafeToString(item.id, "") then
            if SafeToInt(item.addedTimestamp, 0) < SafeToInt(existing.addedTimestamp, 0) then return
            result.Delete(i)
            exit for
        end if
    end for
    if result.Count() < limit then
        result.Push(item)
    else if CatalogRecentBefore(item, result[result.Count() - 1]) then
        result[result.Count() - 1] = item
    else
        return
    end if
    i = result.Count() - 1
    while i > 0
        if not CatalogRecentBefore(result[i], result[i - 1]) then exit while
        previous = result[i - 1]
        result[i - 1] = result[i]
        result[i] = previous
        i = i - 1
    end while
end sub

function CatalogRecentItems(items as object, limit = 6 as integer) as object
    result = []
    for each item in items
        CatalogInsertRecent(result, item, limit)
    end for
    return result
end function

function CatalogPage(items as object, page as integer, pageSize as integer) as object
    result = []
    if page < 0 or pageSize < 1 then return result
    startIndex = page * pageSize
    for i = startIndex to startIndex + pageSize - 1
        if i >= items.Count() then exit for
        result.Push(items[i])
    end for
    return result
end function

function CatalogSearch(items as object, query as string, filterType = "all" as string) as object
    result = []
    q = LCase(query.Trim())
    for each item in items
        itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, "live"))
        if filterType = "all" or filterType = itemType then
            if q = "" or Instr(1, LCase(SafeToString(item.title, "")), q) > 0 then result.Push(item)
        end if
    end for
    return result
end function

function CatalogVisiblePersonalItems(items as object, liveCats as object, vodCats as object, seriesCats as object) as object
    maps = {
        live: CatalogCategoryMap(liveCats),
        movie: CatalogCategoryMap(vodCats),
        series: CatalogCategoryMap(seriesCats)
    }
    result = []
    for each item in items
        kind = NormalizeMediaTypeKey(SafeToString(item.itemType, "live"))
        lookup = maps[kind]
        if lookup = invalid then lookup = {}
        if not IsAdultMediaItem(item, lookup) then result.Push(item)
    end for
    return result
end function

function CatalogCategoryCount(categories as object) as integer
    total = 0
    for each c in categories
        id = NormalizeCategoryId(c.categoryId, NormalizeCategoryId(c.id, ""))
        if id <> "all" and id <> "favorites" then total = total + 1
    end for
    return total
end function

' Compact Registry references retain media type, so identical numeric IDs do not collide.
function EncodeFavoriteRefs(items as object) as object
    result = []
    for each item in items
        kind = NormalizeMediaTypeKey(SafeToString(item.itemType, "live"))
        prefix = "l:"
        if kind = "movie" then prefix = "m:"
        if kind = "series" then prefix = "s:"
        result.Push(prefix + SafeToString(item.id, ""))
    end for
    return result
end function

function DecodeFavoriteRefs(items as object) as object
    result = []
    for each item in items
        if type(item) = "roAssociativeArray" then
            result.Push(item)
        else
            text = SafeToString(item, "")
            if Len(text) > 2 then
                kind = "live"
                if Left(text, 2) = "m:" then kind = "movie"
                if Left(text, 2) = "s:" then kind = "series"
                result.Push({id: Mid(text, 3), itemType: kind, contentType: kind, isReference: true})
            end if
        end if
    end for
    return result
end function

function CatalogResolvePersonalItems(favorites as object, live as object, vod as object, series as object, liveCats as object, vodCats as object, seriesCats as object) as object
    wanted = {}
    for each item in favorites
        key = NormalizeMediaTypeKey(SafeToString(item.itemType, "live")) + ":" + SafeToString(item.id, "")
        wanted[key] = invalid
    end for
    for each pool in [live, vod, series]
        for each item in pool
            key = NormalizeMediaTypeKey(SafeToString(item.itemType, "live")) + ":" + SafeToString(item.id, "")
            if wanted.DoesExist(key) then wanted[key] = item
        end for
    end for
    result = []
    for each item in favorites
        key = NormalizeMediaTypeKey(SafeToString(item.itemType, "live")) + ":" + SafeToString(item.id, "")
        resolved = wanted[key]
        if resolved <> invalid then
            result.Push(resolved)
        else if item.isReference <> true then
            result.Push(item)
        end if
    end for
    return CatalogVisiblePersonalItems(result, liveCats, vodCats, seriesCats)
end function

function CategoryIsHidden(preferences as object, kind as string, categoryId as string) as boolean
    if preferences = invalid then return false
    group = preferences[kind]
    if group = invalid then return false
    return (group[categoryId] = true)
end function


' =============================================================================
' RECOMENDAÇÕES PERSONALIZADAS DETERMINÍSTICAS (Módulo 5)
' =============================================================================

function BuildLocalRecommendations(continueWatching as object, recentMovies as object, recentSeries as object, favorites as object, limit = 6 as integer) as object
    topCatMap = {}
    topWatchedTitle = ""
    watchedIds = {}

    if continueWatching <> invalid and type(continueWatching) = "roArray" then
        for each cw in continueWatching
            if type(cw) = "roAssociativeArray" then
                wId = SafeToString(cw.id, "")
                if wId <> "" then watchedIds[wId] = true
                sId = SafeToString(cw.seriesId, "")
                if sId <> "" then watchedIds[sId] = true
                catId = SafeToString(cw.categoryId, "")
                if catId <> "" then
                    topCatMap[catId] = SafeToInt(topCatMap[catId], 0) + 3
                end if
                if topWatchedTitle = "" then
                    topWatchedTitle = SafeToString(cw.title, "")
                end if
            end if
        end for
    end if

    if favorites <> invalid and type(favorites) = "roArray" then
        for each fav in favorites
            if type(fav) = "roAssociativeArray" then
                catId = SafeToString(fav.categoryId, "")
                if catId <> "" then
                    topCatMap[catId] = SafeToInt(topCatMap[catId], 0) + 2
                end if
            end if
        end for
    end if

    candidates = []
    pools = []
    if recentMovies <> invalid and type(recentMovies) = "roArray" then pools.Push(recentMovies)
    if recentSeries <> invalid and type(recentSeries) = "roArray" then pools.Push(recentSeries)

    for each pool in pools
        for each item in pool
            if type(item) = "roAssociativeArray" then
                itemId = SafeToString(item.id, "")
                if not watchedIds.DoesExist(itemId) then
                    score = 1
                    catId = SafeToString(item.categoryId, "")
                    if catId <> "" and topCatMap.DoesExist(catId) then
                        score = score + topCatMap[catId]
                    end if
                    rating = SafeToInt(item.rating_5based, SafeToInt(item.rating, 0))
                    score = score + rating
                    candidates.Push({ item: item, score: score })
                end if
            end if
        end for
    end for

    ' Ordenação por pontuação decrescente
    for i = 0 to candidates.Count() - 1
        for j = i + 1 to candidates.Count() - 1
            if candidates[j].score > candidates[i].score then
                temp = candidates[i]
                candidates[i] = candidates[j]
                candidates[j] = temp
            end if
        end for
    end for

    resultItems = []
    for i = 0 to candidates.Count() - 1
        if resultItems.Count() >= limit then exit for
        resultItems.Push(candidates[i].item)
    end for

    contextText = "Recomendados para Você"
    if topWatchedTitle <> "" then
        contextText = "Porque você assistiu " + topWatchedTitle
    end if

    return {
        contextTitle: contextText,
        items: resultItems
    }
end function

' =============================================================================
' FILTRAGEM E ORDENAÇÃO AVANÇADA DE FAVORITOS (Módulo 7)
' =============================================================================

function FilterFavoritesByType(favorites as object, targetType as string) as object
    if favorites = invalid or type(favorites) <> "roArray" then return []
    cleanType = LCase(SafeToString(targetType, "all").Trim())
    if cleanType = "all" then return favorites
    filtered = []
    for each item in favorites
        if type(item) = "roAssociativeArray" then
            itemType = NormalizeMediaTypeKey(SafeToString(item.itemType, SafeToString(item.contentType, "movie")))
            if itemType = cleanType then filtered.Push(item)
        end if
    end for
    return filtered
end function

function SortFavorites(favorites as object, sortMode = "recent" as string) as object
    if favorites = invalid or type(favorites) <> "roArray" then return []
    sorted = []
    for each item in favorites
        sorted.Push(item)
    end for
    if sortMode = "alpha" then
        for i = 0 to sorted.Count() - 1
            for j = i + 1 to sorted.Count() - 1
                tI = LCase(SafeToString(sorted[i].title, ""))
                tJ = LCase(SafeToString(sorted[j].title, ""))
                if tJ < tI then
                    temp = sorted[i]
                    sorted[i] = sorted[j]
                    sorted[j] = temp
                end if
            end for
        end for
    end if
    return sorted
end function

' =============================================================================
' CONTROLE PARENTAL E PERFIL INFANTIL (Módulo 10)
' =============================================================================

function IsCategoryBlocked(catId as string, catName as string, blockedMap as object, isKidsProfile = false as boolean) as boolean
    cleanId = SafeToString(catId, "")
    cleanName = LCase(SafeToString(catName, ""))

    if isKidsProfile then
        if IsAdultCategoryText(cleanName) then return true
        kidsBlacklist = ["18+", "+18", "adult", "adulto", "xxx", "erotico", "erótico", "sexo", "mature", "horror", "violencia", "terror"]
        for each term in kidsBlacklist
            if Instr(1, cleanName, term) > 0 then return true
        end for
    end if

    if blockedMap <> invalid and type(blockedMap) = "roAssociativeArray" then
        for each kind in ["live", "movies", "series"]
            if blockedMap[kind] <> invalid and type(blockedMap[kind]) = "roArray" then
                for each bId in blockedMap[kind]
                    if SafeToString(bId, "") = cleanId then return true
                end for
            end if
        end for
    end if

    return false
end function