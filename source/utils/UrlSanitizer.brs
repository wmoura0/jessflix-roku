' =============================================================================
' UrlSanitizer.brs — Utilitário de segurança para mascarar credenciais em URLs e logs
' Paridade com lib/services/url_sanitizer.dart da referência Fire TV
' NUNCA registra senhas ou URLs completas contendo credenciais em logs
' =============================================================================

' Mascara usuário, senha e tokens sensíveis de uma URL ou texto para exibição ou log seguro
function SanitizeUrl(rawUrl as string) as string
    if rawUrl = invalid or Len(rawUrl.Trim()) = 0 then return ""

    clean = rawUrl.Trim()

    ' 1. Mascara parâmetros de query sensíveis (password, pass, username, token, etc.)
    sensitiveKeys = ["username", "user", "usr", "u", "password", "pass", "pwd", "passwd", "p", "token", "access_token", "key", "secret", "auth", "api_key"]
    for each k in sensitiveKeys
        regexQuery = CreateObject("roRegex", "([?&]" + k + "=)([^&\s]+)", "i")
        clean = regexQuery.ReplaceAll(clean, "\1***")
    end for

    ' 2. Mascara credenciais no formato http://user:pass@host
    regexAuth = CreateObject("roRegex", "(https?://)([^:@\s/]+):([^@\s/]+)@", "i")
    clean = regexAuth.ReplaceAll(clean, "\1***:***@")

    ' 3. Mascara rotas padrão Xtream Codes: /live/user/pass/123.m3u8, /movie/user/pass/123.mp4, /series/user/pass/123.mp4
    regexXtreamTyped = CreateObject("roRegex", "(/(?:live|movie|series)/)([^/\s]+)/([^/\s]+)/([0-9]+(?:\.[a-zA-Z0-9]+)?)", "i")
    clean = regexXtreamTyped.ReplaceAll(clean, "\1***/***/\4")

    ' 4. Mascara rotas diretas legadas Xtream: http://host:port/user/pass/123.ts (sem destruir posters .jpg/.png/.webp)
    regexXtreamDirect = CreateObject("roRegex", "(https?://[^/\s]+/)(?!live/|movie/|series/|player_api|get\.php)([^/\s]+)/([^/\s]+)/([0-9]+(?:\.(?:ts|m3u8|mp4|mkv|avi|flv|mov|wmv))?)(?=[?#\s]|$)", "i")
    clean = regexXtreamDirect.ReplaceAll(clean, "\1***/***/\4")

    return clean
end function

' Limpa mensagens de erro que possam conter URLs ou parâmetros com credenciais embutidas
function SanitizeErrorMessage(message as string) as string
    if message = invalid or Len(message) = 0 then return ""
    return SanitizeUrl(message)
end function

' Normaliza o endereço base do servidor Xtream garantindo http:// ou https:// e removendo barras finais
function NormalizeServerUrl(rawServerUrl as string) as string
    if rawServerUrl = invalid then return ""
    trimmed = rawServerUrl.Trim()
    if Len(trimmed) = 0 then return ""

    lowerText = LCase(trimmed)
    if Left(lowerText, 7) <> "http://" and Left(lowerText, 8) <> "https://" then
        trimmed = "http://" + trimmed
    end if

    while Right(trimmed, 1) = "/"
        trimmed = Left(trimmed, Len(trimmed) - 1)
    end while

    return trimmed
end function

' Normaliza uma URL completa de lista M3U/M3U8 preservando caminho e query string exatamente como fornecidos
function NormalizeM3uUrl(rawM3uUrl as string) as string
    if rawM3uUrl = invalid then return ""
    trimmed = rawM3uUrl.Trim()
    if Len(trimmed) = 0 then return ""

    lowerText = LCase(trimmed)
    if Left(lowerText, 7) <> "http://" and Left(lowerText, 8) <> "https://" then
        trimmed = "http://" + trimmed
    end if

    return trimmed
end function

' Valida sintaticamente uma URL HTTP/HTTPS (para M3U ou Servidor Xtream) antes de disparar rede
function ValidateHttpUrl(rawUrl as string, isM3u = true as boolean) as object
    if rawUrl = invalid or Len(rawUrl.Trim()) = 0 then
        msgEmpty = "Informe a URL completa da lista M3U (ex: http://servidor.com/get.php?...)."
        if not isM3u then msgEmpty = "Informe o endereço do servidor Xtream (ex: http://servidor.com:8080)."
        return {
            isValid: false,
            normalizedUrl: "",
            errorMessage: msgEmpty
        }
    end if

    normUrl = ""
    if isM3u then
        normUrl = NormalizeM3uUrl(rawUrl)
    else
        normUrl = NormalizeServerUrl(rawUrl)
    end if

    if Instr(1, normUrl, " ") > 0 then
        return {
            isValid: false,
            normalizedUrl: normUrl,
            errorMessage: "A URL contém espaços em branco inválidos. Revise o endereço digitado."
        }
    end if

    lowerUrl = LCase(normUrl)
    afterScheme = ""
    if Left(lowerUrl, 7) = "http://" then
        afterScheme = Mid(normUrl, 8)
    else if Left(lowerUrl, 8) = "https://" then
        afterScheme = Mid(normUrl, 9)
    else
        return {
            isValid: false,
            normalizedUrl: normUrl,
            errorMessage: "A URL deve iniciar com http:// ou https://."
        }
    end if

    slashIdx = Instr(1, afterScheme, "/")
    hostPort = afterScheme
    if slashIdx > 0 then
        hostPort = Left(afterScheme, slashIdx - 1)
    end if

    hasDotOrColon = (Instr(1, hostPort, ".") > 0 or Instr(1, hostPort, ":") > 0 or LCase(hostPort) = "localhost")
    if Len(hostPort) < 3 or not hasDotOrColon then
        return {
            isValid: false,
            normalizedUrl: normUrl,
            errorMessage: "Domínio ou IP inválido na URL informada. Verifique o endereço do servidor."
        }
    end if

    return {
        isValid: true,
        normalizedUrl: normUrl,
        errorMessage: ""
    }
end function

' Gera chave de escopo estável por servidor e usuário Xtream (segura para qualquer thread)
function BuildAccountScopeKey(serverUrl as string, username as string) as string
    if serverUrl = invalid or username = invalid then return "unconfigured_scope"
    regexClean = CreateObject("roRegex", "[^a-zA-Z0-9]", "")
    cleanServer = regexClean.ReplaceAll(LCase(NormalizeServerUrl(serverUrl)), "_")
    cleanUser = regexClean.ReplaceAll(LCase(username.Trim()), "_")
    if cleanServer = "" or cleanUser = "" then return "unconfigured_scope"
    if Len(cleanServer) > 36 then cleanServer = Left(cleanServer, 36)
    if Len(cleanUser) > 24 then cleanUser = Left(cleanUser, 24)
    return "xt_" + cleanServer + "_" + cleanUser
end function

' Gera chave de escopo determinística e segura para uma lista M3U sem expor senhas no nome da chave
function BuildM3uScopeKey(playlistUrl as string) as string
    if playlistUrl = invalid or Len(playlistUrl.Trim()) = 0 then return "unconfigured_scope"
    norm = NormalizeM3uUrl(playlistUrl)

    ' Extrai apenas o host para legibilidade e aplica hash djb2 positivo na URL completa
    lowerNorm = LCase(norm)
    afterScheme = lowerNorm
    if Left(lowerNorm, 7) = "http://" then
        afterScheme = Mid(lowerNorm, 8)
    else if Left(lowerNorm, 8) = "https://" then
        afterScheme = Mid(lowerNorm, 9)
    end if

    slashIdx = Instr(1, afterScheme, "/")
    hostOnly = afterScheme
    if slashIdx > 0 then hostOnly = Left(afterScheme, slashIdx - 1)

    cleanHost = ""
    for i = 1 to Len(hostOnly)
        chCode = Asc(Mid(hostOnly, i, 1))
        if (chCode >= 97 and chCode <= 122) or (chCode >= 48 and chCode <= 57) then
            cleanHost = cleanHost + Chr(chCode)
        else
            cleanHost = cleanHost + "_"
        end if
        if Len(cleanHost) >= 24 then exit for
    end for

    hashVal = 5381
    for j = 1 to Len(lowerNorm)
        cCode = Asc(Mid(lowerNorm, j, 1))
        hashVal = (((hashVal mod 65000000) * 33) + cCode) mod 1073741824
    end for
    hashInt = int(hashVal)
    if hashInt < 0 then hashInt = -hashInt

    return "m3u_" + cleanHost + "_" + LCase(StrI(hashInt, 16).Trim())
end function

' Codifica componente de URL (RFC 3986 Percent-Encoding com suporte completo a UTF-8)
' em BrightScript puro (roByteArray), seguro para uso na Render Thread e em Tasks
' sem depender de roUrlTransfer.Escape().
function PercentEncodeComponent(rawVal as dynamic) as string
    if rawVal = invalid then return ""
    t = type(rawVal)
    strVal = ""
    if t = "roString" or t = "String" then
        strVal = rawVal
    else if t = "roInt" or t = "roInteger" or t = "Integer" or t = "LongInteger" then
        strVal = rawVal.ToStr().Trim()
    else
        return ""
    end if

    if Len(strVal) = 0 then return ""

    ba = CreateObject("roByteArray")
    ba.FromAsciiString(strVal)
    return PercentEncodeBytes(ba)
end function

function PercentEncodeBytes(ba as object) as string
    hexChars = "0123456789ABCDEF"
    encoded = ""

    for i = 0 to ba.Count() - 1
        b = ba[i]
        isAlphaUpper = (b >= 65 and b <= 90)
        isAlphaLower = (b >= 97 and b <= 122)
        isDigit = (b >= 48 and b <= 57)
        isUnreservedMark = (b = 45 or b = 95 or b = 46 or b = 126)

        if isAlphaUpper or isAlphaLower or isDigit or isUnreservedMark then
            encoded = encoded + Chr(b)
        else
            hi = Int(b / 16)
            lo = b mod 16
            encoded = encoded + "%" + Mid(hexChars, hi + 1, 1) + Mid(hexChars, lo + 1, 1)
        end if
    end for

    return encoded
end function

function SanitizePlaybackMessage(message as string, request as dynamic) as string
    clean = SanitizeErrorMessage(message)
    if request <> invalid and request.redactValues <> invalid then
        for each secret in request.redactValues
            if secret <> "" then
                clean = clean.Replace(secret, "***")
                clean = clean.Replace(PercentEncodeComponent(secret), "***")
            end if
        end for
    end if
    clean = CreateObject("roRegex", "https?://[^\s""<>]+", "i").ReplaceAll(clean, "[URL omitida]")
    clean = CreateObject("roRegex", "(token|password|username|secret)[ :=]+[^\s,;]+", "i").ReplaceAll(clean, "[dado protegido]")
    return clean
end function

' Redimensiona URLs TMDB para caber com folga na resolucao UI 1280x720 / FHD sem estourar VRAM
' nem disparar sg.scene.bitmap.big (ex.: substitui w780, original, w1280, w600_and_h900_bestv2 por w342).
function OptimizeTmdbImageUrl(rawUrl as dynamic, isBackdrop = false as boolean) as string
    if rawUrl = invalid then return ""
    t = type(rawUrl)
    if t <> "roString" and t <> "String" then return ""
    u = rawUrl.Trim()
    if u = "" then return ""
    lu = LCase(u)
    if Instr(1, lu, "image.tmdb.org/t/p/") = 0 then return u
    targetSize = "w342"
    if isBackdrop and Instr(1, lu, "h900") = 0 and Instr(1, lu, "w600") = 0 then
        ' Para backdrops/posters em 1280x720, w342 garante altura <= 513px mesmo em artes portrait
        targetSize = "w342"
    end if
    re = CreateObject("roRegex", "/t/p/(original|w1280|w780|w600_and_h900_bestv2|w500)/", "i")
    return re.ReplaceAll(u, "/t/p/" + targetSize + "/")
end function
