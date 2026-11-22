' =============================================================================
' AppTheme.brs — Paleta oficial de cores e escala tipográfica 10-foot v1.7.5
' Alto contraste para leitura confortável à distância em TV (Roku Express FHD)
' =============================================================================
function GetAppTheme() as object
    ' Legacy key focusCyan remains an API alias; its value is the approved red.
    return {
        primary: "0xEB040BFF",
        surfaceSecondary: "0x121214FF",
        surfaceElevated: "0x29292EFF",
        focusCyan: "0xEB040BFF",
        focusFillTint: "0x1F0004FF",
        background: "0x030304FF",
        backgroundHeader: "0x030303FF",
        borderSubtle: "0x29292EFF",
        divider: "0x29292EFF",
        textPrimary: "0xFAFAFFFF",
        textSecondary: "0xCFCFD9FF",
        textMuted: "0xB8B8C6FF",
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

' Escala tipográfica global v1.7.5 ampliada para leitura real em TV (10-foot UI / 1920x1080)
function GetTypography() as object
    return {
        small: 26,
        metadata: 27,
        card: 28,
        body: 29,
        cardLarge: 30,
        searchField: 33,
        sectionCompact: 34,
        section: 35,
        titleCompact: 48,
        title: 50,
        hero: 52
    }
end function
