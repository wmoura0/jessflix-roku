' v153 disk-backed Xtream catalog. Only Tasks may import this file.
' Native boundaries: AsyncGetToFile, roByteArray.ReadFile(offset,length), WriteAsciiFile.
function DiskCatalogDownload(url as string, path as string, timeoutMs as integer) as object
    clock = PerfStart()
    fs = CreateObject("roFileSystem")
    for hop = 0 to 5
        transfer = CreateObject("roUrlTransfer")
        port = CreateObject("roMessagePort")
        transfer.SetMessagePort(port)
        transfer.SetUrl(url)
        transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
        transfer.InitClientCertificates()
        transfer.EnableEncodings(true)
        transfer.AddHeader("User-Agent", PlaybackUserAgent())
        if not transfer.AsyncGetToFile(path) then return {isOk: false, httpCode: 0}
        redirect = ""
        while clock.TotalMilliseconds() < timeoutMs
            if m.top.cancelRequested=true then
                transfer.AsyncCancel()
                return {isOk:false,httpCode:0,cancelled:true}
            end if
            event = wait(250, port)
            stat = fs.Stat(path)
            if stat <> invalid then
                if SafeToInt(stat.size, 0) > 67108864 then
                    transfer.AsyncCancel()
                    print "[JESSFLIX_LOG][CATEGORY_RESPONSE_OVERSIZED] raw_file_budget=64MiB"
                    return {isOk: false, httpCode: 0}
                end if
            end if
            if type(event) = "roUrlEvent" then
                code = event.GetResponseCode()
                if code = 301 or code = 302 or code = 303 or code = 307 or code = 308 then
                    headers = event.GetResponseHeaders()
                    if type(headers) = "roAssociativeArray" then
                        for each key in headers
                            if LCase(key) = "location" then redirect = SafeToString(headers[key], "")
                        end for
                    end if
                    if redirect <> "" and hop < 5 then
                        redirect = ResolveStreamRedirect(url, redirect)
                        if redirect = "" then return {isOk: false, httpCode: code}
                        url = redirect
                        exit while
                    end if
                end if
                return {isOk: code = 200, httpCode: code}
            end if
        end while
        if redirect = "" then
            transfer.AsyncCancel()
            return {isOk: false, httpCode: 0}
        end if
    end for
    return {isOk: false, httpCode: 0}
end function

function DiskParserState(prefix as string, kind as string, category as string) as object
    return {prefix: prefix, kind: kind, categoryId: category, depth: 0, quoted: false, escaped: false, started: false, ended: false, expect: "value", failed: false, record: DiskNewBytes(), batch: [], batchBytes: 0, pages: 0, count: 0, mismatch: false, bytes: 0, recent: []}
end function

' A compact row contains no direct_source, playback URL, synopsis or API credentials.
function DiskCompactRow(raw as object, kind as string, secrets = invalid as dynamic) as object
    id = SafeToString(raw.stream_id, "")
    if kind = "series" then id = SafeToString(raw.series_id, "")
    if id = "" then return invalid
    poster = SafeToString(raw.stream_icon, SafeToString(raw.cover, ""))
    if SanitizeUrl(poster) <> poster then poster = ""
    if type(secrets) = "roArray" then
        for each secret in secrets
            if secret <> "" then
                if Instr(1, poster, secret) > 0 or Instr(1, poster, PercentEncodeComponent(secret)) > 0 then poster = ""
            end if
        end for
    end if
    return [id, SafeToString(raw.name, SafeToString(raw.title,"")), SafeToString(raw.category_id, "0"), poster, SafeToString(raw.container_extension, ""), SafeToInt(raw.added, 0)]
end function

function DiskHydrate(row as object, kind as string) as object
    mediaType = "movie"
    if kind = "series" then mediaType = "series"
    item = {id: row[0], title: row[1], categoryId: row[2], iconUrl: row[3], containerExtension: row[4], addedTimestamp: row[5], itemType: mediaType, contentType: mediaType}
    if kind = "series" then
        item.seriesId = SafeToInt(row[0], 0)
    else
        item.streamId = SafeToInt(row[0], 0)
    end if
    return item
end function

sub DiskFlush(state as object)
    if state.batch.Count() = 0 then return
    path = state.prefix + "_" + state.pages.ToStr() + ".json"
    text = FormatJson(state.batch)
    state.bytes = state.bytes + DiskUtf8Size(text)
    ' Capacity failure is explicit, never a silently truncated successful catalog.
    if state.bytes > 16777216 then
        print "[JESSFLIX_LOG][CATEGORY_RESPONSE_OVERSIZED] compact_file_budget=16MiB"
        state.failed = true
        return
    end if
    if not DiskWrite(path, text) then
        print "[JESSFLIX_LOG][CATEGORY_STORAGE_FAILED]"
        state.failed = true
        return
    end if
    if state.policyContext<>invalid then
        count=0
        for each row in state.batch
            if DiskRowAllowed(state.policyContext,row,state.kind,false) then
                range=state.categoryRanges[row[2]]
                if range=invalid then range={first:state.pages,last:state.pages,count:0}
                range.last=state.pages:range.count=range.count+1
                state.categoryRanges[row[2]]=range
                if state.categoryId="all" or row[2]=state.categoryId then count=count+1
            end if
        end for
        state.policyStats.pages.Push(count)
        state.policyStats.total=state.policyStats.total+count
    end if
    state.pages = state.pages + 1
    state.batch = []
    state.batchBytes = 0
end sub

' Byte scanner maintains quotes/escapes/nesting across 64KiB blocks and UTF-8 boundaries.
' ParseJson is called on exactly one complete record, never on the downloaded array.
sub DiskFeed(state as object, bytes as object)
    for each byte in bytes
        if state.failed then return
        if state.depth = 0 then
            if byte <> 9 and byte <> 10 and byte <> 13 and byte <> 32 then
                if not state.started then
                    if byte <> 91 then
                        state.failed = true
                        return
                    end if
                    state.started = true
                else if state.ended then
                    state.failed = true
                else if byte = 93 and state.expect <> "object" then
                    state.ended = true
                else if byte = 44 and state.expect = "separator" then
                    state.expect = "object"
                else if byte = 123 and state.expect <> "separator" then
                    state.depth = 1
                    state.record.Push(byte)
                else
                    state.failed = true
                end if
            end if
        else
            state.record.Push(byte)
            if state.record.Count() > 262144 then
                print "[JESSFLIX_LOG][CATEGORY_RESPONSE_OVERSIZED] single_record_budget=256KiB"
                state.failed = true
                return
            end if
            if state.escaped then
                state.escaped = false
            else if state.quoted and byte = 92 then
                state.escaped = true
            else if byte = 34 then
                state.quoted = not state.quoted
            else if not state.quoted then
                if byte = 123 then state.depth = state.depth + 1
                if byte = 125 then state.depth = state.depth - 1
            end if
            if state.depth = 0 then
                raw = ParseJson(state.record.ToAsciiString())
                state.record = DiskNewBytes()
                if type(raw) <> "roAssociativeArray" then
                    state.failed = true
                    return
                end if
                row = DiskCompactRow(raw, state.kind, state.secrets)
                raw = invalid
                if row = invalid then
                    state.failed = true
                    return
                end if
                if state.categoryId <> "all" and row[2] <> state.categoryId then state.mismatch = true
                rowBytes = DiskUtf8Size(FormatJson(row))
                if state.batch.Count() > 0 and state.batchBytes + rowBytes > 65536 then DiskFlush(state)
                state.batch.Push(row)
                state.batchBytes = state.batchBytes + rowBytes
                state.count = state.count + 1
                state.expect = "separator"
                if state.batch.Count() = 64 or state.batchBytes >= 65536 then DiskFlush(state)
            end if
        end if
    end for
end sub

function DiskBuildFile(path as string, prefix as string, kind as string, category as string, secrets = invalid as dynamic) as dynamic
    state = DiskParserState(prefix, kind, category)
    state.secrets = secrets
    if m.top<>invalid then
        policy=m.top.compactPolicy
        if type(policy)="roAssociativeArray" then
            if policy.kind=kind and policy.categoryId=category then
                state.policyContext={hidden:policy.hidden,diskAdultMaps:{}}
                state.policyContext.diskAdultMaps[kind]=policy.adult
                state.policyStats={pages:[],total:0}
                state.categoryRanges={}
                state.rangePolicyKey=SafeToString(policy.rangeKey,"")
                state.policyKey=policy.key
            end if
        end if
    end if
    offset = 0
    fileSize = DiskFileSize(path)
    if fileSize < 0 then return invalid
    while offset < fileSize and not state.failed
        if m.top<>invalid then
            if m.top.cancelRequested=true then state.failed=true
        end if
        if state.failed then exit while
        length = fileSize - offset
        if length > 65536 then length = 65536
        bytes = DiskReadBytes(path, offset, length)
        if bytes = invalid then
            state.failed = true
            exit while
        end if
        count = bytes.Count()
        if count = 0 then
            state.failed = true
            exit while
        end if
        DiskFeed(state, bytes)
        offset = offset + count
    end while
    if not state.ended or state.depth <> 0 then state.failed = true
    if not state.failed then DiskFlush(state)
    if state.failed then
        DiskRemove(prefix + "_" + state.pages.ToStr() + ".json")
        DiskDelete({prefix: prefix, pages: state.pages})
        return invalid
    end if
    if state.mismatch then print "[JESSFLIX_LOG][CATEGORY_FILTER_IGNORED] retained_on_disk_only=true"
    if state.count > 5000 then print "[JESSFLIX_LOG][CATEGORY_RESPONSE_OVERSIZED] compact_disk_fallback=true"
    manifest = {version: 153, kind: kind, categoryId: category, prefix: prefix, pages: state.pages, totalAvailable: state.count, bytes: state.bytes, filterIgnored: state.mismatch, residentCount: 0}
    if state.policyStats<>invalid then
        manifest.pageStats=state.policyStats
        manifest.policyKey=state.policyKey
        manifest.categoryRanges=state.categoryRanges
        manifest.rangePolicyKey=state.rangePolicyKey
    end if
    if not DiskWrite(prefix + "_manifest.json", FormatJson(manifest)) then
        DiskDelete(manifest)
        return invalid
    end if
    print "[JESSFLIX_LOG][CATALOG_COMPACT_COUNT] count=" + state.count.ToStr() + " residentCount=0"
    return manifest
end function

sub DiskDelete(manifest as object)
    DiskRemove(manifest.prefix + "_manifest.json")
    for page = 0 to manifest.pages - 1
        DiskRemove(manifest.prefix + "_" + page.ToStr() + ".json")
    end for
end sub

' Three category datasets per kind plus one explicit global search dataset.
function DiskCachePut(cache as object, manifest as object) as object
    nextCache = []
    for each entry in cache
        if entry.kind = manifest.kind and (entry.categoryId = manifest.categoryId or (manifest.filterIgnored = true and entry.categoryId <> "all")) then
            DiskDelete(entry)
        else
            nextCache.Push(entry)
        end if
    end for
    nextCache.Push(manifest)
    while true
        categories = 0
        bytes = 0
        for each entry in nextCache
            if entry.kind = manifest.kind and entry.categoryId <> "all" then categories = categories + 1
            bytes = bytes + entry.bytes
        end for
        if categories <= 3 and bytes <= 33554432 then exit while
        if nextCache.Count() <= 1 then exit while
        index = 0
        if categories > 3 then
            while index < nextCache.Count() - 1
                if nextCache[index].kind = manifest.kind and nextCache[index].categoryId <> "all" then exit while
                index = index + 1
            end while
        end if
        victim = nextCache[index]
        nextCache.Delete(index)
        DiskDelete(victim)
        print "[JESSFLIX_LOG][CATEGORY_CACHE_EVICT] kind=" + victim.kind
    end while
    return nextCache
end function

function DiskPreferredFiles(manifests as object, kind as string, category as string) as object
    result = []
    exact = invalid
    broad = invalid
    for each entry in manifests
        if entry.kind = kind then
            if entry.categoryId = "all" then return [entry]
            if entry.categoryId = category then exact = entry
            if entry.filterIgnored = true then broad = entry
            result.Push(entry)
        end if
    end for
    if exact <> invalid then return [exact]
    if broad <> invalid then return [broad]
    return result
end function

function DiskRowAllowed(store as object, row as object, kind as string, personal as boolean) as boolean
    classification = store.diskAdultMaps[kind][row[2]]
    if type(classification) = "roBoolean" or type(classification) = "Boolean" then
        if classification then return false
    else
        if IsAdultMediaItem({categoryId: row[2], title: row[1]}, store.diskAdultMaps[kind]) then return false
    end if
    if not personal and CategoryIsHidden(store.hidden, kind, row[2]) then return false
    return true
end function

function DiskVisibleItem(store as object, row as object, kind as string, personal = false as boolean) as dynamic
    if not DiskRowAllowed(store, row, kind, personal) then return invalid
    return DiskHydrate(row, kind)
end function

' One page of compact rows is resident during scanning, plus at most eight hydrated results.
function DiskQuery(store as object, request as object) as object
    if store.diskStats <> invalid then
        quick = DiskQuickPage(store, request)
        if quick <> invalid then return quick
    end if
    kind = SafeToString(request.kind, "movies")
    category = SafeToString(request.categoryId, "all")
    size = SafeToInt(request.pageSize, 8)
    if size < 1 or size > 8 then size = 8
    page = SafeToInt(request.page, 0)
    result = {items: [], totalCount: 0, page: page, favoriteIds: {}, resolvedIds: {}, residentCount: 0, cachedCategoryCount: store.disk.Count()}
    skip = SafeToInt(request.offset, page * size)
    kinds = [kind]
    searching = request.mode = "search"
    personal = kind = "favorites" and not searching
    if searching or personal then kinds = ["movies", "series"]
    if searching then
        if request.filterType="movie" then kinds=["movies"]
        if request.filterType="series" then kinds=["series"]
        if request.filterType="live" then kinds=[]
    end if
    query = SearchNormalize(SafeToString(request.query, ""))
    cursor = request.searchCursor
    block = 0
    blocksRead = 0
    if searching and cursor <> invalid then
        result.totalCount = cursor.total
        result.items = cursor.items
    end if
    for each currentKind in kinds
        for each manifest in DiskPreferredFiles(store.disk, currentKind, category)
            pageStats = {pages: [], total: 0}
            for index = 0 to manifest.pages - 1
                readBlock = true
                if searching and cursor <> invalid then readBlock = block >= cursor.block
                block = block + 1
                if readBlock then
                rows = DiskReadJson(manifest.prefix + "_" + index.ToStr() + ".json")
                if type(rows) <> "roArray" then
                    result.missingKind=currentKind
                    result.cacheMiss = true
                    return result
                end if
                countInPage = 0
                for each row in rows
                    matches = (category = "all" or category = row[2] or personal or searching or category = "favorites")
                    media = "movie"
                    if currentKind = "series" then media = "series"
                    key = media + ":" + row[0]
                    if personal or category = "favorites" then matches = (store.favoriteIds[key] = true)
                    if personal and category = "Canais" then matches = false
                    if personal and category = "Filmes" and currentKind <> "movies" then matches = false
                    if personal and category = "Séries" and currentKind <> "series" then matches = false
                    if searching then
                        matches = (query = "" or Instr(1, SearchNormalize(row[1]), query) > 0)
                        filter = SafeToString(request.filterType, "all")
                        if filter <> "all" and filter <> media then matches = false
                    end if
                    if personal and store.favoriteIds[key] = true then result.resolvedIds[key]=true
                    if matches then
                        if DiskRowAllowed(store, row, currentKind, personal) then
                            if result.totalCount >= skip and result.items.Count() < size then
                                result.items.Push(DiskHydrate(row, currentKind))
                                result.favoriteIds[key] = store.favoriteIds[key] = true
                            end if
                            result.totalCount = result.totalCount + 1
                            countInPage = countInPage + 1
                        end if
                    end if
                end for
                rows = invalid
                if store.capturePageStats = true then
                    pageStats.pages.Push(countInPage)
                    pageStats.total = pageStats.total + countInPage
                end if
                blocksRead = blocksRead + 1
                if searching and request.localDirect = true and blocksRead >= 16 then
                    result.searchCursor = {block: block, total: result.totalCount, items: result.items}
                    result.partial = true
                    result.residentCount = result.items.Count()
                    return result
                end if
                end if
            end for
            if store.capturePageStats = true then store.generatedPageStats[manifest.prefix] = pageStats
        end for
    end for
    result.residentCount = result.items.Count()
    return result
end function

sub DiskDecorateStore(store as object)
    if type(store.disk) <> "roArray" then store.disk = []
    store.diskStats = {}
    store.diskMissing = {}
    store.diskVisibleTotals = {movies: 0, series: 0}
    store.recentMovies = []
    store.recentSeries = []
    for each kind in ["movies", "series"]
        recent = []
        if type(store.homeProjection) = "roAssociativeArray" then
            previous = store.homeProjection[kind]
            if type(previous) = "roArray" then
                for each item in previous
                    if not IsAdultMediaItem(item, store.diskAdultMaps[kind]) and not CategoryIsHidden(store.hidden, kind, SafeToString(item.categoryId, "0")) then recent.Push(item)
                end for
                recent = CatalogRecentItems(recent)
            end if
        end if
        for each manifest in DiskPreferredFiles(store.disk, kind, "all")
            stats = {pages: [], total: 0}
            for index = 0 to manifest.pages - 1
                rows = DiskReadJson(manifest.prefix + "_" + index.ToStr() + ".json")
                countInPage = 0
                if type(rows) <> "roArray" then store.diskMissing[manifest.prefix] = true
                if type(rows) = "roArray" then
                    for each row in rows
                        if DiskRowAllowed(store, row, kind, false) then
                            countInPage = countInPage + 1
                            store.diskVisibleTotals[kind] = store.diskVisibleTotals[kind] + 1
                            consider = recent.Count() < 6
                            if not consider then consider = CatalogRecentBefore({id: row[0], addedTimestamp: row[5]}, recent[recent.Count() - 1])
                            if consider then
                                CatalogInsertRecent(recent, DiskHydrate(row, kind), 6)
                            end if
                        end if
                    end for
                end if
                stats.pages.Push(countInPage)
                stats.total = stats.total + countInPage
            end for
            store.diskStats[manifest.prefix] = stats
        end for
        if kind = "movies" then store.recentMovies = recent
        if kind = "series" then store.recentSeries = recent
    end for
end sub

sub DiskDecorateSummary(store as object, summary as object)
    summary.totalAvailable = {live: summary.rawCounts.live, movies: -1, series: -1}
    summary.residentCount = {live: store.groups.live.items.Count(), movies: store.recentMovies.Count(), series: store.recentSeries.Count()}
    summary.catalogPoolResidentCount = {movies: store.groups.movies.items.Count(), series: store.groups.series.items.Count()}
    summary.cachedCategoryCount = store.disk.Count()
    summary.favoritesCount = store.favoriteReferenceCount
    for each kind in ["movies", "series"]
        total = 0
        for each manifest in DiskPreferredFiles(store.disk, kind, "all")
            total = total + manifest.totalAvailable
            if manifest.categoryId = "all" then summary.totalAvailable[kind] = manifest.totalAvailable
        end for
        ' counts describe known datasets; complete total stays unknown until global discovery.
        summary.rawCounts[kind] = total
        summary.counts[kind] = store.diskVisibleTotals[kind]
    end for
    ' Resume records already have small metadata; do not require resident catalog objects.
    history = store.personalProgress
    if type(history) = "roArray" then
        for each record in history
            kind = "movies"
            if record.itemType = "series" then kind = "series"
            if CanResumePlayback(SafeToInt(record.positionSecs, 0), SafeToInt(record.durationSecs, 0)) then
                parent = {}
                for each field in record
                    parent[field] = record[field]
                end for
                if kind = "series" then
                    parent.id = record.seriesId
                    parent.seriesId = SafeToInt(record.seriesId, 0)
                end if
                if store.diskAdultMaps[kind].DoesExist(SafeToString(parent.categoryId, "")) and not IsAdultMediaItem(parent, store.diskAdultMaps[kind]) and not CategoryIsHidden(store.hidden, kind, SafeToString(parent.categoryId, "0")) then
                    copy = {}
                    for each field in record
                        copy[field] = record[field]
                    end for
                    copy.parentItem = parent
                    copy.isProgress = true
                    summary.continueWatching.Push(copy)
                    if summary.continueWatching.Count() >= 4 then exit for
                end if
            end if
        end for
        summary.continueWatching.SortBy("updatedAt", "r")
    end if
end sub

function DiskNavigationPage(store as object, request as object) as object
    if request.kind <> "favorites" then return DiskQuery(store, request)
    memory = store.favoritesByType[SafeToString(request.categoryId, "all")]
    if memory = invalid then memory = []
    if request.categoryId = "Canais" then return DiskMemoryPage(store, request, memory)
    return DiskMergePage(store, request, memory)
end function

function DiskMergePage(store as object, request as object, memory as object) as object
    size = SafeToInt(request.pageSize, 6)
    if size < 1 or size > 8 then size = 6
    page = SafeToInt(request.page, 0)
    skip = page * size
    memoryPage = CatalogPage(memory, page, size)
    adjusted = {}
    for each field in request
        adjusted[field] = request[field]
    end for
    adjusted.offset = skip - memory.Count()
    if adjusted.offset < 0 then adjusted.offset = 0
    adjusted.pageSize = size
    result = DiskQuery(store, adjusted)
    result.totalCount = result.totalCount + memory.Count()
    merged = memoryPage
    for each item in result.items
        if merged.Count() < size then merged.Push(item)
    end for
    result.items = merged
    result.page = page
    return result
end function

function DiskSearchPage(store as object, request as object) as object
    memory = []
    query = SearchNormalize(SafeToString(request.query, ""))
    filter = SafeToString(request.filterType, "all")
    for each entry in store.search
        if filter = "all" or filter = entry.kind then
            if query = "" or Instr(1, entry.text, query) > 0 then memory.Push(entry.item)
        end if
    end for
    request.mode = "search"
    request.pageSize = 6
    if filter = "live" then return DiskMemoryPage(store, request, memory)
    print "[JESSFLIX_LOG][SEARCH_INDEX_COUNT] resident_live=" + store.search.Count().ToStr() + " vod_series=disk"
    result = DiskMergePage(store, request, memory)
    movieComplete = false
    seriesComplete = false
    for each manifest in store.disk
        if manifest.categoryId = "all" then
            if manifest.kind = "movies" then movieComplete = true
            if manifest.kind = "series" then seriesComplete = true
        end if
    end for
    result.pendingNetwork = false
    if query <> "" and filter <> "live" then
        result.pendingNetwork = (not movieComplete and filter <> "series") or (not seriesComplete and filter <> "movie")
    end if
    return result
end function

function DiskNewBytes() as object
    return CreateObject("roByteArray")
end function

function DiskWrite(path as string, text as string) as boolean
    return WriteAsciiFile(path, text)
end function
function DiskRead(path as string) as string
    if not CreateObject("roFileSystem").Exists(path) then
        print "[JESSFLIX_LOG][DISK_FILE_MISSING]"
        return ""
    end if
    return ReadAsciiFile(path)
end function

function DiskReadJson(path as string) as dynamic
    text = DiskRead(path)
    if Len(text.Trim()) = 0 then
        print "[JESSFLIX_LOG][DISK_JSON_EMPTY]"
        return invalid
    end if
    rows = ParseJson(text)
    if type(rows) <> "roArray" then
        print "[JESSFLIX_LOG][DISK_JSON_INVALID]"
        return invalid
    end if
    for each row in rows
        if type(row) <> "roArray" then return invalid
        if row.Count() <> 6 then return invalid
        for i = 0 to 4
            if type(row[i]) <> "roString" and type(row[i]) <> "String" then return invalid
        end for
        if type(row[5]) <> "roInt" and type(row[5]) <> "Integer" then return invalid
    end for
    return rows
end function
sub DiskRemove(path as string)
    CreateObject("roFileSystem").Delete(path)
end sub

' Page counts are scalar projections, computed once per policy revision. No item/title index.
function DiskQuickPage(store as object, request as object) as dynamic
    if request.kind <> "movies" and request.kind <> "series" then return invalid
    if request.categoryId = "favorites" or request.mode = "search" then return invalid
    kind = request.kind
    category = SafeToString(request.categoryId, "all")
    manifests = DiskPreferredFiles(store.disk, kind, category)
    total = 0
    for each manifest in manifests
        if store.diskMissing <> invalid then
            if store.diskMissing[manifest.prefix] = true then return {items: [], totalCount: 0, page: 0, cacheMiss: true, favoriteIds: {}}
        end if
        if category <> "all" and (manifest.categoryId <> category or manifest.filterIgnored = true) and store.diskStatsCategory <> category then return invalid
        if store.diskStats[manifest.prefix] = invalid then return invalid
        total = total + store.diskStats[manifest.prefix].total
    end for
    size = SafeToInt(request.pageSize, 8)
    if size < 1 or size > 8 then size = 8
    page = SafeToInt(request.page, 0)
    maxPage = Int((total + size - 1) / size) - 1
    if page > maxPage then page = maxPage
    if page < 0 then page = 0
    skip = page * size
    result = {items: [], totalCount: total, page: page, favoriteIds: {}, resolvedIds: {}, residentCount: 0, cachedCategoryCount: store.disk.Count()}
    for each manifest in manifests
        stats = store.diskStats[manifest.prefix]
        for index = 0 to stats.pages.Count() - 1
            count = stats.pages[index]
            if skip >= count then
                skip = skip - count
            else
                rows = DiskReadJson(manifest.prefix + "_" + index.ToStr() + ".json")
                if type(rows) <> "roArray" then
                    result.cacheMiss = true
                    return result
                end if
                for each row in rows
                    if (category = "all" or row[2] = category) and DiskRowAllowed(store, row, kind, false) then
                        if skip > 0 then
                            skip = skip - 1
                        else
                            item = DiskHydrate(row, kind)
                            result.items.Push(item)
                            key = item.itemType + ":" + item.id
                            result.favoriteIds[key] = store.favoriteIds[key] = true
                            if result.items.Count() = size then
                                result.residentCount = result.items.Count()
                                return result
                            end if
                        end if
                    end if
                end for
            end if
        end for
    end for
    result.residentCount = result.items.Count()
    return result
end function

function DiskUtf8Size(text as string) as integer
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(text)
    return bytes.Count()
end function

function DiskFileSize(path as string) as integer
    stat = CreateObject("roFileSystem").Stat(path)
    if stat = invalid then return -1
    return SafeToInt(stat.size, -1)
end function
function DiskReadBytes(path as string, offset as integer, length as integer) as dynamic
    bytes = CreateObject("roByteArray")
    if not bytes.ReadFile(path, offset, length) then return invalid
    return bytes
end function

function DiskMemoryPage(store as object, request as object, items as object) as object
    size = SafeToInt(request.pageSize, 6)
    if size < 1 or size > 8 then size = 6
    page = SafeToInt(request.page, 0)
    last = Int((items.Count() + size - 1) / size) - 1
    if page > last then page = last
    if page < 0 then page = 0
    result = {items: CatalogPage(items, page, size), totalCount: items.Count(), page: page, favoriteIds: {}, pendingNetwork: false}
    for each item in result.items
        key = item.itemType + ":" + item.id
        result.favoriteIds[key] = store.favoriteIds[key] = true
    end for
    return result
end function

' Build only policy/favorite maps and manifest metadata; no resident catalog/index.
function DiskResolvePage(request as object) as object
    manifests = request.diskCatalogs
    if type(manifests) <> "roArray" then manifests = []
    for each manifest in manifests
        if manifest.pages<0 or (manifest.pages=0 and manifest.totalAvailable>0) then
            return {items:[],totalCount:0,page:0,favoriteIds:{},cacheMiss:true}
        end if
    end for
    categories = request.categories
    if type(categories) <> "roArray" then categories = []
    hidden = request.hidden
    if type(hidden) <> "roAssociativeArray" then hidden = {}
    adult = CatalogCategoryMap(categories)
    context = {disk: manifests, hidden: hidden, diskAdultMaps: {}, favoriteIds: {}}
    context.diskAdultMaps[request.kind] = adult
    if type(request.favoriteIds) = "roAssociativeArray" then context.favoriteIds = request.favoriteIds
    ' Counts belong to this exact manifest prefix/category/policy, not to m.store.
    context.generatedPageStats = {}
    context.capturePageStats = request.categoryId <> "favorites"
    statsReady = type(request.diskPageStats) = "roAssociativeArray"
    if statsReady then
        for each manifest in manifests
            if request.diskPageStats[manifest.prefix] = invalid then statsReady = false
        end for
    end if
    if statsReady and request.categoryId <> "favorites" then
        context.diskStats = request.diskPageStats
        context.diskStatsCategory = request.categoryId
    end if
    CategoryTrace("DISK_PAGE_CONTEXT_READY", request.kind, request.categoryId, manifests.Count(), request.requestId)
    CategoryTrace("CATEGORY_PAGE_READ", request.kind, request.categoryId, -1, request.requestId)
    CategoryTrace("DISK_PAGE_READ", request.kind, request.categoryId, -1, request.requestId)
    result=invalid
    if context.diskStats=invalid then result=DiskRangePage(context,request)
    if result=invalid then result = DiskNavigationPage(context, request)
    size = SafeToInt(request.pageSize, 8)
    if size < 1 or size > 8 then size = 8
    last = Int((result.totalCount + size - 1) / size) - 1
    if last < 0 then last = 0
    if result.cacheMiss <> true and SafeToInt(request.page, 0) > last and SafeToInt(result.page,0)<>last then
        adjusted = {}
        for each field in request
            adjusted[field] = request[field]
        end for
        adjusted.page = last
        result = DiskNavigationPage(context, adjusted)
    end if
    if result.cacheMiss <> true and context.generatedPageStats.Count() > 0 then result.diskPageStats = context.generatedPageStats
    if result.cacheMiss = true then
        CategoryTrace("CACHE_INVALID", request.kind, request.categoryId, -1, request.requestId)
    else
        if manifests.Count()>0 then print "[JESSFLIX_LOG][CATEGORY_CACHE_VALID] kind="+request.kind
        CategoryTrace("DISK_PAGE_READY", request.kind, request.categoryId, result.items.Count(), request.requestId)
    end if
    return result
end function

' Search and personal pages are self-contained, bounded and independent of m.store.
' Re-scan compact disk blocks for each page; only one <=64-row block is resident.
function DiskResolveLocal(request as object) as object
    searching = request.mode = "search"
    if searching then print "[JESSFLIX_LOG][SEARCH_DISK_RESOLVE_START]"
    if searching then print "[JESSFLIX_LOG][SEARCH_SCAN_START]"
    manifests = request.diskCatalogs
    if type(manifests) <> "roArray" then manifests = []
    hidden = request.hidden
    if type(hidden) <> "roAssociativeArray" then hidden = {}
    context = {disk: manifests, hidden: hidden, favoriteIds: {}, diskAdultMaps: {}}
    categories = {live: request.liveCategories, movies: request.vodCategories, series: request.seriesCategories}
    for each kind in ["live", "movies", "series"]
        cats = categories[kind]
        if type(cats) <> "roArray" then cats = []
        context.diskAdultMaps[kind] = CatalogCategoryMap(cats)
    end for
    if type(request.favorites) = "roArray" then
        for each reference in request.favorites
            key = NormalizeMediaTypeKey(SafeToString(reference.itemType,"live")) + ":" + SafeToString(reference.id,"")
            context.favoriteIds[key] = true
        end for
    end if
    size = SafeToInt(request.pageSize,6)
    if size < 1 or size > 8 then size = 6
    page = SafeToInt(request.page,0)
    if page < 0 then page = 0
    skip = page * size
    query = SearchNormalize(SafeToString(request.query,""))
    filter = SafeToString(request.filterType,"all")
    category = SafeToString(request.categoryId,"all")
    memoryPage = []
    memoryCount = 0
    pools = {live: request.live, movies: request.movies, series: request.series}
    for each kind in ["live", "movies", "series"]
        pool = pools[kind]
        if searching and filter<>"all" then
            selected="live"
            if kind="movies" then selected="movie"
            if kind="series" then selected="series"
            if selected<>filter then pool=[]
        end if
        if type(pool) <> "roArray" then pool = []
        for each item in pool
            media = NormalizeMediaTypeKey(SafeToString(item.itemType,"live"))
            key = media + ":" + SafeToString(item.id,"")
            matches = false
            if searching then
                text = SearchNormalize(SafeToString(item.title,SafeToString(item.name,"")) + " " + SafeToString(item.groupTitle,SafeToString(item.subtitle,"")))
                matches = (filter = "all" or filter = media) and (query = "" or Instr(1,text,query)>0)
                if CategoryIsHidden(hidden,kind,SafeToString(item.categoryId,"0")) then matches = false
            else
                matches = context.favoriteIds[key] = true
                if category="Canais" and media<>"live" then matches=false
                if category="Filmes" and media<>"movie" then matches=false
                if category="Séries" and media<>"series" then matches=false
            end if
            if matches and not IsAdultMediaItem(item,context.diskAdultMaps[kind]) then
                if memoryCount >= skip and memoryPage.Count() < size then memoryPage.Push(item)
                memoryCount = memoryCount + 1
            end if
        end for
    end for
    adjusted = {}
    for each field in request
        adjusted[field] = request[field]
    end for
    adjusted.kind = "favorites"
    adjusted.categoryId = category
    adjusted.offset = skip-memoryCount
    if adjusted.offset < 0 then adjusted.offset=0
    adjusted.pageSize = size
    result = {items: [],totalCount: 0,page:page,favoriteIds:{}}
    if (searching and filter<>"live") or (not searching and category<>"Canais") then result = DiskQuery(context,adjusted)
    merged = memoryPage
    for each item in result.items
        if merged.Count() < size then merged.Push(item)
    end for
    ' Missing legacy references resolve one ID at a time, without any global list.
    extraCount=0
    result.missingReferences=[]
    if not searching and type(request.favorites)="roArray" then
        for each reference in request.favorites
            media=NormalizeMediaTypeKey(SafeToString(reference.itemType,"live"))
            id=SafeToString(reference.id,"")
            key=media+":"+id
            eligible=(media="movie" or media="series") and category<>"Canais"
            if category="Filmes" and media<>"movie" then eligible=false
            if category="Séries" and media<>"series" then eligible=false
            locallyKnown=false
            if result.resolvedIds<>invalid then locallyKnown=result.resolvedIds[key]=true
            if eligible and not locallyKnown then
                cached=DiskReadJson(DiskFavoritePath(request.scopeKey,media,id))
                kind="movies"
                if media="series" then kind="series"
                if type(cached)="roArray" and cached.Count()=1 then
                    cached=cached[0]
                    if DiskRowAllowed(context,cached,kind,true) then
                        position=memoryCount+result.totalCount+extraCount
                        if position>=skip and merged.Count()<size then merged.Push(DiskHydrate(cached,kind))
                        extraCount=extraCount+1
                    end if
                else
                    attempted=false
                    if request.favoriteAttempted<>invalid then attempted=request.favoriteAttempted[key]=true
                    if not attempted and result.missingReferences.Count()<1 then result.missingReferences.Push({id:id,itemType:media})
                end if
            end if
        end for
    end if
    result.items = merged
    result.totalCount = result.totalCount + memoryCount + extraCount
    result.page = page
    result.residentCount = merged.Count()
    result.pendingNetwork = false
    result.localOnly = searching and request.globalSearch<>true
    result.indexPending=request.indexPending
    result.searchFailed=request.indexFailed=true
    result.favoriteIds = {}
    for each item in merged
        key = NormalizeMediaTypeKey(SafeToString(item.itemType,"live")) + ":" + SafeToString(item.id,"")
        result.favoriteIds[key] = context.favoriteIds[key] = true
    end for
    if searching then print "[JESSFLIX_LOG][SEARCH_RESULTS_READY] count=" + merged.Count().ToStr()
    return result
end function

' Numeric ID and hashed scope prevent credentials/path data in snapshot names.
function DiskFavoritePath(scope as string, media as string, id as string) as string
    return "tmp:/jf_fav_" + BuildM3uScopeKey("https://favorite.invalid/"+scope) + "_" + media + "_" + SafeToInt(id,0).ToStr() + ".json"
end function

' Descriptor validity includes every compact block, not just the manifest marker.
function DiskManifestValid(entry as object) as boolean
    if entry.pages=0 and entry.totalAvailable>0 then return false
    fs=CreateObject("roFileSystem")
    if not fs.Exists(entry.prefix+"_manifest.json") then return false
    for index=0 to entry.pages-1
        if not fs.Exists(entry.prefix+"_"+index.ToStr()+".json") then return false
    end for
    return true
end function

function SearchNormalize(text as string) as string
    text=LCase(text.Trim())
    if m.searchAccentRegex=invalid then m.searchAccentRegex=CreateObject("roRegex","[áàâãäéèêëíìîïóòôõöúùûüç]","")
    if not m.searchAccentRegex.IsMatch(text) then return text
    accents=["á","à","â","ã","ä","é","è","ê","ë","í","ì","î","ï","ó","ò","ô","õ","ö","ú","ù","û","ü","ç"]
    plain=["a","a","a","a","a","e","e","e","e","i","i","i","i","o","o","o","o","o","u","u","u","u","c"]
    for index=0 to accents.Count()-1
        text=text.Replace(accents[index],plain[index])
    end for
    return text
end function

' One scalar range per category, created during compact parsing. No ID/item index.
function DiskRangePage(store as object,request as object) as dynamic
    category=SafeToString(request.categoryId,"all")
    if category="all" or category="favorites" or store.disk.Count()<>1 then return invalid
    manifest=store.disk[0]
    if type(manifest.categoryRanges)<>"roAssociativeArray" or request.diskRangePolicyKey=invalid then return invalid
    if manifest.rangePolicyKey<>request.diskRangePolicyKey then return invalid
    range=manifest.categoryRanges[category]
    size=SafeToInt(request.pageSize,8)
    if size<1 or size>8 then size=8
    total=0
    if range<>invalid then total=range.count
    page=SafeToInt(request.page,0):last=Int((total+size-1)/size)-1
    if last<0 then last=0
    if page>last then page=last
    if page<0 then page=0
    result={items:[],totalCount:total,page:page,favoriteIds:{},residentCount:0}
    if range=invalid then return result
    skip=page*size
    for index=range.first to range.last
        rows=DiskReadJson(manifest.prefix+"_"+index.ToStr()+".json")
        if type(rows)<>"roArray" then
            result.cacheMiss=true
            return result
        end if
        for each row in rows
            if row[2]=category and DiskRowAllowed(store,row,request.kind,false) then
                if skip>0 then
                    skip=skip-1
                else
                    item=DiskHydrate(row,request.kind)
                    result.items.Push(item)
                    key=item.itemType+":"+item.id
                    result.favoriteIds[key]=store.favoriteIds[key]=true
                    if result.items.Count()=size then
                        result.residentCount=result.items.Count()
                        return result
                    end if
                end if
            end if
        end for
    end for
    result.residentCount=result.items.Count()
    return result
end function

' Independent bounded windows: a full Live page cannot consume the VOD budget.
function DiskResolveSearch(request as object) as object
    filter=SafeToString(request.filterType,"all")
    kinds=["live","movies","series"]
    filters={live:"live",movies:"movie",series:"series"}
    groups={live:[],movies:[],series:[]}:totals={live:0,movies:0,series:0}
    states={}:results={}:cursors={}:complete=true:continuing=false:pending="":missing="":anyFailed=false
    for each kind in kinds
        wanted=filter="all" or filter=filters[kind]
        if wanted then
            print "[JESSFLIX_LOG][SEARCH_SOURCE_BEGIN] type="+kind
            input={}
            for each key in request
                input[key]=request[key]
            end for
            input.filterType=filters[kind]:input.pageSize=6
            if filter="all" and request.sourcePages<>invalid then input.page=SafeToInt(request.sourcePages[kind],0)
            input.searchCursor=invalid
            if request.searchCursors<>invalid then input.searchCursor=request.searchCursors[kind]
            ready=true:failed=false
            if request.globalSearch=true and kind<>"live" and request.query<>"" then
                ready=false
                for each manifest in request.diskCatalogs
                    if manifest.kind=kind and manifest.categoryId="all" then ready=true
                end for
                if request.sourceFailures<>invalid then failed=request.sourceFailures[kind]=true
            end if
            input.indexPending=""
            if not ready and not failed then input.indexPending=kind
            input.indexFailed=failed
            result=invalid
            if request.sourceResults<>invalid then result=request.sourceResults[kind]
            if result=invalid then result=DiskResolveLocal(input)
            if result.cacheMiss=true then missing=kind:complete=false
            groups[kind]=result.items:totals[kind]=result.totalCount
            state="ready"
            if not ready then
                state="indexing":complete=false
                if pending="" and not failed then pending=kind
            end if
            if failed then state="failed":complete=false:anyFailed=true
            if result.partial=true then
                state="scanning":complete=false:continuing=true
                cursors[kind]=result.searchCursor
            else if ready and result.cacheMiss<>true then
                results[kind]=result
                print "[JESSFLIX_LOG][SEARCH_SOURCE_READY] type="+kind+" count="+result.totalCount.ToStr()
            end if
            states[kind]=state
        end if
    end for
    items=[]:total=0
    for each kind in kinds
        for each item in groups[kind]
            items.Push(item)
        end for
        total=total+totals[kind]
    end for
    response={items:items,groups:groups,sourceTotals:totals,sourceStates:states,sourceResults:results,searchCursors:cursors,hasContinuation:continuing,partial:continuing,allSourcesComplete:complete,indexPending:pending,totalCount:total,page:SafeToInt(request.page,0),residentCount:items.Count(),pendingNetwork:pending<>""}
    response.searchFailed=anyFailed
    if missing<>"" then response.cacheMiss=true:response.missingKind=missing
    if filter<>"all" then
        for each kind in kinds
            if filter=filters[kind] and cursors[kind]<>invalid then response.searchCursor=cursors[kind]
        end for
    end if
    if complete then print "[JESSFLIX_LOG][SEARCH_ALL_SOURCES_COMPLETE]"
    return response
end function
