' =============================================================================
' CloudSyncTask.brs — Task em Background para Firebase Auth v2 + Firestore REST
' Opera integralmente fora da Render Thread. Nunca registra tokens ou credenciais.
' =============================================================================

sub init()
    m.top.functionName = "executeCloudSyncOperation"
end sub

sub executeCloudSyncOperation()
    req = m.top.request
    if req = invalid or type(req) <> "roAssociativeArray" then return

    op = SafeToString(req.op, "sync_now")
    reqToken = SafeToInt(req.requestToken, 0)
    scopeKey = SafeToString(req.scopeKey, "unconfigured_scope")
    profileId = SafeToString(req.profileId, "default_profile")
    forceSync = (req.force = true)
    print "[CLOUD_SYNC][START] op=" + op + " token=" + reqToken.ToStr()

    if m.top.cancelRequested = true then
        m.top.response = {requestToken: reqToken, op: op, isSuccess: false, cancelled: true, scopeKey: scopeKey}
        return
    end if

    if op = "unpair" then
        ClearCloudSyncConfig()
        SaveCloudSyncPendingQueue(scopeKey, [])
        m.top.response = {
            requestToken: reqToken,
            op: op,
            isSuccess: true,
            scopeKey: scopeKey,
            cloudSyncState: CloudSyncBuildSafeStatusSummary(LoadCloudSyncConfig(), 0)
        }
        print "[CLOUD_SYNC][END] op=unpair status=ok"
        return
    end if

    cfg = LoadCloudSyncConfig()
    dtNow = CreateObject("roDateTime")
    nowMs = cdbl(dtNow.AsSeconds()) * 1000.0#
    pairingDisplayOut = ""

    if op = "pair_create" then
        devInfo = CreateObject("roDeviceInfo")
        randSeed = devInfo.GetRandomUUID() + "|" + dtNow.AsSeconds().ToStr() + "|" + CreateObject("roTimespan").TotalMilliseconds().ToStr()
        newCode = CloudSyncGeneratePairingCode(randSeed)
        identity = CloudSyncDeriveAuthIdentity(newCode)
        if identity = invalid then
            m.top.response = cloudSyncErrorResult(reqToken, op, scopeKey, cfg, "pair_error", "Falha ao gerar código de pareamento.")
            return
        end if
        authRes = cloudSyncAuthRequest("signUp", identity.email, identity.password)
        if not authRes.ok and authRes.errorCode = "EMAIL_EXISTS" then
            authRes = cloudSyncAuthRequest("signInWithPassword", identity.email, identity.password)
        end if
        if not authRes.ok then
            cfg.enabled = false
            cfg.lastSyncStatus = "error"
            cfg.lastErrorMessage = authRes.message
            SaveCloudSyncConfig(cfg)
            m.top.response = cloudSyncErrorResult(reqToken, op, scopeKey, cfg, authRes.code, authRes.message)
            return
        end if
        cfg.enabled = true
        cfg.pairingCode = identity.cleanCode
        cfg.maskedCode = identity.maskedCode
        cfg.uid = authRes.uid
        cfg.idToken = authRes.idToken
        cfg.refreshToken = authRes.refreshToken
        cfg.tokenExpiresAtMs = nowMs + (cdbl(authRes.expiresInSecs) * 1000.0#)
        cfg.lastSyncStatus = "ok"
        cfg.lastErrorMessage = ""
        SaveCloudSyncConfig(cfg)
        pairingDisplayOut = identity.formattedCode
    else if op = "pair_join" then
        rawEntered = SafeToString(req.pairingCode, "")
        identity = CloudSyncDeriveAuthIdentity(rawEntered)
        if identity = invalid then
            m.top.response = cloudSyncErrorResult(reqToken, op, scopeKey, cfg, "invalid_code", "Código inválido. Digite os 20 caracteres do código de pareamento.")
            return
        end if
        authRes = cloudSyncAuthRequest("signInWithPassword", identity.email, identity.password)
        if not authRes.ok then
            cfg.lastErrorMessage = authRes.message
            m.top.response = cloudSyncErrorResult(reqToken, op, scopeKey, cfg, authRes.code, authRes.message)
            return
        end if
        cfg.enabled = true
        cfg.pairingCode = identity.cleanCode
        cfg.maskedCode = identity.maskedCode
        cfg.uid = authRes.uid
        cfg.idToken = authRes.idToken
        cfg.refreshToken = authRes.refreshToken
        cfg.tokenExpiresAtMs = nowMs + (cdbl(authRes.expiresInSecs) * 1000.0#)
        cfg.lastSyncStatus = "ok"
        cfg.lastErrorMessage = ""
        SaveCloudSyncConfig(cfg)
    else
        if cfg.enabled <> true or SafeToString(cfg.uid, "") = "" then
            m.top.response = cloudSyncErrorResult(reqToken, op, scopeKey, cfg, "not_paired", "Sincronização em nuvem não configurada neste aparelho.")
            return
        end if
    end if

    pendingQueue = LoadCloudSyncPendingQueue(scopeKey)
    if not forceSync and op = "sync_push" then
        if (nowMs - cfg.lastPushAtMs) < 25000.0# and cfg.lastPushAtMs > 0.0# then
            m.top.response = {
                requestToken: reqToken,
                op: op,
                isSuccess: true,
                throttled: true,
                scopeKey: scopeKey,
                cloudSyncState: CloudSyncBuildSafeStatusSummary(cfg, pendingQueue.Count())
            }
            return
        end if
    else if not forceSync and op = "sync_now" and pendingQueue.Count() = 0 then
        if (nowMs - cfg.lastSyncAtMs) < 4000.0# and cfg.lastSyncAtMs > 0.0# then
            m.top.response = {
                requestToken: reqToken,
                op: op,
                isSuccess: true,
                throttled: true,
                scopeKey: scopeKey,
                cloudSyncState: CloudSyncBuildSafeStatusSummary(cfg, pendingQueue.Count())
            }
            return
        end if
    end if

    tokenCheck = cloudSyncEnsureValidToken(cfg, nowMs)
    if not tokenCheck.ok then
        cfg.lastSyncStatus = tokenCheck.code
        cfg.lastErrorMessage = tokenCheck.message
        SaveCloudSyncConfig(cfg)
        m.top.response = cloudSyncErrorResult(reqToken, op, scopeKey, cfg, tokenCheck.code, tokenCheck.message)
        return
    end if
    cfg = tokenCheck.cfg

    accountHash = CloudSyncBuildAccountHash(scopeKey, profileId)
    docPathUrl = "https://firestore.googleapis.com/v1/projects/" + CloudSyncProjectId() + "/databases/" + CloudSyncDatabaseId() + "/documents/sync_users/" + cfg.uid + "/accounts/" + accountHash

    getRes = cloudSyncHttpRequest("GET", docPathUrl, "", cfg.idToken, 10000)
    if getRes.cancelled then
        m.top.response = {requestToken: reqToken, op: op, isSuccess: false, cancelled: true, scopeKey: scopeKey}
        return
    end if

    remoteExists = false
    remoteList = []
    if getRes.ok then
        remoteExists = true
        decoded = CloudSyncDecodeFirestoreDoc(getRes.body)
        if decoded.exists then
            remoteList = CloudSyncParseWirePayload(decoded.itemsJson, scopeKey)
        end if
    else if getRes.httpCode <> 404 then
        errMeta = cloudSyncClassifyHttpError(getRes.httpCode, getRes.body, "firestore_get")
        cfg.lastSyncStatus = errMeta.code
        cfg.lastErrorMessage = errMeta.message
        SaveCloudSyncConfig(cfg)
        m.top.response = cloudSyncErrorResult(reqToken, op, scopeKey, cfg, errMeta.code, errMeta.message)
        return
    end if

    localList = LoadContinueWatchingList(scopeKey)
    manualResets = LoadManualResetsMap(scopeKey)
    mergeOut = CloudSyncMergeProgressLists(localList, remoteList, manualResets)

    pushedRemote = false
    shouldPush = mergeOut.remoteNeedsPush or (not remoteExists and (mergeOut.merged.Count() > 0 or pendingQueue.Count() > 0 or op = "pair_create")) or (pendingQueue.Count() > 0 and not mergeOut.localChanged)
    if shouldPush then
        itemsJsonText = CloudSyncBuildWirePayload(mergeOut.merged, mergeOut.effectiveManualResets)
        patchBody = CloudSyncEncodeFirestoreDoc(cfg.uid, itemsJsonText, nowMs)
        patchRes = cloudSyncHttpRequest("PATCH", docPathUrl, patchBody, cfg.idToken, 10000)
        if patchRes.cancelled then
            m.top.response = {requestToken: reqToken, op: op, isSuccess: false, cancelled: true, scopeKey: scopeKey}
            return
        end if
        if not patchRes.ok then
            errMeta = cloudSyncClassifyHttpError(patchRes.httpCode, patchRes.body, "firestore_patch")
            cfg.lastSyncStatus = errMeta.code
            cfg.lastErrorMessage = errMeta.message
            SaveCloudSyncConfig(cfg)
            m.top.response = cloudSyncErrorResult(reqToken, op, scopeKey, cfg, errMeta.code, errMeta.message)
            return
        end if
        pushedRemote = true
        cfg.lastPushAtMs = nowMs
        SaveCloudSyncPendingQueue(scopeKey, [])
        pendingQueue = []
    else if pendingQueue.Count() > 0 then
        SaveCloudSyncPendingQueue(scopeKey, [])
        pendingQueue = []
    end if

    if mergeOut.localChanged then
        ApplyMergedProgressList(scopeKey, mergeOut.merged)
    end if
    SaveManualResetsMap(scopeKey, mergeOut.effectiveManualResets)

    cfg.lastSyncAtMs = nowMs
    cfg.lastSyncStatus = "ok"
    cfg.lastErrorMessage = ""
    SaveCloudSyncConfig(cfg)

    finalCw = LoadContinueWatchingList(scopeKey)
    print "[CLOUD_SYNC][END] op=" + op + " status=ok merged=" + mergeOut.merged.Count().ToStr() + " localChanged=" + mergeOut.localChanged.ToStr() + " pushed=" + pushedRemote.ToStr()
    m.top.response = {
        requestToken: reqToken,
        op: op,
        isSuccess: true,
        scopeKey: scopeKey,
        localChanged: mergeOut.localChanged,
        pushedRemote: pushedRemote,
        continueWatching: finalCw,
        pairingCodeDisplay: pairingDisplayOut,
        cloudSyncState: CloudSyncBuildSafeStatusSummary(cfg, pendingQueue.Count())
    }
end sub

function cloudSyncErrorResult(reqToken as integer, op as string, scopeKey as string, cfg as object, errCode as string, errMsg as string) as object
    pendingCnt = LoadCloudSyncPendingQueue(scopeKey).Count()
    print "[CLOUD_SYNC][END] op=" + op + " status=error code=" + errCode
    return {
        requestToken: reqToken,
        op: op,
        isSuccess: false,
        scopeKey: scopeKey,
        errorCode: errCode,
        errorMessage: errMsg,
        cloudSyncState: CloudSyncBuildSafeStatusSummary(cfg, pendingCnt)
    }
end function

function cloudSyncEnsureValidToken(cfg as object, nowMs as double) as object
    idTok = SafeToString(cfg.idToken, "")
    refTok = SafeToString(cfg.refreshToken, "")
    if idTok <> "" and cfg.tokenExpiresAtMs > (nowMs + 60000.0#) then
        return {ok: true, cfg: cfg}
    end if
    if refTok <> "" then
        refreshUrl = "https://securetoken.googleapis.com/v1/token?key=" + CloudSyncApiKey()
        formBody = "grant_type=refresh_token&refresh_token=" + PercentEncodeComponent(refTok)
        res = cloudSyncHttpRequest("POST_FORM", refreshUrl, formBody, "", 10000)
        if res.ok then
            parsed = ParseJson(res.body)
            if type(parsed) = "roAssociativeArray" and SafeToString(parsed.id_token, "") <> "" then
                cfg.idToken = SafeToString(parsed.id_token, "")
                if SafeToString(parsed.refresh_token, "") <> "" then cfg.refreshToken = SafeToString(parsed.refresh_token, "")
                if SafeToString(parsed.user_id, "") <> "" then cfg.uid = SafeToString(parsed.user_id, "")
                cfg.tokenExpiresAtMs = nowMs + (cdbl(SafeToInt(parsed.expires_in, 3600)) * 1000.0#)
                SaveCloudSyncConfig(cfg)
                return {ok: true, cfg: cfg}
            end if
        end if
    end if
    if SafeToString(cfg.pairingCode, "") <> "" then
        identity = CloudSyncDeriveAuthIdentity(cfg.pairingCode)
        if identity <> invalid then
            authRes = cloudSyncAuthRequest("signInWithPassword", identity.email, identity.password)
            if authRes.ok then
                cfg.uid = authRes.uid
                cfg.idToken = authRes.idToken
                cfg.refreshToken = authRes.refreshToken
                cfg.tokenExpiresAtMs = nowMs + (cdbl(authRes.expiresInSecs) * 1000.0#)
                SaveCloudSyncConfig(cfg)
                return {ok: true, cfg: cfg}
            end if
            return {ok: false, code: authRes.code, message: authRes.message}
        end if
    end if
    return {ok: false, code: "auth_invalid", message: "Sessão de sincronização expirada. Gere ou insira o código novamente."}
end function

function cloudSyncAuthRequest(endpointName as string, email as string, password as string) as object
    authUrl = "https://identitytoolkit.googleapis.com/v1/accounts:" + endpointName + "?key=" + CloudSyncApiKey()
    payload = FormatJson({email: email, password: password, returnSecureToken: true})
    res = cloudSyncHttpRequest("POST", authUrl, payload, "", 10000)
    if res.ok then
        parsed = ParseJson(res.body)
        if type(parsed) = "roAssociativeArray" and SafeToString(parsed.idToken, "") <> "" then
            return {
                ok: true,
                uid: SafeToString(parsed.localId, ""),
                idToken: SafeToString(parsed.idToken, ""),
                refreshToken: SafeToString(parsed.refreshToken, ""),
                expiresInSecs: SafeToInt(parsed.expiresIn, 3600)
            }
        end if
    end if
    meta = cloudSyncClassifyHttpError(res.httpCode, res.body, "auth")
    return {ok: false, code: meta.code, errorCode: meta.rawError, message: meta.message}
end function

function cloudSyncClassifyHttpError(httpCode as integer, bodyText as string, stage as string) as object
    rawErr = ""
    if bodyText <> invalid and bodyText.Trim() <> "" then
        parsed = ParseJson(bodyText)
        if type(parsed) = "roAssociativeArray" and type(parsed.error) = "roAssociativeArray" then
            rawErr = SafeToString(parsed.error.message, SafeToString(parsed.error.status, ""))
        end if
    end if
    if httpCode = 0 then
        return {code: "network_offline", rawError: "OFFLINE", message: "Sem conexão ou tempo limite esgotado. Alterações salvas na fila offline."}
    end if
    if Instr(1, rawErr, "OPERATION_NOT_ALLOWED") > 0 or Instr(1, rawErr, "CONFIGURATION_NOT_FOUND") > 0 then
        return {code: "rules_or_provider_pending", rawError: rawErr, message: "Provedor E-mail/Senha ainda não habilitado no Firebase Console."}
    end if
    if Instr(1, rawErr, "EMAIL_NOT_FOUND") > 0 or Instr(1, rawErr, "INVALID_LOGIN_CREDENTIALS") > 0 or Instr(1, rawErr, "INVALID_PASSWORD") > 0 then
        return {code: "invalid_code", rawError: rawErr, message: "Código de pareamento não encontrado ou incorreto."}
    end if
    if Instr(1, rawErr, "EMAIL_EXISTS") > 0 then
        return {code: "email_exists", rawError: "EMAIL_EXISTS", message: "Código já registrado."}
    end if
    if httpCode = 401 then
        return {code: "auth_invalid", rawError: rawErr, message: "Sessão expirada. Refaça o pareamento nas Configurações."}
    end if
    if httpCode = 403 then
        return {code: "rules_or_provider_pending", rawError: rawErr, message: "Regras Firestore v2 ainda não publicadas ou acesso negado."}
    end if
    if httpCode = 429 then
        return {code: "rate_limited", rawError: rawErr, message: "Limite temporário do servidor atingido. Tentaremos novamente depois."}
    end if
    return {code: "http_error", rawError: rawErr, message: "Não foi possível sincronizar agora (HTTP " + httpCode.ToStr() + ")."}
end function

function cloudSyncHttpRequest(method as string, url as string, bodyText as string, bearerToken as string, timeoutMs as integer) as object
    transfer = CreateObject("roUrlTransfer")
    port = CreateObject("roMessagePort")
    transfer.SetMessagePort(port)
    transfer.SetUrl(url)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.InitClientCertificates()
    transfer.EnableEncodings(true)
    transfer.RetainBodyOnError(true)
    csVer = "3.2.2"
    csAppInfo = CreateObject("roAppInfo")
    if csAppInfo <> invalid and csAppInfo.GetVersion() <> invalid and csAppInfo.GetVersion().Trim() <> "" then
        cvp = csAppInfo.GetVersion().Trim().Split(".")
        if cvp.Count() >= 3 then csVer = cvp[0] + "." + cvp[1] + "." + cvp[2] else csVer = csAppInfo.GetVersion().Trim()
    end if
    transfer.AddHeader("User-Agent", "JessFlixRoku/" + csVer)
    if bearerToken <> "" then transfer.AddHeader("Authorization", "Bearer " + bearerToken)

    started = false
    if method = "GET" then
        started = transfer.AsyncGetToString()
    else if method = "PATCH" then
        transfer.AddHeader("Content-Type", "application/json")
        transfer.SetRequest("PATCH")
        started = transfer.AsyncPostFromString(bodyText)
    else if method = "POST_FORM" then
        transfer.AddHeader("Content-Type", "application/x-www-form-urlencoded")
        started = transfer.AsyncPostFromString(bodyText)
    else
        transfer.AddHeader("Content-Type", "application/json")
        started = transfer.AsyncPostFromString(bodyText)
    end if
    if not started then return {ok: false, httpCode: 0, body: "", cancelled: false}

    clock = PerfStart()
    while clock.TotalMilliseconds() < timeoutMs
        if m.top.cancelRequested = true then
            transfer.AsyncCancel()
            return {ok: false, httpCode: 0, body: "", cancelled: true}
        end if
        ev = wait(200, port)
        if type(ev) = "roUrlEvent" then
            code = ev.GetResponseCode()
            respBody = SafeToString(ev.GetString(), "")
            return {ok: (code >= 200 and code < 300), httpCode: code, body: respBody, cancelled: false}
        end if
    end while
    transfer.AsyncCancel()
    return {ok: false, httpCode: 0, body: "", cancelled: false}
end function
