' =============================================================================
' AppTheme.brs — Paleta oficial de cores e constantes visuais do JessFlix
' Espelha exatamente os tokens de lib/theme/app_colors.dart do projeto Android
' =============================================================================
function GetAppTheme() as object
    return {
        ' 1. Azul principal (#3EA6FF)
        primary: "0x3EA6FFFF",
        ' 2. Azul escuro de superfície (#1E2C42)
        surfaceSecondary: "0x1E2C42FF",
        surfaceElevated: "0x24354FFF",
        ' 3. Ciano de seleção / Foco D-Pad (#00E5FF)
        focusCyan: "0x00E5FFFF",
        focusFillTint: "0x163854FF",
        ' 4. Fundo profundo (#070F18) e bordas discretas (#26394F)
        background: "0x070F18FF",
        backgroundHeader: "0x0B1624FF",
        borderSubtle: "0x26394FFF",
        divider: "0x1B2838FF",
        ' 5. Cores neutras para contraste à distância na TV
        textPrimary: "0xF5F8FCFF",
        textSecondary: "0x8DAEC4FF",
        textMuted: "0x64748BFF",
        ' 6. Cores funcionais de status
        success: "0x00E676FF",
        warning: "0xFFB300FF",
        error: "0xEF5350FF"
    }
end function

' Formata segundos em string amigável HH:MM:SS ou MM:SS (paridade com PlaybackProgressService.formatDuration)
function FormatDurationSeconds(totalSeconds as integer) as string
    if totalSeconds <= 0 then return "00:00"

    hours = Int(totalSeconds / 3600)
    remainder = totalSeconds mod 3600
    minutes = Int(remainder / 60)
    seconds = remainder mod 60

    mStr = Right("0" + minutes.ToStr(), 2)
    sStr = Right("0" + seconds.ToStr(), 2)

    if hours > 0 then
        hStr = Right("0" + hours.ToStr(), 2)
        return hStr + ":" + mStr + ":" + sStr
    end if

    return mStr + ":" + sStr
end function
