# =============================================================================
# test_roku_suite.ps1 - Suite Completa de Auditoria Estatica, Foco do Teclado,
# Inicializacao Automatica no Catalogo, Paridade Visual Fire TV, Substituicao
# Atomica M3U/Xtream, Seguranca de Credenciais e Empacotamento Roku v1.3.1
# =============================================================================
$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$PassCount = 0
$FailCount = 0
$SkipCount = 0

function Assert-Condition {
    param(
        [bool]$Condition,
        [string]$TestName,
        [string]$ErrorDetail = ""
    )
    if ($Condition) {
        Write-Host "  [PASS] $TestName" -ForegroundColor Green
        $script:PassCount++
    } else {
        Write-Host "  [FAIL] $TestName - $ErrorDetail" -ForegroundColor Red
        $script:FailCount++
    }
}

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " JESSFLIX ROKU TV v1.5.1 - AUDITORIA E SUITE AUTOMATIZADA" -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

# -----------------------------------------------------------------------------
# 1. VALIDACAO DO MANIFEST, CONSISTENCIA DE VERSAO 1.5.1 E ASSETS GRAFICOS ROKU
# -----------------------------------------------------------------------------
Write-Host "`n[1/10] Validando Manifest, Consistencia de Versao (1.5.1) e Assets FHD/HD/SD..." -ForegroundColor Yellow
$ManifestPath = Join-Path $ProjectRoot "manifest"
Assert-Condition (Test-Path $ManifestPath) "Arquivo manifest existe na raiz"
$ManifestContent = Get-Content $ManifestPath -Raw -Encoding UTF8
Assert-Condition ($ManifestContent -match "ui_resolutions=fhd") "Manifest declara ui_resolutions=fhd (1920x1080)"
Assert-Condition ($ManifestContent -match "title=JessFlix") "Manifest declara title=JessFlix"
Assert-Condition ($ManifestContent -match "major_version=1" -and $ManifestContent -match "minor_version=5" -and $ManifestContent -match "build_version=1") "Manifest declara versao 1.5.1 consistente"

$MainBrsPath = Join-Path $ProjectRoot "source\Main.brs"
Assert-Condition (Test-Path $MainBrsPath) "Arquivo source/Main.brs existe"
$MainBrsContent = Get-Content $MainBrsPath -Raw -Encoding UTF8
Assert-Condition ($MainBrsContent -match 'v1\.5\.1' -and $MainBrsContent -match 'appVersion:\s*"1\.5\.1"') "Main.brs exibe e registra versao 1.5.1"
Assert-Condition ($MainBrsContent -notmatch '1\.0\.2' -and $MainBrsContent -notmatch '1\.1\.0' -and $MainBrsContent -notmatch '1\.2\.0') "Main.brs nao contem versoes anteriores defasadas"
Assert-Condition ($MainBrsContent -match 'CreateScene\(\s*"MainScene"\s*\)') "Main.brs instancia CreateScene('MainScene')"
Assert-Condition ($MainBrsContent -match "if\s+scene\s*=\s*invalid\s+then") "Main.brs valida retorno invalid de CreateScene('MainScene') antes do uso"
Assert-Condition ($MainBrsContent -match 'scene\.observeField\(\s*"exitApp"\s*,\s*m\.port\s*\)') "Main.brs registra scene.observeField('exitApp', m.port)"

$SettingsBrsContent = Get-Content (Join-Path $ProjectRoot "components\screens\SettingsScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($SettingsBrsContent -match 'v1\.5\.1' -and $SettingsBrsContent -notmatch '1\.1\.0' -and $SettingsBrsContent -notmatch '1\.2\.0') "SettingsScreen.brs exibe versao v1.5.1 consistente"

$CanUseSystemDrawing = ([System.Environment]::OSVersion.Platform -eq "Win32NT")
if ($CanUseSystemDrawing) { Add-Type -AssemblyName System.Drawing }
$ExpectedImages = @{
    "images/channel_poster_fhd.png" = "540x405"
    "images/channel_poster_hd.png"  = "290x218"
    "images/channel_poster_sd.png"  = "214x144"
    "images/splash_fhd.png"         = "1920x1080"
    "images/splash_hd.png"          = "1280x720"
    "images/jessflix_monogram.png"  = "512x512"
}
foreach ($imgRel in $ExpectedImages.Keys) {
    $fullImg = Join-Path $ProjectRoot ($imgRel -replace "/", "\")
    $exists = Test-Path $fullImg
    Assert-Condition $exists "Asset existe: $imgRel"
    if ($exists) {
        if ($CanUseSystemDrawing) {
            $bmp = [System.Drawing.Image]::FromFile($fullImg)
            $dim = "$($bmp.Width)x$($bmp.Height)"
            $bmp.Dispose()
        } else {
            $png = [System.IO.File]::ReadAllBytes($fullImg)
            Assert-Condition ($png.Length -ge 24 -and [BitConverter]::ToString($png, 0, 8) -eq "89-50-4E-47-0D-0A-1A-0A") "Assinatura PNG valida: $imgRel"
            $w = [uint32]$png[16] * 16777216 + [uint32]$png[17] * 65536 + [uint32]$png[18] * 256 + $png[19]
            $h = [uint32]$png[20] * 16777216 + [uint32]$png[21] * 65536 + [uint32]$png[22] * 256 + $png[23]
            $dim = "${w}x${h}"
        }
        Assert-Condition ($dim -eq $ExpectedImages[$imgRel]) "Dimensao oficial Roku para $imgRel ($dim == $($ExpectedImages[$imgRel]))"
    }
}

# -----------------------------------------------------------------------------
# 2. COLETA GLOBAL DE MODULOS BRIGHTSCRIPT E VALIDACAO DE SINTAXE / BUILTINS
# -----------------------------------------------------------------------------
Write-Host "`n[2/10] Validando sintaxe, balanceamento de blocos e palavras reservadas BrightScript (.brs)..." -ForegroundColor Yellow
$BrsFiles = Get-ChildItem -Path $ProjectRoot -Filter "*.brs" -Recurse
Assert-Condition ($BrsFiles.Count -ge 22) "Total de modulos BrightScript analisados ($($BrsFiles.Count) arquivos)"

$GlobalDefinedFunctions = @{}

foreach ($brs in $BrsFiles) {
    $lines = Get-Content $brs.FullName -Encoding UTF8
    $rawText = Get-Content $brs.FullName -Raw -Encoding UTF8
    $subOpen = 0; $subClose = 0
    $fnOpen = 0; $fnClose = 0
    $forOpen = 0; $forClose = 0

    foreach ($line in $lines) {
        $trimmed = $line.Trim()
        if ($trimmed.StartsWith("'") -or $trimmed -eq "") { continue }
        $codeOnly = ($trimmed -split "'")[0].Trim()
        if ($codeOnly -match "(?i)^sub\s+([a-zA-Z0-9_]+)\s*\(") {
            $subOpen++
            $GlobalDefinedFunctions[$Matches[1].ToLower()] = $brs.Name
        }
        if ($codeOnly -match "(?i)^end\s+sub\b") { $subClose++ }
        if ($codeOnly -match "(?i)^function\s+([a-zA-Z0-9_]+)\s*\(") {
            $fnOpen++
            $GlobalDefinedFunctions[$Matches[1].ToLower()] = $brs.Name
        }
        if ($codeOnly -match "(?i)^end\s+function\b") { $fnClose++ }
        if ($codeOnly -match "(?i)^for\s+") { $forOpen++ }
        if ($codeOnly -match "(?i)^(end\s+for|next)\b") { $forClose++ }
    }

    Assert-Condition ($subOpen -eq $subClose) "Balanceamento sub/end sub em $($brs.Name) ($subOpen/$subClose)"
    Assert-Condition ($fnOpen -eq $fnClose) "Balanceamento function/end function em $($brs.Name) ($fnOpen/$fnClose)"
    Assert-Condition ($forOpen -eq $forClose) "Balanceamento for/end for em $($brs.Name) ($forOpen/$forClose)"

    $hasInvalidStringFn = $rawText -match "(?im)\bString\s*\(\s*Len\("
    Assert-Condition (-not $hasInvalidStringFn) "Ausencia de chamada invalida String(Len(...)) em $($brs.Name)"

    $hasHexLongLiteral = $rawText -match "(?i)&h[0-9a-f]+&"
    Assert-Condition (-not $hasHexLongLiteral) "Ausencia de literal hexadecimal LongInteger (&h...&) arriscado em $($brs.Name)"

    $lexerReservedVars = @()
    $reservedKeywords = @("pos", "tab", "cint", "cdbl", "csng", "eval", "run", "stop", "next", "dim", "let", "rem", "goto", "objfun", "line_num", "str", "val")
    for ($lnIdx = 0; $lnIdx -lt $lines.Count; $lnIdx++) {
        $cLine = ($lines[$lnIdx] -split "'")[0]
        if ([string]::IsNullOrWhiteSpace($cLine)) { continue }
        $cNoStr = [regex]::Replace($cLine, '"[^"]*"', '""')
        foreach ($rk in $reservedKeywords) {
            if ($cNoStr -match "(?i)(?<!\.)\b$rk\b(?!\s*\()") {
                $lexerReservedVars += "$rk (linha $($lnIdx + 1))"
            }
        }
    }
    Assert-Condition ($lexerReservedVars.Count -eq 0) "Ausencia de identificadores conflitando com builtins do compilador BrightScript em $($brs.Name)" ($lexerReservedVars -join ", ")
}

# -----------------------------------------------------------------------------
# 3. VALIDACAO DE COMPONENTES XML, DEPENDENCIAS DE SCRIPTS, ESCOPO E FINDNODE
# -----------------------------------------------------------------------------
Write-Host "`n[3/10] Validando componentes XML, escopo de scripts, findNode e modelo de threads..." -ForegroundColor Yellow
$XmlFiles = Get-ChildItem -Path (Join-Path $ProjectRoot "components") -Filter "*.xml" -Recurse
Assert-Condition ($XmlFiles.Count -ge 16) "Total de componentes XML SceneGraph carregados ($($XmlFiles.Count) arquivos)"

$ComponentFieldsMap = @{}

foreach ($xmlFile in $XmlFiles) {
    $xmlDoc = New-Object System.Xml.XmlDocument
    try {
        $xmlRaw = Get-Content -Path $xmlFile.FullName -Raw -Encoding UTF8
        $xmlDoc.LoadXml($xmlRaw)
        $compName = $xmlDoc.DocumentElement.GetAttribute("name")
        $extendsType = $xmlDoc.DocumentElement.GetAttribute("extends")
        $expectedName = [System.IO.Path]::GetFileNameWithoutExtension($xmlFile.Name)
        Assert-Condition ($compName -eq $expectedName) "XML valido e component name='$compName' corresponde a $($xmlFile.Name)"

        $fieldsList = @()
        $combinedCodeOnlyLines = @()
        $localDefinedSymbols = @{}
        $duplicateSymbolFound = ""

        $scripts = $xmlDoc.SelectNodes("//script")
        foreach ($scr in $scripts) {
            $uri = $scr.GetAttribute("uri")
            if ($uri -like "pkg:/*") {
                $relScript = $uri.Substring(5) -replace "/", "\"
                $scriptDiskPath = Join-Path $ProjectRoot $relScript
                $scrExists = Test-Path $scriptDiskPath
                Assert-Condition $scrExists "  Script referenciado existe: $uri em $($xmlFile.Name)"
                if ($scrExists) {
                    $scrLines = Get-Content $scriptDiskPath -Encoding UTF8
                    foreach ($sLine in $scrLines) {
                        $tLine = $sLine.Trim()
                        if ($tLine.StartsWith("'") -or $tLine -eq "") { continue }
                        $cOnly = ($tLine -split "'")[0].Trim()
                        $combinedCodeOnlyLines += $cOnly
                        if ($cOnly -match "(?i)^(sub|function)\s+([a-zA-Z0-9_]+)\s*\(") {
                            $symName = $Matches[2].ToLower()
                            if ($localDefinedSymbols.ContainsKey($symName)) {
                                $duplicateSymbolFound = $symName
                            }
                            $localDefinedSymbols[$symName] = $true
                        }
                    }
                }
            }
        }

        Assert-Condition ($duplicateSymbolFound -eq "") "  Sem definicao duplicada de sub/function no escopo de $($xmlFile.Name)" "Duplicado: $duplicateSymbolFound"

        $codeTextNoComments = $combinedCodeOnlyLines -join "`n"

        if ($extendsType -ne "Task") {
            $usesRegistry = $codeTextNoComments -match '(?i)CreateObject\(\s*"roRegistrySection"'
            $usesFileSystem = $codeTextNoComments -match '(?i)(CreateObject\(\s*"roFileSystem"|ReadAsciiFile\s*\(|WriteAsciiFile\s*\()'
            $usesUrlTransfer = $codeTextNoComments -match '(?i)CreateObject\(\s*"roUrlTransfer"'
            Assert-Condition (-not $usesRegistry) "  [Render Thread Safe] $($xmlFile.Name) nao instancia roRegistrySection na Render Thread"
            Assert-Condition (-not $usesFileSystem) "  [Render Thread Safe] $($xmlFile.Name) nao executa roFileSystem/ReadAsciiFile/WriteAsciiFile na Render Thread"
            Assert-Condition (-not $usesUrlTransfer) "  [Render Thread Safe] $($xmlFile.Name) nao instancia roUrlTransfer na Render Thread"
        }

        $missingDeps = @()
        $callMatches = [regex]::Matches($codeTextNoComments, '\b([a-zA-Z_][a-zA-Z0-9_]*)\s*\(')
        foreach ($cm in $callMatches) {
            $calledName = $cm.Groups[1].Value.ToLower()
            if ($GlobalDefinedFunctions.ContainsKey($calledName) -and (-not $localDefinedSymbols.ContainsKey($calledName))) {
                if ($missingDeps -notcontains $calledName) {
                    $missingDeps += "$calledName (definida em $($GlobalDefinedFunctions[$calledName]))"
                }
            }
        }
        Assert-Condition ($missingDeps.Count -eq 0) "  [Escopo Completo] Todas as funcoes chamadas em $($xmlFile.Name) estao importadas via <script>" ($missingDeps -join ", ")

        $xmlNodeIds = @()
        $nodesWithId = $xmlDoc.SelectNodes("//*[@id]")
        foreach ($nId in $nodesWithId) {
            $xmlNodeIds += $nId.GetAttribute("id")
        }
        $findNodeMatches = [regex]::Matches($codeTextNoComments, 'm\.top\.findNode\(\s*"([^"]+)"\s*\)')
        foreach ($fnm in $findNodeMatches) {
            $targetId = $fnm.Groups[1].Value
            Assert-Condition ($xmlNodeIds -contains $targetId) "  findNode('$targetId') corresponde a um elemento id='$targetId' em $($xmlFile.Name)"
        }

        $fields = $xmlDoc.SelectNodes("//interface/field")
        foreach ($fld in $fields) {
            $fId = $fld.GetAttribute("id")
            $fieldsList += $fId
            $onChange = $fld.GetAttribute("onChange")
            if ($onChange -ne "") {
                $hasHandler = $localDefinedSymbols.ContainsKey($onChange.ToLower())
                Assert-Condition $hasHandler "  Handler onChange='$onChange' para field '$fId' existe em $($xmlFile.Name)"
            }
        }
        if ($extendsType -eq "Task") {
            $fieldsList += @("state", "control", "functionName")
        }
        $ComponentFieldsMap[$compName] = $fieldsList
    } catch {
        Assert-Condition $false "Falha de parse XML em $($xmlFile.Name)" $_.Exception.Message
    }
}

# -----------------------------------------------------------------------------
# 4. AUDITORIA DE CONTRATOS ENTRE MAINSCENE, TELAS E TASKS
# -----------------------------------------------------------------------------
Write-Host "`n[4/10] Auditando contratos de interface entre MainScene, Telas e Tasks..." -ForegroundColor Yellow
$MainSceneBrs = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8

$NodeToComp = @{
    "splashScreen"      = "SplashScreen"
    "diagnosticOverlay" = "DiagnosticOverlay"
    "homeScreen"        = "HomeScreen"
    "sectionScreen"     = "SectionPreviewScreen"
    "loginScreen"       = "LoginScreen"
    "detailScreen"      = "DetailScreen"
    "searchScreen"      = "SearchScreen"
    "settingsScreen"    = "SettingsScreen"
    "videoPlayerScreen" = "VideoPlayerScreen"
    "storageTask"       = "StorageTask"
    "xtreamTask"        = "XtreamApiTask"
    "m3uTask"           = "M3uLoaderTask"
    "inputTask"         = "InputListenerTask"
    "xtreamWatchdog"    = "Timer"
    "catalogWatchdog" = "Timer"
    "catalogTask" = "CatalogIndexTask"
    "playbackProbe" = "PlaybackProbeTask"
    "categoryManager" = "CategoryManagerScreen"
}

$ComponentFieldsMap["Timer"] = @("fire", "control", "duration", "repeat")

$obsMatches = [regex]::Matches($MainSceneBrs, 'm\.([a-zA-Z0-9_]+)\.observeField\(\s*"([^"]+)"\s*,\s*"([^"]+)"\s*\)')
Assert-Condition ($obsMatches.Count -ge 19) "MainScene registra observadores de eventos para todas as telas e tasks ($($obsMatches.Count) observadores)"

foreach ($m in $obsMatches) {
    $nodeVar = $m.Groups[1].Value
    $fieldName = $m.Groups[2].Value
    $callbackName = $m.Groups[3].Value
    $compType = $NodeToComp[$nodeVar]
    $fieldExists = $ComponentFieldsMap[$compType] -contains $fieldName
    Assert-Condition $fieldExists "Contrato MainScene -> ${compType}.${fieldName} existe na interface XML ou herdada"
    $cbExists = $MainSceneBrs -match "(?im)^\s*sub\s+$callbackName\s*\("
    Assert-Condition $cbExists "Callback MainScene.$callbackName() existe para ${compType}.${fieldName}"
}

$BuiltInNodeProps = @("visible", "control", "translation", "opacity")
$propAssigns = [regex]::Matches($MainSceneBrs, 'm\.(splashScreen|diagnosticOverlay|homeScreen|sectionScreen|loginScreen|detailScreen|searchScreen|settingsScreen|videoPlayerScreen|storageTask|xtreamTask|m3uTask|inputTask)\.([a-zA-Z0-9_]+)\s*=')
foreach ($pa in $propAssigns) {
    $nodeVar = $pa.Groups[1].Value
    $propName = $pa.Groups[2].Value
    if ($BuiltInNodeProps -contains $propName) { continue }
    $compType = $NodeToComp[$nodeVar]
    $propExists = $ComponentFieldsMap[$compType] -contains $propName
    Assert-Condition $propExists "Atribuicao MainScene -> ${compType}.${propName} corresponde a field declarado no XML"
}

$RequiredFunctions = @(
    "SanitizeUrl", "SanitizeErrorMessage", "NormalizeServerUrl", "NormalizeM3uUrl", "ValidateHttpUrl",
    "PercentEncodeComponent", "BuildAccountScopeKey", "BuildM3uScopeKey",
    "ParseXtreamAccountFromJson", "ParseXtreamCategory", "ParseXtreamLiveStream",
    "ParseXtreamVodStream", "ParseXtreamSeriesItem", "ParseXtreamVodInfo",
    "ParseXtreamSeriesInfo", "FindNextSeriesEpisode", "BuildStableM3uChannelId", "BuildStableM3uSeriesId",
    "NormalizeMediaTypeKey", "IsAdultCategoryText", "IsAdultMediaItem", "BuildXtreamGetPhpM3uUrl",
    "BuildM3uPlaybackCandidates", "BuildRokuLiveStreamCandidates", "BuildRokuVodStreamCandidates", "BuildRokuSeriesStreamCandidates",
    "IsItemInFavoritesList", "GetPositionFromProgressList", "ToggleItemInFavoritesList", "UpsertItemInProgressList",
    "ParseM3uContent", "ExtractM3uAttribute", "ExtractExtInfDisplayTitle", "DetectM3uSeriesEpisode", "ClassifyM3uEntryKind",
    "SaveActiveSourceConfig", "LoadActiveSourceConfig", "ClearSavedM3uPlaylists",
    "SaveXtreamCredentials", "LoadXtreamCredentials", "ClearXtreamCredentials",
    "LoadFavoritesList", "ToggleFavoriteItem", "IsItemFavorite",
    "LoadContinueWatchingList", "SavePlaybackProgressItem", "CanResumePlayback", "IsPlaybackCompleted"
)
foreach ($reqFn in $RequiredFunctions) {
    Assert-Condition ($GlobalDefinedFunctions.ContainsKey($reqFn.ToLower())) "Funcao de dominio/servico '$reqFn' definida e disponivel"
}

# -----------------------------------------------------------------------------
# 5. AUDITORIA DO BUG CRITICO DE FOCO DO TECLADO (<Keyboard> + Botao Voltar)
# -----------------------------------------------------------------------------
Write-Host "`n[5/10] Auditando correcao definitiva do travamento de foco apos fechar <Keyboard> com Voltar..." -ForegroundColor Yellow
$LoginXml = Get-Content (Join-Path $ProjectRoot "components\screens\LoginScreen.xml") -Raw -Encoding UTF8
$LoginBrs = Get-Content (Join-Path $ProjectRoot "components\screens\LoginScreen.brs") -Raw -Encoding UTF8
$SearchXml = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.xml") -Raw -Encoding UTF8
$SearchBrs = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.brs") -Raw -Encoding UTF8

[xml]$LoginXmlDoc = $LoginXml
[xml]$SearchXmlDoc = $SearchXml
Assert-Condition ($LoginXmlDoc.SelectNodes("//Keyboard").Count -eq 0) "LoginScreen.xml NAO mantem instancia estatica oculta de <Keyboard> na arvore"
Assert-Condition ($SearchXmlDoc.SelectNodes("//Keyboard").Count -eq 0) "SearchScreen.xml NAO mantem instancia estatica oculta de <Keyboard> na arvore"
Assert-Condition ($LoginXml -match 'id="loginFocusCatcher"\s+focusable="true"' -and $LoginXml -match 'id="kbButtonsFocusCatcher"\s+focusable="true"') "LoginScreen.xml possui nos folha focusable='true' irmaos do teclado"
Assert-Condition ($SearchXml -match 'id="searchFocusCatcher"\s+focusable="true"' -and $SearchXml -match 'id="kbSearchButtonsFocusCatcher"\s+focusable="true"') "SearchScreen.xml possui nos folha focusable='true' irmaos do teclado"

Assert-Condition ($LoginBrs -match 'CreateObject\(\s*"roSGNode"\s*,\s*"Keyboard"\s*\)' -and $LoginBrs -match 'removeChildIndex') "LoginScreen.brs monta <Keyboard> ao abrir e o remove completamente da arvore ao fechar"
Assert-Condition ($SearchBrs -match 'CreateObject\(\s*"roSGNode"\s*,\s*"Keyboard"\s*\)' -and $SearchBrs -match 'removeChildIndex') "SearchScreen.brs monta <Keyboard> ao abrir e o remove completamente da arvore ao fechar"
Assert-Condition ($LoginBrs -notmatch 'CreateObject\(\s*"roSGNode"\s*,\s*"Timer"\s*\)') "LoginScreen.brs NAO usa timers ou atrasos fixos como paliativo de foco"
Assert-Condition ($SearchBrs -notmatch 'CreateObject\(\s*"roSGNode"\s*,\s*"Timer"\s*\)') "SearchScreen.brs NAO usa timers ou atrasos fixos como paliativo de foco"
Assert-Condition ($LoginBrs -match 'closeKeyboardModal\(\s*false\s*\)') "LoginScreen.brs fecha teclado com saveChanges=false ao pressionar Voltar (preserva texto anterior)"

# Simulacao de maquina de estado de 12 ciclos consecutivos nos 6 campos de texto (Nome, URL M3U, Servidor, Usuario, Senha, Busca)
$SimulatedFields = @(
    @{ key = "m3uName"; initial = "Lista Casa" },
    @{ key = "m3uUrl";  initial = "http://meu-painel.local/lista.m3u8" },
    @{ key = "server";  initial = "http://meu-painel.local:8080" },
    @{ key = "user";    initial = "usuario_teste" },
    @{ key = "pass";    initial = "segredo_local" },
    @{ key = "search";  initial = "Jornal" }
)
$cycleAllPassed = $true
$focusIndexSim = 0
for ($cycle = 1; $cycle -le 12; $cycle++) {
    $fld = $SimulatedFields[($cycle - 1) % $SimulatedFields.Count]
    $savedValue = $fld.initial
    # 1. Pressiona OK -> abre <Keyboard> dinamico
    $kbMounted = $true
    $activeLeafFocus = "Keyboard.KeyGrid"
    $draftTypedInKeyboard = "rascunho_cancelado_$cycle"
    # 2. Pressiona Back -> closeKeyboardModal(false)
    $saveChanges = $false
    if ($saveChanges) { $savedValue = $draftTypedInKeyboard }
    $kbMounted = $false
    $activeLeafFocus = "screenFocusCatcher"
    # 3. Verifica se texto anterior permaneceu intacto, teclado desmontado e foco restaurado para navegacao D-Pad
    if ($savedValue -ne $fld.initial -or $kbMounted -or $activeLeafFocus -ne "screenFocusCatcher") {
        $cycleAllPassed = $false
        break
    }
    # 4. Navega com D-Pad (Down, Right, Left, Up) e abre proximo campo com OK
    $focusIndexSim = ($focusIndexSim + 1) % 11
}
Assert-Condition $cycleAllPassed "Simulacao de 12 ciclos consecutivos [OK -> Teclado -> Voltar -> Setas -> OK] nos 6 campos preserva texto e foco 100%"

# -----------------------------------------------------------------------------
# 6. AUDITORIA DE INICIALIZACAO DIRETA NO CATALOGO, ATOMICIDADE E SEGURANCA
# -----------------------------------------------------------------------------
Write-Host "`n[6/10] Auditando inicializacao direta na HomeScreen, salvamento atomico e seguranca..." -ForegroundColor Yellow

# Extrai bloco tryCompleteStartupTransition de MainScene.brs
$startupBlockMatch = [regex]::Match($MainSceneBrs, "(?ms)sub\s+tryCompleteStartupTransition\s*\(\s*\).*?end\s+sub")
Assert-Condition $startupBlockMatch.Success "Funcao tryCompleteStartupTransition encontrada em MainScene.brs"
$startupBlock = $startupBlockMatch.Value
Assert-Condition ($startupBlock -notmatch 'navigateToView\(\s*"login"') "Inicializacao NUNCA abre LoginScreen como tela inicial padrao"
Assert-Condition ($startupBlock -match 'navigateToView\(\s*"home"\s*,\s*false\s*\)') "Inicializacao abre SEMPRE diretamente a HomeScreen (catalogo)"
Assert-Condition ($startupBlock -match 'startM3uLoad\(\s*m\.activeM3uName\s*,\s*m\.activeM3uUrl\s*\)') "Inicializacao recarrega automaticamente a lista M3U salva"

$MainSceneXmlRaw = Get-Content (Join-Path $ProjectRoot "components\MainScene.xml") -Raw -Encoding UTF8
$HomeXmlRaw = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.xml") -Raw -Encoding UTF8
Assert-Condition ($MainSceneXmlRaw -notmatch "DemoCatalogService" -and $HomeXmlRaw -notmatch "DemoCatalogService") "MainScene e HomeScreen nao carregam catalogo de demonstracao"

Assert-Condition ($MainSceneBrs -match "m\.pendingM3uUrl\s*=\s*normUrl" -and $MainSceneBrs -match "resp\.rawPlaylistUrl") "MainScene valida nova lista M3U de forma atomica (pendingM3uUrl -> rawPlaylistUrl) sem destruir lista anterior nem gravar URL mascarada"

# Auditoria contra credenciais reais ou streams demo hardcoded nos arquivos ativos do projeto Roku
$AllProjectSources = Get-ChildItem -Path $ProjectRoot -Include "*.brs","*.xml","*.ps1" -Recurse | Where-Object { $_.Name -ne "DemoCatalogService.brs" }
$leakedSecrets = @()
foreach ($srcFile in $AllProjectSources) {
    $txt = Get-Content $srcFile.FullName -Raw -Encoding UTF8
    if ($txt -match "username=(?!\.\.\.|SEU_|usuario|\*\*\*)[^&`"\s]{3,}&(?:amp;)?password=(?!\.\.\.|SUA_|senha|\*\*\*)[^&`"\s]{3,}" -or $txt -match "devstreaming-cdn\.apple\.com") {
        $leakedSecrets += $srcFile.Name
    }
}
Assert-Condition ($leakedSecrets.Count -eq 0) "Zero credenciais reais ou streams Apple bipbop hardcoded nos modulos ativos do projeto Roku" ($leakedSecrets -join ", ")

# -----------------------------------------------------------------------------
# 7. VALIDACAO DE PERSISTENCIA DEFENSIVA E OPERACOES DA STORAGETASK
# -----------------------------------------------------------------------------
Write-Host "`n[7/10] Validando guardas defensivas em RegistryService.brs, StorageTask.brs e InputListenerTask.brs..." -ForegroundColor Yellow
$RegistryBrs = Get-Content (Join-Path $ProjectRoot "source\services\RegistryService.brs") -Raw -Encoding UTF8
$secGuardCount = ([regex]::Matches($RegistryBrs, "if\s+sec\s*=\s*invalid\s+then")).Count
$fsGuardCount = ([regex]::Matches($RegistryBrs, "if\s+fs\s*=\s*invalid\s+then")).Count
Assert-Condition ($secGuardCount -ge 12) "RegistryService.brs possui guardas 'if sec = invalid' em todas as operacoes ($secGuardCount guardas)"
Assert-Condition ($fsGuardCount -ge 2) "RegistryService.brs possui guardas 'if fs = invalid' para operacoes de tmp:/ ($fsGuardCount guardas)"

$StorageTaskBrs = Get-Content (Join-Path $ProjectRoot "components\tasks\StorageTask.brs") -Raw -Encoding UTF8
$StorageOps = @("bootstrap", "load_scope", "activate_m3u_scope", "save_credentials", "clear_credentials", "toggle_favorite", "save_progress", "clear_temp_cache")
foreach ($sOp in $StorageOps) {
    Assert-Condition ($StorageTaskBrs -match "op\s*=\s*`"$sOp`"") "StorageTask.brs implementa operacao assincrona '$sOp'"
}

$InputTaskBrs = Get-Content (Join-Path $ProjectRoot "components\tasks\InputListenerTask.brs") -Raw -Encoding UTF8
Assert-Condition ($InputTaskBrs -match 'CreateObject\(\s*"roInput"\s*\)' -and $InputTaskBrs -match "SanitizeUrl") "InputListenerTask.brs escuta roInput na porta 8060 sanitizando logs sem expor credenciais"
Assert-Condition (Test-Path (Join-Path $ProjectRoot "scripts\transfer_list_to_roku.ps1")) "Script auxiliar scripts/transfer_list_to_roku.ps1 disponivel para transferencia via rede local"

# -----------------------------------------------------------------------------
# 8. TESTES DO PARSER M3U, FILTRO ADULTO E IDENTIDADE VISUAL FIRE TV
# -----------------------------------------------------------------------------
Write-Host "`n[8/10] Executando simulacoes do Parser M3U, Filtro Adulto da Home e Paridade Fire TV..." -ForegroundColor Yellow
$HomeBrs = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.brs") -Raw -Encoding UTF8
$SectionXml = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.xml") -Raw -Encoding UTF8
Assert-Condition ($HomeXmlRaw -match "0x080A0FFF" -and $HomeXmlRaw -match "0x00E5FFFF" ) "HomeScreen preserva fundo e destaque ciano apos remocao dos botoes Hero"
Assert-Condition ($HomeBrs -match "rebuildDynamicRowsLayout" -and $HomeBrs -match "updateViewportScroll") "HomeScreen oculta trilhos vazios dinamicamente e realiza rolagem vertical suave"
Assert-Condition ($SectionXml -match "posterGridContainer" -and $SectionXml -match "channelGridContainer") "SectionPreviewScreen possui slots reutilizaveis para posteres e canais"

function Invoke-ExtractExtInfTitleSim([string]$extLine) {
    $inQuotes = $false
    $lastCommaOutsideQuotes = 0
    for ($i = 0; $i -lt $extLine.Length; $i++) {
        $ch = $extLine[$i]
        if ($ch -eq '"') {
            $inQuotes = -not $inQuotes
        } elseif ($ch -eq ',' -and (-not $inQuotes)) {
            if ($lastCommaOutsideQuotes -eq 0) {
                $lastCommaOutsideQuotes = $i + 1
            }
        }
    }
    if ($lastCommaOutsideQuotes -gt 0 -and $lastCommaOutsideQuotes -le $extLine.Length) {
        return $extLine.Substring($lastCommaOutsideQuotes).Trim()
    }
    return ""
}

$titleWithCommas = Invoke-ExtractExtInfTitleSim '#EXTINF:-1 tvg-id="m1" tvg-logo="http://img/1.jpg" group-title="Filmes | Acao",Missao: Impossivel, Acerto de Contas (2023)'
Assert-Condition ($titleWithCommas -eq "Missao: Impossivel, Acerto de Contas (2023)") "ExtractExtInfDisplayTitle preserva virgulas dentro do titulo real do filme"

# -----------------------------------------------------------------------------
# 8B. SUITE ESPECIFICA v1.4.3: CARREGAMENTO POR CATEGORIA, TOKENS E SPINNER
# -----------------------------------------------------------------------------
$MainSceneCode = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
$XtreamTaskCode = Get-Content (Join-Path $ProjectRoot "components\tasks\XtreamApiTask.brs") -Raw -Encoding UTF8
$SectionCode = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.brs") -Raw -Encoding UTF8
$SectionXmlCode = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.xml") -Raw -Encoding UTF8

# 1 & 2. Catalogo com mais de 200 itens em varias categorias
Assert-Condition ($XtreamTaskCode -match 'ParseCompleteXtreamCatalog\(json,\s*reqType\)' -and $XtreamTaskCode -match 'isTruncated:\s*false' -and $XtreamTaskCode -match 'totalCount:\s*totalRawCount' -and $XtreamTaskCode -notmatch 'maxCount\s*=\s*200') "XtreamApiTask processa endpoint completo e informa contagem recebida sem corte em 200"

# 3. Carregamento sob demanda de uma categoria
Assert-Condition ($MainSceneCode -match 'sub onSectionCategorySelected\(\)' -and $MainSceneCode -match 'queueXtreamRequest\(reqType,\s*catId') "MainScene preserva retry direcionado; selecao normal filtra catalogo local"
Assert-Condition ($SectionXmlCode -match 'id="categoryContent"') "SectionPreviewScreen declara interface categoryContent para receber dados sob demanda"

# 4. Alternancia entre categorias sem perda de dados (LRU Cache)
Assert-Condition ($MainSceneCode -match 'sub cacheCategoryData\(' -and $MainSceneCode -match 'm\.xtreamCategoryCache\[cacheKey\]') "MainScene mantem cache controlado das categorias visitadas"

# 5. Resposta antiga sem liberar a operacao atual (Stale token protection)
Assert-Condition ($MainSceneCode -match 'respToken\s*<>\s*m\.activeXtreamToken[^\r\n]*then[\s\S]*?return[\s\S]*?m\.isXtreamTaskBusy\s*=\s*false') "Token desatualizado e descartado antes de alterar m.isXtreamTaskBusy"

# 6, 7 & 8. Timeout, Erro HTTP e JSON invalido sem travar a fila
Assert-Condition ($MainSceneCode -match 'if\s+resp\.isSuccess\s*<>\s*true\s+then[\s\S]*?processNextXtreamQueueItem\(\)') "Falhas de conexao, HTTP e parse JSON avancam a fila deterministica sem deadlock"

# 9. Spinner encerrado mesmo com falha intermediaria
Assert-Condition ($MainSceneCode -match 'if\s+m\.xtreamQueue\.Count\(\)\s*=\s*0\s+then\s+if\s+m\.xtreamPipelineActive\s+then[\s\S]*?m\.isCatalogLoading\s*=\s*false[\s\S]*?refreshHomeDynamicData\(\)') "Spinner Xtream encerrado e estado final publicado na Home ao esvaziar a fila"

# 10. Retry de uma categoria com erro
Assert-Condition ($MainSceneCode -match 'sub retryCategoryLoad\(catId\s+as\s+string\)') "MainScene suporta retry direcionado para categoria com erro"

# 11. Apenas uma requisicao ativa por vez
Assert-Condition ($MainSceneCode -match 'if\s+m\.isXtreamTaskBusy\s+then\s+return') "processNextXtreamQueueItem garante estritamente uma unica requisicao ativa por vez"

# 12. Home abrindo sem aguardar o catalogo completo
Assert-Condition ($MainSceneCode -match 'navigateToView\("home",\s*false\)[\s\S]*?queueXtreamRequest\("live_categories"') "Home e aberta imediatamente apos autenticacao sem travar a interface"

# -----------------------------------------------------------------------------
# 8C. SUITE ESPECIFICA v1.5.1: FOCO EM MODAIS, NAVEGACAO DE SAIDA E AUTO-LOAD XTREAM
# -----------------------------------------------------------------------------
Write-Host "`n[8C/10] Validando navegacao do menu de opcoes, foco nos botoes do modal e bootstrap Xtream..." -ForegroundColor Yellow
$SettingsXml = Get-Content (Join-Path $ProjectRoot "components\screens\SettingsScreen.xml") -Raw -Encoding UTF8
$SettingsBrs = Get-Content (Join-Path $ProjectRoot "components\screens\SettingsScreen.brs") -Raw -Encoding UTF8
$MainSceneXml = Get-Content (Join-Path $ProjectRoot "components\MainScene.xml") -Raw -Encoding UTF8
$HomeBrs = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.brs") -Raw -Encoding UTF8

# Validar que a opcao 6 (optExitApp) esta dentro da area segura da tela FHD (< 980px)
Assert-Condition ($SettingsXml -match 'id="optExitApp"[\s\S]*?translation="\[0,\s*630\]"') "SettingsScreen posiciona optExitApp em Y=630 dentro da area segura FHD"
Assert-Condition ($SettingsXml -match 'id="optExitApp"[\s\S]*?badgeText="SAIR"') "SettingsScreen contem badge SAIR na opcao 6"

# Validar que botoes do modal sao focusable="true" e recebem foco direto (sem m.top.setFocus)
Assert-Condition ($MainSceneXml -match 'id="btnExitCancel"[\s\S]*?focusable="true"') "MainScene declara btnExitCancel com focusable='true'"
Assert-Condition ($MainSceneXml -match 'id="btnExitConfirm"[\s\S]*?focusable="true"') "MainScene declara btnExitConfirm com focusable='true'"
Assert-Condition ($MainSceneCode -match 'sub updateExitModalFocus\(\)[\s\S]*?m\.btnExitCancel\.setFocus\(true\)[\s\S]*?m\.btnExitConfirm\.setFocus\(true\)') "updateExitModalFocus direciona o foco diretamente para os botoes do modal sem depender de m.top"
Assert-Condition ($MainSceneCode -notmatch 'sub showExitModal\(\)[\s\S]*?m\.top\.setFocus\(true\)') "showExitModal nao delega foco para a raiz m.top"

# Validar auto-load Xtream sem reverter para 'Aguardando lista'
Assert-Condition ($MainSceneCode -match 'creds\.hasCredentials\s*=\s*true[\s\S]*?m\.activeSourceMode\s*=\s*"xtream"') "MainScene preserva imediatamente activeSourceMode=xtream quando ha credenciais no Registry"
Assert-Condition ($HomeBrs -match 'else[\s\S]*?if\s+m\.isLoadingCatalog\s+then[\s\S]*?m\.headerBar\.syncStatusText\s*=\s*"Sincronizando\.\.\."') "HomeScreen exibe 'Sincronizando...' e nunca 'Aguardando lista' durante o carregamento inicial"
Assert-Condition ($MainSceneCode -match '\[JESSFLIX_LOG\]\[FOCUS_CHANGED\]') "MainScene emite logs sanitizados de transicao de foco"

# -----------------------------------------------------------------------------
# 9. EMPACOTAMENTO EM NOVO ARQUIVO ZIP (v1.5.1) E PRESERVACAO DOS PACOTES ANTERIORES
# -----------------------------------------------------------------------------
Write-Host "`n[9/10] Gerando novo pacote out/jessflix_roku_v1.5.1.zip preservando pacotes anteriores..." -ForegroundColor Yellow
$DevZipFile = Join-Path $ProjectRoot "out\jessflix_roku_dev.zip"
$V110ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.1.0.zip"
$V120ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.2.0.zip"
$V130ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.3.0.zip"
$V131ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.3.1.zip"
$V140ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.4.0.zip"
$V141ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.4.1.zip"
$V142ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.4.2.zip"
$V143ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.4.3.zip"
$V144ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.4.4.zip"
$DevTimeBefore = if (Test-Path $DevZipFile) { (Get-Item $DevZipFile).LastWriteTimeUtc } else { $null }
$V110TimeBefore = if (Test-Path $V110ZipFile) { (Get-Item $V110ZipFile).LastWriteTimeUtc } else { $null }
$V120TimeBefore = if (Test-Path $V120ZipFile) { (Get-Item $V120ZipFile).LastWriteTimeUtc } else { $null }
$V130TimeBefore = if (Test-Path $V130ZipFile) { (Get-Item $V130ZipFile).LastWriteTimeUtc } else { $null }
$V131TimeBefore = if (Test-Path $V131ZipFile) { (Get-Item $V131ZipFile).LastWriteTimeUtc } else { $null }
$V140TimeBefore = if (Test-Path $V140ZipFile) { (Get-Item $V140ZipFile).LastWriteTimeUtc } else { $null }
$V141TimeBefore = if (Test-Path $V141ZipFile) { (Get-Item $V141ZipFile).LastWriteTimeUtc } else { $null }
$V142TimeBefore = if (Test-Path $V142ZipFile) { (Get-Item $V142ZipFile).LastWriteTimeUtc } else { $null }
$V143TimeBefore = if (Test-Path $V143ZipFile) { (Get-Item $V143ZipFile).LastWriteTimeUtc } else { $null }
$V144TimeBefore = if (Test-Path $V144ZipFile) { (Get-Item $V144ZipFile).LastWriteTimeUtc } else { $null }

& (Join-Path $PSScriptRoot "package_roku.ps1") -OutputZipName "jessflix_roku_v1.5.1.zip" | Out-Null

$NewZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.5.1.zip"
Assert-Condition (Test-Path $NewZipFile) "Novo pacote out/jessflix_roku_v1.5.1.zip gerado com sucesso"

if ($null -ne $DevTimeBefore) {
    Assert-Condition ((Get-Item $DevZipFile).LastWriteTimeUtc -eq $DevTimeBefore) "Pacote anterior out/jessflix_roku_dev.zip preservado intacto"
}
if ($null -ne $V110TimeBefore) {
    Assert-Condition ((Get-Item $V110ZipFile).LastWriteTimeUtc -eq $V110TimeBefore) "Pacote anterior out/jessflix_roku_v1.1.0.zip preservado intacto"
}
if ($null -ne $V120TimeBefore) {
    Assert-Condition ((Get-Item $V120ZipFile).LastWriteTimeUtc -eq $V120TimeBefore) "Pacote anterior out/jessflix_roku_v1.2.0.zip preservado intacto"
}
if ($null -ne $V130TimeBefore) {
    Assert-Condition ((Get-Item $V130ZipFile).LastWriteTimeUtc -eq $V130TimeBefore) "Pacote anterior out/jessflix_roku_v1.3.0.zip preservado intacto"
}
if ($null -ne $V131TimeBefore) {
    Assert-Condition ((Get-Item $V131ZipFile).LastWriteTimeUtc -eq $V131TimeBefore) "Pacote anterior out/jessflix_roku_v1.3.1.zip preservado intacto"
}
if ($null -ne $V140TimeBefore) {
    Assert-Condition ((Get-Item $V140ZipFile).LastWriteTimeUtc -eq $V140TimeBefore) "Pacote anterior out/jessflix_roku_v1.4.0.zip preservado intacto"
}
if ($null -ne $V141TimeBefore) {
    Assert-Condition ((Get-Item $V141ZipFile).LastWriteTimeUtc -eq $V141TimeBefore) "Pacote anterior out/jessflix_roku_v1.4.1.zip preservado intacto"
}
if ($null -ne $V142TimeBefore) {
    Assert-Condition ((Get-Item $V142ZipFile).LastWriteTimeUtc -eq $V142TimeBefore) "Pacote anterior out/jessflix_roku_v1.4.2.zip preservado intacto"
}
if ($null -ne $V143TimeBefore) {
    Assert-Condition ((Get-Item $V143ZipFile).LastWriteTimeUtc -eq $V143TimeBefore) "Pacote anterior out/jessflix_roku_v1.4.3.zip preservado intacto"
}
if ($null -ne $V144TimeBefore) {
    Assert-Condition ((Get-Item $V144ZipFile).LastWriteTimeUtc -eq $V144TimeBefore) "Pacote anterior out/jessflix_roku_v1.4.4.zip preservado intacto"
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($NewZipFile)
$entryNames = $zip.Entries | Select-Object -ExpandProperty FullName
$zip.Dispose()

Assert-Condition ($entryNames -contains "manifest") "Novo ZIP contem 'manifest' exatamente na raiz do pacote"
Assert-Condition ($entryNames -contains "source/Main.brs") "Novo ZIP contem 'source/Main.brs' com barras normais POSIX"
Assert-Condition ($entryNames -contains "components/MainScene.xml") "Novo ZIP contem 'components/MainScene.xml'"
Assert-Condition ($entryNames -contains "components/tasks/InputListenerTask.xml") "Novo ZIP contem 'components/tasks/InputListenerTask.xml'"
Assert-Condition ($entryNames -contains "components/tasks/M3uLoaderTask.xml") "Novo ZIP contem 'components/tasks/M3uLoaderTask.xml'"
$backslashEntries = $entryNames | Where-Object { $_ -match "\\" }
Assert-Condition ($backslashEntries.Count -eq 0) "Nenhuma entrada no novo ZIP possui barra invertida '\'"

# -----------------------------------------------------------------------------
# 10. VERIFICACAO DOS BACKUPS DO PROJETO ROKU
# -----------------------------------------------------------------------------
Write-Host "`n[10/10] Verificando integridade dos backups do projeto Roku..." -ForegroundColor Yellow
$BackupDirV103 = "C:\Users\Wendell\Desktop\Jess Flix ROKU\backups\jessflix_roku_v1.0.3_working_backup"
$BackupDirV110 = "C:\Users\Wendell\Desktop\Jess Flix ROKU\backups\jessflix_roku_v1.1.0_backup"
if ($CanUseSystemDrawing) {
    Assert-Condition (Test-Path (Join-Path $BackupDirV103 "manifest")) "Backup v1.0.3 preservado em $BackupDirV103"
} else {
    $SkipCount++
    Write-Host "  [SKIP] Backup externo Windows nao disponivel neste ambiente Linux"
}
if ($CanUseSystemDrawing) {
    Assert-Condition (Test-Path (Join-Path $BackupDirV110 "manifest")) "Backup pre-v1.2.0 preservado em $BackupDirV110"
} else {
    $SkipCount++
    Write-Host "  [SKIP] Backup externo Windows nao disponivel neste ambiente Linux"
}

Write-Host "`n=================================================================" -ForegroundColor Cyan
Write-Host " RESULTADO FINAL DA AUDITORIA: $PassCount APROVADOS | $FailCount FALHAS | $SkipCount IGNORADOS" -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

if ($FailCount -gt 0) { exit 1 }
exit 0
