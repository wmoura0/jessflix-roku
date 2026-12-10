' =============================================================================
' Main.brs — Ponto de entrada nativo do aplicativo JessFlix para Roku TV
' =============================================================================
sub Main(args as dynamic)
    print "[BOOT] Main started"
    installedVer = "3.2.3"
    appInfo = CreateObject("roAppInfo")
    if appInfo <> invalid then
        rawManifestVer = appInfo.GetVersion()
        if rawManifestVer <> invalid and rawManifestVer.Trim() <> "" and rawManifestVer.Trim() <> "0.0.0" then
            vParts = rawManifestVer.Trim().Split(".")
            if vParts.Count() >= 3 then
                installedVer = vParts[0] + "." + vParts[1] + "." + vParts[2]
            else
                installedVer = rawManifestVer.Trim()
            end if
        end if
    end if
    ' v3.2.3 — sincronizado dinamicamente com roAppInfo().GetVersion() do manifest instalado
    print "[JESSFLIX_LOG][APP_START] Inicializando aplicativo JessFlix Roku TV v" + installedVer + "..."

    screen = CreateObject("roSGScreen")
    if screen = invalid then
        print "[JESSFLIX][FATAL] Falha ao criar roSGScreen."
        return
    end if

    m.port = CreateObject("roMessagePort")
    screen.setMessagePort(m.port)

    ' Configura nós globais compartilhados de tema e estado da sessão
    m.global = screen.getGlobalNode()
    if m.global <> invalid then
        m.global.addFields({
            appVersion: installedVer,
            themePrimary: "0x3EA6FFFF",
            themeSurface: "0x1E2C42FF",
            themeFocusCyan: "0x00E5FFFF",
            themeBackground: "0x070F18FF",
            themeBorderSubtle: "0x26394FFF",
            themeTextPrimary: "0xF5F8FCFF",
            themeTextSecondary: "0x8DAEC4FF",
            themeTextMuted: "0x64748BFF",
            themeSuccess: "0x00E676FF",
            themeWarning: "0xFFB300FF",
            themeError: "0xEF5350FF",
            activeServerUrl: "",
            activeUsername: "",
            activeAccountStatus: "Nenhuma lista configurada",
            activeExpiration: "Indeterminado",
            isAuthenticated: false
        })
    end if

    ' Carrega a cena raiz SceneGraph (MainScene) e valida instanciação
    scene = screen.CreateScene("MainScene")
    if scene = invalid then
        print "[JESSFLIX][FATAL] CreateScene('MainScene') retornou invalid. Verifique o console BrightScript (porta 8085)."
        return
    end if

    ' Registra observador de saída na porta de mensagens da Main Thread
    scene.observeField("exitApp", m.port)

    screen.show()

    ' Sinaliza para a MainScene argumentos externos de inicialização ou provisionamento LAN (sem logar credenciais)
    if args <> invalid and type(args) = "roAssociativeArray" then
        hasProvisionArgs = (args.m3u_url <> invalid or args.server_url <> invalid or args.contentId <> invalid)
        if hasProvisionArgs then
            scene.launchArgs = args
        end if
    end if

    ' Loop principal de eventos do sistema Roku
    while true
        msg = wait(0, m.port)
        msgType = type(msg)

        if msgType = "roSGScreenEvent" then
            if msg.isScreenClosed() then
                print "[JESSFLIX] Encerrando aplicativo JessFlix Roku TV."
                exit while
            end if
        else if msgType = "roSGNodeEvent" then
            field = msg.getField()
            if field = "exitApp" and msg.getData() = true then
                print "[JESSFLIX] Solicitação de saída confirmada pelo usuário."
                screen.close()
                exit while
            end if
        end if
    end while
end sub
