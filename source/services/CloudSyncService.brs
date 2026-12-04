' =============================================================================
' CloudSyncService.brs — Lógica pura de sincronização Firebase v2 (multiplataforma)
' Compatível com esquema wire do JessFlix Fire TV v1.2.13 (itemsJson / 30 itens / 60KB).
' ZERO acesso direto a roRegistrySection, roFileSystem ou roUrlTransfer (Render Thread Safe).
' =============================================================================

function CloudSyncProjectId() as string
    return "jessflix-sync-60d42"
end function

function CloudSyncApiKey() as string
    return "AIzaSyClu_cKtwrcPsnlKN7klrEpbe_lUKgXU9k"
end function

function CloudSyncDatabaseId() as string
    return "(default)"
end function

function CloudSyncMaxItems() as integer
    return 30
end function

function CloudSyncMaxJsonBytes() as integer
    return 60000
end function

function CloudSyncCrockfordAlphabet() as string
    return "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
end function

function CloudSyncSha256Hex(rawInput as string) as string
    digest = CreateObject("roEVPDigest")
    if digest = invalid then return ""
    if digest.Setup("sha256") <> 0 then return ""
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(rawInput)
    digest.Update(ba)
    return LCase(digest.Final())
end function

' Gera codigo de pareamento de 100 bits em Crockford Base32 (20 caracteres: XXXX-XXXX-XXXX-XXXX-XXXX)
function CloudSyncGeneratePairingCode(entropySeed = "" as string) as string
    seed = SafeToString(entropySeed, "")
    if seed = "" then
        dt = CreateObject("roDateTime")
        ts = CreateObject("roTimespan")
        seed = dt.AsSeconds().ToStr() + "|" + ts.TotalMilliseconds().ToStr()
    end if
    alphabet = CloudSyncCrockfordAlphabet()
    hA = CloudSyncSha256Hex("jf_pair_a|" + seed)
    hB = CloudSyncSha256Hex("jf_pair_b|" + hA + "|" + seed)
    hexPool = hA + hB
    if Len(hexPool) < 80 then return ""
    charsOut = ""
    for i = 0 to 19
        byteHex = Mid(hexPool, (i * 2) + 1, 2)
        hiNib = Instr(1, "0123456789abcdef", Mid(byteHex, 1, 1)) - 1
        loNib = Instr(1, "0123456789abcdef", Mid(byteHex, 2, 1)) - 1
        if hiNib < 0 then hiNib = 0
        if loNib < 0 then loNib = 0
        idx32 = ((hiNib * 16) + loNib) mod 32
        charsOut = charsOut + Mid(alphabet, idx32 + 1, 1)
    end for
    return CloudSyncFormatPairingCode(charsOut)
end function

function CloudSyncNormalizePairingCode(rawCode as string) as string
    if rawCode = invalid then return ""
    txt = UCase(rawCode.Trim())
    alphabet = CloudSyncCrockfordAlphabet()
    cleaned = ""
    for i = 1 to Len(txt)
        ch = Mid(txt, i, 1)
        if ch = "-" or ch = " " or ch = "_" or ch = "." then
            ' Ignora separadores visuais
        else
            if ch = "O" then ch = "0"
            if ch = "I" or ch = "L" then ch = "1"
            if Instr(1, alphabet, ch) = 0 then return ""
            cleaned = cleaned + ch
        end if
    end for
    if Len(cleaned) <> 20 then return ""
    return cleaned
end function

function CloudSyncFormatPairingCode(rawOrClean as string) as string
    cleaned = CloudSyncNormalizePairingCode(rawOrClean)
    if cleaned = "" then return ""
    return Mid(cleaned, 1, 4) + "-" + Mid(cleaned, 5, 4) + "-" + Mid(cleaned, 9, 4) + "-" + Mid(cleaned, 13, 4) + "-" + Mid(cleaned, 17, 4)
end function

function CloudSyncMaskPairingCode(rawCode as string) as string
    cleaned = CloudSyncNormalizePairingCode(rawCode)
    if cleaned = "" then return ""
    return Left(cleaned, 4) + "-••••-••••-••••-" + Right(cleaned, 4)
end function

' Deriva identidade deterministica Email/Senha no Firebase Auth sem enviar credenciais Xtream
function CloudSyncDeriveAuthIdentity(rawCode as string) as dynamic
    cleaned = CloudSyncNormalizePairingCode(rawCode)
    if cleaned = "" then return invalid
    hEmail = CloudSyncSha256Hex("jessflix_pair_email_v2|" + cleaned)
    hPass = CloudSyncSha256Hex("jessflix_pair_pass_v2|" + cleaned)
    if Len(hEmail) < 32 or Len(hPass) < 48 then return invalid
    return {
        cleanCode: cleaned,
        formattedCode: CloudSyncFormatPairingCode(cleaned),
        maskedCode: CloudSyncMaskPairingCode(cleaned),
        email: "sync-" + Left(hEmail, 24) + "@pair.jessflix.invalid",
        password: "Jf2!" + Left(hPass, 44),
        pairFingerprint: Left(hEmail, 12)
    }
end function

' Constroi hash SHA-256 opaco da conta (apenas scopeKey + profileId locais; zero URL/usuario/senha Xtream)
function CloudSyncBuildAccountHash(scopeKey as string, profileId = "default_profile" as string) as string
    sClean = LCase(SafeToString(scopeKey, "unconfigured_scope").Trim())
    pClean = LCase(SafeToString(profileId, "default_profile").Trim())
    if sClean = "" then sClean = "unconfigured_scope"
    if pClean = "" then pClean = "default_profile"
    return CloudSyncSha256Hex("jessflix_sync_v2|" + sClean + "|" + pClean)
end function

function CloudSyncResolveTimestampMs(entry as dynamic) as double
    if entry = invalid or type(entry) <> "roAssociativeArray" then return 0.0#
    msVal = SafeToLongMs(entry.updatedAtMs, 0.0#)
    if msVal > 0.0# then return msVal
    secVal = SafeToInt(entry.updatedAt, 0)
    if secVal > 0 then return cdbl(secVal) * 1000.0#
    msTime = SafeToLongMs(entry["time"], 0.0#)
    return msTime
end function

function CloudSyncExtractSafeCoverUrl(rawCover as dynamic) as string
    u = SafeToString(rawCover, "").Trim()
    if u = "" then return ""
    lu = LCase(u)
    if Left(lu, 7) <> "http://" and Left(lu, 8) <> "https://" then return ""
    cleanU = SanitizeUrl(u)
    if cleanU <> u then return ""
    return cleanU
end function

function CloudSyncCloneProgressEntry(src as object) as object
    copyObj = {}
    if src = invalid or type(src) <> "roAssociativeArray" then return copyObj
    for each k in src
        copyObj[k] = src[k]
    end for
    return copyObj
end function

' Serializa lista local em JSON compativel com Fire TV v1.2.13 (max 30 itens, max 60KB)
function CloudSyncBuildWirePayload(progressList as dynamic, manualResets = invalid as dynamic) as string
    mergedInput = []
    seenKeys = {}
    if progressList <> invalid and type(progressList) = "roArray" then
        for each entry in progressList
            if type(entry) = "roAssociativeArray" then
                canonKey = BuildCanonicalProgressKey(entry)
                if canonKey <> "" and not seenKeys.DoesExist(canonKey) then
                    seenKeys[canonKey] = true
                    mergedInput.Push(entry)
                end if
            end if
        end for
    end if

    ' Garante que resets manuais recentes sem item no carrossel ainda propaguem para nuvem
    if manualResets <> invalid and type(manualResets) = "roAssociativeArray" then
        for each resetKey in manualResets
            if not seenKeys.DoesExist(resetKey) then
                resetRec = manualResets[resetKey]
                if type(resetRec) = "roAssociativeArray" then
                    resetTs = SafeToLongMs(resetRec.manualResetAt, SafeToLongMs(resetRec.resetAtMs, 0.0#))
                    if resetTs > 0.0# then
                        stub = {
                            id: SafeToString(resetRec.id, ""),
                            seriesId: SafeToString(resetRec.seriesId, ""),
                            episodeId: SafeToString(resetRec.episodeId, SafeToString(resetRec.id, "")),
                            resumeEpisodeId: SafeToString(resetRec.episodeId, SafeToString(resetRec.id, "")),
                            itemType: SafeToString(resetRec.itemType, "movie"),
                            contentType: SafeToString(resetRec.itemType, "movie"),
                            title: SafeToString(resetRec.title, "Título"),
                            subtitle: SafeToString(resetRec.subtitle, ""),
                            categoryId: SafeToString(resetRec.categoryId, ""),
                            seasonNumber: SafeToInt(resetRec.seasonNumber, 1),
                            episodeNum: SafeToInt(resetRec.episodeNum, 1),
                            positionSecs: 0,
                            durationSecs: SafeToInt(resetRec.durationSecs, 0),
                            completed: false,
                            updatedAtMs: resetTs,
                            manualResetAt: resetTs
                        }
                        if stub.id <> "" or stub.seriesId <> "" then
                            seenKeys[resetKey] = true
                            mergedInput.Push(stub)
                        end if
                    end if
                end if
            end if
        end for
    end if

    ' Ordena por updatedAtMs decrescente antes de limitar a 30 itens
    nItems = mergedInput.Count()
    for i = 0 to nItems - 2
        for j = i + 1 to nItems - 1
            tI = CloudSyncResolveTimestampMs(mergedInput[i])
            tJ = CloudSyncResolveTimestampMs(mergedInput[j])
            if tJ > tI then
                tmpIt = mergedInput[i]
                mergedInput[i] = mergedInput[j]
                mergedInput[j] = tmpIt
            end if
        end for
    end for

    wireRows = []
    maxItems = CloudSyncMaxItems()
    maxBytes = CloudSyncMaxJsonBytes()
    for each entry in mergedInput
        if wireRows.Count() >= maxItems then exit for
        normType = NormalizeMediaTypeKey(SafeToString(entry.itemType, SafeToString(entry.contentType, "movie")))
        if normType = "live" then
            ' Canais ao vivo nao sincronizam progresso
        else
            wireType = "movie"
            if normType = "series" then wireType = "series"
            epId = SafeToString(entry.resumeEpisodeId, SafeToString(entry.episodeId, SafeToString(entry.id, "")))
            sId = SafeToString(entry.seriesId, SafeToString(entry.id, ""))
            streamTxt = SafeToString(entry.id, epId)
            if wireType = "series" and epId <> "" then streamTxt = epId
            posSecs = SafeToInt(entry.positionSecs, 0)
            durSecs = SafeToInt(entry.durationSecs, 0)
            tsMs = CloudSyncResolveTimestampMs(entry)
            resetMs = SafeToLongMs(entry.manualResetAt, 0.0#)
            isComp = (entry.completed = true) or IsPlaybackCompleted(posSecs, durSecs)

            wireRow = {}
            wireRow["streamId"] = SafeToInt(streamTxt, 0)
            if SafeToInt(streamTxt, 0) <= 0 then wireRow["streamId"] = streamTxt
            wireRow["seriesId"] = sId
            wireRow["type"] = wireType
            wireRow["title"] = SafeToString(entry.title, "Título")
            wireRow["subtitle"] = SafeToString(entry.subtitle, "")
            wireRow["coverUrl"] = CloudSyncExtractSafeCoverUrl(entry.iconUrl)
            wireRow["pos"] = posSecs
            wireRow["dur"] = durSecs
            wireRow["time"] = SafeToInt(Int(tsMs / 1000.0#), 0)
            wireRow["timeMs"] = tsMs
            wireRow["containerExtension"] = SafeToString(entry.containerExtension, "mp4")
            wireRow["categoryId"] = SafeToString(entry.categoryId, "")
            wireRow["seasonNumber"] = SafeToInt(entry.seasonNumber, 1)
            wireRow["episodeNum"] = SafeToInt(entry.episodeNum, SafeToInt(entry.episodeNumber, 1))
            wireRow["manualResetAt"] = resetMs
            wireRow["completed"] = isComp
            if entry.isNextEpisodeReady = true then wireRow["isNextEpisodeReady"] = true
            if SafeToString(entry.lastCompletedEpisodeId, "") <> "" then wireRow["lastCompletedEpisodeId"] = SafeToString(entry.lastCompletedEpisodeId, "")

            wireRows.Push(wireRow)
        end if
    end for

    encoded = FormatJson(wireRows)
    if encoded = invalid then return "[]"
    while Len(encoded) > maxBytes and wireRows.Count() > 0
        wireRows.Pop()
        encoded = FormatJson(wireRows)
        if encoded = invalid then return "[]"
    end while
    return encoded
end function

' Converte itemsJson do Firestore (Fire TV v1.2.13) em itens normalizados do Roku
function CloudSyncParseWirePayload(itemsJson as string, scopeKey as string) as object
    outList = []
    if itemsJson = invalid or itemsJson.Trim() = "" then return outList
    parsed = ParseJson(itemsJson)
    if parsed = invalid or type(parsed) <> "roArray" then return outList

    for each wireItem in parsed
        if type(wireItem) = "roAssociativeArray" then
            rawType = LCase(SafeToString(wireItem["type"], "movie"))
            normType = "movie"
            if rawType = "series" or rawType = "episode" then normType = "series"
            rawStream = SafeToString(wireItem["streamId"], "")
            rawSeries = SafeToString(wireItem["seriesId"], "")
            if normType = "series" and rawSeries = "" then rawSeries = rawStream
            if rawStream <> "" or rawSeries <> "" then
                posSecs = SafeToInt(wireItem["pos"], 0)
                if posSecs < 0 then posSecs = 0
                durSecs = SafeToInt(wireItem["dur"], 0)
                if durSecs < 0 then durSecs = 0
                timeMs = SafeToLongMs(wireItem["timeMs"], 0.0#)
                if timeMs <= 0.0# then
                    rawT = SafeToLongMs(wireItem["time"], 0.0#)
                    if rawT > 100000000000.0# then
                        timeMs = rawT
                    else if rawT > 0.0# then
                        timeMs = rawT * 1000.0#
                    end if
                end if
                resetMs = SafeToLongMs(wireItem["manualResetAt"], 0.0#)
                sNum = SafeToInt(wireItem["seasonNumber"], 1)
                eNum = SafeToInt(wireItem["episodeNum"], 1)
                epId = rawStream
                if normType = "series" and epId = "" then epId = rawSeries
                canonId = rawStream
                if normType = "series" and rawSeries <> "" then canonId = rawSeries
                isDone = (wireItem["completed"] = true) or IsPlaybackCompleted(posSecs, durSecs)
                if resetMs > 0.0# and posSecs = 0 then isDone = false
                ratio = 0.0
                if isDone then
                    ratio = 1.0
                else if durSecs > 0 then
                    ratio = posSecs / durSecs
                    if ratio > 1.0 then ratio = 1.0
                end if
                subText = SafeToString(wireItem["subtitle"], "")
                badgeText = "FILME"
                if normType = "series" then badgeText = "T" + sNum.ToStr() + ":E" + eNum.ToStr()
                isNextReady = (wireItem["isNextEpisodeReady"] = true) or (normType = "series" and posSecs = 0 and resetMs <= 0.0# and not isDone)

                rokuItem = {
                    version: 1,
                    id: canonId,
                    seriesId: rawSeries,
                    episodeId: epId,
                    resumeEpisodeId: epId,
                    seasonNumber: sNum,
                    episodeNumber: eNum,
                    episodeNum: eNum,
                    categoryId: SafeToString(wireItem["categoryId"], ""),
                    episode: {
                        id: epId,
                        seasonNumber: sNum,
                        episodeNum: eNum,
                        title: subText,
                        containerExtension: SafeToString(wireItem["containerExtension"], "mp4")
                    },
                    itemType: normType,
                    contentType: normType,
                    title: SafeToString(wireItem["title"], "Título"),
                    subtitle: subText,
                    iconUrl: CloudSyncExtractSafeCoverUrl(wireItem["coverUrl"]),
                    containerExtension: SafeToString(wireItem["containerExtension"], "mp4"),
                    streamFormat: "",
                    streamUrl: "",
                    positionSecs: posSecs,
                    durationSecs: durSecs,
                    progressRatio: ratio,
                    completed: isDone,
                    badge: badgeText,
                    isProgress: (resetMs <= 0.0# or posSecs >= 10 or isNextReady),
                    isNextEpisodeReady: isNextReady,
                    lastCompletedEpisodeId: SafeToString(wireItem["lastCompletedEpisodeId"], ""),
                    scopeKey: scopeKey,
                    syncSource: "cloud",
                    updatedAt: SafeToInt(Int(timeMs / 1000.0#), 0),
                    updatedAtMs: timeMs,
                    manualResetAt: resetMs
                }
                outList.Push(rokuItem)
            end if
        end if
    end for
    return outList
end function

function CloudSyncPickWinnerBetween(localEntry as dynamic, remoteEntry as dynamic, manualResetRecordMs = 0.0# as double) as object
    localReset = 0.0#
    if localEntry <> invalid then localReset = SafeToLongMs(localEntry.manualResetAt, 0.0#)
    if manualResetRecordMs > localReset then localReset = manualResetRecordMs
    remoteReset = 0.0#
    if remoteEntry <> invalid then remoteReset = SafeToLongMs(remoteEntry.manualResetAt, 0.0#)
    maxResetMs = localReset
    if remoteReset > maxResetMs then maxResetMs = remoteReset

    localTs = CloudSyncResolveTimestampMs(localEntry)
    remoteTs = CloudSyncResolveTimestampMs(remoteEntry)

    ' Se houver reset manual mais recente (ou igual com tolerance 0) que o progresso do outro lado, reset vence
    if maxResetMs > 0.0# then
        localPlayedAfterReset = (localEntry <> invalid and (SafeToInt(localEntry.positionSecs, 0) > 0 or localEntry.isNextEpisodeReady = true) and localTs > maxResetMs + 1000.0#)
        remotePlayedAfterReset = (remoteEntry <> invalid and (SafeToInt(remoteEntry.positionSecs, 0) > 0 or remoteEntry.isNextEpisodeReady = true) and remoteTs > maxResetMs + 1000.0#)
        if not localPlayedAfterReset and not remotePlayedAfterReset then
            template = remoteEntry
            fromCloud = true
            if localEntry <> invalid and localReset >= remoteReset then
                template = localEntry
                fromCloud = false
            end if
            resetOut = CloudSyncCloneProgressEntry(template)
            resetOut.positionSecs = 0
            resetOut.progressRatio = 0.0
            resetOut.completed = false
            resetOut.isProgress = false
            resetOut.isNextEpisodeReady = false
            resetOut.manualResetAt = maxResetMs
            resetOut.updatedAtMs = maxResetMs
            if fromCloud then resetOut.syncSource = "cloud"
            return {
                winner: resetOut,
                choseCloud: fromCloud,
                needsRemotePush: (remoteEntry = invalid or remoteReset < maxResetMs or SafeToInt(remoteEntry.positionSecs, 0) > 0)
            }
        end if
    end if

    if localEntry = invalid then
        cEntry = CloudSyncCloneProgressEntry(remoteEntry)
        cEntry.syncSource = "cloud"
        return {winner: cEntry, choseCloud: true, needsRemotePush: false}
    end if
    if remoteEntry = invalid then
        return {winner: CloudSyncCloneProgressEntry(localEntry), choseCloud: false, needsRemotePush: true}
    end if

    ' Comparacao de avanco (mais avancado vence; manualResetAt ja tratado acima)
    normType = NormalizeMediaTypeKey(SafeToString(localEntry.itemType, SafeToString(remoteEntry.itemType, "movie")))
    localWins = true
    tie = false

    if normType = "series" then
        lSeason = SafeToInt(localEntry.seasonNumber, 1)
        rSeason = SafeToInt(remoteEntry.seasonNumber, 1)
        lEpNum = SafeToInt(localEntry.episodeNum, SafeToInt(localEntry.episodeNumber, 1))
        rEpNum = SafeToInt(remoteEntry.episodeNum, SafeToInt(remoteEntry.episodeNumber, 1))
        if lSeason <> rSeason then
            localWins = (lSeason > rSeason)
        else if lEpNum <> rEpNum then
            localWins = (lEpNum > rEpNum)
        else
            lComp = 0
            if localEntry.completed = true or IsPlaybackCompleted(SafeToInt(localEntry.positionSecs, 0), SafeToInt(localEntry.durationSecs, 0)) then lComp = 1
            rComp = 0
            if remoteEntry.completed = true or IsPlaybackCompleted(SafeToInt(remoteEntry.positionSecs, 0), SafeToInt(remoteEntry.durationSecs, 0)) then rComp = 1
            if lComp <> rComp then
                localWins = (lComp > rComp)
            else
                lPos = SafeToInt(localEntry.positionSecs, 0)
                rPos = SafeToInt(remoteEntry.positionSecs, 0)
                if lPos <> rPos then
                    localWins = (lPos > rPos)
                else
                    tie = true
                    localWins = (localTs >= remoteTs)
                end if
            end if
        end if
    else
        lComp = 0
        if localEntry.completed = true or IsPlaybackCompleted(SafeToInt(localEntry.positionSecs, 0), SafeToInt(localEntry.durationSecs, 0)) then lComp = 1
        rComp = 0
        if remoteEntry.completed = true or IsPlaybackCompleted(SafeToInt(remoteEntry.positionSecs, 0), SafeToInt(remoteEntry.durationSecs, 0)) then rComp = 1
        if lComp <> rComp then
            localWins = (lComp > rComp)
        else
            lPos = SafeToInt(localEntry.positionSecs, 0)
            rPos = SafeToInt(remoteEntry.positionSecs, 0)
            if lPos <> rPos then
                localWins = (lPos > rPos)
            else
                tie = true
                localWins = (localTs >= remoteTs)
            end if
        end if
    end if

    winnerObj = invalid
    choseCloud = false
    needsPush = false
    if localWins then
        winnerObj = CloudSyncCloneProgressEntry(localEntry)
        choseCloud = false
        if not tie then
            needsPush = true
        else if remoteTs < localTs then
            needsPush = true
        end if
    else
        winnerObj = CloudSyncCloneProgressEntry(remoteEntry)
        winnerObj.syncSource = "cloud"
        choseCloud = true
        needsPush = false
    end if

    ' Preserva mapa de episodios assistidos de ambos os lados em series
    if normType = "series" then
        mergedStates = {}
        for each side in [remoteEntry, localEntry]
            if side <> invalid and side.episodeStates <> invalid and type(side.episodeStates) = "roAssociativeArray" then
                for each eKey in side.episodeStates
                    st = side.episodeStates[eKey]
                    if type(st) = "roAssociativeArray" then
                        existingSt = mergedStates[eKey]
                        if existingSt = invalid then
                            mergedStates[eKey] = st
                        else
                            if st.completed = true or SafeToInt(st.positionSecs, 0) > SafeToInt(existingSt.positionSecs, 0) then
                                mergedStates[eKey] = st
                            end if
                        end if
                    end if
                end for
            end if
        end for
        if mergedStates.Count() > 0 then winnerObj.episodeStates = mergedStates
    end if

    return {winner: winnerObj, choseCloud: choseCloud, needsRemotePush: needsPush}
end function

' Mescla listas local e remota com tie-breaker deterministico e resets manuais
function CloudSyncMergeProgressLists(localList as dynamic, remoteList as dynamic, manualResets = invalid as dynamic) as object
    localByKey = {}
    remoteByKey = {}
    allKeys = {}

    if localList <> invalid and type(localList) = "roArray" then
        for each lIt in localList
            if type(lIt) = "roAssociativeArray" then
                ck = BuildCanonicalProgressKey(lIt)
                if ck <> "" and not localByKey.DoesExist(ck) then
                    localByKey[ck] = lIt
                    allKeys[ck] = true
                end if
            end if
        end for
    end if

    if remoteList <> invalid and type(remoteList) = "roArray" then
        for each rIt in remoteList
            if type(rIt) = "roAssociativeArray" then
                ck = BuildCanonicalProgressKey(rIt)
                if ck <> "" and not remoteByKey.DoesExist(ck) then
                    remoteByKey[ck] = rIt
                    allKeys[ck] = true
                end if
            end if
        end for
    end if

    if manualResets <> invalid and type(manualResets) = "roAssociativeArray" then
        for each rk in manualResets
            if not allKeys.DoesExist(rk) then
                resetRec = manualResets[rk]
                if type(resetRec) = "roAssociativeArray" then allKeys[rk] = true
            end if
        end for
    end if

    merged = []
    localChanged = false
    remoteNeedsPush = false
    effectiveResets = {}

    for each k in allKeys
        lEntry = localByKey[k]
        rEntry = remoteByKey[k]
        mResetMs = 0.0#
        if manualResets <> invalid and type(manualResets) = "roAssociativeArray" and manualResets.DoesExist(k) then
            rRec = manualResets[k]
            if type(rRec) = "roAssociativeArray" then
                mResetMs = SafeToLongMs(rRec.manualResetAt, SafeToLongMs(rRec.resetAtMs, 0.0#))
            end if
        end if

        if lEntry <> invalid or rEntry <> invalid then
            decision = CloudSyncPickWinnerBetween(lEntry, rEntry, mResetMs)
            w = decision.winner
            if w <> invalid then
                if decision.choseCloud then localChanged = true
                if decision.needsRemotePush then remoteNeedsPush = true
                wReset = SafeToLongMs(w.manualResetAt, 0.0#)
                if wReset > 0.0# and SafeToInt(w.positionSecs, 0) = 0 and w.isNextEpisodeReady <> true then
                    effectiveResets[k] = {
                        canonKey: k,
                        id: SafeToString(w.id, ""),
                        seriesId: SafeToString(w.seriesId, ""),
                        episodeId: SafeToString(w.episodeId, ""),
                        itemType: SafeToString(w.itemType, "movie"),
                        title: SafeToString(w.title, ""),
                        seasonNumber: SafeToInt(w.seasonNumber, 1),
                        episodeNum: SafeToInt(w.episodeNum, 1),
                        durationSecs: SafeToInt(w.durationSecs, 0),
                        manualResetAt: wReset
                    }
                end if
                merged.Push(w)
            end if
        else if mResetMs > 0.0# and manualResets <> invalid then
            effectiveResets[k] = manualResets[k]
            remoteNeedsPush = true
        end if
    end for

    ' Ordena lista unificada pelo timestamp mais recente (max 30)
    for i = 0 to merged.Count() - 2
        for j = i + 1 to merged.Count() - 1
            if CloudSyncResolveTimestampMs(merged[j]) > CloudSyncResolveTimestampMs(merged[i]) then
                tmpM = merged[i]
                merged[i] = merged[j]
                merged[j] = tmpM
            end if
        end for
    end for

    bounded = []
    maxItems = CloudSyncMaxItems()
    for each mItem in merged
        if bounded.Count() >= maxItems then exit for
        bounded.Push(mItem)
    end for

    boundedResets = {}
    resetKeys = []
    cutoffMs = 0.0#
    dtCutoff = CreateObject("roDateTime")
    if dtCutoff <> invalid then
        cutoffSec = dtCutoff.AsSeconds() - (90 * 86400)
        if cutoffSec > 0 then cutoffMs = cdbl(cutoffSec) * 1000.0#
    end if
    for each rk in effectiveResets
        rObj = effectiveResets[rk]
        if type(rObj) = "roAssociativeArray" then
            rTs = SafeToLongMs(rObj.manualResetAt, SafeToLongMs(rObj.resetAtMs, 0.0#))
            if rTs > 0.0# and (cutoffMs <= 0.0# or rTs >= cutoffMs) then
                resetKeys.Push({key: rk, ts: rTs, obj: rObj})
            end if
        end if
    end for
    for i = 0 to resetKeys.Count() - 2
        for j = i + 1 to resetKeys.Count() - 1
            if resetKeys[j].ts > resetKeys[i].ts then
                tmpR = resetKeys[i]
                resetKeys[i] = resetKeys[j]
                resetKeys[j] = tmpR
            end if
        end for
    end for
    maxResets = CloudSyncMaxItems()
    for rIdx = 0 to resetKeys.Count() - 1
        if rIdx >= maxResets then exit for
        boundedResets[resetKeys[rIdx].key] = resetKeys[rIdx].obj
    end for

    return {
        merged: bounded,
        localChanged: localChanged,
        remoteNeedsPush: remoteNeedsPush,
        effectiveManualResets: boundedResets
    }
end function

' Serializa documento Firestore REST v2 respeitando firestore.rules.v2.proposed
function CloudSyncEncodeFirestoreDoc(uid as string, itemsJson as string, updatedAtMs as double) as string
    safeItems = itemsJson
    if safeItems = invalid or Len(safeItems) < 2 then safeItems = "[]"
    doc = {
        fields: {
            schemaVersion: { integerValue: "2" },
            updatedAtMs: { integerValue: FormatLongMsString(updatedAtMs) },
            lastUid: { stringValue: SafeToString(uid, "") },
            devicePlatform: { stringValue: "roku" },
            itemsJson: { stringValue: safeItems }
        }
    }
    return FormatJson(doc)
end function

function CloudSyncDecodeFirestoreDoc(bodyText as string) as object
    out = {exists: false, schemaVersion: 0, updatedAtMs: 0.0#, lastUid: "", devicePlatform: "", itemsJson: "[]"}
    if bodyText = invalid or bodyText.Trim() = "" then return out
    parsed = ParseJson(bodyText)
    if parsed = invalid or type(parsed) <> "roAssociativeArray" then return out
    f = parsed.fields
    if f = invalid or type(f) <> "roAssociativeArray" then return out
    out.exists = true
    if f.schemaVersion <> invalid and type(f.schemaVersion) = "roAssociativeArray" then
        out.schemaVersion = SafeToInt(f.schemaVersion.integerValue, 0)
    end if
    if f.updatedAtMs <> invalid and type(f.updatedAtMs) = "roAssociativeArray" then
        out.updatedAtMs = SafeToLongMs(f.updatedAtMs.integerValue, 0.0#)
    end if
    if f.lastUid <> invalid and type(f.lastUid) = "roAssociativeArray" then
        out.lastUid = SafeToString(f.lastUid.stringValue, "")
    end if
    if f.devicePlatform <> invalid and type(f.devicePlatform) = "roAssociativeArray" then
        out.devicePlatform = SafeToString(f.devicePlatform.stringValue, "")
    end if
    if f.itemsJson <> invalid and type(f.itemsJson) = "roAssociativeArray" then
        out.itemsJson = SafeToString(f.itemsJson.stringValue, "[]")
    end if
    return out
end function

' Constroi resumo seguro para UI/Diagnostico (NUNCA contem tokens, e-mail, senha ou codigo bruto)
function CloudSyncBuildSafeStatusSummary(cfg as dynamic, pendingCount = 0 as integer) as object
    summary = {
        enabled: false,
        isPaired: false,
        maskedCode: "",
        lastSyncAtMs: 0.0#,
        lastSyncStatus: "unconfigured",
        lastErrorMessage: "",
        pendingCount: pendingCount
    }
    if cfg = invalid or type(cfg) <> "roAssociativeArray" then return summary
    summary.enabled = (cfg.enabled = true)
    summary.maskedCode = SafeToString(cfg.maskedCode, "")
    if summary.maskedCode = "" and SafeToString(cfg.pairingCode, "") <> "" then
        summary.maskedCode = CloudSyncMaskPairingCode(cfg.pairingCode)
    end if
    summary.isPaired = (summary.enabled and SafeToString(cfg.uid, "") <> "" and summary.maskedCode <> "")
    summary.lastSyncAtMs = SafeToLongMs(cfg.lastSyncAtMs, 0.0#)
    summary.lastSyncStatus = SafeToString(cfg.lastSyncStatus, "idle")
    summary.lastErrorMessage = SafeToString(cfg.lastErrorMessage, "")
    return summary
end function
