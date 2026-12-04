' =============================================================================
' LoginScreen.brs — Gerenciador de Fonte (M3U / Xtream) com ciclo determinístico
' de foco para o componente nativo <Keyboard> (zero timers, zero travamento ao
' pressionar Voltar, preservação integral do texto anterior em cancelamento).
' =============================================================================
sub init()
    m.loginFocusCatcher = m.top.findNode("loginFocusCatcher")
    m.kbButtonsFocusCatcher = m.top.findNode("kbButtonsFocusCatcher")
    m.keyboardMount = m.top.findNode("keyboardMount")
    m.lanHintLabel = m.top.findNode("lanHintLabel")

    ' Coluna Esquerda (0..4): Lista M3U e Ações
    m.fieldM3uName = m.top.findNode("fieldM3uName")
    m.fieldM3uUrl = m.top.findNode("fieldM3uUrl")
    m.btnLoadM3u = m.top.findNode("btnLoadM3u")
    m.btnClearSaved = m.top.findNode("btnClearSaved")
    m.btnSecondaryAction = m.top.findNode("btnSecondaryAction")

    ' Coluna Direita (5..10): Conta do Servidor (Xtream API ou M3U get.php)
    m.fieldServer = m.top.findNode("fieldServer")
    m.fieldUser = m.top.findNode("fieldUser")
    m.fieldPass = m.top.findNode("fieldPass")
    m.fieldRemember = m.top.findNode("fieldRemember")
    m.btnConnectXtream = m.top.findNode("btnConnectXtream")
    m.btnLoadXtreamM3u = m.top.findNode("btnLoadXtreamM3u")

    m.statusBoxBorder = m.top.findNode("statusBoxBorder")
    m.statusBoxBg = m.top.findNode("statusBoxBg")
    m.statusLabel = m.top.findNode("statusLabel")

    m.keyboardOverlay = m.top.findNode("keyboardOverlay")
    m.kbModalTitle = m.top.findNode("kbModalTitle")
    m.kbBtnConfirm = m.top.findNode("kbBtnConfirm")
    m.kbBtnCancel = m.top.findNode("kbBtnCancel")

    m.focusables = [
        m.fieldM3uName,
        m.fieldM3uUrl,
        m.btnLoadM3u,
        m.btnClearSaved,
        m.btnSecondaryAction,
        m.fieldServer,
        m.fieldUser,
        m.fieldPass,
        m.fieldRemember,
        m.btnConnectXtream,
        m.btnLoadXtreamM3u
    ]

    m.focusIndex = 1
    m.rememberCredentials = true
    m.isKeyboardOpen = false
    m.activeKeyboard = invalid
    m.kbFocusZone = "keyboard"
    m.kbButtonIndex = 0
    m.editingTarget = ""
    m.previousFieldText = ""
    m.m3uNameValue = "Minha Lista M3U"
    m.m3uUrlValue = ""

    ' Garante que sempre que MainScene focar LoginScreen, o foco folha caia em loginFocusCatcher
    m.top.observeField("focusedChild", "onTopFocusChanged")

    refreshFieldLabels()
    updateFocusVisuals()
end sub

sub onTopFocusChanged()
    if m.isKeyboardOpen then return
    if m.top.hasFocus() and m.loginFocusCatcher <> invalid then
        m.loginFocusCatcher.setFocus(true)
    end if
end sub

sub restoreScreenLeafFocus()
    if m.loginFocusCatcher <> invalid then
        m.loginFocusCatcher.setFocus(true)
    else
        m.top.setFocus(true)
    end if
end sub

sub destroyActiveKeyboardNode()
    if m.activeKeyboard <> invalid then
        m.activeKeyboard.setFocus(false)
        m.activeKeyboard = invalid
    end if
    if m.keyboardMount <> invalid then
        while m.keyboardMount.getChildCount() > 0
            m.keyboardMount.removeChildIndex(0)
        end while
    end if
end sub

sub onCredentialsFieldChanged()
    if m.top.m3uName <> invalid and m.top.m3uName.Trim() <> "" then
        m.m3uNameValue = m.top.m3uName.Trim()
    end if
    if m.top.m3uUrl <> invalid then
        m.m3uUrlValue = m.top.m3uUrl.Trim()
    end if
    if m.fieldM3uUrl <> invalid then
        refreshFieldLabels()
    end if
end sub

sub refreshFieldLabels()
    if m.fieldM3uUrl = invalid then return

    ipStr = SafeToString(m.top.localIpAddress, "")
    if m.lanHintLabel <> invalid then
        if ipStr <> "" then
            m.lanHintLabel.text = "TV na rede local (" + ipStr + ":8060) • Você também pode transferir a lista pelo script transfer_list_to_roku.ps1 sem digitar no controle."
        else
            m.lanHintLabel.text = "Configure URL M3U ou conta Xtream. A fonte anterior é preservada caso uma nova URL falhe na validação."
        end if
    end if

    if m.m3uNameValue <> "" then
        m.fieldM3uName.titleText = m.m3uNameValue
    else
        m.fieldM3uName.titleText = "Minha Lista M3U"
    end if

    if m.m3uUrlValue <> "" then
        m.fieldM3uUrl.titleText = SanitizeUrl(m.m3uUrlValue)
        m.fieldM3uUrl.subtitleText = "URL informada • Pressione OK para editar ou desça para 'Validar e Carregar'"
    else
        m.fieldM3uUrl.titleText = "(Pressione OK para digitar a URL http://... da sua lista)"
        m.fieldM3uUrl.subtitleText = "Aceita links .m3u, .m3u8 e get.php?username=...&type=m3u_plus"
    end if

    srv = m.top.serverUrl.Trim()
    usr = m.top.username.Trim()
    pwd = m.top.password.Trim()

    if srv <> "" then
        m.fieldServer.titleText = SanitizeUrl(srv)
    else
        m.fieldServer.titleText = "(Pressione OK para informar http://servidor)"
    end if

    if usr <> "" then
        m.fieldUser.titleText = usr
    else
        m.fieldUser.titleText = "(Pressione OK para informar o usuário)"
    end if

    if pwd <> "" then
        maskLen = Len(pwd)
        if maskLen > 16 then maskLen = 16
        masked = ""
        for i = 1 to maskLen
            masked = masked + "*"
        end for
        m.fieldPass.titleText = masked + " (" + Len(pwd).ToStr() + " caracteres)"
    else
        m.fieldPass.titleText = "(Pressione OK para informar a senha)"
    end if

    if m.rememberCredentials then
        m.fieldRemember.titleText = "[X] Salvar automaticamente para abrir direto no catálogo"
        m.fieldRemember.badgeText = "AUTO"
    else
        m.fieldRemember.titleText = "[  ] Usar apenas nesta sessão (não salvar no aparelho)"
        m.fieldRemember.badgeText = "SESSÃO"
    end if

    m.btnSecondaryAction.titleText = "← Voltar ao Catálogo"
    if m.top.hasActiveCatalog then
        m.btnSecondaryAction.subtitleText = "Manter lista atual intacta e retornar"
    else
        m.btnSecondaryAction.subtitleText = "Retornar para a Tela Inicial"
    end if
    m.btnSecondaryAction.badgeText = "VOLTAR"
end sub

sub updateFocusVisuals()
    for i = 0 to m.focusables.Count() - 1
        m.focusables[i].isFocused = (i = m.focusIndex and not m.isKeyboardOpen)
    end for

    if m.isKeyboardOpen then
        m.kbBtnConfirm.isFocused = (m.kbFocusZone = "buttons" and m.kbButtonIndex = 0)
        m.kbBtnCancel.isFocused = (m.kbFocusZone = "buttons" and m.kbButtonIndex = 1)
    else
        m.kbBtnConfirm.isFocused = false
        m.kbBtnCancel.isFocused = false
    end if
end sub

sub onBusyStateChanged()
    if m.btnLoadM3u = invalid then return
    if m.top.isBusy then
        m.btnLoadM3u.titleText = "Validando e baixando lista M3U..."
        m.btnLoadM3u.badgeText = "AGUARDE"
        m.btnConnectXtream.titleText = "Autenticando no servidor..."
        m.btnConnectXtream.badgeText = "AGUARDE"
        m.btnLoadXtreamM3u.titleText = "Baixando lista M3U do servidor..."
        m.btnLoadXtreamM3u.badgeText = "AGUARDE"
    else
        m.btnLoadM3u.titleText = "Validar e Carregar Lista M3U"
        m.btnLoadM3u.badgeText = "ATIVAR"
        m.btnConnectXtream.titleText = "Conectar via API Xtream (Padrão Fire TV)"
        m.btnConnectXtream.badgeText = "XTREAM"
        m.btnLoadXtreamM3u.titleText = "Carregar como Lista M3U Completa (get.php)"
        m.btnLoadXtreamM3u.badgeText = "M3U GET"
    end if
end sub

sub onStatusMessageChanged()
    if m.statusLabel = invalid then return
    msg = m.top.statusMessage
    if msg = "" then return
    m.statusLabel.text = SanitizeErrorMessage(msg)
    if m.top.statusIsError then
        m.statusBoxBorder.color = "0xEF5350FF"
        m.statusBoxBg.color = "0x2A1219FF"
        m.statusLabel.color = "0xFF8A80FF"
    else
        m.statusBoxBorder.color = "0x00E676FF"
        m.statusBoxBg.color = "0x0E291EFF"
        m.statusLabel.color = "0x00E676FF"
    end if
end sub

sub openKeyboardForField(targetKey as string, title as string, currentText as string)
    destroyActiveKeyboardNode()

    m.editingTarget = targetKey
    m.previousFieldText = currentText
    m.isKeyboardOpen = true
    m.kbFocusZone = "keyboard"
    m.kbButtonIndex = 0
    m.kbModalTitle.text = title

    kbNode = CreateObject("roSGNode", "Keyboard")
    if kbNode <> invalid and m.keyboardMount <> invalid then
        kbNode.showTextEditBox = true
        kbNode.text = currentText
        m.keyboardMount.appendChild(kbNode)
        if kbNode.textEditBox <> invalid then
            kbNode.textEditBox.cursorPosition = Len(currentText)
        end if
        m.activeKeyboard = kbNode
    end if

    m.keyboardOverlay.visible = true
    updateFocusVisuals()

    if m.activeKeyboard <> invalid then
        m.activeKeyboard.setFocus(true)
        if m.activeKeyboard.textEditBox <> invalid then
            m.activeKeyboard.textEditBox.cursorPosition = Len(currentText)
        end if
    else if m.kbButtonsFocusCatcher <> invalid then
        m.kbFocusZone = "buttons"
        m.kbButtonsFocusCatcher.setFocus(true)
        updateFocusVisuals()
    end if
end sub

sub closeKeyboardModal(saveChanges as boolean)
    targetEdited = m.editingTarget
    editedValue = m.previousFieldText
    if saveChanges and m.activeKeyboard <> invalid then
        editedValue = m.activeKeyboard.text.Trim()
    end if

    ' 1. Desmonta e destrói completamente o <Keyboard> antes de restaurar o foco da tela
    destroyActiveKeyboardNode()
    m.keyboardOverlay.visible = false
    m.isKeyboardOpen = false
    m.kbFocusZone = "keyboard"
    m.kbButtonIndex = 0

    ' 2. Aplica alteração SOMENTE quando saveChanges = true (Confirmar / Play);
    '    quando Voltar / Cancelar é usado, o valor anterior permanece intacto!
    if saveChanges then
        if targetEdited = "m3uName" then
            if editedValue = "" then editedValue = "Minha Lista M3U"
            m.m3uNameValue = editedValue
            m.top.m3uName = editedValue
        else if targetEdited = "m3uUrl" then
            m.m3uUrlValue = NormalizeM3uUrl(editedValue)
            m.top.m3uUrl = m.m3uUrlValue
            if m.m3uUrlValue <> "" then
                m.focusIndex = 2
            end if
        else if targetEdited = "server" then
            m.top.serverUrl = NormalizeServerUrl(editedValue)
        else if targetEdited = "user" then
            m.top.username = editedValue
        else if targetEdited = "pass" then
            m.top.password = editedValue
        end if
        refreshFieldLabels()
    end if

    ' 3. Devolve o foco determinístico ao nó folha irmão loginFocusCatcher
    restoreScreenLeafFocus()
    updateFocusVisuals()
end sub

sub triggerFocusedAction()
    if m.top.isBusy then return

    if m.focusIndex = 0 then
        openKeyboardForField("m3uName", "Nome da Lista (ex: Lista Principal)", m.m3uNameValue)
    else if m.focusIndex = 1 then
        openKeyboardForField("m3uUrl", "URL da Lista M3U / M3U8 (http://... ou https://...)", m.m3uUrlValue)
    else if m.focusIndex = 2 then
        validation = ValidateHttpUrl(m.m3uUrlValue, true)
        if not validation.isValid then
            m.top.statusIsError = true
            m.top.statusMessage = validation.errorMessage
            return
        end if
        m.m3uUrlValue = validation.normalizedUrl
        m.top.m3uUrl = m.m3uUrlValue
        m.top.statusIsError = false
        m.top.statusMessage = "Validando e baixando lista M3U de " + SanitizeUrl(m.m3uUrlValue) + " ..."
        m.top.loginAction = {
            action: "load_m3u",
            playlistName: m.m3uNameValue,
            playlistUrl: m.m3uUrlValue,
            remember: m.rememberCredentials
        }
    else if m.focusIndex = 3 then
        m.m3uUrlValue = ""
        m.top.m3uUrl = ""
        m.top.serverUrl = ""
        m.top.username = ""
        m.top.password = ""
        refreshFieldLabels()
        m.top.statusIsError = false
        m.top.statusMessage = "Fonte salva removida deste aparelho."
        m.top.loginAction = {
            action: "clear_credentials"
        }
    else if m.focusIndex = 4 then
        m.top.navigateBack = true
    else if m.focusIndex = 5 then
        openKeyboardForField("server", "Endereço do Servidor / DNS (ex: http://servidor.dominio)", m.top.serverUrl)
    else if m.focusIndex = 6 then
        openKeyboardForField("user", "Usuário da Lista", m.top.username)
    else if m.focusIndex = 7 then
        openKeyboardForField("pass", "Senha da Lista", m.top.password)
    else if m.focusIndex = 8 then
        m.rememberCredentials = not m.rememberCredentials
        refreshFieldLabels()
    else if m.focusIndex = 9 then
        srvCheck = ValidateHttpUrl(m.top.serverUrl, false)
        usr = m.top.username.Trim()
        pwd = m.top.password.Trim()
        if not srvCheck.isValid then
            m.top.statusIsError = true
            m.top.statusMessage = srvCheck.errorMessage
            return
        end if
        if usr = "" or pwd = "" then
            m.top.statusIsError = true
            m.top.statusMessage = "Informe o Usuário e a Senha antes de conectar."
            return
        end if
        m.top.serverUrl = srvCheck.normalizedUrl
        m.top.statusIsError = false
        m.top.statusMessage = "Autenticando com servidor " + SanitizeUrl(srvCheck.normalizedUrl) + " ..."
        m.top.loginAction = {
            action: "connect_xtream",
            serverUrl: srvCheck.normalizedUrl,
            username: usr,
            password: pwd,
            remember: m.rememberCredentials
        }
    else if m.focusIndex = 10 then
        srvCheck = ValidateHttpUrl(m.top.serverUrl, false)
        usr = m.top.username.Trim()
        pwd = m.top.password.Trim()
        if not srvCheck.isValid then
            m.top.statusIsError = true
            m.top.statusMessage = srvCheck.errorMessage
            return
        end if
        if usr = "" or pwd = "" then
            m.top.statusIsError = true
            m.top.statusMessage = "Informe Servidor, Usuário e Senha para gerar a lista M3U (get.php)."
            return
        end if
        generatedM3u = BuildXtreamGetPhpM3uUrl(srvCheck.normalizedUrl, usr, pwd)
        listLabel = m.m3uNameValue
        if listLabel = "" or listLabel = "Minha Lista M3U" then
            listLabel = "Lista " + usr
        end if
        m.top.serverUrl = srvCheck.normalizedUrl
        m.top.statusIsError = false
        m.top.statusMessage = "Baixando e validando lista M3U completa de " + SanitizeUrl(srvCheck.normalizedUrl) + " ..."
        m.top.loginAction = {
            action: "load_m3u",
            playlistName: listLabel,
            playlistUrl: generatedM3u,
            remember: m.rememberCredentials
        }
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false

    if m.isKeyboardOpen then
        if key = "play" then
            closeKeyboardModal(true)
            return true
        else if key = "back" then
            closeKeyboardModal(false)
            return true
        end if

        if m.kbFocusZone = "keyboard" then
            ' Quando o cursor sai da última linha do <Keyboard> com seta Baixo, transfere foco folha para kbButtonsFocusCatcher
            if key = "down" then
                m.kbFocusZone = "buttons"
                m.kbButtonIndex = 0
                if m.kbButtonsFocusCatcher <> invalid then
                    m.kbButtonsFocusCatcher.setFocus(true)
                end if
                updateFocusVisuals()
                return true
            end if
            return false
        else
            if key = "up" then
                m.kbFocusZone = "keyboard"
                updateFocusVisuals()
                if m.activeKeyboard <> invalid then
        m.activeKeyboard.setFocus(true)
        if m.activeKeyboard.textEditBox <> invalid then
            m.activeKeyboard.textEditBox.cursorPosition = Len(SafeToString(m.activeKeyboard.text, ""))
        end if
                end if
                return true
            else if key = "left" then
                m.kbButtonIndex = 0
                updateFocusVisuals()
                return true
            else if key = "right" then
                m.kbButtonIndex = 1
                updateFocusVisuals()
                return true
            else if key = "OK" then
                if m.kbButtonIndex = 0 then
                    closeKeyboardModal(true)
                else
                    closeKeyboardModal(false)
                end if
                return true
            end if
            return true
        end if
    end if

    if key = "back" then
        m.top.navigateBack = true
        return true
    else if key = "down" then
        ' Coluna Esquerda: 0..4 | Coluna Direita: 5..10
        if m.focusIndex >= 0 and m.focusIndex < 4 then
            m.focusIndex = m.focusIndex + 1
            updateFocusVisuals()
        else if m.focusIndex >= 5 and m.focusIndex < 10 then
            m.focusIndex = m.focusIndex + 1
            updateFocusVisuals()
        end if
        return true
    else if key = "up" then
        if m.focusIndex > 0 and m.focusIndex <= 4 then
            m.focusIndex = m.focusIndex - 1
            updateFocusVisuals()
        else if m.focusIndex > 5 and m.focusIndex <= 10 then
            m.focusIndex = m.focusIndex - 1
            updateFocusVisuals()
        end if
        return true
    else if key = "right" then
        if m.focusIndex <= 4 then
            mappedRight = m.focusIndex + 5
            if mappedRight > 10 then mappedRight = 10
            m.focusIndex = mappedRight
            updateFocusVisuals()
        end if
        return true
    else if key = "left" then
        if m.focusIndex >= 5 then
            mappedLeft = m.focusIndex - 5
            if mappedLeft > 4 then mappedLeft = 4
            if mappedLeft < 0 then mappedLeft = 0
            m.focusIndex = mappedLeft
            updateFocusVisuals()
        end if
        return true
    else if key = "OK" or key = "play" then
        triggerFocusedAction()
        return true
    end if

    return false
end function
