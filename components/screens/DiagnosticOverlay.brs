' =============================================================================
' DiagnosticOverlay.brs — Lógica de Exibição e Navegação D-Pad do Diagnóstico
' =============================================================================
sub init()
    m.lblDiagTitle = m.top.findNode("lblDiagTitle")
    if m.lblDiagTitle <> invalid then
        appInfo = CreateObject("roAppInfo")
        verStr = "3.2.3"
        if appInfo <> invalid and appInfo.GetVersion() <> invalid and appInfo.GetVersion().Trim() <> "" then
            vp = appInfo.GetVersion().Trim().Split(".")
            if vp.Count() >= 3 then verStr = vp[0] + "." + vp[1] + "." + vp[2] else verStr = appInfo.GetVersion().Trim()
        end if
        m.lblDiagTitle.text = "JESSFLIX ROKU — PAINEL DE DIAGNÓSTICO v" + verStr
    end if
    m.lblTimer = m.top.findNode("lblTimer")
    m.lblRegistry = m.top.findNode("lblRegistry")
    m.lblCreds = m.top.findNode("lblCreds")
    m.lblSceneGraph = m.top.findNode("lblSceneGraph")
    m.lblHome = m.top.findNode("lblHome")
    m.lblFocus = m.top.findNode("lblFocus")
    m.lblServer = m.top.findNode("lblServer")
    m.lblHttp = m.top.findNode("lblHttp")
    m.lblAuth = m.top.findNode("lblAuth")
    m.lblCatalogs = m.top.findNode("lblCatalogs")
    m.lblCounts = m.top.findNode("lblCounts")
    m.lblLastEvent = m.top.findNode("lblLastEvent")

    m.borderBtn0 = m.top.findNode("borderBtn0")
    m.bgBtn0 = m.top.findNode("bgBtn0")
    m.lblBtn0 = m.top.findNode("lblBtn0")

    m.borderBtn1 = m.top.findNode("borderBtn1")
    m.bgBtn1 = m.top.findNode("bgBtn1")
    m.lblBtn1 = m.top.findNode("lblBtn1")

    m.borderBtn2 = m.top.findNode("borderBtn2")
    m.bgBtn2 = m.top.findNode("bgBtn2")
    m.lblBtn2 = m.top.findNode("lblBtn2")

    m.focusIndex = 0
    updateButtonFocus()
    onDataChanged()
end sub

sub onDataChanged()
    if m.lblRegistry <> invalid then
        m.lblRegistry.text = m.top.registryStatus
        if m.top.registryStatus = "OK" then
            m.lblRegistry.color = "0x00E676FF"
        else if m.top.registryStatus = "ERRO" then
            m.lblRegistry.color = "0xEF5350FF"
        else
            m.lblRegistry.color = "0xFFB300FF"
        end if
    end if

    if m.lblCreds <> invalid then
        m.lblCreds.text = m.top.credsStatus
        if m.top.credsStatus = "ENCONTRADAS" then
            m.lblCreds.color = "0x00E676FF"
        else if m.top.credsStatus = "AUSENTES" then
            m.lblCreds.color = "0x9E9EA8FF"
        else
            m.lblCreds.color = "0xFFB300FF"
        end if
    end if

    if m.lblHome <> invalid then
        m.lblHome.text = m.top.homeStatus
        if m.top.homeStatus = "ABERTA" then
            m.lblHome.color = "0x00E676FF"
        else if m.top.homeStatus = "ERRO" then
            m.lblHome.color = "0xEF5350FF"
        else
            m.lblHome.color = "0xFFB300FF"
        end if
    end if

    if m.lblFocus <> invalid then m.lblFocus.text = m.top.focusStatus
    if m.lblServer <> invalid then
        m.lblServer.text = m.top.serverStatus
        if m.top.serverStatus = "CONECTADO" then
            m.lblServer.color = "0x00E676FF"
        else if m.top.serverStatus = "FALHA / TIMEOUT" then
            m.lblServer.color = "0xEF5350FF"
        else
            m.lblServer.color = "0xEB040BFF"
        end if
    end if

    if m.lblHttp <> invalid then m.lblHttp.text = m.top.httpStatus
    if m.lblAuth <> invalid then
        m.lblAuth.text = m.top.authStatus
        if m.top.authStatus = "OK" then
            m.lblAuth.color = "0x00E676FF"
        else if m.top.authStatus = "FALHA" then
            m.lblAuth.color = "0xEF5350FF"
        else
            m.lblAuth.color = "0xFFB300FF"
        end if
    end if

    if m.lblCatalogs <> invalid then
        catText = "Live: " + m.top.liveStatus + " | VOD: " + m.top.vodStatus + " | Séries: " + m.top.seriesStatus
        m.lblCatalogs.text = catText
    end if

    if m.lblCounts <> invalid then m.lblCounts.text = m.top.countsSummary
    if m.lblLastEvent <> invalid then m.lblLastEvent.text = m.top.lastEventText
    if m.lblTimer <> invalid then m.lblTimer.text = "Tempo decorrido: " + m.top.elapsedText
end sub

sub updateButtonFocus()
    ' Botão 0: Home Offline
    if m.focusIndex = 0 then
        m.borderBtn0.color = "0xEB040BFF"
        m.bgBtn0.color = "0x18314CFF"
        m.lblBtn0.color = "0xFFFFFFFF"
    else
        m.borderBtn0.color = "0x121214FF"
        m.bgBtn0.color = "0x111E2EFF"
        m.lblBtn0.color = "0x9E9EA8FF"
    end if

    ' Botão 1: Configurações
    if m.focusIndex = 1 then
        m.borderBtn1.color = "0xEB040BFF"
        m.bgBtn1.color = "0x18314CFF"
        m.lblBtn1.color = "0xFFFFFFFF"
    else
        m.borderBtn1.color = "0x121214FF"
        m.bgBtn1.color = "0x111E2EFF"
        m.lblBtn1.color = "0x9E9EA8FF"
    end if

    ' Botão 2: Fechar Painel
    if m.focusIndex = 2 then
        m.borderBtn2.color = "0xEB040BFF"
        m.bgBtn2.color = "0x18314CFF"
        m.lblBtn2.color = "0xFFFFFFFF"
    else
        m.borderBtn2.color = "0x121214FF"
        m.bgBtn2.color = "0x111E2EFF"
        m.lblBtn2.color = "0x9E9EA8FF"
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false

    if key = "left" then
        if m.focusIndex > 0 then
            m.focusIndex = m.focusIndex - 1
            updateButtonFocus()
        end if
        return true
    else if key = "right" then
        if m.focusIndex < 2 then
            m.focusIndex = m.focusIndex + 1
            updateButtonFocus()
        end if
        return true
    else if key = "OK" then
        if m.focusIndex = 0 then
            m.top.actionSelected = "open_home_offline"
        else if m.focusIndex = 1 then
            m.top.actionSelected = "open_settings"
        else if m.focusIndex = 2 then
            m.top.actionSelected = "close_diagnostic"
        end if
        return true
    else if key = "back" then
        m.top.actionSelected = "open_home_offline"
        return true
    end if

    return false
end function
