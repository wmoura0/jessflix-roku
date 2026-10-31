' =============================================================================
' InputListenerTask.brs — Escuta eventos externos ECP (POST http://<IP>:8060/input)
' Permite enviar m3u_url (e m3u_name) ou server_url/username/password via LAN.
' Nunca imprime URLs completas, usuários ou senhas no console.
' =============================================================================
sub init()
    m.top.functionName = "listenForExternalInput"
end sub

sub listenForExternalInput()
    inputObj = CreateObject("roInput")
    if inputObj = invalid then return

    msgPort = CreateObject("roMessagePort")
    inputObj.SetMessagePort(msgPort)

    while true
        evt = wait(0, msgPort)
        if evt <> invalid and type(evt) = "roInputEvent" then
            info = evt.GetInfo()
            if info <> invalid and type(info) = "roAssociativeArray" then
                m3uUrl = SafeToString(info.m3u_url, SafeToString(info.m3uUrl, ""))
                m3uName = SafeToString(info.m3u_name, SafeToString(info.m3uName, "Lista JessFlix"))
                srvUrl = SafeToString(info.server_url, SafeToString(info.serverUrl, ""))
                usrName = SafeToString(info.username, "")
                usrPass = SafeToString(info.password, "")
                transferMode = LCase(SafeToString(info.mode, ""))

                if m3uUrl <> "" then
                    print "[JESSFLIX] Lista M3U recebida via rede local: " + SanitizeUrl(m3uUrl)
                    m.top.receivedPayload = {
                        sourceType: "m3u",
                        m3uUrl: m3uUrl,
                        m3uName: m3uName
                    }
                else if srvUrl <> "" and usrName <> "" and usrPass <> "" then
                    print "[JESSFLIX] Credenciais de servidor recebidas via rede local: " + SanitizeUrl(srvUrl)
                    if transferMode = "m3u_get" or transferMode = "get_php" then
                        builtM3u = BuildXtreamGetPhpM3uUrl(srvUrl, usrName, usrPass)
                        m.top.receivedPayload = {
                            sourceType: "m3u",
                            m3uUrl: builtM3u,
                            m3uName: m3uName
                        }
                    else
                        m.top.receivedPayload = {
                            sourceType: "xtream",
                            serverUrl: srvUrl,
                            username: usrName,
                            password: usrPass
                        }
                    end if
                end if
            end if
        end if
    end while
end sub
