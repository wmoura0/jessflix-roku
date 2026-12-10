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
        if not transfer.AsyncGetToFile(path) then return {isOk: false, httpCode: 0, reason: "async_start_failed"}
        redirect = ""
        while clock.TotalMilliseconds() < timeoutMs
            if m.top.cancelRequested=true then
                transfer.AsyncCancel()
                return {isOk:false,httpCode:0,cancelled:true,reason:"cancelled"}
            end if
            event = wait(250, port)
            stat = fs.Stat(path)
            if stat <> invalid then
                if SafeToInt(stat.size, 0) > 134217728 then
                    transfer.AsyncCancel()
                    print "[JESSFLIX_LOG][CATEGORY_RESPONSE_OVERSIZED] raw_file_budget=128MiB"
                    return {isOk: false, httpCode: 0, reason: "oversized_128mib"}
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
                        if redirect = "" then return {isOk: false, httpCode: code, reason: "redirect_invalid"}
                        url = redirect
                        exit while
                    end if
                end if
                failReason = "ok"
                if code <> 200 then
                    rawFail = SanitizeErrorMessage(SafeToString(event.GetFailureReason(), ""))
                    if code <= 0 then
                        failReason = "transport:" + rawFail
                    else
                        failReason = "http_" + code.ToStr()
                    end if
                end if
                return {isOk: code = 200, httpCode: code, reason: failReason}
            end if
        end while
        if redirect = "" then
            transfer.AsyncCancel()
            return {isOk: false, httpCode: 0, reason: "timeout_" + timeoutMs.ToStr() + "ms"}
        end if
    end for
    return {isOk: false, httpCode: 0, reason: "max_redirects"}
end function

function DiskStripUtf8Bom(rawText as string) as string
    if rawText = invalid or Len(rawText) < 3 then return SafeToString(rawText, "")
    if Asc(Mid(rawText, 1, 1)) = 239 and Asc(Mid(rawText, 2, 1)) = 187 and Asc(Mid(rawText, 3, 1)) = 191 then
        return Mid(rawText, 4)
    end if
    return rawText
end function

sub DiskRecordFingerprintRow(state as object, rowId as string)
    if state = invalid or rowId = "" then return
    if state.firstIds = invalid then state.firstIds = []
    if state.firstIds.Count() < 5 then state.firstIds.Push(rowId)
    state.lastId = rowId
end sub

function DiskBuildFingerprint(state as object) as string
    if state = invalid or SafeToInt(state.count, 0) <= 0 then return ""
    headStr = ""
    if type(state.firstIds) = "roArray" then
        for i = 0 to state.firstIds.Count() - 1
            if i > 0 then headStr = headStr + ","
            headStr = headStr + SafeToString(state.firstIds[i], "")
        end for
    end if
    return headStr + "|" + SafeToString(state.lastId, "") + "#" + SafeToInt(state.count, 0).ToStr()
end function

function DiskNavPrimaryRoot() as string
    if m.diskNavRoot <> invalid and m.diskNavRoot <> "" then return m.diskNavRoot
    fs = CreateObject("roFileSystem")
    root = "tmp:/"
    if fs <> invalid and fs.Exists("cachefs:/") then
        probePath = "cachefs:/jf_nav_probe.tmp"
        if WriteAsciiFile(probePath, "ok") then
            if fs.Exists(probePath) and ReadAsciiFile(probePath) = "ok" then root = "cachefs:/"
            fs.Delete(probePath)
        end if
    end if
    m.diskNavRoot = root
    return root
end function

function DiskNavCandidateRoots() as object
    primary = DiskNavPrimaryRoot()
    if primary = "cachefs:/" then return ["cachefs:/", "tmp:/"]
    return ["tmp:/"]
end function

function DiskNormalizeCatId(rawVal as dynamic, fallback = "" as string) as string
    if rawVal = invalid then return fallback
    vt = type(rawVal)
    clean = ""
    if vt = "roString" or vt = "String" then
        clean = rawVal.Trim()
    else if vt = "roInt" or vt = "Integer" or vt = "roInteger" or vt = "roLongInteger" or vt = "LongInteger" then
        clean = rawVal.ToStr().Trim()
    else if vt = "roFloat" or vt = "Float" or vt = "roDouble" or vt = "Double" then
        clean = Int(rawVal).ToStr().Trim()
    else
        clean = SafeToString(rawVal, "").Trim()
    end if
    low = LCase(clean)
    if clean = "" or low = "null" or low = "none" or low = "undefined" then return fallback
    return clean
end function

sub DiskCollectCatToken(rawVal as dynamic, outList as object, seen as object)
    token = DiskNormalizeCatId(rawVal, "")
    if token = "" or token = "0" then return
    if seen[token] = true then return
    seen[token] = true
    outList.Push(token)
end sub

function DiskExtractAllCatIdsCsv(raw as object) as string
    if raw = invalid or type(raw) <> "roAssociativeArray" then return "0"
    seen = CreateObject("roAssociativeArray")
    seen.SetModeCaseSensitive()
    outList = []
    DiskCollectCatToken(raw.category_id, outList, seen)
    catIds = raw.category_ids
    if catIds <> invalid then
        catIdsType = type(catIds)
        if catIdsType = "roArray" then
            for each cid in catIds
                DiskCollectCatToken(cid, outList, seen)
            end for
        else if catIdsType = "roAssociativeArray" then
            for each ck in catIds
                DiskCollectCatToken(catIds[ck], outList, seen)
            end for
        else if catIdsType = "roString" or catIdsType = "String" then
            trimmedIds = catIds.Trim()
            if Left(trimmedIds, 1) = "[" and Right(trimmedIds, 1) = "]" then
                trimmedIds = Mid(trimmedIds, 2, Len(trimmedIds) - 2)
            end if
            parts = trimmedIds.Split(",")
            for each part in parts
                pClean = part.Replace("""", "").Trim()
                DiskCollectCatToken(pClean, outList, seen)
            end for
        end if
    end if
    if outList.Count() = 0 then return "0"
    joined = outList[0]
    for i = 1 to outList.Count() - 1
        joined = joined + "," + outList[i]
    end for
    return joined
end function

function DiskRowMatchesCategory(row as object, category as string) as boolean
    req = DiskNormalizeCatId(category, "")
    if req = "" or req = "all" then return true
    if row = invalid or type(row) <> "roArray" or row.Count() < 3 then return false
    rowCat = DiskNormalizeCatId(row[2], "0")
    if rowCat = req then return true
    if row.Count() >= 7 then
        catsCsv = SafeToString(row[6], "")
        if catsCsv <> "" and catsCsv <> rowCat then
            for each part in catsCsv.Split(",")
                if DiskNormalizeCatId(part, "") = req then return true
            end for
        end if
    end if
    return false
end function

function DiskManifestTrustsServerCategory(manifest as object, category as string) as boolean
    ' v3.2.0 REGRA CRITICA: NUNCA despejar itens de outras categorias dentro de uma categoria especifica.
    ' Toda categoria especifica exige correspondencia estrita de category_id ou category_ids.
    return false
end function

function DiskParserState(prefix as string, kind as string, category as string) as object
    seenIds = CreateObject("roAssociativeArray")
    seenIds.SetModeCaseSensitive()
    foreignCats = CreateObject("roAssociativeArray")
    foreignCats.SetModeCaseSensitive()
    return {prefix: prefix, kind: kind, categoryId: category, rootKind: "", keyQuoted: false, keyEscaped: false, depth: 0, quoted: false, escaped: false, started: false, ended: false, bomDone: false, expect: "value", failed: false, record: DiskNewBytes(), batch: [], batchBytes: 0, pages: 0, count: 0, serverRawCount: 0, discardedDuplicate: 0, uncategorizedCount: 0, mismatch: false, isGlobalDump: false, matchCount: 0, mismatchCount: 0, knownCategoryCount: 0, foreignCats: foreignCats, seenIds: seenIds, firstIds: [], lastId: "", skippedInvalid: 0, bytes: 0, recent: []}
end function

function DiskMatchesRequestedCategory(raw as object, requestedCategory as string) as boolean
    reqCat = DiskNormalizeCatId(requestedCategory, "all")
    if reqCat = "" or reqCat = "all" or reqCat = "favorites" then return true
    if raw = invalid or type(raw) <> "roAssociativeArray" then return false
    primCat = DiskNormalizeCatId(raw.category_id, "")
    if primCat = reqCat then return true
    catIds = raw.category_ids
    if catIds <> invalid then
        catIdsType = type(catIds)
        if catIdsType = "roArray" then
            for each cid in catIds
                if DiskNormalizeCatId(cid, "") = reqCat then return true
            end for
        else if catIdsType = "roAssociativeArray" then
            for each ck in catIds
                if DiskNormalizeCatId(catIds[ck], "") = reqCat then return true
            end for
        else if catIdsType = "roString" or catIdsType = "String" then
            trimmedIds = catIds.Trim()
            if Left(trimmedIds, 1) = "[" and Right(trimmedIds, 1) = "]" then
                trimmedIds = Mid(trimmedIds, 2, Len(trimmedIds) - 2)
            end if
            parts = trimmedIds.Split(",")
            for each part in parts
                if DiskNormalizeCatId(part.Replace("""", ""), "") = reqCat then return true
            end for
        end if
    end if
    return false
end function

sub DiskTrackCategoryMismatch(state as object, rowCat as string, catsCsv = "" as string)
    if state = invalid then return
    reqCat = DiskNormalizeCatId(state.categoryId, "all")
    if reqCat = "" or reqCat = "all" or reqCat = "favorites" then return
    cleanRowCat = DiskNormalizeCatId(rowCat, "0")
    matched = (cleanRowCat = reqCat)
    if not matched and catsCsv <> "" then
        for each part in catsCsv.Split(",")
            if DiskNormalizeCatId(part, "") = reqCat then
                matched = true
                exit for
            end if
        end for
    end if
    if matched then
        state.matchCount = SafeToInt(state.matchCount, 0) + 1
    else
        state.mismatchCount = SafeToInt(state.mismatchCount, 0) + 1
        if state.foreignCats = invalid then
            state.foreignCats = CreateObject("roAssociativeArray")
            state.foreignCats.SetModeCaseSensitive()
        end if
        if cleanRowCat <> "" and cleanRowCat <> "0" then state.foreignCats[cleanRowCat] = true
    end if
    fCount = 0
    if state.foreignCats <> invalid then fCount = state.foreignCats.Count()
    mCount = SafeToInt(state.mismatchCount, 0)
    hCount = SafeToInt(state.matchCount, 0)
    knownCats = SafeToInt(state.knownCategoryCount, 0)
    if (knownCats <= 0 or (fCount * 3) >= knownCats) and hCount >= 1 and fCount >= 2 and mCount >= 5 and (mCount > hCount or fCount >= 3) then
        state.mismatch = true
        state.isGlobalDump = true
        return
    end if
    if fCount >= 3 and mCount > 50 and state.count > 100 then
        if knownCats <= 0 or (fCount * 3) >= knownCats then
            state.mismatch = true
            state.isGlobalDump = true
        end if
    end if
end sub

' A compact row contains no direct_source, playback URL, synopsis or API credentials.
function DiskCompactRow(raw as object, kind as string, secrets = invalid as dynamic, requestedCategory = "" as string) as object
    if raw = invalid or type(raw) <> "roAssociativeArray" then return invalid
    id = DiskNormalizeCatId(raw.stream_id, "")
    if kind = "series" then id = DiskNormalizeCatId(raw.series_id, "")
    if id = "" then id = DiskNormalizeCatId(raw.id, "")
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
    allCatsCsv = DiskExtractAllCatIdsCsv(raw)
    reqCat = DiskNormalizeCatId(requestedCategory, "")
    effectiveCat = DiskNormalizeCatId(raw.category_id, "0")
    if effectiveCat = "0" and allCatsCsv <> "" and allCatsCsv <> "0" then
        parts = allCatsCsv.Split(",")
        if parts.Count() > 0 and DiskNormalizeCatId(parts[0], "") <> "" then
            effectiveCat = DiskNormalizeCatId(parts[0], "0")
        end if
    end if
    ' Strict P0: NEVER stamp foreign or "0" items with reqCat unless raw truly belongs to reqCat.
    if reqCat <> "" and reqCat <> "all" and reqCat <> "favorites" then
        if DiskMatchesRequestedCategory(raw, reqCat) then
            effectiveCat = reqCat
        end if
    end if
    return [id, SafeToString(raw.name, SafeToString(raw.title,"")), effectiveCat, poster, SafeToString(raw.container_extension, ""), SafeToInt(raw.added, 0), allCatsCsv]
end function

function DiskHydrate(row as object, kind as string) as object
    mediaType = "movie"
    if kind = "series" then mediaType = "series"
    item = {id: row[0], title: row[1], categoryId: row[2], iconUrl: row[3], containerExtension: row[4], addedTimestamp: row[5], itemType: mediaType, contentType: mediaType}
    if row.Count() >= 7 and SafeToString(row[6], "") <> "" then
        item.categoryIds = row[6].Split(",")
    end if
    if kind = "series" then
        item.seriesId = SafeToInt(row[0], 0)
    else
        item.streamId = SafeToInt(row[0], 0)
    end if
    return item
end function

function DiskMergeCatsCsv(existingCsv as string, extraCsv as string) as string
    seen = CreateObject("roAssociativeArray")
    seen.SetModeCaseSensitive()
    merged = []
    for each src in [existingCsv, extraCsv]
        if src <> "" then
            for each part in src.Split(",")
                tok = DiskNormalizeCatId(part, "")
                if tok <> "" and tok <> "0" and seen[tok] <> true then
                    seen[tok] = true
                    merged.Push(tok)
                end if
            end for
        end if
    end for
    if merged.Count() = 0 then return "0"
    res = merged[0]
    for i = 1 to merged.Count() - 1
        res = res + "," + merged[i]
    end for
    return res
end function

sub DiskFlush(state as object)
    if state.batch.Count() = 0 then return
    path = state.prefix + "_" + state.pages.ToStr() + ".json"
    text = FormatJson(state.batch)
    state.bytes = state.bytes + DiskUtf8Size(text)
    ' Capacity failure is explicit, never a silently truncated successful catalog.
    if state.bytes > 50331648 then
        print "[JESSFLIX_LOG][CATEGORY_RESPONSE_OVERSIZED] compact_file_budget=48MiB"
        state.failed = true
        return
    end if
    if not DiskWrite(path, text) then
        print "[JESSFLIX_LOG][CATEGORY_STORAGE_FAILED]"
        state.failed = true
        return
    end if
    if state.policyContext<>invalid then
        state.policyContext.trustedCategoryId = ""
        if state.categoryId <> "all" and state.categoryId <> "favorites" and state.mismatch <> true then
            state.policyContext.trustedCategoryId = state.categoryId
        end if
        if state.categoryRanges <> invalid then state.categoryRanges.SetModeCaseSensitive()
        count=0
        for each row in state.batch
            if DiskRowAllowed(state.policyContext,row,state.kind,false) then
                catList = [DiskNormalizeCatId(row[2], "0")]
                if row.Count() >= 7 and SafeToString(row[6], "") <> "" then
                    seenRowCats = CreateObject("roAssociativeArray")
                    seenRowCats.SetModeCaseSensitive()
                    seenRowCats[catList[0]] = true
                    for each pCat in row[6].Split(",")
                        cleanPCat = DiskNormalizeCatId(pCat, "")
                        if cleanPCat <> "" and cleanPCat <> "0" and seenRowCats[cleanPCat] <> true then
                            seenRowCats[cleanPCat] = true
                            catList.Push(cleanPCat)
                        end if
                    end for
                end if
                for each rangeCat in catList
                    range=state.categoryRanges[rangeCat]
                    if range=invalid then range={first:state.pages,last:state.pages,count:0}
                    range.last=state.pages:range.count=range.count+1
                    state.categoryRanges[rangeCat]=range
                end for
                if state.categoryId="all" or DiskRowMatchesCategory(row, state.categoryId) then count=count+1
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
' Suporta nativamente arrays JSON ([{...},...]) e objetos PHP chaveados ({"10":{...},...}) em O(1) RAM.
sub DiskFeed(state as object, bytes as object)
    for each byte in bytes
        if state.failed then return
        if state.depth = 0 then
            if state.rootKind = "object" and state.keyQuoted = true then
                if state.keyEscaped = true then
                    state.keyEscaped = false
                else if byte = 92 then
                    state.keyEscaped = true
                else if byte = 34 then
                    state.keyQuoted = false
                    state.expect = "colon"
                end if
            else if not state.started and state.bomDone <> true and (byte = 239 or byte = 187 or byte = 191) then
                if byte = 191 then state.bomDone = true
            else if byte <> 9 and byte <> 10 and byte <> 13 and byte <> 32 then
                state.bomDone = true
                if not state.started then
                    if byte = 91 then
                        state.started = true
                        state.rootKind = "array"
                        state.expect = "value"
                    else if byte = 123 then
                        state.started = true
                        state.rootKind = "object"
                        state.expect = "key_or_end"
                    else
                        state.failed = true
                        return
                    end if
                else if state.ended then
                    state.failed = true
                else if state.rootKind = "array" then
                    if byte = 93 and state.expect <> "object" then
                        state.ended = true
                    else if byte = 44 and state.expect = "separator" then
                        state.expect = "object"
                    else if byte = 123 and state.expect <> "separator" then
                        state.depth = 1
                        state.record.Push(byte)
                    else
                        state.failed = true
                    end if
                else
                    if byte = 125 and (state.expect = "key_or_end" or state.expect = "separator") then
                        state.ended = true
                    else if byte = 44 and state.expect = "separator" then
                        state.expect = "key"
                    else if byte = 34 and (state.expect = "key_or_end" or state.expect = "key") then
                        state.keyQuoted = true
                        state.keyEscaped = false
                    else if byte = 58 and state.expect = "colon" then
                        state.expect = "obj_value"
                    else if byte = 123 and state.expect = "obj_value" then
                        state.depth = 1
                        state.record.Push(byte)
                    else
                        state.failed = true
                    end if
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
                state.serverRawCount = SafeToInt(state.serverRawCount, 0) + 1
                raw = ParseJson(state.record.ToAsciiString())
                state.record = DiskNewBytes()
                if type(raw) = "roAssociativeArray" then
                    row = DiskCompactRow(raw, state.kind, state.secrets, state.categoryId)
                    raw = invalid
                    if row <> invalid then
                        dupKey = state.kind + ":" + row[0]
                        if state.seenIds <> invalid and state.seenIds[dupKey] = true then
                            state.discardedDuplicate = SafeToInt(state.discardedDuplicate, 0) + 1
                            ' Merge categories if still in current batch
                            for each bRow in state.batch
                                if bRow[0] = row[0] and row.Count() >= 7 then
                                    oldCsv = row[6]
                                    if bRow.Count() >= 7 then oldCsv = SafeToString(bRow[6], "")
                                    mergedCsv = DiskMergeCatsCsv(oldCsv, SafeToString(row[6], ""))
                                    if bRow.Count() >= 7 then bRow[6] = mergedCsv else bRow.Push(mergedCsv)
                                    exit for
                                end if
                            end for
                        else
                            if state.seenIds <> invalid then state.seenIds[dupKey] = true
                            catsCsv = ""
                            if row.Count() >= 7 then catsCsv = SafeToString(row[6], "")
                            if DiskNormalizeCatId(row[2], "0") = "0" then state.uncategorizedCount = SafeToInt(state.uncategorizedCount, 0) + 1
                            DiskTrackCategoryMismatch(state, row[2], catsCsv)
                            DiskRecordFingerprintRow(state, row[0])
                            rowBytes = Len(row[0]) + Len(row[1]) + Len(row[2]) + Len(row[3]) + Len(row[4]) + Len(catsCsv) + 36
                            if state.batch.Count() > 0 and state.batchBytes + rowBytes > 65536 then DiskFlush(state)
                            state.batch.Push(row)
                            state.batchBytes = state.batchBytes + rowBytes
                            state.count = state.count + 1
                            if state.batch.Count() = 64 or state.batchBytes >= 65536 then DiskFlush(state)
                        end if
                    else
                        state.skippedInvalid = SafeToInt(state.skippedInvalid, 0) + 1
                    end if
                else
                    state.skippedInvalid = SafeToInt(state.skippedInvalid, 0) + 1
                end if
                state.expect = "separator"
            end if
        end if
    end for
end sub

function DiskCoerceJsonCatalogArray(parsed as dynamic) as dynamic
    if type(parsed) = "roArray" then return parsed
    if type(parsed) = "roAssociativeArray" and parsed.Count() > 0 then
        extracted = []
        for each k in parsed
            v = parsed[k]
            if type(v) = "roAssociativeArray" then
                if v.DoesExist("stream_id") or v.DoesExist("series_id") or v.DoesExist("category_id") or v.DoesExist("category_name") or v.DoesExist("id") or v.DoesExist("name") or v.DoesExist("title") then
                    extracted.Push(v)
                end if
            end if
        end for
        if extracted.Count() > 0 then return extracted
    end if
    return invalid
end function

function DiskBuildFile(path as string, prefix as string, kind as string, category as string, secrets = invalid as dynamic) as dynamic
    state = DiskParserState(prefix, kind, category)
    state.secrets = secrets
    if m.top<>invalid then
        policy=m.top.compactPolicy
        if type(policy)="roAssociativeArray" then
            state.knownCategoryCount = SafeToInt(policy.totalCategories, 0)
            if policy.kind=kind and policy.categoryId=category then
                state.policyContext={hidden:policy.hidden,diskAdultMaps:{}}
                state.policyContext.diskAdultMaps[kind]=policy.adult
                state.policyStats={pages:[],total:0}
                state.categoryRanges=CreateObject("roAssociativeArray")
                state.categoryRanges.SetModeCaseSensitive()
                state.rangePolicyKey=SafeToString(policy.rangeKey,"")
                state.policyKey=policy.key
            end if
        end if
    end if
    offset = 0
    fileSize = DiskFileSize(path)
    if fileSize <= 0 then return invalid
    usedFastParse = false
    ' v3.2.3 Item 6d: eleva fast-path C ParseJson de 256KB para 1.5MB (reduz parse de categorias grandes de 12s -> ~300ms mantendo streaming DiskFeed para cat=all)
    if fileSize <= 1572864 then
        rawJsonText = DiskStripUtf8Bom(ReadAsciiFile(path))
        if rawJsonText <> invalid and Len(rawJsonText) > 0 then
            parsedArr = DiskCoerceJsonCatalogArray(ParseJson(rawJsonText))
            rawJsonText = ""
            if type(parsedArr) = "roArray" then
                usedFastParse = true
                state.started = true
                state.ended = true
                state.depth = 0
                itemTotal = parsedArr.Count()
                for idx = 0 to itemTotal - 1
                    if (idx and 63) = 0 and m.top <> invalid then
                        if m.top.cancelRequested = true then
                            state.failed = true
                            exit for
                        end if
                    end if
                    state.serverRawCount = SafeToInt(state.serverRawCount, 0) + 1
                    raw = parsedArr[idx]
                    parsedArr[idx] = invalid
                    if type(raw) = "roAssociativeArray" then
                        row = DiskCompactRow(raw, state.kind, state.secrets, state.categoryId)
                        raw = invalid
                        if row <> invalid then
                            dupKey = state.kind + ":" + row[0]
                            if state.seenIds <> invalid and state.seenIds[dupKey] = true then
                                state.discardedDuplicate = SafeToInt(state.discardedDuplicate, 0) + 1
                                for each bRow in state.batch
                                    if bRow[0] = row[0] and row.Count() >= 7 then
                                        oldCsv = row[6]
                                        if bRow.Count() >= 7 then oldCsv = SafeToString(bRow[6], "")
                                        mergedCsv = DiskMergeCatsCsv(oldCsv, SafeToString(row[6], ""))
                                        if bRow.Count() >= 7 then bRow[6] = mergedCsv else bRow.Push(mergedCsv)
                                        exit for
                                    end if
                                end for
                            else
                                if state.seenIds <> invalid then state.seenIds[dupKey] = true
                                catsCsv = ""
                                if row.Count() >= 7 then catsCsv = SafeToString(row[6], "")
                                if DiskNormalizeCatId(row[2], "0") = "0" then state.uncategorizedCount = SafeToInt(state.uncategorizedCount, 0) + 1
                                DiskTrackCategoryMismatch(state, row[2], catsCsv)
                                DiskRecordFingerprintRow(state, row[0])
                                rowBytes = Len(row[0]) + Len(row[1]) + Len(row[2]) + Len(row[3]) + Len(row[4]) + 36
                                if state.batch.Count() > 0 and state.batchBytes + rowBytes > 65536 then DiskFlush(state)
                                state.batch.Push(row)
                                state.batchBytes = state.batchBytes + rowBytes
                                state.count = state.count + 1
                                if state.batch.Count() = 64 or state.batchBytes >= 65536 then DiskFlush(state)
                                if state.failed then exit for
                            end if
                        else
                            state.skippedInvalid = SafeToInt(state.skippedInvalid, 0) + 1
                        end if
                    else
                        state.skippedInvalid = SafeToInt(state.skippedInvalid, 0) + 1
                    end if
                end for
                parsedArr = invalid
            end if
        end if
    end if
    if not usedFastParse then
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
    end if
    if not state.ended or state.depth <> 0 then state.failed = true
    if not state.failed then DiskFlush(state)
    state.seenIds = invalid
    if state.failed then
        DiskRemove(prefix + "_" + state.pages.ToStr() + ".json")
        DiskDelete({prefix: prefix, pages: state.pages})
        return invalid
    end if
    if state.mismatch then print "[JESSFLIX_LOG][CATEGORY_FILTER_IGNORED] retained_on_disk_only=true"
    if state.count > 5000 then print "[JESSFLIX_LOG][CATEGORY_RESPONSE_OVERSIZED] compact_disk_fallback=true"
    manifest = {version: 153, schemaRev: 300, strictCatRev: 321, sidxLeakGuardRev: 322, kind: kind, categoryId: category, prefix: prefix, pages: state.pages, totalAvailable: state.count, serverRawCount: SafeToInt(state.serverRawCount, state.count), processedCount: state.count, discardedInvalid: SafeToInt(state.skippedInvalid, 0), discardedDuplicate: SafeToInt(state.discardedDuplicate, 0), uncategorizedCount: SafeToInt(state.uncategorizedCount, 0), bytes: state.bytes, filterIgnored: (state.mismatch = true), isGlobalDump: (state.isGlobalDump = true), matchCount: SafeToInt(state.matchCount, 0), mismatchCount: SafeToInt(state.mismatchCount, 0), fingerprint: DiskBuildFingerprint(state), residentCount: 0}
    if state.policyStats<>invalid then
        if not state.mismatch and (SafeToInt(state.policyStats.total, 0) > 0 or state.count = 0) then
            manifest.pageStats=state.policyStats
            manifest.policyKey=state.policyKey
        end if
        manifest.categoryRanges=state.categoryRanges
        manifest.rangePolicyKey=state.rangePolicyKey
    end if
    if not DiskWrite(prefix + "_manifest.json", FormatJson(manifest)) then
        DiskDelete(manifest)
        return invalid
    end if
    fsClean = CreateObject("roFileSystem")
    if fsClean <> invalid then
        extraIdx = state.pages
        while fsClean.Exists(prefix + "_" + extraIdx.ToStr() + ".json")
            fsClean.Delete(prefix + "_" + extraIdx.ToStr() + ".json")
            extraIdx = extraIdx + 1
        end while
    end if
    print "[JESSFLIX_LOG][CATALOG_COMPACT_COUNT] count=" + state.count.ToStr() + " residentCount=0"
    print "[CATALOG_TRACE] stage=disk_build kind=" + kind + " cat=" + category + " raw=" + SafeToInt(state.serverRawCount, state.count).ToStr() + " saved=" + state.count.ToStr() + " dup=" + SafeToInt(state.discardedDuplicate, 0).ToStr() + " inv=" + SafeToInt(state.skippedInvalid, 0).ToStr() + " uncat=" + SafeToInt(state.uncategorizedCount, 0).ToStr() + " match=" + SafeToInt(state.matchCount, 0).ToStr() + " mismatch=" + SafeToInt(state.mismatchCount, 0).ToStr() + " pages=" + state.pages.ToStr() + " dump=" + (state.isGlobalDump = true).ToStr()
    return manifest
end function

sub DiskDelete(manifest as object)
    if manifest = invalid then return
    if Instr(1, SafeToString(manifest.prefix, ""), "jf_sidx_") > 0 then return
    DiskRemove(manifest.prefix + "_manifest.json")
    for page = 0 to manifest.pages - 1
        DiskRemove(manifest.prefix + "_" + page.ToStr() + ".json")
    end for
end sub

' Navigation cache LRU (<= 10 categories per kind, <= 64 MiB). Never touches jf_sidx_* SearchIndex files.
function DiskCachePut(cache as object, manifest as object) as object
    if manifest = invalid then return cache
    if Instr(1, SafeToString(manifest.prefix, ""), "jf_sidx_") > 0 then return cache
    nextCache = []
    for each entry in cache
        if entry.kind = manifest.kind and (entry.categoryId = manifest.categoryId or (manifest.filterIgnored = true and manifest.isGlobalDump = true and entry.categoryId <> "all")) then
            if SafeToString(entry.prefix, "") <> SafeToString(manifest.prefix, "") then DiskDelete(entry)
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
        if categories <= 24 and bytes <= 134217728 then exit while
        if nextCache.Count() <= 1 then exit while
        index = 0
        if categories > 24 then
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
    allEntry = invalid
    broad = invalid
    normCat = DiskNormalizeCatId(category, "all")
    for each entry in manifests
        if entry.kind = kind then
            entryCat = DiskNormalizeCatId(entry.categoryId, "")
            if entryCat = "all" then allEntry = entry
            if entryCat = normCat then exact = entry
            if entry.filterIgnored = true and entry.isGlobalDump = true then broad = entry
            result.Push(entry)
        end if
    end for
    if normCat = "all" or normCat = "" then
        if allEntry <> invalid then return [allEntry]
        if broad <> invalid then return [broad]
        return result
    end if
    if exact <> invalid and exact.filterIgnored <> true then return [exact]
    if allEntry <> invalid then return [allEntry]
    if exact <> invalid then return [exact]
    if broad <> invalid then return [broad]
    return result
end function

function DiskRowAllowed(store as object, row as object, kind as string, personal as boolean) as boolean
    adultMap = store.diskAdultMaps[kind]
    classification = invalid
    if adultMap <> invalid then classification = adultMap[row[2]]
    if type(classification) = "roBoolean" or type(classification) = "Boolean" then
        if classification then return false
    else
        trustedCat = SafeToString(store.trustedCategoryId, "")
        if trustedCat <> "" and adultMap <> invalid and adultMap[trustedCat] = false then
            if IsAdultCategoryText(row[1]) then return false
        else
            if IsAdultMediaItem({categoryId: row[2], title: row[1]}, adultMap) then return false
        end if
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
        if quick <> invalid then
            quick.resolvePath = "quick"
            return quick
        end if
    end if
    kind = SafeToString(request.kind, "movies")
    category = SafeToString(request.categoryId, "all")
    size = SafeToInt(request.pageSize, 15)
    if size < 1 or size > 50 then size = 15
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
                    matches = (personal or searching or category = "favorites" or DiskRowMatchesCategory(row, category) or DiskManifestTrustsServerCategory(manifest, category))
                    media = "movie"
                    if currentKind = "series" then media = "series"
                    key = media + ":" + row[0]
                    if personal or category = "favorites" then matches = (store.favoriteIds[key] = true)
                    if personal and category = "Canais" then matches = false
                    if personal and category = "Filmes" and currentKind <> "movies" then matches = false
                    if personal and category = "Séries" and currentKind <> "series" then matches = false
                    if searching then
                        if SafeToString(request.query, "").Trim() <> "" and query = "" then
                            matches = false
                        else
                            matches = SearchMatchesNormalized(SearchNormalize(row[1]), query, SearchQueryTokens(query))
                        end if
                        filter = SafeToString(request.filterType, "all")
                        if filter <> "all" and filter <> media then matches = false
                    end if
                    if personal and store.favoriteIds[key] = true then result.resolvedIds[key]=true
                    if matches then
                        if DiskRowAllowed(store, row, currentKind, personal) then
                            if (not searching or result.resolvedIds[key] <> true) and result.totalCount >= skip and result.items.Count() < size then
                                result.items.Push(DiskHydrate(row, currentKind))
                                result.favoriteIds[key] = store.favoriteIds[key] = true
                            end if
                            if not searching or result.resolvedIds[key] <> true then result.totalCount = result.totalCount + 1 : if searching then result.resolvedIds[key] = true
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
    result.resolvePath = "query"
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
    summary.continueWatching = []
    seenCwKeys = {}
    history = store.personalProgress
    if type(history) = "roArray" then
        for each record in history
            kind = "movies"
            if record.itemType = "series" then kind = "series"
            if IsValidContinueWatchingEntry(record) then
                parent = {}
                for each field in record
                    parent[field] = record[field]
                end for
                if kind = "series" then
                    sIdStr = SafeToString(record.seriesId, SafeToString(record.id, ""))
                    parent.id = sIdStr
                    parent.seriesId = sIdStr
                end if
                catId = SafeToString(parent.categoryId, "")
                adultMap = invalid
                if store.diskAdultMaps <> invalid then adultMap = store.diskAdultMaps[kind]
                catMapLoaded = (adultMap <> invalid and type(adultMap) = "roAssociativeArray" and adultMap.Count() > 0)
                isHidden = false
                if catId <> "" and catId <> "0" then isHidden = CategoryIsHidden(store.hidden, kind, catId)
                isAdult = false
                if catMapLoaded then
                    isAdult = IsAdultMediaItem(parent, adultMap)
                else
                    isAdult = IsAdultMediaItem(parent, invalid)
                end if
                if not isHidden and not isAdult then
                    cwKey = BuildCanonicalProgressKey(record)
                    if cwKey = "" or not seenCwKeys.DoesExist(cwKey) then
                        if cwKey <> "" then seenCwKeys[cwKey] = true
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
    size = SafeToInt(request.pageSize, 10)
    if size < 1 or size > 50 then size = 10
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
            if SearchMatchesNormalized(entry.text, query, SearchQueryTokens(query)) then memory.Push(entry.item)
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
        if row.Count() < 6 then return invalid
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
    hasNonEmptyManifest = false
    for each manifest in manifests
        if store.diskMissing <> invalid then
            if store.diskMissing[manifest.prefix] = true then return {items: [], totalCount: 0, page: 0, cacheMiss: true, favoriteIds: {}}
        end if
        if SafeToInt(manifest.totalAvailable, 0) > 0 then hasNonEmptyManifest = true
        if DiskManifestTrustsServerCategory(manifest, category) then return invalid
        if category <> "all" and (manifest.categoryId <> category or manifest.filterIgnored = true) and store.diskStatsCategory <> category then return invalid
        if store.diskStats[manifest.prefix] = invalid then return invalid
        total = total + store.diskStats[manifest.prefix].total
    end for
    if total <= 0 and hasNonEmptyManifest then return invalid
    size = SafeToInt(request.pageSize, 15)
    if size < 1 or size > 50 then size = 15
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
                    if (DiskRowMatchesCategory(row, category) or DiskManifestTrustsServerCategory(manifest, category)) and DiskRowAllowed(store, row, kind, false) then
                        if skip > 0 then
                            skip = skip - 1
                        else
                            item = DiskHydrate(row, kind)
                            result.items.Push(item)
                            key = item.itemType + ":" + item.id
                            result.favoriteIds[key] = store.favoriteIds[key] = true
                            if result.items.Count() = size then
                                result.residentCount = result.items.Count()
                                result.resolvePath = "quick"
                                return result
                            end if
                        end if
                    end if
                end for
            end if
        end for
    end for
    if page = 0 and result.items.Count() = 0 and hasNonEmptyManifest then return invalid
    result.residentCount = result.items.Count()
    result.resolvePath = "quick"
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
    size = SafeToInt(request.pageSize, 10)
    if size < 1 or size > 50 then size = 10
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
    context = {disk: manifests, hidden: hidden, diskAdultMaps: {}, favoriteIds: {}, trustedCategoryId: ""}
    context.diskAdultMaps[request.kind] = adult
    reqCatTrusted = SafeToString(request.categoryId, "all")
    if manifests.Count() = 1 and reqCatTrusted <> "all" and reqCatTrusted <> "favorites" then
        if manifests[0].categoryId = reqCatTrusted and manifests[0].filterIgnored <> true then
            context.trustedCategoryId = reqCatTrusted
        end if
    end if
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
    resolvedPath="query"
    ' v3.2.0: Leitura direta particionada (cat_vod_<id>.dat / cat_series_<id>.dat) com isolamento estrito por category_id
    if reqCatTrusted <> "all" and reqCatTrusted <> "favorites" and SafeToString(request.scopeKey, "") <> "" then
        result = PartitionReadCategoryPage(SafeToString(request.scopeKey, ""), SafeToString(request.kind, "movies"), reqCatTrusted, SafeToInt(request.page, 0), SafeToInt(request.pageSize, 15), adult, hidden, context.favoriteIds)
        if result <> invalid then resolvedPath = "partition"
    end if
    ' v3.2.3 Item 6a: sem particao e sem manifesto (manifestCat=none), devolve cacheMiss/isLoading e NUNCA publica pagina valida count=0
    if result = invalid and manifests.Count() = 0 then
        print "[PAGE_RESOLVE_TRACE] kind=" + SafeToString(request.kind, "") + " category=" + reqCatTrusted + " manifestCat=none totalAvailable=0 match=0 mismatch=0 filterIgnored=false isGlobalDump=false fp= rangeKeys=none path=cacheMiss items=0 total=0"
        CategoryTrace("CACHE_INVALID", request.kind, request.categoryId, -1, request.requestId)
        return {items: [], totalCount: 0, page: SafeToInt(request.page, 0), favoriteIds: {}, cacheMiss: true, isLoading: true, resolvePath: "cacheMiss"}
    end if
    if result=invalid and context.diskStats=invalid then
        result=DiskRangePage(context,request)
        if result<>invalid then resolvedPath="range"
    end if
    if result=invalid then
        result = DiskNavigationPage(context, request)
        if result<>invalid and SafeToString(result.resolvePath,"")<>"" then resolvedPath=SafeToString(result.resolvePath,"query")
    end if
    size = SafeToInt(request.pageSize, 15)
    if size < 1 or size > 50 then size = 15
    last = Int((result.totalCount + size - 1) / size) - 1
    if last < 0 then last = 0
    if result.cacheMiss <> true and SafeToInt(request.page, 0) > last and SafeToInt(result.page,0)<>last then
        adjusted = {}
        for each field in request
            adjusted[field] = request[field]
        end for
        adjusted.page = last
        result = DiskNavigationPage(context, adjusted)
        if result<>invalid and SafeToString(result.resolvePath,"")<>"" then resolvedPath=SafeToString(result.resolvePath,"query")
    end if
    if result.cacheMiss = true then resolvedPath = "cacheMiss"
    ' v3.2.1 Guarda final anti-vazamento: NENHUM item de outra categoria pode passar em categoria especifica
    leakedBlocked = 0
    if result <> invalid and type(result.items) = "roArray" and reqCatTrusted <> "all" and reqCatTrusted <> "favorites" and reqCatTrusted <> "recent" and reqCatTrusted <> "continue" and reqCatTrusted <> "" then
        strictItems = []
        for each chkIt in result.items
            chkCat = DiskNormalizeCatId(chkIt.categoryId, "0")
            chkOk = (chkCat = reqCatTrusted)
            if not chkOk and type(chkIt.categoryIds) = "roArray" then
                for each extraCid in chkIt.categoryIds
                    if DiskNormalizeCatId(extraCid, "") = reqCatTrusted then
                        chkOk = true
                        exit for
                    end if
                end for
            end if
            if chkOk then
                strictItems.Push(chkIt)
            else
                leakedBlocked = leakedBlocked + 1
                print "[CATEGORY][LEAK_BLOCKED] kind=" + SafeToString(request.kind, "") + " expected=" + reqCatTrusted + " got=" + chkCat + " id=" + SafeToString(chkIt.id, "") + " title=" + SafeToString(chkIt.title, "")
            end if
        end for
        if leakedBlocked > 0 then
            result.items = strictItems
            result.residentCount = strictItems.Count()
            if SafeToInt(result.totalCount, 0) >= leakedBlocked then
                result.totalCount = SafeToInt(result.totalCount, 0) - leakedBlocked
            end if
        end if
    end if
    if result.cacheMiss <> true and context.generatedPageStats.Count() > 0 then result.diskPageStats = context.generatedPageStats
    ' H-M3: telemetria obrigatoria de resolucao de pagina em 1 linha (manifesto + chaves de categoryRanges + caminho)
    mCat = "none" : mAvail = 0 : mMatch = 0 : mMismatch = 0 : mFilterIgn = false : mGlobal = false : mFp = "" : mRangeKeys = "none"
    if manifests.Count() > 0 and type(manifests[0]) = "roAssociativeArray" then
        m0 = manifests[0]
        mCat = SafeToString(m0.categoryId, "none")
        mAvail = SafeToInt(m0.totalAvailable, 0)
        mMatch = SafeToInt(m0.matchCount, 0)
        mMismatch = SafeToInt(m0.mismatchCount, 0)
        mFilterIgn = (m0.filterIgnored = true)
        mGlobal = (m0.isGlobalDump = true)
        mFp = SafeToString(m0.fingerprint, "")
        if type(m0.categoryRanges) = "roAssociativeArray" then
            rkList = []
            for each rk in m0.categoryRanges
                if rkList.Count() < 12 then rkList.Push(rk)
            end for
            if rkList.Count() > 0 then mRangeKeys = rkList.Join(",")
            if m0.categoryRanges.Count() > 12 then mRangeKeys = mRangeKeys + "(+" + (m0.categoryRanges.Count() - 12).ToStr() + ")"
        end if
    end if
    if result <> invalid and type(result) = "roAssociativeArray" then
        result.resolvePath = resolvedPath
        result.filterIgnored = mFilterIgn
        result.isGlobalDump = mGlobal
        result.leakedBlocked = leakedBlocked
        result.manifestCategoryId = mCat
    end if
    print "[PAGE_RESOLVE_TRACE] kind=" + SafeToString(request.kind, "") + " category=" + reqCatTrusted + " manifestCat=" + mCat + " totalAvailable=" + mAvail.ToStr() + " match=" + mMatch.ToStr() + " mismatch=" + mMismatch.ToStr() + " filterIgnored=" + mFilterIgn.ToStr() + " isGlobalDump=" + mGlobal.ToStr() + " fp=" + mFp + " rangeKeys=" + mRangeKeys + " path=" + resolvedPath + " items=" + result.items.Count().ToStr() + " total=" + SafeToInt(result.totalCount, 0).ToStr()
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
    size = SafeToInt(request.pageSize, 10)
    if size < 1 or size > 50 then size = 10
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
                matches = (filter = "all" or filter = media) and SearchMatchesNormalized(text, query, SearchQueryTokens(query))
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
    if entry = invalid or type(entry) <> "roAssociativeArray" then return false
    if SafeToInt(entry.schemaRev, 0) < 300 then return false
    if SafeToInt(entry.strictCatRev, 0) < 321 then return false
    if SafeToInt(entry.sidxLeakGuardRev, 0) < 322 then return false
    if SafeToString(entry.categoryId, "") = "" or SafeToString(entry.prefix, "") = "" then return false
    if entry.pages=0 and entry.totalAvailable>0 then return false
    fs=CreateObject("roFileSystem")
    if not fs.Exists(entry.prefix+"_manifest.json") then return false
    for index=0 to entry.pages-1
        if not fs.Exists(entry.prefix+"_"+index.ToStr()+".json") then return false
    end for
    return true
end function

function SearchNormalize(text as string) as string
    if text = "" then return ""
    text = LCase(text.Trim())
    if text = "" then return ""
    if m.searchAccentRegex = invalid then
        m.searchAccentRegex = CreateObject("roRegex", "[áàâãäéèêëíìîïóòôõöúùûüçñýÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑÝ]", "")
    end if
    if m.searchPunctRegex = invalid then
        m.searchPunctRegex = CreateObject("roRegex", "[^a-z0-9 ]+", "")
    end if
    if m.searchSpacesRegex = invalid then
        m.searchSpacesRegex = CreateObject("roRegex", "  +", "")
    end if
    if m.searchAccentRegex.IsMatch(text) then
        accents = ["á","à","â","ã","ä","é","è","ê","ë","í","ì","î","ï","ó","ò","ô","õ","ö","ú","ù","û","ü","ç","ñ","ý","Á","À","Â","Ã","Ä","É","È","Ê","Ë","Í","Ì","Î","Ï","Ó","Ò","Ô","Õ","Ö","Ú","Ù","Û","Ü","Ç","Ñ","Ý"]
        plain = ["a","a","a","a","a","e","e","e","e","i","i","i","i","o","o","o","o","o","u","u","u","u","c","n","y","a","a","a","a","a","e","e","e","e","i","i","i","i","o","o","o","o","o","u","u","u","u","c","n","y"]
        for index = 0 to accents.Count() - 1
            text = text.Replace(accents[index], plain[index])
        end for
    end if
    if m.searchPunctRegex.IsMatch(text) then
        text = m.searchPunctRegex.ReplaceAll(text, " ")
    end if
    if Instr(1, text, "  ") > 0 then
        text = m.searchSpacesRegex.ReplaceAll(text, " ")
    end if
    return text.Trim()
end function

function SearchNormalizeTitle(text as string) as string
    return SearchNormalize(text)
end function

function SearchSafeNormRow(normVal as string, rawVal as string) as string
    if normVal = "" then return SearchNormalizeTitle(rawVal)
    if m.searchDirtyNormRegex = invalid then
        m.searchDirtyNormRegex = CreateObject("roRegex", "[^a-z0-9 ]", "")
    end if
    if m.searchDirtyNormRegex.IsMatch(normVal) then return SearchNormalizeTitle(rawVal)
    return normVal
end function

function SearchQueryTokens(normQuery as string) as object
    if normQuery = "" then return []
    rawParts = normQuery.Split(" ")
    tokens = []
    for each part in rawParts
        if part <> "" then tokens.Push(part)
    end for
    return tokens
end function

function SearchMatchesNormalized(normText as string, normQuery as string, queryTokens as object) as boolean
    if normQuery = "" then return true
    if normText = "" then return false
    if Instr(1, normText, normQuery) > 0 then return true
    tCount = queryTokens.Count()
    if tCount <= 1 then return false
    for tIdx = 0 to tCount - 1
        if Instr(1, normText, queryTokens[tIdx]) = 0 then return false
    end for
    return true
end function

' One scalar range per category, created during compact parsing. No ID/item index.
function DiskRangePage(store as object,request as object) as dynamic
    category=SafeToString(request.categoryId,"all")
    if category="all" or category="favorites" or store.disk.Count()<>1 then return invalid
    manifest=store.disk[0]
    if type(manifest.categoryRanges)<>"roAssociativeArray" or request.diskRangePolicyKey=invalid then return invalid
    if manifest.rangePolicyKey<>request.diskRangePolicyKey then return invalid
    range=manifest.categoryRanges[category]
    ' H-M1: sem range valido para a categoria pedida, NUNCA retorna pagina vazia valida;
    ' retorna invalid para obrigar DiskResolvePage a cair para DiskNavigationPage/DiskQuery (varredura real).
    if range=invalid or SafeToInt(range.count,0)<=0 then return invalid
    if manifest.categoryId=category and manifest.filterIgnored<>true then
        if SafeToInt(manifest.mismatchCount,0)>0 then return invalid
    end if
    size=SafeToInt(request.pageSize,15)
    if size<1 or size>50 then size=15
    total=range.count
    page=SafeToInt(request.page,0):last=Int((total+size-1)/size)-1
    if last<0 then last=0
    if page>last then page=last
    if page<0 then page=0
    result={items:[],totalCount:total,page:page,favoriteIds:{},residentCount:0,resolvePath:"range"}
    skip=page*size
    for index=range.first to range.last
        rows=DiskReadJson(manifest.prefix+"_"+index.ToStr()+".json")
        if type(rows)<>"roArray" then
            result.cacheMiss=true
            return result
        end if
        for each row in rows
            if (DiskRowMatchesCategory(row, category) or DiskManifestTrustsServerCategory(manifest, category)) and DiskRowAllowed(store,row,request.kind,false) then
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
    if page=0 and result.items.Count()=0 and SafeToInt(manifest.totalAvailable,0)>0 then return invalid
    result.residentCount=result.items.Count()
    return result
end function

' =============================================================================
' SEARCH INDEX v1 (jf_sidx_*) - Persistente, Compacto, Atomico e Independente do LRU
' =============================================================================

function SearchIndexScopeHash(scopeKey as string) as string
    cleanScope = SafeToString(scopeKey, "unconfigured_scope")
    return BuildM3uScopeKey("https://sidx.invalid/" + cleanScope)
end function

function SearchIndexCatHash(category as string) as string
    return BuildM3uScopeKey("https://sidxcat.invalid/" + SafeToString(category, "0"))
end function

function SearchIndexPrimaryRoot() as string
    if m.sidxPrimaryRoot <> invalid and m.sidxPrimaryRoot <> "" then return m.sidxPrimaryRoot
    fs = CreateObject("roFileSystem")
    root = "tmp:/"
    if fs <> invalid and fs.Exists("cachefs:/") then
        probePath = "cachefs:/jf_sidx_probe.tmp"
        if WriteAsciiFile(probePath, "ok") then
            if fs.Exists(probePath) and ReadAsciiFile(probePath) = "ok" then root = "cachefs:/"
            fs.Delete(probePath)
        end if
    end if
    m.sidxPrimaryRoot = root
    return root
end function

function SearchIndexCandidateRoots() as object
    primary = SearchIndexPrimaryRoot()
    if primary = "cachefs:/" then return ["cachefs:/", "tmp:/"]
    return ["tmp:/"]
end function

function SearchIndexMetaPath(root as string, scopeHash as string, kind as string) as string
    return root + "jf_sidx_v1_" + scopeHash + "_" + kind + "_meta.json"
end function

function SearchIndexChunkPath(root as string, scopeHash as string, kind as string, catHash as string, gen as integer, cIdx as integer) as string
    return root + "jf_sidx_v1_" + scopeHash + "_" + kind + "_s_" + catHash + "_g" + gen.ToStr() + "_" + cIdx.ToStr() + ".json"
end function

function SearchIndexAtomicWrite(targetPath as string, jsonText as string, keepBackup as boolean) as boolean
    fs = CreateObject("roFileSystem")
    if fs = invalid then return false
    tmpPath = targetPath + ".tmp"
    bakPath = targetPath + ".bak"
    fs.Delete(tmpPath)
    if not WriteAsciiFile(tmpPath, jsonText) then return false
    expectedBytes = DiskUtf8Size(jsonText)
    if not fs.Exists(tmpPath) or DiskFileSize(tmpPath) <> expectedBytes then
        fs.Delete(tmpPath)
        return false
    end if
    if keepBackup then
        parsedCheck = ParseJson(ReadAsciiFile(tmpPath))
        if parsedCheck = invalid then
            fs.Delete(tmpPath)
            return false
        end if
        parsedCheck = invalid
    end if
    hadOriginal = fs.Exists(targetPath)
    if hadOriginal then
        origBytes = DiskFileSize(targetPath)
        fs.Delete(bakPath)
        bakOk = fs.Rename(targetPath, bakPath)
        if not bakOk then
            copiedBak = fs.CopyFile(targetPath, bakPath)
            bakValid = (copiedBak and fs.Exists(bakPath) and origBytes > 0 and DiskFileSize(bakPath) = origBytes)
            if bakValid and keepBackup then
                bakValid = (ParseJson(ReadAsciiFile(bakPath)) <> invalid)
            end if
            if not bakValid then
                fs.Delete(bakPath)
                fs.Delete(tmpPath)
                return false
            end if
            fs.Delete(targetPath)
        end if
    end if
    movedOk = fs.Rename(tmpPath, targetPath)
    if not movedOk then
        movedOk = fs.CopyFile(tmpPath, targetPath)
        fs.Delete(tmpPath)
    end if
    commitValid = (movedOk and fs.Exists(targetPath) and DiskFileSize(targetPath) = expectedBytes)
    if commitValid and keepBackup then
        commitValid = (ParseJson(ReadAsciiFile(targetPath)) <> invalid)
    end if
    if not commitValid then
        fs.Delete(tmpPath)
        fs.Delete(targetPath)
        if hadOriginal and fs.Exists(bakPath) then
            if not fs.Rename(bakPath, targetPath) then
                fs.CopyFile(bakPath, targetPath)
            end if
        end if
        return false
    end if
    if not keepBackup then fs.Delete(bakPath)
    return true
end function

function SearchIndexParseValidMeta(rawText as string, scopeHash as string, kind as string) as dynamic
    if rawText = invalid or Len(rawText.Trim()) = 0 then return invalid
    parsed = ParseJson(rawText)
    if type(parsed) <> "roAssociativeArray" then return invalid
    if SafeToInt(parsed.version, 0) <> 1 then return invalid
    if SafeToInt(parsed.schemaRev, 0) < 300 then return invalid
    if SafeToInt(parsed.sidxLeakGuardRev, 0) < 322 then return invalid
    if SafeToString(parsed.scopeHash, "") <> scopeHash then return invalid
    if SafeToString(parsed.kind, "") <> kind then return invalid
    if type(parsed.segments) <> "roAssociativeArray" then return invalid
    return parsed
end function

function SearchIndexReadMeta(scopeKey as string, kind as string) as object
    scopeHash = SearchIndexScopeHash(scopeKey)
    fs = CreateObject("roFileSystem")
    roots = SearchIndexCandidateRoots()
    if fs <> invalid then
        for each root in roots
            metaPath = SearchIndexMetaPath(root, scopeHash, kind)
            if fs.Exists(metaPath) then
                parsed = SearchIndexParseValidMeta(ReadAsciiFile(metaPath), scopeHash, kind)
                if parsed <> invalid then return {root: root, scopeHash: scopeHash, meta: parsed, existed: true}
            end if
            if fs.Exists(metaPath + ".bak") then
                parsed = SearchIndexParseValidMeta(ReadAsciiFile(metaPath + ".bak"), scopeHash, kind)
                if parsed <> invalid then return {root: root, scopeHash: scopeHash, meta: parsed, existed: true}
            end if
        end for
    end if
    freshSegments = CreateObject("roAssociativeArray")
    freshSegments.SetModeCaseSensitive()
    return {
        root: SearchIndexPrimaryRoot(),
        scopeHash: scopeHash,
        meta: {version: 1, schemaRev: 300, sidxLeakGuardRev: 322, scopeHash: scopeHash, kind: kind, updatedAt: 0, segments: freshSegments},
        existed: false
    }
end function

function SearchIndexSanitizePoster(rawPoster as dynamic, secrets = invalid as dynamic) as string
    poster = SafeToString(rawPoster, "").Trim()
    if poster = "" then return ""
    low = LCase(poster)
    if Left(low, 7) <> "http://" and Left(low, 8) <> "https://" then return ""
    if Instr(1, low, "player_api.php") > 0 or Instr(1, low, "/get.php") > 0 then return ""
    if SanitizeUrl(poster) <> poster then return ""
    if Instr(1, poster, "@") > 0 then return ""
    if type(secrets) = "roArray" then
        for each rawSecret in secrets
            secret = SafeToString(rawSecret, "")
            if secret <> "" then
                lowSecret = LCase(secret)
                lowEnc = LCase(PercentEncodeComponent(secret))
                if Instr(1, low, lowSecret) > 0 or Instr(1, low, lowEnc) > 0 then return ""
            end if
        end for
    end if
    return poster
end function

function SearchIndexLastSlash(urlText as string) as integer
    idx = Len(urlText)
    while idx > 9
        if Mid(urlText, idx, 1) = "/" then return idx
        idx = idx - 1
    end while
    return 0
end function

function SearchIndexEncodePoster(posterUrl as string, bases as object, baseMap as object, stats as object) as string
    if posterUrl = "" then return ""
    rawLen = DiskUtf8Size(posterUrl)
    stats.rawPosterBytes = stats.rawPosterBytes + rawLen
    slashIdx = SearchIndexLastSlash(posterUrl)
    if slashIdx > 9 and slashIdx < Len(posterUrl) then
        baseDir = Left(posterUrl, slashIdx)
        if SanitizeUrl(baseDir) <> baseDir or Instr(1, baseDir, "@") > 0 then return ""
        tailPart = Mid(posterUrl, slashIdx + 1)
        bIdx = baseMap[baseDir]
        if bIdx = invalid and bases.Count() < 64 then
            bIdx = bases.Count()
            bases.Push(baseDir)
            baseMap[baseDir] = bIdx
        end if
        if bIdx <> invalid then
            shortRef = "@" + bIdx.ToStr() + "/" + tailPart
            stats.storedPosterBytes = stats.storedPosterBytes + DiskUtf8Size(shortRef)
            return shortRef
        end if
    end if
    stats.storedPosterBytes = stats.storedPosterBytes + rawLen
    return posterUrl
end function

function SearchIndexExpandPoster(posterRef as string, bases as dynamic) as string
    if posterRef = "" then return ""
    if Left(posterRef, 1) = "@" and type(bases) = "roArray" then
        slashIdx = Instr(2, posterRef, "/")
        if slashIdx > 2 then
            bIdx = SafeToInt(Mid(posterRef, 2, slashIdx - 2), -1)
            if bIdx >= 0 and bIdx < bases.Count() then
                return SafeToString(bases[bIdx], "") + Mid(posterRef, slashIdx + 1)
            end if
        end if
    end if
    return posterRef
end function

function SearchIndexHydrateRow(sRow as object, kind as string, bases as dynamic) as object
    mediaType = "movie"
    if kind = "series" then mediaType = "series"
    poster = SearchIndexExpandPoster(SafeToString(sRow[4], ""), bases)
    addedTs = 0
    if sRow.Count() >= 7 then addedTs = SafeToInt(sRow[6], 0)
    rawExt = SafeToString(sRow[5], "")
    if Left(rawExt, 1) = "." then rawExt = Mid(rawExt, 2)
    if rawExt = "" then rawExt = "mp4"
    item = {
        id: sRow[0],
        title: sRow[1],
        name: sRow[1],
        categoryId: sRow[3],
        iconUrl: poster,
        cover: poster,
        containerExtension: rawExt,
        addedTimestamp: addedTs,
        itemType: mediaType,
        contentType: mediaType
    }
    item.streamId = SafeToInt(sRow[0], 0)
    if kind = "series" then
        item.seriesId = SafeToInt(sRow[0], 0)
    end if
    return item
end function

function SearchIndexRowAllowed(adultMap as object, hiddenMap as object, kind as string, sRow as object) as boolean
    classification = adultMap[sRow[3]]
    if type(classification) = "roBoolean" or type(classification) = "Boolean" then
        if classification then return false
    else
        if IsAdultMediaItem({categoryId: sRow[3], title: sRow[1]}, adultMap) then return false
    end if
    if CategoryIsHidden(hiddenMap, kind, sRow[3]) then return false
    return true
end function

function SearchIndexReadChunk(chunkPath as string) as dynamic
    fs = CreateObject("roFileSystem")
    if fs = invalid then return invalid
    if not fs.Exists(chunkPath) then return invalid
    rawText = ReadAsciiFile(chunkPath)
    if rawText = invalid or Len(rawText.Trim()) = 0 then return invalid
    parsed = ParseJson(rawText)
    if type(parsed) <> "roAssociativeArray" then return invalid
    if SafeToInt(parsed.v, 0) <> 1 then return invalid
    if type(parsed.rows) <> "roArray" then return invalid
    for each sRow in parsed.rows
        if type(sRow) <> "roArray" then return invalid
        if sRow.Count() < 6 then return invalid
        if (type(sRow[0]) <> "roString" and type(sRow[0]) <> "String") or (type(sRow[2]) <> "roString" and type(sRow[2]) <> "String") then return invalid
    end for
    return parsed
end function

function SearchIndexNewSegmentState(root as string, scopeHash as string, kind as string, category as string, catHash as string, nextGen as integer, secrets as dynamic) as object
    baseMap = CreateObject("roAssociativeArray")
    baseMap.SetModeCaseSensitive()
    seenIds = CreateObject("roAssociativeArray")
    seenIds.SetModeCaseSensitive()
    foreignCats = CreateObject("roAssociativeArray")
    foreignCats.SetModeCaseSensitive()
    coveredCats = CreateObject("roAssociativeArray")
    coveredCats.SetModeCaseSensitive()
    return {
        root: root,
        scopeHash: scopeHash,
        kind: kind,
        categoryId: category,
        catHash: catHash,
        gen: nextGen,
        secrets: secrets,
        coveredCats: coveredCats,
        rootKind: "",
        keyQuoted: false,
        keyEscaped: false,
        depth: 0,
        quoted: false,
        escaped: false,
        started: false,
        ended: false,
        bomDone: false,
        expect: "value",
        failed: false,
        record: DiskNewBytes(),
        rows: [],
        bases: [],
        baseMap: baseMap,
        seenIds: seenIds,
        rowBytesAccum: 0,
        chunks: 0,
        chunkSizes: [],
        count: 0,
        serverRawCount: 0,
        discardedInvalid: 0,
        discardedDuplicate: 0,
        uncategorizedCount: 0,
        bytes: 0,
        mismatch: false,
        isGlobalDump: false,
        matchCount: 0,
        mismatchCount: 0,
        knownCategoryCount: 0,
        foreignCats: foreignCats,
        firstIds: [],
        lastId: "",
        rawPosterBytes: 0,
        storedPosterBytes: 0,
        parseMode: "stream_64k",
        parseJsonMs: 0,
        normMs: 0,
        chunkMs: 0,
        diskMs: 0,
        metaMs: 0
    }
end function

sub SearchIndexFlushChunk(state as object)
    if state.rows.Count() = 0 then return
    clockChunk = PerfStart()
    if state.bases.Count() > 0 then
        state.storedPosterBytes = state.storedPosterBytes + DiskUtf8Size(FormatJson(state.bases))
    end if
    chunkObj = {v: 1, bases: state.bases, rows: state.rows}
    chunkText = FormatJson(chunkObj)
    chunkBytes = DiskUtf8Size(chunkText)
    state.chunkMs = state.chunkMs + clockChunk.TotalMilliseconds()
    ' Sem teto artificial de 24 MiB: grava enquanto o sistema de arquivos suportar, registrando falha real se o disco recusar.
    clockDisk = PerfStart()
    chunkPath = SearchIndexChunkPath(state.root, state.scopeHash, state.kind, state.catHash, state.gen, state.chunks)
    if not SearchIndexAtomicWrite(chunkPath, chunkText, false) then
        if state.chunks = 0 and state.root = "cachefs:/" then
            state.root = "tmp:/"
            chunkPath = SearchIndexChunkPath(state.root, state.scopeHash, state.kind, state.catHash, state.gen, state.chunks)
            if not SearchIndexAtomicWrite(chunkPath, chunkText, false) then
                state.diskMs = state.diskMs + clockDisk.TotalMilliseconds()
                state.failed = true
                return
            end if
        else
            state.diskMs = state.diskMs + clockDisk.TotalMilliseconds()
            state.failed = true
            return
        end if
    end if
    state.diskMs = state.diskMs + clockDisk.TotalMilliseconds()
    state.chunkSizes.Push(chunkBytes)
    state.bytes = state.bytes + chunkBytes
    state.chunks = state.chunks + 1
    state.rows = []
    state.bases = []
    state.baseMap = CreateObject("roAssociativeArray")
    state.baseMap.SetModeCaseSensitive()
    state.rowBytesAccum = 0
end sub

sub SearchIndexPushRecord(state as object, stableId as string, titleText as string, rowCatId as string, rawPoster as string, extText as string, addedTs as integer, allCatsCsv = "" as string)
    if stableId = "" then return
    mediaType = "movie"
    if state.kind = "series" then mediaType = "series"
    dedupKey = mediaType + ":" + stableId
    if state.seenIds[dedupKey] = true then
        state.discardedDuplicate = SafeToInt(state.discardedDuplicate, 0) + 1
        for each existingRow in state.rows
            if existingRow[0] = stableId and allCatsCsv <> "" then
                oldCsv = SafeToString(existingRow[3], "")
                if existingRow.Count() >= 8 then oldCsv = SafeToString(existingRow[7], oldCsv)
                mergedCsv = DiskMergeCatsCsv(oldCsv, allCatsCsv)
                if existingRow.Count() >= 8 then existingRow[7] = mergedCsv else existingRow.Push(mergedCsv)
                exit for
            end if
        end for
        return
    end if
    state.seenIds[dedupKey] = true
    if DiskNormalizeCatId(rowCatId, "0") = "0" then
        state.uncategorizedCount = SafeToInt(state.uncategorizedCount, 0) + 1
    end if
    clockNorm = PerfStart()
    cleanPoster = SearchIndexSanitizePoster(rawPoster, state.secrets)
    posterRef = SearchIndexEncodePoster(cleanPoster, state.bases, state.baseMap, state)
    normTitle = SearchNormalizeTitle(titleText)
    state.normMs = state.normMs + clockNorm.TotalMilliseconds()
    if allCatsCsv = "" then allCatsCsv = DiskNormalizeCatId(rowCatId, "0")
    if state.coveredCats <> invalid then
        normRC = DiskNormalizeCatId(rowCatId, "0")
        if normRC <> "" and normRC <> "0" then state.coveredCats[normRC] = true
        if allCatsCsv <> "" and allCatsCsv <> "0" and allCatsCsv <> normRC then
            for each cTok in allCatsCsv.Split(",")
                cleanCTok = DiskNormalizeCatId(cTok, "")
                if cleanCTok <> "" and cleanCTok <> "0" then state.coveredCats[cleanCTok] = true
            end for
        end if
    end if
    sidxRow = [stableId, titleText, normTitle, rowCatId, posterRef, extText, addedTs, allCatsCsv]
    rowBytes = Len(stableId) + (Len(titleText) * 2) + Len(normTitle) + Len(rowCatId) + Len(posterRef) + Len(extText) + Len(allCatsCsv) + 36
    if state.rows.Count() > 0 and (state.rows.Count() >= 250 or state.rowBytesAccum + rowBytes > 49152) then
        SearchIndexFlushChunk(state)
        if state.failed then return
        ' Re-encode poster against fresh chunk base table so @idx always resolves within its own chunk!
        state.rawPosterBytes = state.rawPosterBytes - DiskUtf8Size(cleanPoster)
        state.storedPosterBytes = state.storedPosterBytes - DiskUtf8Size(posterRef)
        posterRef = SearchIndexEncodePoster(cleanPoster, state.bases, state.baseMap, state)
        sidxRow = [stableId, titleText, normTitle, rowCatId, posterRef, extText, addedTs, allCatsCsv]
        rowBytes = Len(stableId) + (Len(titleText) * 2) + Len(normTitle) + Len(rowCatId) + Len(posterRef) + Len(extText) + Len(allCatsCsv) + 36
    end if
    state.rows.Push(sidxRow)
    state.rowBytesAccum = state.rowBytesAccum + rowBytes
    state.count = state.count + 1
    if state.rows.Count() >= 250 or state.rowBytesAccum >= 49152 then
        SearchIndexFlushChunk(state)
    end if
end sub

sub SearchIndexFeedBytes(state as object, bytes as object)
    mediaType = "movie"
    if state.kind = "series" then mediaType = "series"
    for each byte in bytes
        if state.failed then return
        if state.depth = 0 then
            if state.rootKind = "object" and state.keyQuoted = true then
                if state.keyEscaped = true then
                    state.keyEscaped = false
                else if byte = 92 then
                    state.keyEscaped = true
                else if byte = 34 then
                    state.keyQuoted = false
                    state.expect = "colon"
                end if
            else if not state.started and state.bomDone <> true and (byte = 239 or byte = 187 or byte = 191) then
                if byte = 191 then state.bomDone = true
            else if byte <> 9 and byte <> 10 and byte <> 13 and byte <> 32 then
                state.bomDone = true
                if not state.started then
                    if byte = 91 then
                        state.started = true
                        state.rootKind = "array"
                        state.expect = "value"
                    else if byte = 123 then
                        state.started = true
                        state.rootKind = "object"
                        state.expect = "key_or_end"
                    else
                        state.failed = true
                        return
                    end if
                else if state.ended then
                    state.failed = true
                else if state.rootKind = "array" then
                    if byte = 93 and state.expect <> "object" then
                        state.ended = true
                    else if byte = 44 and state.expect = "separator" then
                        state.expect = "object"
                    else if byte = 123 and state.expect <> "separator" then
                        state.depth = 1
                        state.record.Push(byte)
                    else
                        state.failed = true
                    end if
                else
                    if byte = 125 and (state.expect = "key_or_end" or state.expect = "separator") then
                        state.ended = true
                    else if byte = 44 and state.expect = "separator" then
                        state.expect = "key"
                    else if byte = 34 and (state.expect = "key_or_end" or state.expect = "key") then
                        state.keyQuoted = true
                        state.keyEscaped = false
                    else if byte = 58 and state.expect = "colon" then
                        state.expect = "obj_value"
                    else if byte = 123 and state.expect = "obj_value" then
                        state.depth = 1
                        state.record.Push(byte)
                    else
                        state.failed = true
                    end if
                end if
            end if
        else
            state.record.Push(byte)
            if state.record.Count() > 262144 then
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
                state.serverRawCount = SafeToInt(state.serverRawCount, 0) + 1
                clockRecParse = PerfStart()
                rawObj = ParseJson(state.record.ToAsciiString())
                state.parseJsonMs = state.parseJsonMs + clockRecParse.TotalMilliseconds()
                state.record = DiskNewBytes()
                if type(rawObj) = "roAssociativeArray" then
                    stableId = DiskNormalizeCatId(rawObj.stream_id, "")
                    if state.kind = "series" then stableId = DiskNormalizeCatId(rawObj.series_id, "")
                    if stableId = "" then stableId = DiskNormalizeCatId(rawObj.id, "")
                    if stableId <> "" then
                        titleText = SafeToString(rawObj.name, SafeToString(rawObj.title, ""))
                        allCatsCsv = DiskExtractAllCatIdsCsv(rawObj)
                        rowCatId = DiskNormalizeCatId(rawObj.category_id, "0")
                        if rowCatId = "0" and allCatsCsv <> "" and allCatsCsv <> "0" then
                            firstParts = allCatsCsv.Split(",")
                            if firstParts.Count() > 0 then rowCatId = DiskNormalizeCatId(firstParts[0], "0")
                        end if
                        if state.categoryId <> "" and state.categoryId <> "all" and state.categoryId <> "favorites" then
                            if DiskMatchesRequestedCategory(rawObj, state.categoryId) then rowCatId = state.categoryId
                        end if
                        rawPoster = SafeToString(rawObj.stream_icon, SafeToString(rawObj.cover, ""))
                        extText = SafeToString(rawObj.container_extension, "")
                        addedTs = SafeToInt(rawObj.added, 0)
                        rawObj = invalid
                        DiskTrackCategoryMismatch(state, rowCatId, allCatsCsv)
                        DiskRecordFingerprintRow(state, stableId)
                        SearchIndexPushRecord(state, stableId, titleText, rowCatId, rawPoster, extText, addedTs, allCatsCsv)
                    else
                        state.discardedInvalid = SafeToInt(state.discardedInvalid, 0) + 1
                    end if
                else
                    state.discardedInvalid = SafeToInt(state.discardedInvalid, 0) + 1
                end if
                rawObj = invalid
                state.expect = "separator"
            end if
        end if
    end for
end sub

sub SearchIndexCleanupGenChunks(root as string, scopeHash as string, kind as string, catHash as string, gen as integer, chunkCount as integer)
    for cIdx = 0 to chunkCount - 1
        DiskRemove(SearchIndexChunkPath(root, scopeHash, kind, catHash, gen, cIdx))
    end for
end sub

function SearchIndexSegmentIsPolluted(metaCtx as object, seg as object, category as string) as boolean
    if type(seg) <> "roAssociativeArray" then return true
    normCat = DiskNormalizeCatId(category, "")
    if normCat = "" or normCat = "all" then return false
    if seg.filterIgnored = true or seg.isGlobalDump = true then return true
    if SafeToInt(seg.matchCount, 0) = 0 and SafeToInt(seg.mismatchCount, 0) > 0 then return true
    segFp = SafeToString(seg.fingerprint, "")
    if segFp <> "" and SafeToInt(seg.count, 0) > 0 and metaCtx <> invalid and type(metaCtx.meta) = "roAssociativeArray" and type(metaCtx.meta.segments) = "roAssociativeArray" then
        for each otherKey in metaCtx.meta.segments
            otherSeg = metaCtx.meta.segments[otherKey]
            if type(otherSeg) = "roAssociativeArray" then
                otherCat = DiskNormalizeCatId(otherSeg.categoryId, "")
                if otherCat <> "" and otherCat <> "all" and otherCat <> normCat then
                    if SafeToString(otherSeg.fingerprint, "") = segFp then
                        return true
                    end if
                end if
            end if
        end for
    end if
    return false
end function

function SearchIndexInvalidateSegment(scopeKey as string, kind as string, category as string, reason = "polluted" as string) as boolean
    if SafeToString(scopeKey, "") = "" or SafeToString(category, "") = "" then return false
    metaCtx = SearchIndexReadMeta(scopeKey, kind)
    catHash = SearchIndexCatHash(category)
    removed = false
    if metaCtx.existed and type(metaCtx.meta.segments) = "roAssociativeArray" then
        seg = metaCtx.meta.segments[catHash]
        if type(seg) = "roAssociativeArray" then
            segRoot = SafeToString(seg.root, metaCtx.root)
            segGen = SafeToInt(seg.gen, 1)
            segChunks = SafeToInt(seg.chunks, 0)
            if segChunks > 0 then SearchIndexCleanupGenChunks(segRoot, metaCtx.scopeHash, kind, SafeToString(seg.catHash, catHash), segGen, segChunks)
            metaCtx.meta.segments.Delete(catHash)
            metaCtx.meta.updatedAt = CreateObject("roDateTime").AsSeconds()
            metaPath = SearchIndexMetaPath(metaCtx.root, metaCtx.scopeHash, kind)
            SearchIndexAtomicWrite(metaPath, FormatJson(metaCtx.meta), true)
            removed = true
        end if
    end if
    ' Remove tambem particao da categoria caso tenha sido contaminada por cache sidx anterior
    if DiskNormalizeCatId(category, "") <> "all" then
        pPath = PartitionCategoryPath(scopeKey, kind, category)
        fs = CreateObject("roFileSystem")
        if fs <> invalid and fs.Exists(pPath) then fs.Delete(pPath)
    end if
    print "[SEARCH][SIDX_INVALIDATED] kind=" + kind + " category=" + category + " reason=" + reason + " removed=" + removed.ToStr()
    return removed
end function

function SearchIndexCommitSegment(metaCtx as object, state as object, oldSeg as dynamic, abortBeforeMeta = false as boolean) as dynamic
    if state.failed or abortBeforeMeta then
        SearchIndexCleanupGenChunks(state.root, state.scopeHash, state.kind, state.catHash, state.gen, state.chunks)
        return invalid
    end if
    clockMeta = PerfStart()
    segFingerprint = DiskBuildFingerprint(state)
    dupOtherCat = ""
    if state.categoryId <> "all" and SafeToInt(state.count, 0) > 0 and segFingerprint <> "" and type(metaCtx.meta.segments) = "roAssociativeArray" then
        for each otherKey in metaCtx.meta.segments
            otherSeg = metaCtx.meta.segments[otherKey]
            if type(otherSeg) = "roAssociativeArray" and SafeToString(otherSeg.categoryId, "") <> state.categoryId and SafeToString(otherSeg.categoryId, "") <> "all" then
                if SafeToString(otherSeg.fingerprint, "") = segFingerprint then
                    dupOtherCat = SafeToString(otherSeg.categoryId, "")
                    state.mismatch = true
                    state.isGlobalDump = true
                    exit for
                end if
            end if
        end for
    end if
    ' v3.2.2 BUG 1: NUNCA gravar segmento sidx corrompido (filterIgnored/isGlobalDump/fp duplicado/match=0 com mismatch>0) em categoria especifica
    if state.categoryId <> "all" and (state.mismatch = true or state.isGlobalDump = true or dupOtherCat <> "" or (SafeToInt(state.matchCount, 0) = 0 and SafeToInt(state.mismatchCount, 0) > 0)) then
        SearchIndexCleanupGenChunks(state.root, state.scopeHash, state.kind, state.catHash, state.gen, state.chunks)
        if type(oldSeg) = "roAssociativeArray" then
            oldGen = SafeToInt(oldSeg.gen, 0)
            oldChunks = SafeToInt(oldSeg.chunks, 0)
            oldRoot = SafeToString(oldSeg.root, metaCtx.root)
            if oldGen > 0 and oldChunks > 0 then SearchIndexCleanupGenChunks(oldRoot, state.scopeHash, state.kind, state.catHash, oldGen, oldChunks)
            metaCtx.meta.segments.Delete(state.catHash)
            metaPathDrop = SearchIndexMetaPath(metaCtx.root, state.scopeHash, state.kind)
            SearchIndexAtomicWrite(metaPathDrop, FormatJson(metaCtx.meta), true)
        end if
        print "[SEARCH][SIDX_REJECTED] kind=" + state.kind + " category=" + state.categoryId + " match=" + SafeToInt(state.matchCount, 0).ToStr() + " mismatch=" + SafeToInt(state.mismatchCount, 0).ToStr() + " dupCat=" + dupOtherCat + " fp=" + segFingerprint
        return invalid
    end if
    coveredList = []
    if state.categoryId = "all" and type(state.coveredCats) = "roAssociativeArray" then
        for each ck in state.coveredCats
            coveredList.Push(ck)
        end for
    end if
    segEntry = {
        categoryId: state.categoryId,
        catHash: state.catHash,
        root: state.root,
        gen: state.gen,
        chunks: state.chunks,
        chunkSizes: state.chunkSizes,
        count: state.count,
        coveredCatIds: coveredList,
        serverRawCount: SafeToInt(state.serverRawCount, state.count),
        discardedInvalid: SafeToInt(state.discardedInvalid, 0),
        discardedDuplicate: SafeToInt(state.discardedDuplicate, 0),
        uncategorizedCount: SafeToInt(state.uncategorizedCount, 0),
        bytes: state.bytes,
        filterIgnored: (state.mismatch = true),
        isGlobalDump: (state.isGlobalDump = true),
        matchCount: SafeToInt(state.matchCount, 0),
        mismatchCount: SafeToInt(state.mismatchCount, 0),
        fingerprint: segFingerprint,
        rawPosterBytes: state.rawPosterBytes,
        storedPosterBytes: state.storedPosterBytes,
        updatedAt: CreateObject("roDateTime").AsSeconds()
    }
    metaCtx.meta.schemaRev = 300
    metaCtx.meta.sidxLeakGuardRev = 322
    metaCtx.meta.segments[state.catHash] = segEntry
    metaCtx.meta.updatedAt = segEntry.updatedAt
    metaPath = SearchIndexMetaPath(state.root, state.scopeHash, state.kind)
    if not SearchIndexAtomicWrite(metaPath, FormatJson(metaCtx.meta), true) then
        if state.root = "cachefs:/" then
            metaPath = SearchIndexMetaPath("tmp:/", state.scopeHash, state.kind)
            if not SearchIndexAtomicWrite(metaPath, FormatJson(metaCtx.meta), true) then
                SearchIndexCleanupGenChunks(state.root, state.scopeHash, state.kind, state.catHash, state.gen, state.chunks)
                return invalid
            end if
        else
            SearchIndexCleanupGenChunks(state.root, state.scopeHash, state.kind, state.catHash, state.gen, state.chunks)
            return invalid
        end if
    end if
    if type(oldSeg) = "roAssociativeArray" then
        oldGen = SafeToInt(oldSeg.gen, 0)
        oldChunks = SafeToInt(oldSeg.chunks, 0)
        oldRoot = SafeToString(oldSeg.root, metaCtx.root)
        if oldGen > 0 and oldGen <> state.gen and oldChunks > 0 then
            SearchIndexCleanupGenChunks(oldRoot, state.scopeHash, state.kind, state.catHash, oldGen, oldChunks)
        end if
    end if
    state.metaMs = state.metaMs + clockMeta.TotalMilliseconds()
    segEntry.timings = {
        mode: state.parseMode,
        parseMs: state.parseJsonMs,
        normMs: state.normMs,
        chunkMs: state.chunkMs,
        diskMs: state.diskMs,
        metaMs: state.metaMs
    }
    return segEntry
end function

function SearchIndexBuildFromRawFile(path as string, scopeKey as string, kind as string, category as string, secrets = invalid as dynamic, abortBeforeMeta = false as boolean) as dynamic
    fileSize = DiskFileSize(path)
    if fileSize < 0 then return invalid
    metaCtx = SearchIndexReadMeta(scopeKey, kind)
    catHash = SearchIndexCatHash(category)
    oldSeg = metaCtx.meta.segments[catHash]
    nextGen = 1
    if type(oldSeg) = "roAssociativeArray" then nextGen = SafeToInt(oldSeg.gen, 0) + 1
    state = SearchIndexNewSegmentState(metaCtx.root, metaCtx.scopeHash, kind, category, catHash, nextGen, secrets)
    if m.top <> invalid and type(m.top.compactPolicy) = "roAssociativeArray" then
        state.knownCategoryCount = SafeToInt(m.top.compactPolicy.totalCategories, 0)
    end if
    usedFastNative = false
    if fileSize > 0 and fileSize <= 262144 then
        clockNative = PerfStart()
        rawJsonText = DiskStripUtf8Bom(ReadAsciiFile(path))
        if rawJsonText <> invalid and Len(rawJsonText) > 0 then
            parsedArr = DiskCoerceJsonCatalogArray(ParseJson(rawJsonText))
            rawJsonText = ""
            state.parseJsonMs = state.parseJsonMs + clockNative.TotalMilliseconds()
            if type(parsedArr) = "roArray" then
                usedFastNative = true
                state.parseMode = "native_json"
                state.started = true
                state.ended = true
                state.depth = 0
                mediaType = "movie"
                if kind = "series" then mediaType = "series"
                itemTotal = parsedArr.Count()
                for idx = 0 to itemTotal - 1
                    if (idx and 63) = 0 and m.top <> invalid then
                        if m.top.cancelRequested = true then
                            state.failed = true
                            exit for
                        end if
                    end if
                    state.serverRawCount = SafeToInt(state.serverRawCount, 0) + 1
                    rawObj = parsedArr[idx]
                    parsedArr[idx] = invalid
                    if type(rawObj) = "roAssociativeArray" then
                        stableId = DiskNormalizeCatId(rawObj.stream_id, "")
                        if kind = "series" then stableId = DiskNormalizeCatId(rawObj.series_id, "")
                        if stableId = "" then stableId = DiskNormalizeCatId(rawObj.id, "")
                        if stableId <> "" then
                            titleText = SafeToString(rawObj.name, SafeToString(rawObj.title, ""))
                            allCatsCsv = DiskExtractAllCatIdsCsv(rawObj)
                            rowCatId = DiskNormalizeCatId(rawObj.category_id, "0")
                            if rowCatId = "0" and allCatsCsv <> "" and allCatsCsv <> "0" then
                                firstParts = allCatsCsv.Split(",")
                                if firstParts.Count() > 0 then rowCatId = DiskNormalizeCatId(firstParts[0], "0")
                            end if
                            if category <> "" and category <> "all" and category <> "favorites" then
                                if DiskMatchesRequestedCategory(rawObj, category) then rowCatId = category
                            end if
                            rawPoster = SafeToString(rawObj.stream_icon, SafeToString(rawObj.cover, ""))
                            extText = SafeToString(rawObj.container_extension, "")
                            addedTs = SafeToInt(rawObj.added, 0)
                            rawObj = invalid
                            DiskTrackCategoryMismatch(state, rowCatId, allCatsCsv)
                            DiskRecordFingerprintRow(state, stableId)
                            SearchIndexPushRecord(state, stableId, titleText, rowCatId, rawPoster, extText, addedTs, allCatsCsv)
                            if state.failed then exit for
                        else
                            state.discardedInvalid = SafeToInt(state.discardedInvalid, 0) + 1
                        end if
                    else
                        state.discardedInvalid = SafeToInt(state.discardedInvalid, 0) + 1
                    end if
                    rawObj = invalid
                end for
                parsedArr = invalid
            end if
        end if
    end if
    if not usedFastNative then
        offset = 0
        while offset < fileSize and not state.failed
            if m.top <> invalid then
                if m.top.cancelRequested = true then state.failed = true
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
            SearchIndexFeedBytes(state, bytes)
            offset = offset + count
        end while
    end if
    if not state.ended or state.depth <> 0 then state.failed = true
    if not state.failed then SearchIndexFlushChunk(state)
    return SearchIndexCommitSegment(metaCtx, state, oldSeg, abortBeforeMeta)
end function

function SearchIndexWriteFromNavManifest(scopeKey as string, kind as string, category as string, navManifest as object, secrets = invalid as dynamic) as dynamic
    if type(navManifest) <> "roAssociativeArray" then return invalid
    if not DiskManifestValid(navManifest) then return invalid
    if DiskNormalizeCatId(category, "") <> "all" then
        if navManifest.filterIgnored = true or navManifest.isGlobalDump = true or (SafeToInt(navManifest.matchCount, 0) = 0 and SafeToInt(navManifest.mismatchCount, 0) > 0) then
            return invalid
        end if
    end if
    metaCtx = SearchIndexReadMeta(scopeKey, kind)
    catHash = SearchIndexCatHash(category)
    oldSeg = metaCtx.meta.segments[catHash]
    nextGen = 1
    if type(oldSeg) = "roAssociativeArray" then nextGen = SafeToInt(oldSeg.gen, 0) + 1
    state = SearchIndexNewSegmentState(metaCtx.root, metaCtx.scopeHash, kind, category, catHash, nextGen, secrets)
    state.parseMode = "nav_manifest"
    state.serverRawCount = SafeToInt(navManifest.serverRawCount, SafeToInt(navManifest.totalAvailable, 0))
    state.discardedInvalid = SafeToInt(navManifest.discardedInvalid, 0)
    state.discardedDuplicate = SafeToInt(navManifest.discardedDuplicate, 0)
    mediaType = "movie"
    if kind = "series" then mediaType = "series"
    for pIdx = 0 to SafeToInt(navManifest.pages, 0) - 1
        if m.top <> invalid and m.top.cancelRequested = true then
            state.failed = true
            exit for
        end if
        clockNavRead = PerfStart()
        navRows = DiskReadJson(navManifest.prefix + "_" + pIdx.ToStr() + ".json")
        state.parseJsonMs = state.parseJsonMs + clockNavRead.TotalMilliseconds()
        if type(navRows) <> "roArray" then
            state.failed = true
            exit for
        end if
        for each nRow in navRows
            stub = {id: SafeToString(nRow[0], "")}
            if kind = "series" then stub.seriesId = stub.id else stub.streamId = stub.id
            stableId = ResolveStableMediaId(stub, mediaType)
            nCatsCsv = ""
            if nRow.Count() >= 7 then nCatsCsv = SafeToString(nRow[6], "")
            SearchIndexPushRecord(state, stableId, SafeToString(nRow[1], ""), SafeToString(nRow[2], category), SafeToString(nRow[3], ""), SafeToString(nRow[4], ""), SafeToInt(nRow[5], 0), nCatsCsv)
            if state.failed then exit for
        end for
        navRows = invalid
        if state.failed then exit for
    end for
    if not state.failed then SearchIndexFlushChunk(state)
    return SearchIndexCommitSegment(metaCtx, state, oldSeg, false)
end function

function SearchIndexInspectSegment(metaCtx as object, seg as object, kind as string, logMissing as boolean, deepParse = false as boolean) as boolean
    if type(seg) <> "roAssociativeArray" then return false
    chunkCount = SafeToInt(seg.chunks, -1)
    segCount = SafeToInt(seg.count, -1)
    if chunkCount < 0 or (chunkCount = 0 and segCount > 0) then return false
    segRoot = SafeToString(seg.root, metaCtx.root)
    catHash = SafeToString(seg.catHash, "")
    gen = SafeToInt(seg.gen, 1)
    fs = CreateObject("roFileSystem")
    if fs = invalid then return false
    for cIdx = 0 to chunkCount - 1
        chunkPath = SearchIndexChunkPath(segRoot, metaCtx.scopeHash, kind, catHash, gen, cIdx)
        if not fs.Exists(chunkPath) then
            if logMissing then
                print "[SEARCH][CHUNK_MISSING] kind=" + kind + " category=" + SafeToString(seg.categoryId, "") + " chunk=" + cIdx.ToStr()
            end if
            return false
        end if
        actualSz = DiskFileSize(chunkPath)
        if actualSz <= 2 then
            if logMissing then
                print "[SEARCH][CHUNK_MISSING] kind=" + kind + " category=" + SafeToString(seg.categoryId, "") + " chunk=" + cIdx.ToStr()
            end if
            return false
        end if
        if type(seg.chunkSizes) = "roArray" and cIdx < seg.chunkSizes.Count() then
            expectedSz = SafeToInt(seg.chunkSizes[cIdx], -1)
            if expectedSz > 0 and actualSz <> expectedSz then
                if logMissing then
                    print "[SEARCH][CHUNK_MISSING] kind=" + kind + " category=" + SafeToString(seg.categoryId, "") + " chunk=" + cIdx.ToStr()
                end if
                return false
            end if
        end if
        if deepParse then
            chunkObj = SearchIndexReadChunk(chunkPath)
            if chunkObj = invalid then
                if logMissing then
                    print "[SEARCH][CHUNK_MISSING] kind=" + kind + " category=" + SafeToString(seg.categoryId, "") + " chunk=" + cIdx.ToStr()
                end if
                return false
            end if
            chunkObj = invalid
        end if
    end for
    return true
end function

function SearchIndexHasValidSegment(scopeKey as string, kind as string, category as string) as boolean
    metaCtx = SearchIndexReadMeta(scopeKey, kind)
    if not metaCtx.existed then return false
    catHash = SearchIndexCatHash(category)
    seg = metaCtx.meta.segments[catHash]
    if type(seg) <> "roAssociativeArray" then return false
    if SearchIndexSegmentIsPolluted(metaCtx, seg, category) then
        SearchIndexInvalidateSegment(scopeKey, kind, category, "polluted_segment")
        return false
    end if
    return SearchIndexInspectSegment(metaCtx, seg, kind, false, false)
end function

function SearchIndexMaterializeNavManifest(scopeKey as string, kind as string, category as string, navPrefix as string, compactPolicy = invalid as dynamic) as dynamic
    metaCtx = SearchIndexReadMeta(scopeKey, kind)
    if not metaCtx.existed then return invalid
    catHash = SearchIndexCatHash(category)
    seg = metaCtx.meta.segments[catHash]
    if type(seg) <> "roAssociativeArray" then return invalid
    if SearchIndexSegmentIsPolluted(metaCtx, seg, category) then
        SearchIndexInvalidateSegment(scopeKey, kind, category, "materialize_polluted")
        return invalid
    end if
    navState = DiskParserState(navPrefix, kind, category)
    if seg.filterIgnored = true then
        navState.mismatch = true
        navState.isGlobalDump = (seg.isGlobalDump = true)
    end if
    if type(compactPolicy) = "roAssociativeArray" then
        navState.knownCategoryCount = SafeToInt(compactPolicy.totalCategories, 0)
        if compactPolicy.kind = kind and compactPolicy.categoryId = category then
            navState.policyContext = {hidden: compactPolicy.hidden, diskAdultMaps: {}}
            navState.policyContext.diskAdultMaps[kind] = compactPolicy.adult
            navState.policyStats = {pages: [], total: 0}
            navState.categoryRanges = {}
            navState.rangePolicyKey = SafeToString(compactPolicy.rangeKey, "")
            navState.policyKey = compactPolicy.key
        end if
    end if
    segRoot = SafeToString(seg.root, metaCtx.root)
    gen = SafeToInt(seg.gen, 1)
    for cIdx = 0 to SafeToInt(seg.chunks, 0) - 1
        chunkPath = SearchIndexChunkPath(segRoot, metaCtx.scopeHash, kind, SafeToString(seg.catHash, catHash), gen, cIdx)
        chunkObj = SearchIndexReadChunk(chunkPath)
        if chunkObj = invalid then
            print "[SEARCH][CHUNK_MISSING] kind=" + kind + " category=" + category + " chunk=" + cIdx.ToStr()
            navState.failed = true
            exit for
        end if
        bases = chunkObj.bases
        for each sRow in chunkObj.rows
            hydratedPoster = SearchIndexExpandPoster(SafeToString(sRow[4], ""), bases)
            addedTs = 0
            if sRow.Count() >= 7 then addedTs = SafeToInt(sRow[6], 0)
            rowCat = DiskNormalizeCatId(sRow[3], "0")
            allCatsCsv = rowCat
            if sRow.Count() >= 8 and SafeToString(sRow[7], "") <> "" then allCatsCsv = SafeToString(sRow[7], "")
            compactRow = [SafeToString(sRow[0], ""), SafeToString(sRow[1], ""), rowCat, hydratedPoster, SafeToString(sRow[5], ""), addedTs, allCatsCsv]
            if DiskNormalizeCatId(compactRow[2], "0") = "0" then navState.uncategorizedCount = SafeToInt(navState.uncategorizedCount, 0) + 1
            DiskTrackCategoryMismatch(navState, compactRow[2], allCatsCsv)
            DiskRecordFingerprintRow(navState, compactRow[0])
            rowBytes = Len(compactRow[0]) + Len(compactRow[1]) + Len(compactRow[2]) + Len(compactRow[3]) + Len(compactRow[4]) + Len(allCatsCsv) + 36
            if navState.batch.Count() > 0 and navState.batchBytes + rowBytes > 65536 then DiskFlush(navState)
            navState.batch.Push(compactRow)
            navState.batchBytes = navState.batchBytes + rowBytes
            navState.count = navState.count + 1
            if navState.batch.Count() = 64 or navState.batchBytes >= 65536 then DiskFlush(navState)
            if navState.failed then exit for
        end for
        chunkObj = invalid
        if navState.failed then exit for
    end for
    if not navState.failed then DiskFlush(navState)
    if navState.failed then
        DiskRemove(navPrefix + "_" + navState.pages.ToStr() + ".json")
        DiskDelete({prefix: navPrefix, pages: navState.pages})
        return invalid
    end if
    if DiskNormalizeCatId(category, "") <> "all" and (navState.mismatch = true or navState.isGlobalDump = true or (SafeToInt(navState.matchCount, 0) = 0 and SafeToInt(navState.mismatchCount, 0) > 0)) then
        DiskDelete({prefix: navPrefix, pages: navState.pages})
        SearchIndexInvalidateSegment(scopeKey, kind, category, "materialize_mismatch")
        return invalid
    end if
    manifest = {version: 153, schemaRev: 300, strictCatRev: 321, sidxLeakGuardRev: 322, kind: kind, categoryId: category, prefix: navPrefix, pages: navState.pages, totalAvailable: navState.count, serverRawCount: SafeToInt(seg.serverRawCount, navState.count), processedCount: navState.count, discardedInvalid: SafeToInt(seg.discardedInvalid, 0), discardedDuplicate: SafeToInt(seg.discardedDuplicate, 0), uncategorizedCount: SafeToInt(navState.uncategorizedCount, 0), bytes: navState.bytes, filterIgnored: (navState.mismatch = true), isGlobalDump: (navState.isGlobalDump = true), matchCount: SafeToInt(navState.matchCount, 0), mismatchCount: SafeToInt(navState.mismatchCount, 0), fingerprint: DiskBuildFingerprint(navState), residentCount: 0}
    if navState.policyStats <> invalid then
        if not navState.mismatch and (SafeToInt(navState.policyStats.total, 0) > 0 or navState.count = 0) then
            manifest.pageStats = navState.policyStats
            manifest.policyKey = navState.policyKey
        end if
        manifest.categoryRanges = navState.categoryRanges
        manifest.rangePolicyKey = navState.rangePolicyKey
    end if
    if not DiskWrite(navPrefix + "_manifest.json", FormatJson(manifest)) then
        DiskDelete(manifest)
        return invalid
    end if
    return manifest
end function

function SearchIndexWarmInspect(scopeKey as string) as object
    clockWarm = PerfStart()
    validSeries = CreateObject("roAssociativeArray")
    validSeries.SetModeCaseSensitive()
    validMovies = CreateObject("roAssociativeArray")
    validMovies.SetModeCaseSensitive()
    validCategories = {series: validSeries, movies: validMovies}
    corruptCategories = {series: [], movies: []}
    totalRecords = 0
    totalChunks = 0
    totalBytes = 0
    rawPosterBytes = 0
    storedPosterBytes = 0
    activeRoot = SearchIndexPrimaryRoot()
    seriesValidCount = 0
    moviesValidCount = 0

    ' v3.2.2 BUG 2: Aproveita imediatamente particoes cat_vod_*.dat / cat_series_*.dat e indice search_*.idx ja salvos em disco (0 HTTP)
    partCounts = PartitionReadCounts(scopeKey)
    fsPart = CreateObject("roFileSystem")
    for each pKind in ["series", "movies"]
        if PartitionCacheIsFresh(scopeKey, pKind, 21600) then
            validCategories[pKind]["all"] = true
            pAllCnt = 0
            if type(partCounts.counts[pKind]) = "roAssociativeArray" then
                pAllCnt = SafeToInt(partCounts.counts[pKind]["all"], 0)
                for each pCid in partCounts.counts[pKind]
                    if pCid <> "" and pCid <> "all" then validCategories[pKind][pCid] = true
                end for
            end if
            totalRecords = totalRecords + pAllCnt
            if pKind = "series" then seriesValidCount = seriesValidCount + 1 else moviesValidCount = moviesValidCount + 1
            print "[SEARCH][WARM_FROM_PARTITION] kind=" + pKind + " mode=fresh_all records=" + pAllCnt.ToStr()
        else if fsPart <> invalid and type(partCounts.counts[pKind]) = "roAssociativeArray" then
            rebuiltFromDisk = PartitionBuildSearchIdxFromDiskPartitions(scopeKey, pKind, partCounts)
            if rebuiltFromDisk > 0 then
                for each pCid in partCounts.counts[pKind]
                    if pCid <> "" and pCid <> "all" and fsPart.Exists(PartitionCategoryPath(scopeKey, pKind, pCid)) then
                        validCategories[pKind][pCid] = true
                    end if
                end for
                print "[SEARCH][WARM_FROM_PARTITION] kind=" + pKind + " mode=partial_dat rebuiltRows=" + rebuiltFromDisk.ToStr()
            end if
        end if
    end for

    for each kind in ["series", "movies"]
        metaCtx = SearchIndexReadMeta(scopeKey, kind)
        if metaCtx.existed then
            activeRoot = metaCtx.root
            for each catKey in metaCtx.meta.segments
                seg = metaCtx.meta.segments[catKey]
                catId = SafeToString(seg.categoryId, "")
                if catId <> "" and SearchIndexSegmentIsPolluted(metaCtx, seg, catId) then
                    SearchIndexInvalidateSegment(scopeKey, kind, catId, "warm_polluted")
                    corruptCategories[kind].Push(catId)
                else if catId <> "" and SearchIndexInspectSegment(metaCtx, seg, kind, true, false) then
                    if catId = "all" then
                        if type(seg.coveredCatIds) = "roArray" then
                            for each covId in seg.coveredCatIds
                                cNorm = DiskNormalizeCatId(covId, "")
                                if cNorm <> "" and cNorm <> "0" then validCategories[kind][cNorm] = true
                            end for
                        end if
                    else
                        validCategories[kind][catId] = true
                    end if
                    if kind = "series" then seriesValidCount = seriesValidCount + 1 else moviesValidCount = moviesValidCount + 1
                    totalRecords = totalRecords + SafeToInt(seg.count, 0)
                    totalChunks = totalChunks + SafeToInt(seg.chunks, 0)
                    totalBytes = totalBytes + SafeToInt(seg.bytes, 0)
                    rawPosterBytes = rawPosterBytes + SafeToInt(seg.rawPosterBytes, 0)
                    storedPosterBytes = storedPosterBytes + SafeToInt(seg.storedPosterBytes, 0)
                else if catId <> "" then
                    corruptCategories[kind].Push(catId)
                end if
            end for
        end if
    end for

    elapsedWarmMs = clockWarm.TotalMilliseconds()
    print "[SEARCH][WARM_START] root=" + activeRoot + " series_cats=" + seriesValidCount.ToStr() + " movies_cats=" + moviesValidCount.ToStr() + " records=" + totalRecords.ToStr() + " chunks=" + totalChunks.ToStr() + " bytes=" + totalBytes.ToStr() + " elapsedMs=" + elapsedWarmMs.ToStr()
    return {
        validCategories: validCategories,
        corruptCategories: corruptCategories,
        seriesValidCount: seriesValidCount,
        moviesValidCount: moviesValidCount,
        totalRecords: totalRecords,
        totalChunks: totalChunks,
        totalBytes: totalBytes,
        rawPosterBytes: rawPosterBytes,
        storedPosterBytes: storedPosterBytes,
        elapsedMs: elapsedWarmMs,
        root: activeRoot,
        categoryCounts: partCounts
    }
end function

function SearchNewTaskCache() as object
    return {
        scopeKey: "",
        liveRev: -1,
        liveRows: [],
        queryLru: [],
        prefixCache: invalid,
        chunkCache: {},
        chunkCacheOrder: []
    }
end function

function SearchBuildLivePoolRows(livePool as dynamic) as object
    rows = []
    if type(livePool) <> "roArray" then return rows
    seenLive = CreateObject("roAssociativeArray")
    seenLive.SetModeCaseSensitive()
    for each liveItem in livePool
        if type(liveItem) = "roAssociativeArray" then
            liveId = ResolveStableMediaId(liveItem, "live")
            if liveId = "" then liveId = SafeToString(liveItem.id, "")
            liveKey = "live:" + liveId
            if seenLive[liveKey] <> true then
                seenLive[liveKey] = true
                liveCatId = SafeToString(liveItem.categoryId, "0")
                groupText = SafeToString(liveItem.groupTitle, SafeToString(liveItem.subtitle, ""))
                liveTitle = SafeToString(liveItem.title, SafeToString(liveItem.name, "")) + " " + groupText
                rows.Push({
                    key: liveKey,
                    catId: liveCatId,
                    norm: SearchNormalizeTitle(liveTitle),
                    normGroup: SearchNormalizeTitle(groupText),
                    item: liveItem
                })
            end if
        end if
    end for
    return rows
end function

function SearchIndexSignature(scopeKey as string, manifests as object, hidden as object) as string
    parts = [scopeKey]
    for each kind in ["series", "movies"]
        metaCtx = SearchIndexReadMeta(scopeKey, kind)
        parts.Push(kind + ":" + SafeToInt(metaCtx.meta.updatedAt, 0).ToStr() + ":" + metaCtx.meta.segments.Count().ToStr())
    end for
    for each mEntry in manifests
        if type(mEntry) = "roAssociativeArray" then
            parts.Push(SafeToString(mEntry.prefix, "") + ":" + SafeToInt(mEntry.pages, 0).ToStr())
        end if
    end for
    parts.Push(FormatJson(hidden))
    return BuildM3uScopeKey("https://sidxsig.invalid/" + parts.Join("|"))
end function

function SearchAssembleResponseFromMatches(request as object, filter as string, reqPage as integer, pageSize as integer, matchRows as object, totals as object, corruptSegments as object, favoriteMap as object, manifests as object, liveGroupHints as object) as object
    groups = {live: [], movies: [], series: []}
    states = {live: "ready", movies: "ready", series: "ready"}
    for each kind in ["live", "movies", "series"]
        kindPage = reqPage
        if filter = "all" and type(request.sourcePages) = "roAssociativeArray" then kindPage = SafeToInt(request.sourcePages[kind], 0)
        if kindPage < 0 then kindPage = 0
        kindSkip = kindPage * pageSize
        kindArr = matchRows[kind]
        if type(kindArr) = "roArray" then
            for idx = kindSkip to kindArr.Count() - 1
                if groups[kind].Count() >= pageSize then exit for
                groups[kind].Push(kindArr[idx].item)
            end for
        end if
    end for

    normQuery = SearchNormalizeTitle(SafeToString(request.query, ""))
    complete = true
    pending = ""
    anyFailed = false
    for each kind in ["movies", "series"]
        ready = true
        failed = false
        if request.globalSearch = true and normQuery <> "" then
            ready = false
            if request.searchIndexComplete <> invalid and request.searchIndexComplete[kind] = true and corruptSegments[kind].Count() = 0 then
                ready = true
            else
                for each mEntry in manifests
                    if mEntry.kind = kind and mEntry.categoryId = "all" then ready = true
                end for
            end if
            if request.sourceFailures <> invalid then failed = (request.sourceFailures[kind] = true)
        end if
        if not ready then
            states[kind] = "indexing"
            complete = false
            if pending = "" and not failed then pending = kind
        end if
        if failed and totals[kind] = 0 and not ready then
            states[kind] = "failed"
            complete = false
            anyFailed = true
        end if
    end for

    items = []
    grandTotal = totals.live + totals.movies + totals.series
    selectedTotal = grandTotal
    if filter = "live" then
        items = groups.live
        selectedTotal = totals.live
    else if filter = "movie" then
        items = groups.movies
        selectedTotal = totals.movies
    else if filter = "series" then
        items = groups.series
        selectedTotal = totals.series
    else
        for each kind in ["live", "movies", "series"]
            for each grpItem in groups[kind]
                items.Push(grpItem)
            end for
        end for
    end if

    respFavs = {}
    for each outItem in items
        itKey = NormalizeMediaTypeKey(SafeToString(outItem.itemType, "live")) + ":" + SafeToString(outItem.id, "")
        respFavs[itKey] = (favoriteMap[itKey] = true)
    end for

    if complete then print "[JESSFLIX_LOG][SEARCH_ALL_SOURCES_COMPLETE]"

    return {
        items: items,
        groups: groups,
        sourceTotals: totals,
        sourceStates: states,
        sourceResults: {},
        searchCursors: {},
        corruptSegments: corruptSegments,
        liveGroupHints: liveGroupHints,
        hasContinuation: false,
        partial: false,
        allSourcesComplete: complete,
        indexPending: pending,
        totalCount: selectedTotal,
        grandTotal: grandTotal,
        page: reqPage,
        favoriteIds: respFavs,
        residentCount: items.Count(),
        pendingNetwork: (pending <> ""),
        searchProgressText: SafeToString(request.searchProgressText, ""),
        searchFailed: anyFailed,
        queryGeneration: SafeToInt(request.queryGeneration, 0)
    }
end function

' Independent bounded windows + SearchIndex v1 local scan with bounded Query LRU + Prefix/Incremental Segment Cache.
function DiskResolveSearch(request as object, taskCache = invalid as dynamic) as object
    clockScan = PerfStart()
    filter = SafeToString(request.filterType, "all")
    rawQuery = SafeToString(request.query, "")
    normQuery = SearchNormalizeTitle(rawQuery)
    queryTokens = SearchQueryTokens(normQuery)
    pageSize = SafeToInt(request.pageSize, 6)
    if pageSize < 1 or pageSize > 8 then pageSize = 6
    reqPage = SafeToInt(request.page, 0)
    if reqPage < 0 then reqPage = 0

    if normQuery = "" and request.globalSearch = true then
        emptyGroups = {live: [], movies: [], series: []}
        emptyTotals = {live: 0, movies: 0, series: 0}
        emptyStates = {live: "ready", movies: "ready", series: "ready"}
        return {
            items: [],
            groups: emptyGroups,
            sourceTotals: emptyTotals,
            sourceStates: emptyStates,
            sourceResults: {},
            searchCursors: {},
            corruptSegments: {movies: [], series: []},
            liveGroupHints: [],
            hasContinuation: false,
            partial: false,
            allSourcesComplete: true,
            indexPending: "",
            totalCount: 0,
            grandTotal: 0,
            page: 0,
            favoriteIds: {},
            residentCount: 0,
            pendingNetwork: false,
            searchProgressText: "",
            searchFailed: false,
            queryGeneration: SafeToInt(request.queryGeneration, 0)
        }
    end if
    print "[SEARCH][LOCAL_SCAN_BEGIN] filter=" + filter + " qlen=" + Len(normQuery).ToStr()

    scopeKey = SafeToString(request.scopeKey, "")
    hidden = request.hidden
    if type(hidden) <> "roAssociativeArray" then hidden = {}
    adultMaps = {}
    catInputs = {live: request.liveCategories, movies: request.vodCategories, series: request.seriesCategories}
    for each kind in ["live", "movies", "series"]
        cats = catInputs[kind]
        if type(cats) <> "roArray" then cats = []
        adultMaps[kind] = CatalogCategoryMap(cats)
    end for

    favoriteMap = {}
    if type(request.favorites) = "roArray" then
        for each ref in request.favorites
            refKey = NormalizeMediaTypeKey(SafeToString(ref.itemType, "live")) + ":" + SafeToString(ref.id, "")
            favoriteMap[refKey] = true
        end for
    end if

    manifests = request.diskCatalogs
    if type(manifests) <> "roArray" then manifests = []

    ' Synchronize Task-local liveRows cache (eliminates cross-thread deep-copy of 2,177 channels per keystroke)
    liveRows = []
    if type(taskCache) = "roAssociativeArray" then
        if taskCache.scopeKey <> scopeKey then
            taskCache.scopeKey = scopeKey
            taskCache.liveRev = -1
            taskCache.liveRows = []
            taskCache.queryLru = []
            taskCache.prefixCache = invalid
            taskCache.chunkCache = {}
            taskCache.chunkCacheOrder = []
        end if
        reqLiveRev = SafeToInt(request.liveRevision, -1)
        if type(request.live) = "roArray" then
            taskCache.liveRows = SearchBuildLivePoolRows(request.live)
            taskCache.liveRev = reqLiveRev
        else if request.needLivePoolCheck = true and (taskCache.liveRev <> reqLiveRev or type(taskCache.liveRows) <> "roArray") then
            return {needLivePool: true, queryGeneration: SafeToInt(request.queryGeneration, 0)}
        end if
        liveRows = taskCache.liveRows
    else if type(request.live) = "roArray" then
        liveRows = SearchBuildLivePoolRows(request.live)
    end if

    sidxSig = ""
    if scopeKey <> "" and type(taskCache) = "roAssociativeArray" then
        sidxSig = SearchIndexSignature(scopeKey, manifests, hidden) + "|lrev=" + SafeToInt(taskCache.liveRev, -1).ToStr()
        ' 1. Bounded 8-entry Query LRU check (instant <2ms filter tab switches & repeated queries)
        for lruIdx = 0 to taskCache.queryLru.Count() - 1
            entry = taskCache.queryLru[lruIdx]
            if entry.normQuery = normQuery and entry.sig = sidxSig and entry.complete = true then
                taskCache.queryLru.Delete(lruIdx)
                taskCache.queryLru.Push(entry)
                cachedResp = SearchAssembleResponseFromMatches(request, filter, reqPage, pageSize, entry.matches, entry.totals, {movies: [], series: []}, favoriteMap, manifests, entry.liveHints)
                scanElapsed = clockScan.TotalMilliseconds()
                print "[SEARCH][CACHE_HIT] type=query_lru qlen=" + Len(normQuery).ToStr() + " elapsedMs=" + scanElapsed.ToStr()
                print "[SEARCH][LOCAL_SCAN_MS] elapsedMs=" + scanElapsed.ToStr() + " chunks=0 source=query_lru"
                print "[SEARCH][LOCAL_SCAN_END] live=" + entry.totals.live.ToStr() + " movies=" + entry.totals.movies.ToStr() + " series=" + entry.totals.series.ToStr() + " chunks=0"
                return cachedResp
            end if
        end for

        ' 2. Bounded <= 400-row Prefix Narrowing Cache (e.g. pad -> padr -> padri with 0 disk I/O when signature matches!)
        pCache = taskCache.prefixCache
        if type(pCache) = "roAssociativeArray" and pCache.capped = false and pCache.corruptCount = 0 and Len(normQuery) >= Len(pCache.normQuery) and pCache.normQuery <> "" and Left(normQuery, Len(pCache.normQuery)) = pCache.normQuery then
            if pCache.sig = sidxSig then
                narrowed = {live: [], movies: [], series: []}
                narrowTotals = {live: 0, movies: 0, series: 0}
                for each kind in ["live", "movies", "series"]
                    for each cand in pCache.matches[kind]
                        if SearchMatchesNormalized(cand.norm, normQuery, queryTokens) then
                            narrowed[kind].Push(cand)
                            narrowTotals[kind] = narrowTotals[kind] + 1
                        end if
                    end for
                end for
                totalNarrow = narrowTotals.live + narrowTotals.movies + narrowTotals.series
                if totalNarrow <= 400 then
                    taskCache.prefixCache = {
                        normQuery: normQuery,
                        sig: sidxSig,
                        capped: false,
                        corruptCount: 0,
                        segGens: pCache.segGens,
                        matches: narrowed,
                        totals: narrowTotals,
                        liveHints: pCache.liveHints
                    }
                    if taskCache.queryLru.Count() >= 8 then taskCache.queryLru.Shift()
                    isAllReady = (request.searchIndexComplete <> invalid and request.searchIndexComplete.movies = true and request.searchIndexComplete.series = true)
                    taskCache.queryLru.Push({normQuery: normQuery, sig: sidxSig, complete: isAllReady, matches: narrowed, totals: narrowTotals, liveHints: pCache.liveHints})
                end if
                narrowResp = SearchAssembleResponseFromMatches(request, filter, reqPage, pageSize, narrowed, narrowTotals, {movies: [], series: []}, favoriteMap, manifests, pCache.liveHints)
                scanElapsed = clockScan.TotalMilliseconds()
                print "[SEARCH][CACHE_HIT] type=prefix_narrow fromLen=" + Len(pCache.normQuery).ToStr() + " toLen=" + Len(normQuery).ToStr() + " elapsedMs=" + scanElapsed.ToStr()
                print "[SEARCH][LOCAL_SCAN_MS] elapsedMs=" + scanElapsed.ToStr() + " chunks=0 source=prefix_narrow"
                print "[SEARCH][LOCAL_SCAN_END] live=" + narrowTotals.live.ToStr() + " movies=" + narrowTotals.movies.ToStr() + " series=" + narrowTotals.series.ToStr() + " chunks=0"
                return narrowResp
            end if
        end if
    end if

    print "[SEARCH][CACHE_MISS] qlen=" + Len(normQuery).ToStr() + " filter=" + filter

    ' v3.2.0: Consulta instantanea no indice particionado por letra inicial (search_a.idx..search_z.idx, search_num.idx)
    if scopeKey <> "" and normQuery <> "" and request.globalSearch = true then
        fastIdxResp = PartitionSearchLetterIndex(request, normQuery, queryTokens, filter, reqPage, pageSize, favoriteMap, adultMaps, hidden)
        if fastIdxResp <> invalid then
            return fastIdxResp
        end if
    end if

    groups = {live: [], movies: [], series: []}
    totals = {live: 0, movies: 0, series: 0}
    states = {live: "ready", movies: "ready", series: "ready"}
    corruptMoviesMap = CreateObject("roAssociativeArray")
    corruptMoviesMap.SetModeCaseSensitive()
    corruptSeriesMap = CreateObject("roAssociativeArray")
    corruptSeriesMap.SetModeCaseSensitive()
    corruptMaps = {movies: corruptMoviesMap, series: corruptSeriesMap}
    chunksScanned = 0

    ' Bounded collector (<= 400 rows total) so we only populate Query LRU / Prefix Cache when small in RAM
    boundedMatches = {live: [], movies: [], series: []}
    boundedTotalStored = 0
    boundedCapped = false
    segGensNow = CreateObject("roAssociativeArray")
    segGensNow.SetModeCaseSensitive()
    liveHintMap = CreateObject("roAssociativeArray")
    liveHintMap.SetModeCaseSensitive()
    liveGroupHints = []

    ' Check if we can incrementally scan ONLY newly added SearchIndex segments for the exact same active query!
    canIncrementalSeg = false
    prevSegCache = invalid
    if type(taskCache) = "roAssociativeArray" and type(taskCache.prefixCache) = "roAssociativeArray" then
        prevSegCache = taskCache.prefixCache
        if prevSegCache.normQuery = normQuery and prevSegCache.capped = false and prevSegCache.corruptCount = 0 and manifests.Count() = 0 then
            canIncrementalSeg = true
        end if
    end if

    ' 1. Live TV (pre-normalized rows, deduplicated by live:<stableId>)
    livePage = reqPage
    if filter = "all" and type(request.sourcePages) = "roAssociativeArray" then livePage = SafeToInt(request.sourcePages.live, 0)
    if livePage < 0 then livePage = 0
    liveSkip = livePage * pageSize
    for each lRow in liveRows
        if SearchMatchesNormalized(lRow.norm, normQuery, queryTokens) then
            if not CategoryIsHidden(hidden, "live", lRow.catId) and not IsAdultMediaItem(lRow.item, adultMaps.live) then
                if totals.live >= liveSkip and groups.live.Count() < pageSize then
                    groups.live.Push(lRow.item)
                end if
                totals.live = totals.live + 1
                if lRow.normGroup <> "" and liveHintMap[lRow.normGroup] <> true and liveGroupHints.Count() < 6 then
                    liveHintMap[lRow.normGroup] = true
                    liveGroupHints.Push(lRow.normGroup)
                end if
                if not boundedCapped then
                    if boundedTotalStored < 400 then
                        boundedMatches.live.Push({norm: lRow.norm, key: lRow.key, segTag: "live", item: lRow.item})
                        boundedTotalStored = boundedTotalStored + 1
                    else
                        boundedCapped = true
                    end if
                end if
            end if
        end if
    end for

    ' 2. Movies & Series (SearchIndex v1 jf_sidx_* + unindexed jf_153_* navigation fallback + M3U pools)
    memPools = {movies: request.movies, series: request.series}

    for each kind in ["movies", "series"]
        mediaType = "movie"
        if kind = "series" then mediaType = "series"
        kindPage = reqPage
        if filter = "all" and type(request.sourcePages) = "roAssociativeArray" then kindPage = SafeToInt(request.sourcePages[kind], 0)
        if kindPage < 0 then kindPage = 0
        kindSkip = kindPage * pageSize

        seenKindIds = CreateObject("roAssociativeArray")
        seenKindIds.SetModeCaseSensitive()
        sidxCovered = CreateObject("roAssociativeArray")
        sidxCovered.SetModeCaseSensitive()

        if scopeKey <> "" then
            metaCtx = SearchIndexReadMeta(scopeKey, kind)
            if metaCtx.existed then
                for each catKey in metaCtx.meta.segments
                    seg = metaCtx.meta.segments[catKey]
                    if type(seg) = "roAssociativeArray" then
                        segCatId = SafeToString(seg.categoryId, "")
                        segRoot = SafeToString(seg.root, metaCtx.root)
                        segGen = SafeToInt(seg.gen, 1)
                        segHash = SafeToString(seg.catHash, catKey)
                        segChunks = SafeToInt(seg.chunks, 0)
                        segTag = kind + ":" + segHash + ":g" + segGen.ToStr()
                        segGensNow[segTag] = true

                        if canIncrementalSeg and prevSegCache.segGens[segTag] = true then
                            sidxCovered[segCatId] = true
                            for each cachedHit in prevSegCache.matches[kind]
                                if cachedHit.segTag = segTag and seenKindIds[cachedHit.key] <> true then
                                    seenKindIds[cachedHit.key] = true
                                    if totals[kind] >= kindSkip and groups[kind].Count() < pageSize then
                                        groups[kind].Push(cachedHit.item)
                                    end if
                                    totals[kind] = totals[kind] + 1
                                    if not boundedCapped then
                                        if boundedTotalStored < 400 then
                                            boundedMatches[kind].Push(cachedHit)
                                            boundedTotalStored = boundedTotalStored + 1
                                        else
                                            boundedCapped = true
                                        end if
                                    end if
                                end if
                            end for
                        else
                            segValid = true
                            for cIdx = 0 to segChunks - 1
                                chunkPath = SearchIndexChunkPath(segRoot, metaCtx.scopeHash, kind, segHash, segGen, cIdx)
                                chunkObj = invalid
                                if type(taskCache) = "roAssociativeArray" and type(taskCache.chunkCache) = "roAssociativeArray" and taskCache.chunkCache.DoesExist(chunkPath) then
                                    chunkObj = taskCache.chunkCache[chunkPath]
                                else
                                    chunkObj = SearchIndexReadChunk(chunkPath)
                                    if chunkObj <> invalid and type(taskCache) = "roAssociativeArray" and type(taskCache.chunkCache) = "roAssociativeArray" then
                                        if taskCache.chunkCacheOrder = invalid then taskCache.chunkCacheOrder = []
                                        if taskCache.chunkCacheOrder.Count() >= 8 then
                                            evictedChunkPath = taskCache.chunkCacheOrder.Shift()
                                            taskCache.chunkCache.Delete(evictedChunkPath)
                                        end if
                                        taskCache.chunkCache[chunkPath] = chunkObj
                                        taskCache.chunkCacheOrder.Push(chunkPath)
                                    end if
                                end if
                                if chunkObj = invalid then
                                    segValid = false
                                    if segCatId <> "" then corruptMaps[kind][segCatId] = true
                                    print "[SEARCH][CHUNK_MISSING] kind=" + kind + " category=" + segCatId + " chunk=" + cIdx.ToStr()
                                else
                                    chunksScanned = chunksScanned + 1
                                    bases = chunkObj.bases
                                    for each sRow in chunkObj.rows
                                        rowNorm = SearchSafeNormRow(SafeToString(sRow[2], ""), SafeToString(sRow[1], ""))
                                        if SearchMatchesNormalized(rowNorm, normQuery, queryTokens) then
                                            dedupKey = mediaType + ":" + sRow[0]
                                            if seenKindIds[dedupKey] <> true then
                                                if SearchIndexRowAllowed(adultMaps[kind], hidden, kind, sRow) then
                                                    seenKindIds[dedupKey] = true
                                                    hydratedItem = invalid
                                                    if totals[kind] >= kindSkip and groups[kind].Count() < pageSize then
                                                        hydratedItem = SearchIndexHydrateRow(sRow, kind, bases)
                                                        groups[kind].Push(hydratedItem)
                                                    end if
                                                    totals[kind] = totals[kind] + 1
                                                    if not boundedCapped then
                                                        if boundedTotalStored < 400 then
                                                            if hydratedItem = invalid then hydratedItem = SearchIndexHydrateRow(sRow, kind, bases)
                                                            boundedMatches[kind].Push({norm: rowNorm, key: dedupKey, segTag: segTag, item: hydratedItem})
                                                            boundedTotalStored = boundedTotalStored + 1
                                                        else
                                                            boundedCapped = true
                                                        end if
                                                    end if
                                                end if
                                            end if
                                        end if
                                    end for
                                end if
                                chunkObj = invalid
                            end for
                            if segValid and segCatId <> "" then sidxCovered[segCatId] = true
                        end if
                    end if
                end for
            end if
        end if

        ' Fallback scan on any navigation manifest (jf_153_*) not yet covered by valid jf_sidx_* segment
        navContext = {diskAdultMaps: adultMaps, hidden: hidden}
        for each mEntry in manifests
            if type(mEntry) = "roAssociativeArray" and mEntry.kind = kind then
                mCatId = SafeToString(mEntry.categoryId, "")
                if sidxCovered[mCatId] <> true then
                    for mPage = 0 to SafeToInt(mEntry.pages, 0) - 1
                        mRows = DiskReadJson(mEntry.prefix + "_" + mPage.ToStr() + ".json")
                        if type(mRows) = "roArray" then
                            chunksScanned = chunksScanned + 1
                            for each mRow in mRows
                                mNorm = SearchNormalizeTitle(mRow[1])
                                if SearchMatchesNormalized(mNorm, normQuery, queryTokens) then
                                    mKey = mediaType + ":" + mRow[0]
                                    if seenKindIds[mKey] <> true then
                                        if DiskRowAllowed(navContext, mRow, kind, false) then
                                            seenKindIds[mKey] = true
                                            hydNav = invalid
                                            if totals[kind] >= kindSkip and groups[kind].Count() < pageSize then
                                                hydNav = DiskHydrate(mRow, kind)
                                                groups[kind].Push(hydNav)
                                            end if
                                            totals[kind] = totals[kind] + 1
                                            if not boundedCapped then
                                                if boundedTotalStored < 400 then
                                                    if hydNav = invalid then hydNav = DiskHydrate(mRow, kind)
                                                    boundedMatches[kind].Push({norm: mNorm, key: mKey, segTag: "nav:" + mEntry.prefix, item: hydNav})
                                                    boundedTotalStored = boundedTotalStored + 1
                                                else
                                                    boundedCapped = true
                                                end if
                                            end if
                                        end if
                                    end if
                                end if
                            end for
                        end if
                        mRows = invalid
                    end for
                end if
            end if
        end for

        ' M3U / resident fallback pool when present
        memPool = memPools[kind]
        if type(memPool) = "roArray" then
            for each memItem in memPool
                if type(memItem) = "roAssociativeArray" then
                    memId = ResolveStableMediaId(memItem, mediaType)
                    if memId = "" then memId = SafeToString(memItem.id, "")
                    memKey = mediaType + ":" + memId
                    if seenKindIds[memKey] <> true then
                        memCatId = SafeToString(memItem.categoryId, "0")
                        memTitle = SafeToString(memItem.title, SafeToString(memItem.name, "")) + " " + SafeToString(memItem.groupTitle, SafeToString(memItem.subtitle, ""))
                        memNorm = SearchNormalizeTitle(memTitle)
                        if SearchMatchesNormalized(memNorm, normQuery, queryTokens) and not CategoryIsHidden(hidden, kind, memCatId) and not IsAdultMediaItem(memItem, adultMaps[kind]) then
                            seenKindIds[memKey] = true
                            if totals[kind] >= kindSkip and groups[kind].Count() < pageSize then
                                groups[kind].Push(memItem)
                            end if
                            totals[kind] = totals[kind] + 1
                            if not boundedCapped then
                                if boundedTotalStored < 400 then
                                    boundedMatches[kind].Push({norm: memNorm, key: memKey, segTag: "mem", item: memItem})
                                    boundedTotalStored = boundedTotalStored + 1
                                else
                                    boundedCapped = true
                                end if
                            end if
                        end if
                    end if
                end if
            end for
        end if
    end for

    corruptSegments = {movies: [], series: []}
    totalCorruptCount = 0
    for each kind in ["movies", "series"]
        for each cCat in corruptMaps[kind]
            corruptSegments[kind].Push(cCat)
            totalCorruptCount = totalCorruptCount + 1
        end for
    end for

    complete = true
    pending = ""
    anyFailed = false
    for each kind in ["movies", "series"]
        ready = true
        failed = false
        if request.globalSearch = true and normQuery <> "" then
            ready = false
            if request.searchIndexComplete <> invalid and request.searchIndexComplete[kind] = true and corruptSegments[kind].Count() = 0 then
                ready = true
            else
                for each mEntry in manifests
                    if mEntry.kind = kind and mEntry.categoryId = "all" then ready = true
                end for
            end if
            if request.sourceFailures <> invalid then failed = (request.sourceFailures[kind] = true)
        end if
        if not ready then
            states[kind] = "indexing"
            complete = false
            if pending = "" and not failed then pending = kind
        end if
        if failed and totals[kind] = 0 and not ready then
            states[kind] = "failed"
            complete = false
            anyFailed = true
        end if
    end for

    ' Save bounded cache entries if <= 400 rows (strictly bounded RAM < 96 KB)
    if type(taskCache) = "roAssociativeArray" and normQuery <> "" and sidxSig <> "" then
        if not boundedCapped and totalCorruptCount = 0 then
            taskCache.prefixCache = {
                normQuery: normQuery,
                sig: sidxSig,
                capped: false,
                corruptCount: 0,
                segGens: segGensNow,
                matches: boundedMatches,
                totals: totals,
                liveHints: liveGroupHints
            }
            if complete then
                if taskCache.queryLru.Count() >= 8 then taskCache.queryLru.Shift()
                taskCache.queryLru.Push({
                    normQuery: normQuery,
                    sig: sidxSig,
                    complete: true,
                    matches: boundedMatches,
                    totals: totals,
                    liveHints: liveGroupHints
                })
            end if
        else
            taskCache.prefixCache = {
                normQuery: normQuery,
                sig: sidxSig,
                capped: true,
                corruptCount: totalCorruptCount,
                segGens: segGensNow,
                matches: {live: [], movies: [], series: []},
                totals: totals,
                liveHints: liveGroupHints
            }
        end if
    end if

    items = []
    grandTotal = totals.live + totals.movies + totals.series
    selectedTotal = grandTotal
    if filter = "live" then
        items = groups.live
        selectedTotal = totals.live
    else if filter = "movie" then
        items = groups.movies
        selectedTotal = totals.movies
    else if filter = "series" then
        items = groups.series
        selectedTotal = totals.series
    else
        for each kind in ["live", "movies", "series"]
            for each grpItem in groups[kind]
                items.Push(grpItem)
            end for
        end for
    end if

    respFavs = {}
    for each outItem in items
        itKey = NormalizeMediaTypeKey(SafeToString(outItem.itemType, "live")) + ":" + SafeToString(outItem.id, "")
        respFavs[itKey] = (favoriteMap[itKey] = true)
    end for

    scanElapsed = clockScan.TotalMilliseconds()
    scanSource = "disk_scan"
    if canIncrementalSeg then scanSource = "incremental_seg"
    if canIncrementalSeg then
        print "[SEARCH][CACHE_HIT] type=incremental_seg chunks=" + chunksScanned.ToStr() + " elapsedMs=" + scanElapsed.ToStr()
    end if
    print "[SEARCH][LOCAL_SCAN_MS] elapsedMs=" + scanElapsed.ToStr() + " chunks=" + chunksScanned.ToStr() + " source=" + scanSource
    print "[SEARCH][LOCAL_SCAN_END] live=" + totals.live.ToStr() + " movies=" + totals.movies.ToStr() + " series=" + totals.series.ToStr() + " chunks=" + chunksScanned.ToStr()
    print "[SEARCH_TRACE] filter=" + filter + " live=" + totals.live.ToStr() + " movies=" + totals.movies.ToStr() + " series=" + totals.series.ToStr() + " complete=" + complete.ToStr() + " stateM=" + states.movies + " stateS=" + states.series + " chunks=" + chunksScanned.ToStr() + " ms=" + scanElapsed.ToStr()
    if complete then print "[JESSFLIX_LOG][SEARCH_ALL_SOURCES_COMPLETE]"

    response = {
        items: items,
        groups: groups,
        sourceTotals: totals,
        sourceStates: states,
        sourceResults: {},
        searchCursors: {},
        corruptSegments: corruptSegments,
        liveGroupHints: liveGroupHints,
        hasContinuation: false,
        partial: false,
        allSourcesComplete: complete,
        indexPending: pending,
        totalCount: selectedTotal,
        grandTotal: grandTotal,
        page: reqPage,
        favoriteIds: respFavs,
        residentCount: items.Count(),
        pendingNetwork: (pending <> ""),
        searchProgressText: SafeToString(request.searchProgressText, ""),
        searchFailed: anyFailed,
        queryGeneration: SafeToInt(request.queryGeneration, 0)
    }
    return response
end function

' =============================================================================
' MOTOR DE CATALOGO PARTICIONADO POR CATEGORIA + INDICE DE BUSCA A-Z (v3.2.0)
' - Arquivos por categoria: cat_vod_<id>.dat, cat_series_<id>.dat, cat_live_<id>.dat
' - Contagens exatas + TTL 6h: category_counts.json
' - Indice de busca por letra: search_a.idx .. search_z.idx, search_num.idx
'   Formato: type|id|catId|normName|title|poster|year
' =============================================================================

function PartitionKindToken(kind as string) as string
    k = LCase(SafeToString(kind, "movies"))
    if k = "series" or k = "serie" then return "series"
    if k = "live" or k = "tv" or k = "channel" then return "live"
    return "vod"
end function

function PartitionCanonicalKind(kind as string) as string
    k = LCase(SafeToString(kind, "movies"))
    if k = "series" or k = "serie" then return "series"
    if k = "live" or k = "tv" or k = "channel" then return "live"
    return "movies"
end function

function PartitionSafeId(rawId as string) as string
    clean = DiskNormalizeCatId(rawId, "0")
    out = ""
    for i = 1 to Len(clean)
        ch = Mid(clean, i, 1)
        code = Asc(ch)
        if (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code = 95 or code = 45 then
            out = out + ch
        else
            out = out + "_"
        end if
    end for
    if out = "" then return "0"
    return out
end function

function PartitionPrefix(scopeKey as string) as string
    return DiskNavPrimaryRoot() + "jf_p32_" + SearchIndexScopeHash(scopeKey) + "_"
end function

function PartitionCategoryPath(scopeKey as string, kind as string, categoryId as string) as string
    return PartitionPrefix(scopeKey) + "cat_" + PartitionKindToken(kind) + "_" + PartitionSafeId(categoryId) + ".dat"
end function

function PartitionCountsPath(scopeKey as string) as string
    return PartitionPrefix(scopeKey) + "category_counts.json"
end function

function PartitionSearchIdxPath(scopeKey as string, bucket as string) as string
    return PartitionPrefix(scopeKey) + "search_" + bucket + ".idx"
end function

function PartitionSearchBucketForNorm(normTitle as string) as string
    if normTitle = "" then return "num"
    c = Asc(Left(normTitle, 1))
    if c >= 97 and c <= 122 then return Chr(c)
    return "num"
end function

function PartitionSanitizeField(rawVal as dynamic) as string
    s = SafeToString(rawVal, "").Trim()
    if s = "" then return ""
    return s.Replace("|", " ").Replace(Chr(10), " ").Replace(Chr(13), " ")
end function

function PartitionExtractYear(title as string) as string
    if Len(title) < 6 then return ""
    re = CreateObject("roRegex", "\((19[5-9][0-9]|20[0-3][0-9])\)", "")
    mList = re.Match(title)
    if type(mList) = "roArray" and mList.Count() >= 2 then return mList[1]
    return ""
end function

function PartitionNewEmptyCounts(scopeKey as string) as object
    liveMap = CreateObject("roAssociativeArray") : liveMap.SetModeCaseSensitive()
    movMap = CreateObject("roAssociativeArray") : movMap.SetModeCaseSensitive()
    serMap = CreateObject("roAssociativeArray") : serMap.SetModeCaseSensitive()
    return {
        version: 322,
        scopeKey: scopeKey,
        ttlSecs: 21600,
        syncedAt: {live: 0, movies: 0, series: 0},
        counts: {live: liveMap, movies: movMap, series: serMap}
    }
end function

function PartitionReadCounts(scopeKey as string) as object
    if SafeToString(scopeKey, "") = "" then return PartitionNewEmptyCounts("")
    path = PartitionCountsPath(scopeKey)
    fs = CreateObject("roFileSystem")
    if fs <> invalid and fs.Exists(path) then
        raw = ReadAsciiFile(path)
        if raw <> invalid and Len(raw) > 2 then
            parsed = ParseJson(raw)
            if type(parsed) = "roAssociativeArray" and SafeToInt(parsed.version, 0) = 322 and type(parsed.counts) = "roAssociativeArray" then
                if type(parsed.syncedAt) <> "roAssociativeArray" then parsed.syncedAt = {live: 0, movies: 0, series: 0}
                for each k in ["live", "movies", "series"]
                    if type(parsed.counts[k]) <> "roAssociativeArray" then
                        mMap = CreateObject("roAssociativeArray")
                        mMap.SetModeCaseSensitive()
                        parsed.counts[k] = mMap
                    end if
                end for
                return parsed
            end if
        end if
    end if
    return PartitionNewEmptyCounts(scopeKey)
end function

sub PartitionWriteCounts(scopeKey as string, countsObj as object)
    if SafeToString(scopeKey, "") = "" or type(countsObj) <> "roAssociativeArray" then return
    DiskWrite(PartitionCountsPath(scopeKey), FormatJson(countsObj))
end sub

function PartitionCacheIsFresh(scopeKey as string, kind as string, ttlSecs = 21600 as integer) as boolean
    cKind = PartitionCanonicalKind(kind)
    meta = PartitionReadCounts(scopeKey)
    if type(meta.syncedAt) <> "roAssociativeArray" then return false
    syncedAt = SafeToInt(meta.syncedAt[cKind], 0)
    if syncedAt <= 0 then return false
    nowSecs = CreateObject("roDateTime").AsSeconds()
    effTtl = ttlSecs
    if effTtl <= 0 then effTtl = SafeToInt(meta.ttlSecs, 21600)
    return (nowSecs - syncedAt) >= 0 and (nowSecs - syncedAt) < effTtl
end function

sub PartitionAppendLinesToFile(path as string, lines as object, overwrite = false as boolean)
    if path = "" or type(lines) <> "roArray" or lines.Count() = 0 then return
    payload = lines.Join(Chr(10)) + Chr(10)
    if overwrite then
        WriteAsciiFile(path, payload)
        return
    end if
    ba = CreateObject("roByteArray")
    if ba <> invalid then
        ba.FromAsciiString(payload)
        ba.AppendFile(path)
    end if
end sub

sub PartitionFlushBuffers(scopeKey as string, kind as string, catBuffers as object, catWritten as object, searchBuffers as object, searchWritten as object)
    for each cid in catBuffers
        arr = catBuffers[cid]
        if type(arr) = "roArray" and arr.Count() > 0 then
            cPath = PartitionCategoryPath(scopeKey, kind, cid)
            isFirst = (catWritten[cid] <> true)
            PartitionAppendLinesToFile(cPath, arr, isFirst)
            catWritten[cid] = true
            catBuffers[cid] = []
        end if
    end for
    for each bKey in searchBuffers
        sArr = searchBuffers[bKey]
        if type(sArr) = "roArray" and sArr.Count() > 0 then
            sPath = PartitionSearchIdxPath(scopeKey, bKey)
            PartitionAppendLinesToFile(sPath, sArr, false)
            searchWritten[bKey] = true
            searchBuffers[bKey] = []
        end if
    end for
end sub

sub PartitionRebuildSearchIdxForKind(scopeKey as string, typeTag as string)
    ' Remove linhas antigas do mesmo typeTag (live/movie/series) apenas ao reindexar o catalogo completo daquele tipo
    buckets = ["num","a","b","c","d","e","f","g","h","i","j","k","l","m","n","o","p","q","r","s","t","u","v","w","x","y","z"]
    fs = CreateObject("roFileSystem")
    if fs = invalid then return
    prefixMatch = typeTag + "|"
    pLen = Len(prefixMatch)
    for each b in buckets
        sPath = PartitionSearchIdxPath(scopeKey, b)
        if fs.Exists(sPath) then
            raw = ReadAsciiFile(sPath)
            if raw <> invalid and Len(raw) > 0 then
                kept = []
                for each ln in raw.Split(Chr(10))
                    if ln <> "" and Left(ln, pLen) <> prefixMatch then kept.Push(ln)
                end for
                if kept.Count() > 0 then
                    WriteAsciiFile(sPath, kept.Join(Chr(10)) + Chr(10))
                else
                    fs.Delete(sPath)
                end if
            end if
        end if
    end for
end sub

function PartitionWriteFromManifest(scopeKey as string, kind as string, manifest as object) as object
    countsMeta = PartitionReadCounts(scopeKey)
    if SafeToString(scopeKey, "") = "" or manifest = invalid or type(manifest) <> "roAssociativeArray" then return countsMeta
    cKind = PartitionCanonicalKind(kind)
    isFullAll = (DiskNormalizeCatId(manifest.categoryId, "") = "all")
    typeTag = "movie"
    if cKind = "series" then typeTag = "series"
    if isFullAll then
        PartitionRebuildSearchIdxForKind(scopeKey, typeTag)
        freshMap = CreateObject("roAssociativeArray")
        freshMap.SetModeCaseSensitive()
        countsMeta.counts[cKind] = freshMap
    end if
    catCounts = countsMeta.counts[cKind]
    if type(catCounts) <> "roAssociativeArray" then
        catCounts = CreateObject("roAssociativeArray")
        catCounts.SetModeCaseSensitive()
        countsMeta.counts[cKind] = catCounts
    end if

    catBuffers = CreateObject("roAssociativeArray") : catBuffers.SetModeCaseSensitive()
    catWritten = CreateObject("roAssociativeArray") : catWritten.SetModeCaseSensitive()
    searchBuffers = CreateObject("roAssociativeArray") : searchBuffers.SetModeCaseSensitive()
    searchWritten = CreateObject("roAssociativeArray") : searchWritten.SetModeCaseSensitive()
    localCatCounts = CreateObject("roAssociativeArray") : localCatCounts.SetModeCaseSensitive()
    bufferedLines = 0
    totalUnique = 0

    for pIdx = 0 to SafeToInt(manifest.pages, 0) - 1
        rows = DiskReadJson(manifest.prefix + "_" + pIdx.ToStr() + ".json")
        if type(rows) = "roArray" then
            for each row in rows
                if type(row) = "roArray" and row.Count() >= 6 then
                    rId = PartitionSanitizeField(row[0])
                    rTitle = PartitionSanitizeField(row[1])
                    rCat = DiskNormalizeCatId(row[2], "0")
                    rPoster = PartitionSanitizeField(row[3])
                    rExt = PartitionSanitizeField(row[4])
                    rAdded = SafeToInt(row[5], 0)
                    rYear = PartitionExtractYear(rTitle)
                    totalUnique = totalUnique + 1

                    ' Extrai estritamente category_id e category_ids (nunca mistura categorias)
                    catTargets = [rCat]
                    seenC = CreateObject("roAssociativeArray") : seenC.SetModeCaseSensitive()
                    seenC[rCat] = true
                    if row.Count() >= 7 and SafeToString(row[6], "") <> "" then
                        for each pPart in SafeToString(row[6], "").Split(",")
                            cTok = DiskNormalizeCatId(pPart, "")
                            if cTok <> "" and cTok <> "0" and seenC[cTok] <> true then
                                seenC[cTok] = true
                                catTargets.Push(cTok)
                            end if
                        end for
                    end if

                    allCsvField = PartitionSanitizeField(SafeToString(row[6], rCat))
                    if allCsvField = "" then allCsvField = rCat
                    datLine = rId + "|" + rTitle + "|" + rCat + "|" + rPoster + "|" + rExt + "|" + rAdded.ToStr() + "|" + rYear + "|" + allCsvField
                    for each targetCid in catTargets
                        if not isFullAll and targetCid <> DiskNormalizeCatId(manifest.categoryId, "") then
                            ' Em download de categoria unica, grava apenas itens cujo category_id/category_ids pertence a ela
                        else
                            if catBuffers[targetCid] = invalid then catBuffers[targetCid] = []
                            catBuffers[targetCid].Push(datLine)
                            localCatCounts[targetCid] = SafeToInt(localCatCounts[targetCid], 0) + 1
                            bufferedLines = bufferedLines + 1
                        end if
                    end for

                    if isFullAll or (manifest.filterIgnored <> true and manifest.isGlobalDump <> true) then
                        normName = SearchNormalizeTitle(rTitle)
                        bKey = PartitionSearchBucketForNorm(normName)
                        idxLine = typeTag + "|" + rId + "|" + rCat + "|" + normName + "|" + rTitle + "|" + rPoster + "|" + rYear
                        if searchBuffers[bKey] = invalid then searchBuffers[bKey] = []
                        searchBuffers[bKey].Push(idxLine)
                        bufferedLines = bufferedLines + 1
                    end if

                    if bufferedLines >= 600 then
                        PartitionFlushBuffers(scopeKey, cKind, catBuffers, catWritten, searchBuffers, searchWritten)
                        bufferedLines = 0
                    end if
                end if
            end for
        end if
        rows = invalid
    end for
    PartitionFlushBuffers(scopeKey, cKind, catBuffers, catWritten, searchBuffers, searchWritten)
    if not isFullAll then
        reqSingleCat = DiskNormalizeCatId(manifest.categoryId, "")
        if reqSingleCat <> "" and SafeToInt(localCatCounts[reqSingleCat], 0) = 0 then
            fsDel = CreateObject("roFileSystem")
            stalePath = PartitionCategoryPath(scopeKey, cKind, reqSingleCat)
            if fsDel <> invalid and fsDel.Exists(stalePath) then fsDel.Delete(stalePath)
            catCounts[reqSingleCat] = 0
        end if
    end if

    for each lCid in localCatCounts
        catCounts[lCid] = localCatCounts[lCid]
    end for
    if isFullAll then
        catCounts["all"] = totalUnique
        countsMeta.syncedAt[cKind] = CreateObject("roDateTime").AsSeconds()
    end if
    PartitionWriteCounts(scopeKey, countsMeta)
    print "[PARTITION][SYNC_SAVED] kind=" + cKind + " cat=" + SafeToString(manifest.categoryId, "all") + " total=" + totalUnique.ToStr() + " buckets=" + localCatCounts.Count().ToStr()
    return countsMeta
end function

function PartitionWriteLiveStreams(scopeKey as string, liveItems as object) as object
    countsMeta = PartitionReadCounts(scopeKey)
    if SafeToString(scopeKey, "") = "" or type(liveItems) <> "roArray" then return countsMeta
    PartitionRebuildSearchIdxForKind(scopeKey, "live")
    freshLive = CreateObject("roAssociativeArray") : freshLive.SetModeCaseSensitive()
    countsMeta.counts.live = freshLive

    catBuffers = CreateObject("roAssociativeArray") : catBuffers.SetModeCaseSensitive()
    catWritten = CreateObject("roAssociativeArray") : catWritten.SetModeCaseSensitive()
    searchBuffers = CreateObject("roAssociativeArray") : searchBuffers.SetModeCaseSensitive()
    searchWritten = CreateObject("roAssociativeArray") : searchWritten.SetModeCaseSensitive()
    bufferedLines = 0

    for each ch in liveItems
        if type(ch) = "roAssociativeArray" then
            cId = PartitionSanitizeField(SafeToString(ch.id, ""))
            cTitle = PartitionSanitizeField(SafeToString(ch.title, SafeToString(ch.name, "")))
            cCat = DiskNormalizeCatId(ch.categoryId, "0")
            cIcon = PartitionSanitizeField(SafeToString(ch.iconUrl, ""))
            catTargets = [cCat]
            seenC = CreateObject("roAssociativeArray") : seenC.SetModeCaseSensitive()
            seenC[cCat] = true
            if type(ch.categoryIds) = "roArray" then
                for each extraC in ch.categoryIds
                    ecTok = DiskNormalizeCatId(extraC, "")
                    if ecTok <> "" and ecTok <> "0" and seenC[ecTok] <> true then
                        seenC[ecTok] = true
                        catTargets.Push(ecTok)
                    end if
                end for
            end if
            datLine = cId + "|" + cTitle + "|" + cCat + "|" + cIcon + "|ts|0|"
            for each tCid in catTargets
                if catBuffers[tCid] = invalid then catBuffers[tCid] = []
                catBuffers[tCid].Push(datLine)
                freshLive[tCid] = SafeToInt(freshLive[tCid], 0) + 1
                bufferedLines = bufferedLines + 1
            end for
            normName = SearchNormalizeTitle(cTitle)
            bKey = PartitionSearchBucketForNorm(normName)
            idxLine = "live|" + cId + "|" + cCat + "|" + normName + "|" + cTitle + "|" + cIcon + "|"
            if searchBuffers[bKey] = invalid then searchBuffers[bKey] = []
            searchBuffers[bKey].Push(idxLine)
            bufferedLines = bufferedLines + 1
            if bufferedLines >= 600 then
                PartitionFlushBuffers(scopeKey, "live", catBuffers, catWritten, searchBuffers, searchWritten)
                bufferedLines = 0
            end if
        end if
    end for
    PartitionFlushBuffers(scopeKey, "live", catBuffers, catWritten, searchBuffers, searchWritten)
    freshLive["all"] = liveItems.Count()
    countsMeta.syncedAt.live = CreateObject("roDateTime").AsSeconds()
    PartitionWriteCounts(scopeKey, countsMeta)
    print "[PARTITION][SYNC_SAVED] kind=live total=" + liveItems.Count().ToStr() + " buckets=" + freshLive.Count().ToStr()
    return countsMeta
end function

function PartitionBuildSearchIdxFromDiskPartitions(scopeKey as string, kind as string, countsMeta = invalid as dynamic) as integer
    if SafeToString(scopeKey, "") = "" then return 0
    cKind = PartitionCanonicalKind(kind)
    if countsMeta = invalid then countsMeta = PartitionReadCounts(scopeKey)
    if type(countsMeta.counts) <> "roAssociativeArray" or type(countsMeta.counts[cKind]) <> "roAssociativeArray" then return 0
    fs = CreateObject("roFileSystem")
    if fs = invalid then return 0
    typeTag = "movie"
    if cKind = "series" then typeTag = "series"
    if cKind = "live" then typeTag = "live"

    catMap = countsMeta.counts[cKind]
    datPaths = []
    for each cid in catMap
        if cid <> "" and cid <> "all" then
            p = PartitionCategoryPath(scopeKey, cKind, cid)
            if fs.Exists(p) then datPaths.Push(p)
        end if
    end for
    if datPaths.Count() = 0 then return 0

    PartitionRebuildSearchIdxForKind(scopeKey, typeTag)
    seenIds = CreateObject("roAssociativeArray") : seenIds.SetModeCaseSensitive()
    searchBuffers = CreateObject("roAssociativeArray") : searchBuffers.SetModeCaseSensitive()
    searchWritten = CreateObject("roAssociativeArray") : searchWritten.SetModeCaseSensitive()
    emptyCats = CreateObject("roAssociativeArray")
    emptyWritten = CreateObject("roAssociativeArray")
    buffered = 0
    totalIndexed = 0

    for each dp in datPaths
        raw = ReadAsciiFile(dp)
        if raw <> invalid and Len(raw) > 0 then
            for each ln in raw.Split(Chr(10))
                if ln <> "" then
                    parts = ln.Split("|")
                    if parts.Count() >= 6 then
                        rId = parts[0]
                        if rId <> "" and seenIds[rId] <> true then
                            seenIds[rId] = true
                            rTitle = parts[1]
                            rCat = DiskNormalizeCatId(parts[2], "0")
                            rPoster = parts[3]
                            rYear = ""
                            if parts.Count() >= 7 then rYear = parts[6]
                            normName = SearchNormalizeTitle(rTitle)
                            bKey = PartitionSearchBucketForNorm(normName)
                            idxLine = typeTag + "|" + rId + "|" + rCat + "|" + normName + "|" + rTitle + "|" + rPoster + "|" + rYear
                            if searchBuffers[bKey] = invalid then searchBuffers[bKey] = []
                            searchBuffers[bKey].Push(idxLine)
                            buffered = buffered + 1
                            totalIndexed = totalIndexed + 1
                            if buffered >= 600 then
                                PartitionFlushBuffers(scopeKey, cKind, emptyCats, emptyWritten, searchBuffers, searchWritten)
                                buffered = 0
                            end if
                        end if
                    end if
                end if
            end for
        end if
        raw = ""
    end for
    PartitionFlushBuffers(scopeKey, cKind, emptyCats, emptyWritten, searchBuffers, searchWritten)
    if totalIndexed > 0 then
        print "[SEARCH][INDEX_FROM_PARTITIONS] kind=" + cKind + " files=" + datPaths.Count().ToStr() + " rows=" + totalIndexed.ToStr()
    end if
    return totalIndexed
end function

function PartitionReadCategoryPage(scopeKey as string, kind as string, category as string, page as integer, pageSize as integer, adultMap as dynamic, hidden as dynamic, favoriteIds as dynamic) as dynamic
    cPath = PartitionCategoryPath(scopeKey, kind, category)
    fs = CreateObject("roFileSystem")
    if fs = invalid or not fs.Exists(cPath) then return invalid
    raw = ReadAsciiFile(cPath)
    if raw = invalid then return invalid
    size = pageSize
    if size < 1 or size > 50 then size = 15
    reqPage = page
    if reqPage < 0 then reqPage = 0
    skip = reqPage * size
    mediaType = "movie"
    if kind = "series" then mediaType = "series"
    if kind = "live" then mediaType = "live"

    result = {items: [], totalCount: 0, page: reqPage, favoriteIds: {}, residentCount: 0, resolvePath: "partition"}
    reqNormCat = DiskNormalizeCatId(category, "")
    leakedBlocked = 0
    lines = raw.Split(Chr(10))
    raw = ""
    for each ln in lines
        if ln <> "" then
            parts = ln.Split("|")
            if parts.Count() >= 6 then
                rId = parts[0]
                rTitle = parts[1]
                rCat = DiskNormalizeCatId(parts[2], "0")
                rPoster = parts[3]
                rExt = parts[4]
                rAdded = SafeToInt(parts[5], 0)
                rYear = ""
                if parts.Count() >= 7 then rYear = parts[6]
                rCatsCsv = rCat
                if parts.Count() >= 8 and parts[7] <> "" then rCatsCsv = parts[7]
                ' Validacao estrita por linha: impede qualquer vazamento de outra categoria
                rowCatMatches = (reqNormCat = "" or reqNormCat = "all" or DiskRowMatchesCategory([rId, rTitle, rCat, rPoster, rExt, rAdded, rCatsCsv], reqNormCat))
                if not rowCatMatches then
                    leakedBlocked = leakedBlocked + 1
                    print "[CATEGORY][LEAK_BLOCKED] source=partition kind=" + kind + " expected=" + reqNormCat + " got=" + rCat + " id=" + rId + " title=" + rTitle
                else
                    isAdult = false
                    if adultMap <> invalid and type(adultMap) = "roAssociativeArray" then
                        if adultMap[rCat] = true then isAdult = true
                    end if
                    if not isAdult and IsAdultCategoryText(rTitle) then isAdult = true
                    if not isAdult and not CategoryIsHidden(hidden, kind, rCat) then
                        if result.totalCount >= skip and result.items.Count() < size then
                            item = {
                                id: rId,
                                title: rTitle,
                                name: rTitle,
                                categoryId: rCat,
                                categoryIds: rCatsCsv.Split(","),
                                iconUrl: rPoster,
                                containerExtension: rExt,
                                addedTimestamp: rAdded,
                                year: rYear,
                                itemType: mediaType,
                                contentType: mediaType
                            }
                            if kind = "series" then
                                item.seriesId = SafeToInt(rId, 0)
                            else
                                item.streamId = SafeToInt(rId, 0)
                            end if
                            result.items.Push(item)
                            key = mediaType + ":" + rId
                            if type(favoriteIds) = "roAssociativeArray" then result.favoriteIds[key] = (favoriteIds[key] = true)
                        end if
                        result.totalCount = result.totalCount + 1
                    end if
                end if
            end if
        end if
    end for
    result.residentCount = result.items.Count()
    result.leakedBlocked = leakedBlocked
    print "[CATEGORY][PARTITION_AUDIT] kind=" + kind + " category=" + reqNormCat + " items=" + result.items.Count().ToStr() + " total=" + result.totalCount.ToStr() + " leakedBlocked=" + leakedBlocked.ToStr()
    if leakedBlocked > 0 and result.totalCount = 0 then
        if fs <> invalid and fs.Exists(cPath) then fs.Delete(cPath)
        print "[CATEGORY][PARTITION_INVALIDATED] kind=" + kind + " category=" + reqNormCat + " reason=all_rows_leaked"
        return invalid
    end if
    return result
end function

function PartitionSearchLetterIndex(request as object, normQuery as string, queryTokens as object, filter as string, reqPage as integer, pageSize as integer, favoriteMap as object, adultMaps as object, hidden as object) as dynamic
    scopeKey = SafeToString(request.scopeKey, "")
    if scopeKey = "" or normQuery = "" then return invalid
    countsMeta = PartitionReadCounts(scopeKey)
    hasMoviesIdx = (SafeToInt(countsMeta.syncedAt.movies, 0) > 0)
    hasSeriesIdx = (SafeToInt(countsMeta.syncedAt.series, 0) > 0)
    hasLiveIdx = (SafeToInt(countsMeta.syncedAt.live, 0) > 0)
    if not hasMoviesIdx and not hasSeriesIdx and not hasLiveIdx then return invalid

    clockFast = PerfStart()
    fs = CreateObject("roFileSystem")
    if fs = invalid then return invalid

    firstBucket = PartitionSearchBucketForNorm(normQuery)
    scanOrder = [firstBucket]
    if Len(normQuery) >= 2 then
        allBuckets = ["num","a","b","c","d","e","f","g","h","i","j","k","l","m","n","o","p","q","r","s","t","u","v","w","x","y","z"]
        for each b in allBuckets
            if b <> firstBucket then scanOrder.Push(b)
        end for
    end if

    groups = {live: [], movies: [], series: []}
    totals = {live: 0, movies: 0, series: 0}
    seedRows = {live: [], movies: [], series: []}
    seedCount = 0
    seedCapped = false
    seenIds = CreateObject("roAssociativeArray") : seenIds.SetModeCaseSensitive()
    filesRead = 0

    for each bucket in scanOrder
        sPath = PartitionSearchIdxPath(scopeKey, bucket)
        if fs.Exists(sPath) then
            raw = ReadAsciiFile(sPath)
            if raw <> invalid and Len(raw) > 0 then
                filesRead = filesRead + 1
                for each ln in raw.Split(Chr(10))
                    if ln <> "" then
                        ' type|id|catId|normName|title|poster|year
                        parts = ln.Split("|")
                        if parts.Count() >= 6 then
                            tTag = parts[0]
                            kindKey = "movies"
                            if tTag = "series" then kindKey = "series"
                            if tTag = "live" then kindKey = "live"
                            allowFilter = (filter = "all" or filter = tTag)
                            if allowFilter then
                                normName = parts[3]
                                if SearchMatchesNormalized(normName, normQuery, queryTokens) then
                                    rId = parts[1]
                                    rCat = parts[2]
                                    dedupKey = tTag + ":" + rId
                                    if seenIds[dedupKey] <> true then
                                        if not CategoryIsHidden(hidden, kindKey, rCat) then
                                            aMap = adultMaps[kindKey]
                                            isAd = false
                                            if aMap <> invalid and aMap[rCat] = true then isAd = true
                                            if not isAd and IsAdultCategoryText(parts[4]) then isAd = true
                                            if not isAd then
                                                seenIds[dedupKey] = true
                                                kPage = reqPage
                                                if filter = "all" and type(request.sourcePages) = "roAssociativeArray" then kPage = SafeToInt(request.sourcePages[kindKey], 0)
                                                if kPage < 0 then kPage = 0
                                                kSkip = kPage * pageSize
                                                builtItem = invalid
                                                if (totals[kindKey] >= kSkip and groups[kindKey].Count() < pageSize) or (filter = "all" and not seedCapped) then
                                                    rYear = ""
                                                    if parts.Count() >= 7 then rYear = parts[6]
                                                    builtItem = {
                                                        id: rId,
                                                        title: parts[4],
                                                        name: parts[4],
                                                        categoryId: rCat,
                                                        iconUrl: parts[5],
                                                        year: rYear,
                                                        itemType: tTag,
                                                        contentType: tTag
                                                    }
                                                    if tTag = "series" then builtItem.seriesId = SafeToInt(rId, 0) else builtItem.streamId = SafeToInt(rId, 0)
                                                end if
                                                if totals[kindKey] >= kSkip and groups[kindKey].Count() < pageSize and builtItem <> invalid then
                                                    groups[kindKey].Push(builtItem)
                                                end if
                                                if filter = "all" and not seedCapped and builtItem <> invalid then
                                                    if seedCount < 400 then
                                                        seedRows[kindKey].Push({norm: normName, item: builtItem})
                                                        seedCount = seedCount + 1
                                                    else
                                                        seedCapped = true
                                                    end if
                                                end if
                                                totals[kindKey] = totals[kindKey] + 1
                                            end if
                                        end if
                                    end if
                                end if
                            end if
                        end if
                    end if
                end for
            end if
        end if
    end for

    items = []
    grandTotal = totals.live + totals.movies + totals.series
    selectedTotal = grandTotal
    if filter = "live" then
        items = groups.live : selectedTotal = totals.live
    else if filter = "movie" then
        items = groups.movies : selectedTotal = totals.movies
    else if filter = "series" then
        items = groups.series : selectedTotal = totals.series
    else
        for each k in ["live", "movies", "series"]
            for each gIt in groups[k]
                items.Push(gIt)
            end for
        end for
    end if

    respFavs = {}
    for each outItem in items
        itKey = NormalizeMediaTypeKey(SafeToString(outItem.itemType, "live")) + ":" + SafeToString(outItem.id, "")
        respFavs[itKey] = (favoriteMap[itKey] = true)
    end for

    allComplete = (hasMoviesIdx and hasSeriesIdx)
    states = {live: "ready", movies: "ready", series: "ready"}
    if not hasMoviesIdx then states.movies = "indexing"
    if not hasSeriesIdx then states.series = "indexing"
    pendingKind = ""
    if not hasMoviesIdx then pendingKind = "movies" else if not hasSeriesIdx then pendingKind = "series"

    elapsedMs = clockFast.TotalMilliseconds()
    print "[SEARCH][PARTITION_IDX_MS] bucket=" + firstBucket + " files=" + filesRead.ToStr() + " live=" + totals.live.ToStr() + " movies=" + totals.movies.ToStr() + " series=" + totals.series.ToStr() + " ms=" + elapsedMs.ToStr()
    return {
        items: items,
        groups: groups,
        sourceTotals: totals,
        sourceStates: states,
        sourceResults: {},
        searchCursors: {},
        corruptSegments: {movies: [], series: []},
        liveGroupHints: [],
        hasContinuation: false,
        partial: false,
        allSourcesComplete: allComplete,
        indexPending: pendingKind,
        totalCount: selectedTotal,
        grandTotal: grandTotal,
        page: reqPage,
        favoriteIds: respFavs,
        residentCount: items.Count(),
        pendingNetwork: (pendingKind <> ""),
        searchProgressText: SafeToString(request.searchProgressText, ""),
        searchFailed: false,
        scanMode: "partition_idx",
        cacheSeed: {capped: (seedCapped or filter <> "all"), rows: seedRows},
        queryGeneration: SafeToInt(request.queryGeneration, 0)
    }
end function
