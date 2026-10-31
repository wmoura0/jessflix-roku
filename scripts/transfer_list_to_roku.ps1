# =============================================================================
# transfer_list_to_roku.ps1 - Transferencia Segura da Lista para a Roku TV via LAN
# Envia a mesma lista M3U ou conta Xtream do Fire TV para o JessFlix Roku pela
# rede local (ECP porta 8060) sem digitar no controle remoto e sem gravar
# senhas ou credenciais em nenhum arquivo do codigo-fonte.
# =============================================================================
param(
    [string]$RokuIp = "",
    [string]$M3uUrl = "",
    [string]$PlaylistName = "Lista JessFlix",
    [string]$ServerUrl = "",
    [string]$Username = "",
    [string]$Password = "",
    [ValidateSet("xtream", "m3u_get")]
    [string]$AccountMode = "xtream",
    [switch]$LaunchApp
)

$ErrorActionPreference = "Stop"

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " JESSFLIX ROKU TV - TRANSFERENCIA DE LISTA PELA REDE LOCAL (LAN)" -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

if ([string]::IsNullOrWhiteSpace($RokuIp)) {
    $RokuIp = (Read-Host "Informe o IP da sua Roku TV (exibido em Configuracoes na TV, ex: 192.168.1.50)").Trim()
}
if ([string]::IsNullOrWhiteSpace($RokuIp)) {
    throw "IP da Roku TV nao informado."
}

$queryPairs = @()

if (-not [string]::IsNullOrWhiteSpace($M3uUrl)) {
    $queryPairs += "m3u_url=" + [System.Uri]::EscapeDataString($M3uUrl.Trim())
    $queryPairs += "m3u_name=" + [System.Uri]::EscapeDataString($PlaylistName.Trim())
} elseif (-not [string]::IsNullOrWhiteSpace($ServerUrl)) {
    if ([string]::IsNullOrWhiteSpace($Username)) {
        $Username = (Read-Host "Informe o Usuario da lista").Trim()
    }
    if ([string]::IsNullOrWhiteSpace($Password)) {
        $secPwd = Read-Host "Informe a Senha da lista" -AsSecureString
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPwd)
        try {
            $Password = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
        } finally {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    }
    $queryPairs += "server_url=" + [System.Uri]::EscapeDataString($ServerUrl.Trim())
    $queryPairs += "username=" + [System.Uri]::EscapeDataString($Username)
    $queryPairs += "password=" + [System.Uri]::EscapeDataString($Password)
    $queryPairs += "m3u_name=" + [System.Uri]::EscapeDataString($PlaylistName.Trim())
    $queryPairs += "mode=" + [System.Uri]::EscapeDataString($AccountMode)
} else {
    Write-Host "`nEscolha como deseja enviar a mesma lista do seu Fire TV:" -ForegroundColor Yellow
    Write-Host "  [1] Informar URL completa da lista M3U / M3U8"
    Write-Host "  [2] Informar Servidor/DNS + Usuario + Senha (API Xtream igual ao Fire TV)"
    Write-Host "  [3] Informar Servidor/DNS + Usuario + Senha (converter em M3U get.php)"
    $choice = (Read-Host "Opcao (1, 2 ou 3)").Trim()

    if ($choice -eq "1") {
        $inputM3u = (Read-Host "Cole a URL http://... da sua lista M3U").Trim()
        if ([string]::IsNullOrWhiteSpace($inputM3u)) { throw "URL M3U vazia." }
        $queryPairs += "m3u_url=" + [System.Uri]::EscapeDataString($inputM3u)
        $queryPairs += "m3u_name=" + [System.Uri]::EscapeDataString($PlaylistName.Trim())
    } else {
        $inputSrv = (Read-Host "Servidor / DNS usado no Fire TV (ex: http://servidor.dominio)").Trim()
        $inputUsr = (Read-Host "Usuario").Trim()
        $secPwd = Read-Host "Senha" -AsSecureString
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPwd)
        $plainPwd = ""
        try {
            $plainPwd = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
        } finally {
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
        if ([string]::IsNullOrWhiteSpace($inputSrv) -or [string]::IsNullOrWhiteSpace($inputUsr) -or [string]::IsNullOrWhiteSpace($plainPwd)) {
            throw "Servidor, Usuario e Senha sao obrigatorios."
        }
        $selMode = if ($choice -eq "3") { "m3u_get" } else { "xtream" }
        $queryPairs += "server_url=" + [System.Uri]::EscapeDataString($inputSrv)
        $queryPairs += "username=" + [System.Uri]::EscapeDataString($inputUsr)
        $queryPairs += "password=" + [System.Uri]::EscapeDataString($plainPwd)
        $queryPairs += "m3u_name=" + [System.Uri]::EscapeDataString($PlaylistName.Trim())
        $queryPairs += "mode=" + $selMode
    }
}

$endpointPath = if ($LaunchApp) { "/launch/dev" } else { "/input" }
$targetEndpoint = "http://${RokuIp}:8060${endpointPath}?" + ($queryPairs -join "&")

Write-Host "`nEnviando configuracao para a Roku TV em http://${RokuIp}:8060${endpointPath} ..." -ForegroundColor Cyan
$resp = Invoke-WebRequest -Uri $targetEndpoint -Method Post -UseBasicParsing -TimeoutSec 15
Write-Host "[OK] Resposta da Roku TV: HTTP $($resp.StatusCode). Sua lista ja esta sendo validada e salva automaticamente na TV!" -ForegroundColor Green
