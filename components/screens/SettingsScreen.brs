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
        m.top.findNode("optManageCategories")
    ]

    m.panelTitleLabel = m.top.findNode("panelTitleLabel")
    m.panelBodyLabel = m.top.findNode("panelBodyLabel")
    m.feedbackBannerLabel = m.top.findNode("feedbackBannerLabel")

    m.focusIndex = 0
    m.showingLanGuide = false
    m.confirmClearPending = false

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

sub refreshDiagnosticPanel()
    if m.panelBodyLabel = invalid then return
    m.showingLanGuide = false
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
        scope = SafeToString(summary.scopeKey, scope)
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

    lines = [
        "• Aplicativo: JessFlix Roku TV v1.6.0 (SceneGraph FHD 1920x1080)",
        "• Dispositivo Roku: " + modelName + " (Roku OS " + osVer + ")  •  Rede LAN: " + localIp,
        "• Fonte Ativa: " + sourceLabel,
        "• Endereço Sanitizado: " + srvSanitized,
        "• Lista / Conta: " + usrStr + " (Credenciais protegidas e ocultas)",
        "• Catálogo Carregado: " + liveCount.ToStr() + " canais • " + vodCount.ToStr() + " filmes • " + seriesCount.ToStr() + " séries",
        "• Favoritos Salvos: " + favCount.ToStr() + " item(ns)  •  Continuar Assistindo: " + cwCount.ToStr() + " item(ns)",
        "• Listas M3U Salvas no Aparelho: " + m3uCount.ToStr() + " lista(s)  •  Escopo: " + scope,
        "• Último Status HTTP: " + lastHttp,
        "",
        "Inicialização Automática Ativa:",
        "• O JessFlix Roku abre sempre direto no catálogo e sincroniza automaticamente sua lista salva."
    ]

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
