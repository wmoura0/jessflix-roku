# =============================================================================
# package_roku.ps1 - Empacotador Oficial e Validador Estatico para Roku OS
# Gera out/jessflix_roku_v2.0.0.zip com barras POSIX ('/') na raiz sem
# sobrescrever pacotes anteriores (jessflix_roku_dev.zip e jessflix_roku_v1.1.0.zip).
# =============================================================================
param(
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$OutputZipName = "jessflix_roku_v3.2.2.zip"
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

Write-Host "=== JESSFLIX ROKU v3.2.2 - VALIDACAO ESTATICA E EMPACOTAMENTO ===" -ForegroundColor Cyan

$ProtectedPackages = @("jessflix_roku_v3.2.1.zip", "jessflix_roku_v3.2.0.zip", "jessflix_roku_v3.1.1.zip", "jessflix_roku_v3.1.0.zip", "jessflix_roku_v3.0.3.zip", "jessflix_roku_v3.0.2.zip", "jessflix_roku_v3.0.1.zip", "jessflix_roku_v3.0.0.zip", "jessflix_roku_v2.1.3.zip", "jessflix_roku_v2.1.2.zip", "jessflix_roku_v2.1.1.zip", "jessflix_roku_v2.1.0.zip", "jessflix_roku_v2.0.2.zip", "jessflix_roku_v2.0.1.zip", "jessflix_roku_v2.0.0.zip", "jessflix_roku_v1.8.0.zip", "jessflix_roku_v1.7.9.zip", "jessflix_roku_v1.7.8_hotfix2.zip", "jessflix_roku_v1.7.8_hotfix1.zip", "jessflix_roku_v1.7.8.zip", "jessflix_roku_v1.7.7.zip", "jessflix_roku_v1.7.6.zip", "jessflix_roku_v1.7.5.zip", "jessflix_roku_v1.7.4.zip", "jessflix_roku_v1.7.3.zip", "jessflix_roku_v1.7.2.zip", "jessflix_roku_v1.7.1.zip", "jessflix_roku_v1.7.0.zip", "jessflix_roku_v1.6.0.zip", "jessflix_roku_v1.5.5.zip", "jessflix_roku_v1.5.4.zip", "jessflix_roku_v1.5.3.zip", "jessflix_roku_v1.5.2.zip", "jessflix_roku_v1.5.1.zip", "jessflix_roku_v1.5.0.zip", "jessflix_roku_v1.4.5.zip", "jessflix_roku_dev.zip", "jessflix_roku_v1.1.0.zip", "jessflix_roku_v1.2.0.zip", "jessflix_roku_v1.3.0.zip", "jessflix_roku_v1.3.1.zip", "jessflix_roku_v1.4.0.zip", "jessflix_roku_v1.4.1.zip", "jessflix_roku_v1.4.2.zip", "jessflix_roku_v1.4.3.zip", "jessflix_roku_v1.4.4.zip")
if ($ProtectedPackages -contains $OutputZipName) {
    throw "OPERACAO BLOQUEADA: Nao e permitido sobrescrever o pacote anterior $OutputZipName."
}

# 1. Validar existencia do manifest
$manifestPath = Join-Path $ProjectRoot "manifest"
if (-not (Test-Path $manifestPath)) {
    throw "ERRO CRITICO: Arquivo 'manifest' nao encontrado em $manifestPath"
}
Write-Host "[OK] Manifest verificado: manifest" -ForegroundColor Green

# 2. Validar todos os arquivos XML SceneGraph
$xmlFiles = Get-ChildItem -Path (Join-Path $ProjectRoot "components") -Filter "*.xml" -Recurse
foreach ($xmlFile in $xmlFiles) {
    try {
        [xml]$doc = Get-Content -Path $xmlFile.FullName -Raw -Encoding UTF8
        Write-Host "[OK] XML valido: $($xmlFile.Name)" -ForegroundColor Green
    } catch {
        throw "ERRO DE SINTAXE XML em $($xmlFile.FullName): $_"
    }
}

# 3. Validar balanceamento basico de blocos BrightScript (.brs)
$brsFiles = Get-ChildItem -Path $ProjectRoot -Filter "*.brs" -Recurse
foreach ($brsFile in $brsFiles) {
    $lines = Get-Content -Path $brsFile.FullName -Encoding UTF8
    $openSubs = 0
    $openFuncs = 0
    foreach ($line in $lines) {
        $clean = ($line -replace "'.*$", "").Trim().ToLower()
        if ($clean -match "^sub\s+") { $openSubs++ }
        if ($clean -match "^end\s+sub\b") { $openSubs-- }
        if ($clean -match "^function\s+") { $openFuncs++ }
        if ($clean -match "^end\s+function\b") { $openFuncs-- }
    }
    if ($openSubs -ne 0 -or $openFuncs -ne 0) {
        throw "ERRO DE BLOCO BRIGHTSCRIPT em $($brsFile.Name): sub balance=$openSubs, function balance=$openFuncs"
    }
    Write-Host "[OK] BrightScript verificado: $($brsFile.Name)" -ForegroundColor Green
}

# 4. Gerar pacote ZIP compativel com Roku (entradas com barras POSIX na raiz)
$outDir = Join-Path $ProjectRoot "out"
if (-not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}
$zipPath = Join-Path $outDir $OutputZipName
if (Test-Path $zipPath) {
    Remove-Item $zipPath -Force
}

$zipArchive = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    $includeItems = @("manifest", "source", "components", "images")
    foreach ($item in $includeItems) {
        $fullItemPath = Join-Path $ProjectRoot $item
        if (Test-Path $fullItemPath -PathType Leaf) {
            [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zipArchive, $fullItemPath, $item, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
        } elseif (Test-Path $fullItemPath -PathType Container) {
            $files = Get-ChildItem -Path $fullItemPath -File -Recurse
            foreach ($f in $files) {
                $relPath = $f.FullName.Substring($ProjectRoot.Length + 1).Replace("\", "/")
                [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zipArchive, $f.FullName, $relPath, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
            }
        }
    }
} finally {
    $zipArchive.Dispose()
}

$zipInfo = Get-Item $zipPath
Write-Host "=== PACOTE GERADO COM SUCESSO: $($zipInfo.FullName) ($([Math]::Round($zipInfo.Length / 1KB, 1)) KB) ===" -ForegroundColor Cyan
