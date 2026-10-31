' =============================================================================
' HttpDiagnostics.brs — Coleta e Registro Seguro de Telemetria de Rede (Zero Credenciais)
' Registra código HTTP, headers, bytes recebidos, assinaturas (JSON/M3U/HTML) e erros
' sem NUNCA vazar usuários, senhas ou tokens privados.
' =============================================================================

function InspectHttpResponsePayload(bodyText as string, httpCode as integer, contentType as string, contentLengthStr as string, stageNumber as integer, stageName as string) as object
    body = SafeToString(bodyText, "")
    bodyLen = Len(body)
    trimmed = body.Trim()

    startsExtM3u = false
    isHtml = false
    isJson = false

    if Len(trimmed) >= 7 and Left(UCase(trimmed), 7) = "#EXTM3U" then
        startsExtM3u = true
    end if

    headLower = LCase(Left(trimmed, 120))
    if Left(headLower, 14) = "<!doctype html" or Left(headLower, 5) = "<html" or Instr(1, headLower, "<head") > 0 or Instr(1, headLower, "<body") > 0 then
        isHtml = true
    end if

    if Left(trimmed, 1) = "{" or Left(trimmed, 1) = "[" then
        isJson = true
    end if

    ' Amostra sanitizada dos primeiros 140 caracteres
    headLen = 140
    if Len(trimmed) < headLen then headLen = Len(trimmed)
    rawSnippet = Left(trimmed, headLen)
    sanitizedSnippet = SanitizeErrorMessage(rawSnippet)

    summaryMsg = "Etapa " + stageNumber.ToStr() + " (" + stageName + "): HTTP " + httpCode.ToStr()
    if contentType <> "" then summaryMsg = summaryMsg + " | " + contentType
    summaryMsg = summaryMsg + " | " + bodyLen.ToStr() + " bytes"
    if startsExtM3u then summaryMsg = summaryMsg + " | Formato #EXTM3U"
    if isJson then summaryMsg = summaryMsg + " | Formato JSON"
    if isHtml then summaryMsg = summaryMsg + " | Resposta HTML (Página web/bloqueio)"

    return {
        stageNumber: stageNumber,
        stageName: stageName,
        httpCode: httpCode,
        contentType: contentType,
        contentLength: contentLengthStr,
        actualBytes: bodyLen,
        snippet: sanitizedSnippet,
        startsExtM3u: startsExtM3u,
        isHtml: isHtml,
        isJson: isJson,
        summary: summaryMsg
    }
end function
