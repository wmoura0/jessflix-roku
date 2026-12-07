# =============================================================================
# deploy_roku.ps1 — Script de Deploy Direto para a Roku TV via Rede Local (HTTP Digest)
# Uso: .\scripts\deploy_roku.ps1 -RokuIp "192.168.1.XXX" -DevPassword "SUA_SENHA_DEV"
# =============================================================================
param(
    [Parameter(Mandatory=$true)]
    [string]$RokuIp,

    [Parameter(Mandatory=$true)]
    [string]$DevPassword,

    [string]$OutputZipName = "jessflix_roku_v3.0.2.zip"
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot
$packageScript = Join-Path $PSScriptRoot "package_roku.ps1"

# 1. Empacota e valida antes de enviar
& $packageScript -ProjectRoot $projectRoot -OutputZipName $OutputZipName

$zipPath = Join-Path $projectRoot ("out\" + $OutputZipName)

Write-Host "[DEPLOY] Enviando comando Home keypress via ECP para preparar a Roku TV ($RokuIp)..." -ForegroundColor Yellow
try {
    & curl.exe -s -d "" "http://${RokuIp}:8060/keypress/Home" | Out-Null
    Start-Sleep -Seconds 1
} catch {
    Write-Warning "Não foi possível acionar a porta ECP 8060. Verifique se o IP está correto."
}

Write-Host "[DEPLOY] Enviando pacote $OutputZipName para http://${RokuIp}/plugin_install ..." -ForegroundColor Cyan
& curl.exe --user "rokudev:${DevPassword}" --digest -s -S `
    -F "mysubmit=Install" `
    -F "archive=@${zipPath}" `
    "http://${RokuIp}/plugin_install" -o "$projectRoot\out\deploy_response.html"

if ($LASTEXITCODE -eq 0) {
    Write-Host "[DEPLOY] Upload concluído! Verifique a tela da sua Roku TV e o log Telnet na porta 8085." -ForegroundColor Green
} else {
    Write-Error "[DEPLOY] Falha ao instalar o pacote na Roku TV (Código $LASTEXITCODE)."
}
