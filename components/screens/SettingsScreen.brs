' =============================================================================
' SettingsScreen.brs — Central de Configurações, Fonte Ativa, Guia LAN e Cache
' Opera 100% na Render Thread sem acessar roRegistrySection ou roFileSystem.
' =============================================================================
sub init()
    m.settingsFocusCatcher = m.top.findNode("settingsFocusCatcher")
    m.btnBack = m.top.findNode("btnBack")
    m.options = [
        m.top.findNode("optManageConnection"),
        m.top.findNode("optSyncCatalog"),
        m.top.findNode("optLanTransfer"),
        m.top.findNode("optClearTempCache"),
        m.top.findNode("optLogout"),
        m.top.findNode("optExitApp"),
        m.top.findNode("optManageCategories"),
        m.top.findNode("optCloudSyncCreate"),
        m.top.findNode("optCloudSyncJoin"),
        m.top.findNode("optCloudSyncNow"),
        m.top.findNode("optCloudSyncUnpair")
    ]
    m.optCloudSyncGroup = m.top.findNode("optCloudSyncGroup")

    m.panelTitleLabel = m.top.findNode("panelTitleLabel")
    m.panelBodyLabel = m.top.findNode("panelBodyLabel")
    m.feedbackBannerLabel = m.top.findNode("feedbackBannerLabel")

    m.focusIndex = 0
    m.showingLanGuide = false
    m.confirmClearPending = false
    m.confirmUnpairPending = false
    m.generatedCodeBanner = ""

    m.top.observeField("focusedChild", "onTopFocusChanged")

    refreshDiagnosticPanel()
    updateVisualFocus()
    if m.top.figmaEnabled=true then
        m.figmaGroup=0
        UiSettingsMain()
    end if
end sub

sub onTopFocusChanged()
    if m.top.hasFocus() then restoreFocus()
end sub

sub restoreFocus()
    if m.top.figmaEnabled=true and m.inFigmaDetails<>true then
        UiSettingsMain()
        m.settingsFocusCatcher.setFocus(true)
        return
    end if
    updateVisualFocus()
    focusSelectedOption()
end sub

sub focusSelectedOption()
    target = m.btnBack
    if m.focusIndex >= 0 and m.focusIndex < m.options.Count() then target = m.options[m.focusIndex]
    if target <> invalid then
        target.setFocus(true)
        print "[JESSFLIX_LOG][SETTINGS_FOCUS] index=" + m.focusIndex.ToStr() + " focused=" + target.hasFocus().ToStr()
    end if
end sub

sub onAccountSummaryChanged()
    m.confirmClearPending = false
    m.confirmUnpairPending = false
    if not m.showingLanGuide then
        refreshDiagnosticPanel()
    end if
end sub

sub onCloudSyncStateChanged()
    m.confirmUnpairPending = false
    syncState = m.top.cloudSyncState
    if syncState <> invalid and type(syncState) = "roAssociativeArray" then
        dispCode = SafeToString(syncState.pairingCodeDisplay, "")
        if dispCode <> "" then
            m.generatedCodeBanner = dispCode
        else if syncState.isPaired <> true then
            m.generatedCodeBanner = ""
        end if
    end if
    if not m.showingLanGuide then
        refreshDiagnosticPanel()
    end if
end sub

sub onStatusMessageChanged()
    if m.feedbackBannerLabel <> invalid and m.top.statusMessage <> "" then
        m.feedbackBannerLabel.text = SanitizeErrorMessage(m.top.statusMessage)
    end if
end sub

sub showLanTransferGuide()
    m.showingLanGuide = true
    summary = m.top.accountSummary
    tvIp = "IP_DA_SUA_ROKU_TV"
    if summary <> invalid and type(summary) = "roAssociativeArray" then
        candIp = SafeToString(summary.localIp, "")
        if candIp <> "" then tvIp = candIp
    end if

    m.panelTitleLabel.text = "Transferência Automática via Rede Wi-Fi (Sem Controle Remoto)"
    guideLines = [
        "Como o Fire TV guarda suas credenciais no armazenamento criptografado interno do Android,",
        "você pode enviar a mesma lista diretamente do seu computador para esta Roku TV pela rede local:",
        "",
        "1. Endereço desta Roku TV na rede:  http://" + tvIp + ":8060",
        "2. No computador (PowerShell), execute o script incluído no projeto:",
        "   .\scripts\transfer_list_to_roku.ps1 -RokuIp " + tvIp,
        "",
        "3. Informe sua URL M3U (ou Servidor + Usuário + Senha do Fire TV) quando solicitado.",
        "4. O JessFlix Roku recebe instantaneamente, valida a lista, salva no dispositivo",
        "   e passará a abrir sempre direto no catálogo em todas as próximas inicializações!",
        "",
        "Segurança: Nenhuma senha fica gravada no código-fonte ou nos logs."
    ]
    m.panelBodyLabel.text = guideLines.Join(Chr(10))
    m.feedbackBannerLabel.text = "Aguardando recebimento na porta 8060 (" + tvIp + ") ou pressione a opção 1 para digitar na TV."
end sub

function formatCloudSyncLastTime(syncAtMs as double) as string
    if syncAtMs <= 0.0# then return "Nunca sincronizado"
    dt = CreateObject("roDateTime")
    nowMs = cdbl(dt.AsSeconds()) * 1000.0#
    diffSecs = Int((nowMs - syncAtMs) / 1000.0#)
    if diffSecs < 0 then diffSecs = 0
    if diffSecs < 60 then return "Agora mesmo"
    diffMins = Int(diffSecs / 60)
    if diffMins < 60 then return "Há " + diffMins.ToStr() + " min"
    dtSync = CreateObject("roDateTime")
    dtSync.FromSeconds(Int(syncAtMs / 1000.0#))
    dtSync.ToLocalTime()
    hh = Right("0" + dtSync.GetHours().ToStr(), 2)
    mm = Right("0" + dtSync.GetMinutes().ToStr(), 2)
    dd = Right("0" + dtSync.GetDayOfMonth().ToStr(), 2)
    mo = Right("0" + dtSync.GetMonth().ToStr(), 2)
    return dd + "/" + mo + " às " + hh + ":" + mm
end function

sub refreshDiagnosticPanel()
    if m.panelBodyLabel = invalid then return
    m.showingLanGuide = false
    syncState = m.top.cloudSyncState
    isPaired = false
    maskedCode = "Nenhum código pareado"
    lastSyncTxt = "Nunca sincronizado"
    syncStatusLabel = "Desconectado"
    pendingCnt = 0
    syncErr = ""
    if syncState <> invalid and type(syncState) = "roAssociativeArray" then
        isPaired = (syncState.isPaired = true)
        if SafeToString(syncState.maskedCode, "") <> "" then maskedCode = SafeToString(syncState.maskedCode, maskedCode)
        lastSyncTxt = formatCloudSyncLastTime(SafeToLongMs(syncState.lastSyncAtMs, 0.0#))
        pendingCnt = SafeToInt(syncState.pendingCount, 0)
        rawSt = SafeToString(syncState.lastSyncStatus, "idle")
        syncErr = SafeToString(syncState.lastErrorMessage, "")
        if syncState.isSyncing = true then
            syncStatusLabel = "Sincronizando..."
        else if isPaired and rawSt = "network_offline" then
            syncStatusLabel = "Pareado (Aguardando internet — fila offline ativa)"
        else if isPaired and (rawSt = "ok" or rawSt = "idle") then
            syncStatusLabel = "Conectado e ativo"
        else if isPaired then
            syncStatusLabel = "Pareado (Atenção: " + rawSt + ")"
        end if
    end if

    if m.inFigmaDetails = true and m.figmaGroup = 2 then
        m.panelTitleLabel.text = "Sincronização em Nuvem v2 (Celular • Fire TV • Roku)"
        syncLines = [
            "• Estado: " + syncStatusLabel,
            "• Código Pareado: " + maskedCode,
            "• Última Sincronização: " + lastSyncTxt,
            "• Pendências na Fila Offline: " + pendingCnt.ToStr() + " alteração(ões)",
            ""
        ]
        if m.generatedCodeBanner <> "" then
            syncLines.Push("NOVO CÓDIGO GERADO (digite nos outros aparelhos):")
            syncLines.Push("  " + m.generatedCodeBanner)
            syncLines.Push("")
        end if
        if syncErr <> "" then
            syncLines.Push("Aviso recente: " + SanitizeErrorMessage(syncErr))
            syncLines.Push("")
        end if
        syncLines.Push("Como parear seus 3 aparelhos com segurança:")
        syncLines.Push("1. Em um aparelho, toque em 'Gerar código de pareamento'.")
        syncLines.Push("2. No Celular Android e no Fire TV, escolha 'Inserir código' e informe o mesmo código.")
        syncLines.Push("3. Apenas o progresso (Continuar Assistindo) é sincronizado; servidor e senha IPTV NUNCA saem do dispositivo.")
        m.panelBodyLabel.text = syncLines.Join(Chr(10))
        return
    end if

    m.panelTitleLabel.text = "Fonte Ativa & Diagnóstico do Sistema"

    summary = m.top.accountSummary
    sourceLabel = "Nenhuma fonte configurada"
    srvSanitized = "Nenhuma URL configurada"
    usrStr = "Não configurado"
    scope = "unconfigured_scope"
    favCount = 0
    cwCount = 0
    m3uCount = 0
    liveCount = 0
    vodCount = 0
    seriesCount = 0
    modelName = "Roku TV"
    osVer = "12.0"
    localIp = "Não identificado"
    lastHttp = "Aguardando conexão"

    if summary <> invalid and type(summary) = "roAssociativeArray" then
        sourceLabel = SafeToString(summary.sourceLabel, sourceLabel)
        if summary.serverUrlSanitized <> invalid and summary.serverUrlSanitized <> "" then
            srvSanitized = SanitizeUrl(SafeToString(summary.serverUrlSanitized, srvSanitized))
        end if
        if summary.username <> invalid and summary.username <> "" then
            usrStr = SafeToString(summary.username, usrStr)
        else if summary.accountStatus <> invalid and summary.accountStatus <> "" then
            usrStr = SafeToString(summary.accountStatus, usrStr)
        end if
        scope = "Protegido"
        favCount = SafeToInt(summary.favoritesCount, 0)
        cwCount = SafeToInt(summary.historyCount, 0)
        m3uCount = SafeToInt(summary.m3uCount, 0)
        liveCount = SafeToInt(summary.liveCount, 0)
        vodCount = SafeToInt(summary.vodCount, 0)
        seriesCount = SafeToInt(summary.seriesCount, 0)
        modelName = SafeToString(summary.deviceModel, "Roku TV")
        osVer = SafeToString(summary.osVersion, "12.0")
        ipCandidate = SafeToString(summary.localIp, "")
        if ipCandidate <> "" then localIp = ipCandidate + ":8060"
        lastHttp = SafeToString(summary.lastHttpStatus, lastHttp)
    end if

    diagExtra = ""
    if summary <> invalid and type(summary.catalogDiagnostics) = "roAssociativeArray" then
        dMov = summary.catalogDiagnostics.movies
        dSer = summary.catalogDiagnostics.series
        parts = []
        if dMov <> invalid then parts.Push("Filmes API " + SafeToInt(dMov.serverRawCount, 0).ToStr() + "->" + SafeToInt(dMov.processedCount, 0).ToStr() + " (uncat=" + SafeToInt(dMov.uncategorizedCount, 0).ToStr() + ")")
        if dSer <> invalid then parts.Push("Séries API " + SafeToInt(dSer.serverRawCount, 0).ToStr() + "->" + SafeToInt(dSer.processedCount, 0).ToStr() + " (uncat=" + SafeToInt(dSer.uncategorizedCount, 0).ToStr() + ")")
        memInfo = invalid
        if dMov <> invalid and type(dMov.mem) = "roAssociativeArray" and dMov.mem.available = true then
            memInfo = dMov.mem
        else if dSer <> invalid and type(dSer.mem) = "roAssociativeArray" and dSer.mem.available = true then
            memInfo = dSer.mem
        end if
        if memInfo <> invalid then
            if SafeToInt(memInfo.usedPct, -1) >= 0 and SafeToInt(memInfo.availableKB, -1) >= 0 then
                parts.Push("RAM " + SafeToInt(memInfo.usedPct, 0).ToStr() + "% (livre " + SafeToInt(memInfo.availableMB, 0).ToStr() + "MB)")
            else if SafeToInt(memInfo.usedPct, -1) >= 0 then
                parts.Push("RAM " + SafeToInt(memInfo.usedPct, 0).ToStr() + "%")
            else if SafeToInt(memInfo.availableKB, -1) >= 0 then
                parts.Push("RAM livre " + SafeToInt(memInfo.availableMB, 0).ToStr() + "MB")
            end if
        end if
        if summary.diskManifestCount <> invalid then parts.Push("Manifestos=" + SafeToInt(summary.diskManifestCount, 0).ToStr())
        sIdxTxt = SafeToString(summary.searchIndexSummary, "")
        if sIdxTxt <> "" then parts.Push("Busca: " + sIdxTxt)
        if parts.Count() > 0 then diagExtra = parts.Join(" • ")
    end if

    appVer = GetInstalledAppVersion("3.2.2")
    subLbl = m.top.findNode("settingsSubtitle")
    if subLbl <> invalid then subLbl.text = "Personalize o JessFlix no seu Roku • v" + appVer
    ' v3.2.2 — sempre reflete o manifest real instalado via roAppInfo().GetVersion()
    vodTxt = "..."
    if vodCount >= 0 then vodTxt = vodCount.ToStr()
    seriesTxt = "..."
    if seriesCount >= 0 then seriesTxt = seriesCount.ToStr()
    lines = [
        "• Aplicativo: JessFlix Roku TV v" + appVer + " (SceneGraph FHD 1920x1080 • Esquema v2)",
        "• Dispositivo Roku: " + modelName + " (Roku OS " + osVer + ")  •  Rede LAN: " + localIp,
        "• Fonte Ativa: " + sourceLabel,
        "• Endereço Sanitizado: " + srvSanitized,
        "• Lista / Conta: " + usrStr + " (Credenciais protegidas e ocultas)",
        "• Sincronização em Nuvem: " + syncStatusLabel + " • " + lastSyncTxt,
        "• Catálogo Carregado: " + liveCount.ToStr() + " canais • " + vodTxt + " filmes • " + seriesTxt + " séries",
        "• Favoritos Salvos: " + favCount.ToStr() + " item(ns)  •  Continuar Assistindo: " + cwCount.ToStr() + " item(ns)",
        "• Listas M3U Salvas no Aparelho: " + m3uCount.ToStr() + " lista(s)  •  Escopo: " + scope,
        "• Último Status HTTP: " + lastHttp
    ]
    if diagExtra <> "" then lines.Push("• Auditoria Catálogo / Memória: " + diagExtra)
    if summary <> invalid and type(summary) = "roAssociativeArray" then
        lastPlErr = SanitizeErrorMessage(SafeToString(summary.lastPlayerError, ""))
        if lastPlErr <> "" then lines.Push("• Último Erro do Player: " + lastPlErr)
    end if
    lines.Push("")
    lines.Push("Inicialização Automática Ativa:")
    lines.Push("• O JessFlix Roku abre sempre direto no catálogo e sincroniza automaticamente sua lista salva.")

    m.panelBodyLabel.text = lines.Join(Chr(10))
end sub

sub updateVisualFocus()
    m.btnBack.isFocused = (m.focusIndex = -1)
    for i = 0 to m.options.Count() - 1
        m.options[i].isFocused = (m.focusIndex = i)
    end for
    if m.top.isInFocusChain() then focusSelectedOption()
end sub

sub executeSelectedOption()
    if m.focusIndex = -1 then
        m.top.navigateBack = true
        return
    end if

    if m.focusIndex <> 4 then
        m.confirmClearPending = false
    end if
    if m.focusIndex <> 10 then
        m.confirmUnpairPending = false
    end if

    if m.focusIndex = 0 then
        m.top.settingsAction = { action: "open_login" }
    else if m.focusIndex = 1 then
        refreshDiagnosticPanel()
        m.feedbackBannerLabel.text = "Sincronizando catálogo com a fonte ativa..."
        m.top.settingsAction = { action: "sync_catalog" }
    else if m.focusIndex = 2 then
        showLanTransferGuide()
    else if m.focusIndex = 3 then
        refreshDiagnosticPanel()
        m.feedbackBannerLabel.text = "Limpando cache temporário em segundo plano..."
        m.top.settingsAction = { action: "clear_temp_cache" }
    else if m.focusIndex = 4 then
        if not m.confirmClearPending then
            m.confirmClearPending = true
            m.feedbackBannerLabel.text = "Confirmação: Pressione [OK] novamente para remover a fonte e credenciais salvas nesta TV."
        else
            m.confirmClearPending = false
            refreshDiagnosticPanel()
            m.feedbackBannerLabel.text = "Fonte e credenciais removidas deste aparelho com segurança."
            m.top.settingsAction = { action: "logout" }
        end if
    else if m.focusIndex = 5 then
        m.top.settingsAction = { action: "exit_app" }
    else if m.focusIndex = 6 then
        m.top.settingsAction = { action: "manage_categories" }
    else if m.focusIndex = 7 then
        m.feedbackBannerLabel.text = "Gerando código de pareamento seguro..."
        m.top.settingsAction = { action: "cloud_sync_create" }
    else if m.focusIndex = 8 then
        m.feedbackBannerLabel.text = "Abrindo teclado para inserir código de pareamento..."
        m.top.settingsAction = { action: "cloud_sync_join" }
    else if m.focusIndex = 9 then
        m.feedbackBannerLabel.text = "Sincronizando progresso com a nuvem..."
        m.top.settingsAction = { action: "cloud_sync_now" }
    else if m.focusIndex = 10 then
        if not m.confirmUnpairPending then
            m.confirmUnpairPending = true
            m.feedbackBannerLabel.text = "Confirmação: Pressione [OK] novamente para desconectar a sincronização neste aparelho."
        else
            m.confirmUnpairPending = false
            m.generatedCodeBanner = ""
            m.feedbackBannerLabel.text = "Desconectando sincronização em nuvem..."
            m.top.settingsAction = { action: "cloud_sync_unpair" }
        end if
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.top.figmaEnabled=true then
        if UiSettingsKey(key) then return true
    end if

    if key = "back" then
        m.top.navigateBack = true
        return true
    else if key = "up" then
        m.confirmClearPending = false
        m.confirmUnpairPending = false
        if m.focusIndex > -1 then
            m.focusIndex = m.focusIndex - 1
            if m.focusIndex = 2 then
                showLanTransferGuide()
            else if m.showingLanGuide then
                refreshDiagnosticPanel()
            end if
            updateVisualFocus()
        end if
        return true
    else if key = "down" then
        m.confirmClearPending = false
        m.confirmUnpairPending = false
        if m.focusIndex < m.options.Count() - 1 then
            m.focusIndex = m.focusIndex + 1
            if m.focusIndex = 2 then
                showLanTransferGuide()
            else if m.showingLanGuide then
                refreshDiagnosticPanel()
            end if
            updateVisualFocus()
        end if
        return true
    else if key = "OK" then
        executeSelectedOption()
        return true
    end if

    return false
end function
