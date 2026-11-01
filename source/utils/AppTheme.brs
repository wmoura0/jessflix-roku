' =============================================================================
' AppTheme.brs — Paleta oficial de cores e constantes visuais do JessFlix
' Tokens do arquivo Figma aprovado JessFlix — UI Roku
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
        textPrimary: "0xF7F7FAFF",
        textSecondary: "0x9E9EA8FF",
        textMuted: "0x9E9EA8FF",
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
