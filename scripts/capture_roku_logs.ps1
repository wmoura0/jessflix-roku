# =============================================================================
# capture_roku_logs.ps1 - Captura de Logs do Depurador Roku (Porta 8085)
# Compativel 100% com Windows PowerShell 5.1 e PowerShell 7+
# =============================================================================
param(
    [string]$RokuIp = '192.168.100.69',
    [int]$Port = 8085,
    [string]$OutputFile = 'roku_debugger_log.txt'
)

$ErrorActionPreference = 'Continue'

Write-Host '=================================================================' -ForegroundColor Cyan
Write-Host " JESSFLIX ROKU - CAPTURA DE LOGS DO DEPURADOR (PORTA $Port) " -ForegroundColor Cyan
Write-Host '=================================================================' -ForegroundColor Cyan
Write-Host "Alvo: $RokuIp : $Port" -ForegroundColor Yellow
Write-Host "Arquivo de log: $OutputFile" -ForegroundColor Yellow
Write-Host 'Pressione Ctrl+C para encerrar.' -ForegroundColor Gray
Write-Host ''

Write-Host "[INFO] Conectando a $RokuIp na porta $Port..." -ForegroundColor Cyan

$tcpClient = New-Object System.Net.Sockets.TcpClient
$stream = $null
$reader = $null

try {
    $asyncResult = $tcpClient.BeginConnect($RokuIp, $Port, $null, $null)
    $connected = $asyncResult.AsyncWaitHandle.WaitOne(3000, $false)
    if (-not $connected -or -not $tcpClient.Connected) {
        Write-Host ''
        Write-Host "[AVISO] Nao foi possivel conectar na porta $Port em $RokuIp." -ForegroundColor Red
        Write-Host ''
        Write-Host 'No Roku OS 16+, o acesso externo a portas de depuracao pode estar em modo Limited.' -ForegroundColor Yellow
        Write-Host 'Para liberar no controle remoto da sua Roku TV:' -ForegroundColor White
        Write-Host ' 1. Acesse: Configuracoes - Sistema - Configuracoes avancadas do sistema' -ForegroundColor White
        Write-Host ' 2. Selecione: Controle por apps moveis' -ForegroundColor White
        Write-Host ' 3. Altere de Limited para Padrao ou Permitido.' -ForegroundColor White
        Write-Host ''
        return
    }

    Write-Host "[CONECTADO] Sessao de depuracao ativa na porta $Port!" -ForegroundColor Green
    $stream = $tcpClient.GetStream()
    $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)

    $headerText = '--- LOG CAPTURADO JESSFLIX ROKU - ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ---'
    Set-Content -Path $OutputFile -Value $headerText -Encoding Ascii

    while ($tcpClient.Connected) {
        if ($stream.DataAvailable) {
            $line = $reader.ReadLine()
            if ($line -ne $null) {
                $safeLine = $line -replace 'password=[^&"\s]+', 'password=***'
                $safeLine = $safeLine -replace '"password":"[^"]+"', '"password":"***"'

                Write-Host $safeLine
                Add-Content -Path $OutputFile -Value $safeLine -Encoding Ascii
            }
        } else {
            Start-Sleep -Milliseconds 50
        }
    }
}
catch {
    Write-Host "[ERRO] Excecao na comunicacao: $($_.Exception.Message)" -ForegroundColor Red
}
finally {
    if ($reader -ne $null) {
        $reader.Close()
        $reader.Dispose()
    }
    if ($stream -ne $null) {
        $stream.Close()
        $stream.Dispose()
    }
    if ($tcpClient -ne $null) {
        $tcpClient.Close()
    }
    Write-Host ''
    Write-Host "[CONCLUIDO] Sessao de captura finalizada. Arquivo: $OutputFile" -ForegroundColor Cyan
}
