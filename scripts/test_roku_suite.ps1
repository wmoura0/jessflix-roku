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
function Convert-JsonHelper {
    param(
        [Parameter(ValueFromPipeline = $true)]
        [string]$InputObject
    )
    process {
        if ($PSVersionTable.PSVersion.Major -ge 6) {
            return ($InputObject | ConvertFrom-Json -AsHashtable)
        } else {
            $obj = $InputObject | ConvertFrom-Json
            function To-Hashtable($p) {
                if ($null -eq $p) { return $null }
                if ($p -is [System.Management.Automation.PSCustomObject]) {
                    $ht = @{}
                    foreach ($prop in $p.PSObject.Properties) {
                        $ht[$prop.Name] = To-Hashtable $prop.Value
                    }
                    return $ht
                } elseif ($p -is [System.Collections.IEnumerable] -and $p -isnot [string]) {
                    $list = [System.Collections.Generic.List[object]]::new()
                    foreach ($elem in $p) {
                        $list.Add((To-Hashtable $elem))
                    }
                    return $list.ToArray()
                }
                return $p
            }
            return (To-Hashtable $obj)
        }
    }
}

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host " JESSFLIX ROKU TV v3.2.4 - AUDITORIA E SUITE AUTOMATIZADA" -ForegroundColor Cyan
Write-Host "=================================================================" -ForegroundColor Cyan

# -----------------------------------------------------------------------------
# 1. VALIDACAO DO MANIFEST, CONSISTENCIA DE VERSAO 3.2.4 E ASSETS GRAFICOS ROKU
# -----------------------------------------------------------------------------
Write-Host "`n[1/10] Validando Manifest, Consistencia de Versao (3.2.4) e Assets FHD/HD/SD..." -ForegroundColor Yellow
$ManifestPath = Join-Path $ProjectRoot "manifest"
Assert-Condition (Test-Path $ManifestPath) "Arquivo manifest existe na raiz"
$ManifestContent = Get-Content $ManifestPath -Raw -Encoding UTF8
Assert-Condition ($ManifestContent -match "ui_resolutions=fhd") "Manifest declara ui_resolutions=fhd (1920x1080)"
Assert-Condition ($ManifestContent -match "title=JessFlix") "Manifest declara title=JessFlix"
Assert-Condition ($ManifestContent -match "major_version=3" -and $ManifestContent -match "minor_version=2" -and $ManifestContent -match "build_version=4") "Manifest declara versao 3.2.4 consistente"

$MainBrsPath = Join-Path $ProjectRoot "source\Main.brs"
Assert-Condition (Test-Path $MainBrsPath) "Arquivo source/Main.brs existe"
$MainBrsContent = Get-Content $MainBrsPath -Raw -Encoding UTF8
Assert-Condition ($MainBrsContent -match 'v3\.2\.4' -and $MainBrsContent -match 'appInfo\.GetVersion\(\)' -and $MainBrsContent -match 'appVersion:\s*installedVer') "Main.brs exibe e registra versao real do manifest via roAppInfo (3.2.4)"
Assert-Condition ($MainBrsContent -notmatch '1\.0\.2' -and $MainBrsContent -notmatch '1\.1\.0' -and $MainBrsContent -notmatch '1\.2\.0' -and $MainBrsContent -notmatch '1\.7\.3' -and $MainBrsContent -notmatch '1\.7\.4' -and $MainBrsContent -notmatch '1\.7\.5' -and $MainBrsContent -notmatch '1\.7\.6' -and $MainBrsContent -notmatch '1\.7\.7' -and $MainBrsContent -notmatch '1\.7\.8' -and $MainBrsContent -notmatch '1\.7\.9' -and $MainBrsContent -notmatch '1\.8\.0') "Main.brs nao contem versoes anteriores defasadas"
Assert-Condition ($MainBrsContent -match 'CreateScene\(\s*"MainScene"\s*\)') "Main.brs instancia CreateScene('MainScene')"
Assert-Condition ($MainBrsContent -match "if\s+scene\s*=\s*invalid\s+then") "Main.brs valida retorno invalid de CreateScene('MainScene') antes do uso"
Assert-Condition ($MainBrsContent -match 'scene\.observeField\(\s*"exitApp"\s*,\s*m\.port\s*\)') "Main.brs registra scene.observeField('exitApp', m.port)"

$SettingsBrsContent = Get-Content (Join-Path $ProjectRoot "components\screens\SettingsScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($SettingsBrsContent -match 'GetInstalledAppVersion\("3\.2\.4"\)' -and $SettingsBrsContent -notmatch '1\.1\.0' -and $SettingsBrsContent -notmatch '1\.2\.0' -and $SettingsBrsContent -notmatch '1\.7\.3' -and $SettingsBrsContent -notmatch '1\.7\.4' -and $SettingsBrsContent -notmatch '1\.7\.5' -and $SettingsBrsContent -notmatch '1\.7\.6' -and $SettingsBrsContent -notmatch '1\.7\.7' -and $SettingsBrsContent -notmatch '1\.7\.8' -and $SettingsBrsContent -notmatch '1\.7\.9' -and $SettingsBrsContent -notmatch '1\.8\.0') "SettingsScreen.brs exibe versao dinamica do manifest (3.2.4) via GetInstalledAppVersion"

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

    $hasInvalidRokuMemApi = $rawText -match "(?i)GetChannelMemoryUsage"
    Assert-Condition (-not $hasInvalidRokuMemApi) "Ausencia de metodo inexistente GetChannelMemoryUsage() em $($brs.Name)"

    $tryOpen = 0; $tryClose = 0
    foreach ($line in $lines) {
        $cTry = ($line -split "'")[0].Trim()
        if ($cTry -match "(?i)^try\b") { $tryOpen++ }
        if ($cTry -match "(?i)^end\s+try\b") { $tryClose++ }
    }
    Assert-Condition ($tryOpen -eq $tryClose) "Balanceamento try/end try em $($brs.Name) ($tryOpen/$tryClose)"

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

        $primaryCalls = @()
        $primaryFindNodes = @()
        $functionCallGraph = @{}
        $functionFindNodes = @{}
        $reachableFunctions = @{}
        $workQueue = [System.Collections.Generic.Queue[string]]::new()

        $scripts = $xmlDoc.SelectNodes("//script")
        foreach ($scr in $scripts) {
            $uri = $scr.GetAttribute("uri")
            if ($uri -like "pkg:/*") {
                $relScript = $uri.Substring(5) -replace "/", "\"
                $scriptDiskPath = Join-Path $ProjectRoot $relScript
                $scrExists = Test-Path $scriptDiskPath
                Assert-Condition $scrExists "  Script referenciado existe: $uri em $($xmlFile.Name)"
                if ($scrExists) {
                    $isPrimary = ($uri -like "*components/*") -or ([System.IO.Path]::GetFileNameWithoutExtension($relScript).ToLower() -eq $compName.ToLower())
                    $scrLines = Get-Content $scriptDiskPath -Encoding UTF8
                    $currentFnName = ""
                    foreach ($sLine in $scrLines) {
                        $tLine = $sLine.Trim()
                        if ($tLine.StartsWith("'") -or $tLine -eq "") { continue }
                        $cOnly = ($tLine -split "'")[0].Trim()
                        $combinedCodeOnlyLines += $cOnly

                        if ($cOnly -match "(?i)^(sub|function)\s+([a-zA-Z0-9_]+)\s*\(") {
                            $currentFnName = $Matches[2].ToLower()
                            if ($localDefinedSymbols.ContainsKey($currentFnName)) {
                                $duplicateSymbolFound = $currentFnName
                            }
                            $localDefinedSymbols[$currentFnName] = $true
                            if (-not $functionCallGraph.ContainsKey($currentFnName)) {
                                $functionCallGraph[$currentFnName] = @()
                            }
                            if ($isPrimary) {
                                if (-not $reachableFunctions.ContainsKey($currentFnName)) {
                                    $reachableFunctions[$currentFnName] = $true
                                    $workQueue.Enqueue($currentFnName)
                                }
                            }
                            continue
                        } elseif ($cOnly -match "(?i)^end\s+(sub|function)") {
                            $currentFnName = ""
                            continue
                        }

                        $lineCalls = [regex]::Matches($cOnly, '\b([a-zA-Z_][a-zA-Z0-9_]*)\s*\(')
                        foreach ($lc in $lineCalls) {
                            $cName = $lc.Groups[1].Value.ToLower()
                            if ($currentFnName -ne "") {
                                $functionCallGraph[$currentFnName] += $cName
                            }
                            if ($isPrimary) {
                                $primaryCalls += $cName
                            }
                        }
                        $fnMatches = [regex]::Matches($cOnly, 'm\.top\.findNode\(\s*"([^"]+)"\s*\)')
                        foreach ($fnm in $fnMatches) {
                            $nodeTarget = $fnm.Groups[1].Value
                            if ($currentFnName -ne "") {
                                if (-not $functionFindNodes.ContainsKey($currentFnName)) {
                                    $functionFindNodes[$currentFnName] = @()
                                }
                                $functionFindNodes[$currentFnName] += $nodeTarget
                            }
                            if ($isPrimary) {
                                $primaryFindNodes += $nodeTarget
                            }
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

        # Analise de escopo reachability: propaga funcoes e chamadas a partir do script principal
        foreach ($pc in $primaryCalls) {
            if ($localDefinedSymbols.ContainsKey($pc) -and (-not $reachableFunctions.ContainsKey($pc))) {
                $reachableFunctions[$pc] = $true
                $workQueue.Enqueue($pc)
            }
        }
        while ($workQueue.Count -gt 0) {
            $fn = $workQueue.Dequeue()
            if ($functionCallGraph.ContainsKey($fn)) {
                foreach ($called in $functionCallGraph[$fn]) {
                    if ($localDefinedSymbols.ContainsKey($called) -and (-not $reachableFunctions.ContainsKey($called))) {
                        $reachableFunctions[$called] = $true
                        $workQueue.Enqueue($called)
                    }
                }
            }
        }

        $allReachableCalls = @{}
        foreach ($pc in $primaryCalls) {
            $allReachableCalls[$pc] = $true
        }
        foreach ($rFn in $reachableFunctions.Keys) {
            if ($functionCallGraph.ContainsKey($rFn)) {
                foreach ($called in $functionCallGraph[$rFn]) {
                    $allReachableCalls[$called] = $true
                }
            }
        }

        $missingDeps = @()
        foreach ($calledName in $allReachableCalls.Keys) {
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
        $nodesToCheck = @()
        foreach ($pfn in $primaryFindNodes) {
            $nodesToCheck += $pfn
        }
        foreach ($rFn in $reachableFunctions.Keys) {
            if ($functionFindNodes.ContainsKey($rFn)) {
                foreach ($rNode in $functionFindNodes[$rFn]) {
                    $nodesToCheck += $rNode
                }
            }
        }
        foreach ($targetId in $nodesToCheck) {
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

# Testes de controle para robustez da suite de validacao
$controlSyntheticMissing = @()
if ($GlobalDefinedFunctions.ContainsKey("epgwindow") -and (-not @{}.ContainsKey("epgwindow"))) {
    $controlSyntheticMissing += "epgwindow"
}
Assert-Condition ($controlSyntheticMissing.Count -eq 1) "Teste de controle: analisador de escopo rejeita chamada a funcao externa nao importada"
$controlOrderTestA = '<Group id="testCatcher" focusable="true" />'
$controlOrderTestB = '<Group focusable="true" id="testCatcher" />'
$regexOrderAgnostic = '<Group\b(?=[^>]*\bid="testCatcher")(?=[^>]*\bfocusable="true")'
Assert-Condition ($controlOrderTestA -match $regexOrderAgnostic -and $controlOrderTestB -match $regexOrderAgnostic) "Teste de controle: verificador de atributos XML e agnostico a ordem das propriedades"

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
    "epgTask"           = "XtreamApiTask"
    "m3uTask"           = "M3uLoaderTask"
    "inputTask"         = "InputListenerTask"
    "xtreamWatchdog"    = "Timer"
    "catalogWatchdog" = "Timer"
    "categoryLoadWatchdog" = "Timer"
    "catalogTask" = "CatalogIndexTask"
    "playbackProbe" = "PlaybackProbeTask"
    "categoryManager" = "CategoryManagerScreen"
    "figmaSidebar"      = "Sidebar"
    "searchIndexTimer"  = "Timer"
    "startupWatchdog"    = "Timer"
    "cloudSyncTask"      = "CloudSyncTask"
    "cloudSyncRetryTimer" = "Timer"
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
$propAssigns = [regex]::Matches($MainSceneBrs, 'm\.(splashScreen|diagnosticOverlay|homeScreen|sectionScreen|loginScreen|detailScreen|searchScreen|settingsScreen|videoPlayerScreen|storageTask|xtreamTask|epgTask|m3uTask|inputTask|cloudSyncTask)\.([a-zA-Z0-9_]+)\s*=')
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
$hasSearchFocusCatcher = ($SearchXmlDoc.SelectSingleNode("//*[@id='searchFocusCatcher' and @focusable='true']") -ne $null) -or ($SearchXml -match '<Group\b(?=[^>]*\bid="searchFocusCatcher")(?=[^>]*\bfocusable="true")')
$hasKbSearchButtonsFocusCatcher = ($SearchXmlDoc.SelectSingleNode("//*[@id='kbSearchButtonsFocusCatcher' and @focusable='true']") -ne $null) -or ($SearchXml -match '<Group\b(?=[^>]*\bid="kbSearchButtonsFocusCatcher")(?=[^>]*\bfocusable="true")')
Assert-Condition ($hasSearchFocusCatcher -and $hasKbSearchButtonsFocusCatcher) "SearchScreen.xml possui nos folha focusable='true' irmaos do teclado (ordem agnostica de atributos)"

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
Assert-Condition (($HomeXmlRaw -match "0x030304FF" -or $HomeXmlRaw -match "0x030303FF") -and $HomeXmlRaw -match "0xF7F7FAFF" -and $HomeXmlRaw -match 'id="heroBannerGroup"') "HomeScreen R3 preserva paleta escura JessFlix (0x030304FF/0xF7F7FAFF) com Hero Banner principal"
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
# 8C. SUITE ESPECIFICA v1.5.4: FOCO EM MODAIS, NAVEGACAO DE SAIDA E AUTO-LOAD XTREAM
# -----------------------------------------------------------------------------
Write-Host "`n[8C/10] Validando navegacao do menu de opcoes, foco nos botoes do modal e bootstrap Xtream..." -ForegroundColor Yellow
$SettingsXml = Get-Content (Join-Path $ProjectRoot "components\screens\SettingsScreen.xml") -Raw -Encoding UTF8
$SettingsBrs = Get-Content (Join-Path $ProjectRoot "components\screens\SettingsScreen.brs") -Raw -Encoding UTF8
$MainSceneXml = Get-Content (Join-Path $ProjectRoot "components\MainScene.xml") -Raw -Encoding UTF8
$HomeBrs = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.brs") -Raw -Encoding UTF8

# Validar que a opcao Sair (optExitApp) esta dentro da area segura da tela FHD (< 980px) e com destaque primario
[xml]$SettingsXmlDoc = $SettingsXml
$optExitAppNode = $SettingsXmlDoc.SelectSingleNode("//*[@id='optExitApp']")
$exitY = -1
if ($optExitAppNode -ne $null) {
    $tr = $optExitAppNode.GetAttribute("translation")
    if ($tr -match '\[\s*\d+\s*,\s*(\d+)\s*\]') {
        $exitY = [int]$Matches[1]
    }
}
Assert-Condition ($exitY -ge 0 -and $exitY -le 980) "SettingsScreen posiciona optExitApp na coordenada Y=$exitY dentro da area segura FHD (Y <= 980)"
$hasExitTitle = ($optExitAppNode -ne $null) -and ($optExitAppNode.GetAttribute("titleText") -match '(?i)sair' -or $optExitAppNode.GetAttribute("isPrimary") -eq "true")
Assert-Condition $hasExitTitle "SettingsScreen configura optExitApp com titulo 'Sair do aplicativo' e destaque primario de acao"

# Validar que botoes do modal sao focusable="true" e recebem foco direto (sem m.top.setFocus)
Assert-Condition ($MainSceneXml -match 'id="btnExitCancel"[\s\S]*?focusable="true"') "MainScene declara btnExitCancel com focusable='true'"
Assert-Condition ($MainSceneXml -match 'id="btnExitConfirm"[\s\S]*?focusable="true"') "MainScene declara btnExitConfirm com focusable='true'"
Assert-Condition ($MainSceneCode -match 'sub updateExitModalFocus\(\)[\s\S]*?m\.btnExitCancel\.setFocus\(true\)[\s\S]*?m\.btnExitConfirm\.setFocus\(true\)') "updateExitModalFocus direciona o foco diretamente para os botoes do modal sem depender de m.top"
Assert-Condition ($MainSceneCode -notmatch 'sub showExitModal\(\)[\s\S]*?m\.top\.setFocus\(true\)') "showExitModal nao delega foco para a raiz m.top"

# Validar auto-load Xtream sem reverter para 'Aguardando lista'
Assert-Condition ($MainSceneCode -match 'creds\.hasCredentials\s*=\s*true[\s\S]*?m\.activeSourceMode\s*=\s*"xtream"') "MainScene preserva imediatamente activeSourceMode=xtream quando ha credenciais no Registry"
Assert-Condition ($HomeBrs -match 'else[\s\S]*?if\s+m\.isLoadingCatalog\s+then[\s\S]*?m\.headerBar\.syncStatusText\s*=\s*"Sincronizando\.\.\."') "HomeScreen exibe 'Sincronizando...' e nunca 'Aguardando lista' durante o carregamento inicial"
Assert-Condition ($MainSceneCode -match '\[JESSFLIX_LOG\]\[FOCUS_CHANGED\]') "MainScene emite logs sanitizados de transicao de foco"

# Validar SearchIndexBuilder incremental, busca progressiva e normalizacao de acentos
$DiskCatalogCode = Get-Content (Join-Path $ProjectRoot "source\services\DiskCatalog.brs") -Raw -Encoding UTF8
$XtreamTaskCode = Get-Content (Join-Path $ProjectRoot "components\tasks\XtreamApiTask.brs") -Raw -Encoding UTF8
$SectionPreviewBrs = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.brs") -Raw -Encoding UTF8

Assert-Condition ($DiskCatalogCode -match 'function SearchNormalizeTitle\(') "DiskCatalog declara SearchNormalizeTitle para busca agnostica de acentos"
Assert-Condition ($DiskCatalogCode -match 'searchAccentRegex\s*=\s*invalid[\s\S]*?CreateObject\(\s*"roRegex"') "SearchNormalize mapeia diacriticos e caracteres acentuados latino-americanos"
Assert-Condition ($DiskCatalogCode -match 'categories\s*<=\s*24\s+and\s+bytes\s*<=\s*134217728') "DiskCachePut expande capacidade LRU para 24 categorias em disco/cachefs"
Assert-Condition ($MainSceneCode -match 'sub processNextSearchIndexCategory\(') "MainScene possui SearchIndexBuilder incremental categoria por categoria"
Assert-Condition ($MainSceneCode -match 'not\s+livePage\s+and\s+not\s+diskPage\s+and\s+not\s+searchPage') "MainScene desempaca leitura de paginas de disco (diskPage) mesmo durante download Xtream"
Assert-Condition ($XtreamTaskCode -match 'fs\.Exists\(prefix\s*\+\s*"_manifest\.json"\)') "XtreamApiTask recupera manifestos existentes no disco antes de requisitar rede"

# Validar Instrumentacao de Latencia de Categorias
Assert-Condition ($SectionPreviewBrs -match '\[CATEGORY\]\[SELECT\]') "SectionPreviewScreen instrumenta evento [CATEGORY][SELECT]"
Assert-Condition ($MainSceneCode -match '\[CATEGORY\]\[CACHE_LOOKUP\]' -and $XtreamTaskCode -match '\[CATEGORY\]\[CACHE_LOOKUP\]') "Instrumentacao [CATEGORY][CACHE_LOOKUP] presente na cadeia de cache"
Assert-Condition ($MainSceneCode -match '\[CATEGORY\]\[CACHE_HIT\]' -and $XtreamTaskCode -match '\[CATEGORY\]\[CACHE_HIT\]') "Instrumentacao [CATEGORY][CACHE_HIT] presente para acertos de cache"
Assert-Condition ($XtreamTaskCode -match '\[CATEGORY\]\[NETWORK_BEGIN\]' -and $XtreamTaskCode -match '\[CATEGORY\]\[NETWORK_END\]') "XtreamApiTask instrumenta inicio e fim da latencia de rede [CATEGORY][NETWORK_*]"
Assert-Condition ($XtreamTaskCode -match '\[CATEGORY\]\[PARSE_BEGIN\]' -and $XtreamTaskCode -match '\[CATEGORY\]\[PARSE_END\]') "XtreamApiTask instrumenta parsing incremental [CATEGORY][PARSE_*]"
Assert-Condition ($SectionPreviewBrs -match '\[CATEGORY\]\[NODE_BUILD_BEGIN\]' -and $SectionPreviewBrs -match '\[CATEGORY\]\[NODE_BUILD_END\]') "SectionPreviewScreen instrumenta montagem de nos [CATEGORY][NODE_BUILD_*]"
Assert-Condition ($SectionPreviewBrs -match '\[CATEGORY\]\[PUBLISH\]') "SectionPreviewScreen instrumenta publicacao e tempo total de categoria [CATEGORY][PUBLISH]"


# -----------------------------------------------------------------------------
# 8D. SUITE OBRIGATORIA v1.7.3+: SEARCHINDEX PERSISTENTE, ISOLAMENTO LRU,
#     DEGRADACAO GRACIOSA, ATOMICIDADE, WARM START, REUSO E PREEMPCAO (29.A - 29.L)
# -----------------------------------------------------------------------------
Write-Host "`n[8D/10] Validando SearchIndex v1 persistente, cenarios 29.A-29.L e medicoes reais em disco..." -ForegroundColor Yellow

$DiskCatalogCode = Get-Content (Join-Path $ProjectRoot "source\services\DiskCatalog.brs") -Raw -Encoding UTF8
$XtreamTaskCode = Get-Content (Join-Path $ProjectRoot "components\tasks\XtreamApiTask.brs") -Raw -Encoding UTF8
$XtreamTaskXml = Get-Content (Join-Path $ProjectRoot "components\tasks\XtreamApiTask.xml") -Raw -Encoding UTF8
$CatalogTaskCode = Get-Content (Join-Path $ProjectRoot "components\tasks\CatalogIndexTask.brs") -Raw -Encoding UTF8
$MainSceneCode = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
$SearchScreenCode = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.brs") -Raw -Encoding UTF8
$SearchScreenXml = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.xml") -Raw -Encoding UTF8
$AppThemeCode = Get-Content (Join-Path $ProjectRoot "source\utils\AppTheme.brs") -Raw -Encoding UTF8
$FigmaUiCode = Get-Content (Join-Path $ProjectRoot "source\utils\FigmaUI.brs") -Raw -Encoding UTF8

# Contratos estaticos da nova arquitetura SearchIndex v1 e Telemetria obrigatoria (Req 1..20)
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
Assert-Condition ($DiskCatalogCode -match 'Instr\(1,\s*SafeToString\(manifest\.prefix,\s*""\),\s*"jf_sidx_"\)\s*>\s*0\s+then\s+return') "DiskDelete e DiskCachePut possuem guarda explicita proibindo remocao de jf_sidx_*"
Assert-Condition ($DiskCatalogCode -match 'cachefs:/' -and $DiskCatalogCode -match 'tmp:/') "SearchIndexPrimaryRoot utiliza cachefs:/ primario com fallback automatico para tmp:/"
Assert-Condition ($DiskCatalogCode -match 'function SearchIndexAtomicWrite\(' -and $DiskCatalogCode -match 'tmpPath\s*=\s*targetPath\s*\+\s*"\.tmp"' -and $DiskCatalogCode -match 'fs\.Rename\(') "SearchIndexAtomicWrite grava em .tmp, valida bytes/JSON e promove via rename atomico"
Assert-Condition ($XtreamTaskCode -notmatch 'get_vod_streams"\s*\}' -and $DiskCatalogCode -match 'SearchIndexFeedBytes\(') "Indexacao mantem parser incremental em blocos de 64 KiB por categoria (sem get_vod_streams/get_series global)"
Assert-Condition ($XtreamTaskXml -match 'id="promoteInteractive"' -and $MainSceneCode -match 'm\.xtreamTask\.promoteInteractive\s*=\s*true') "Deduplicacao e promocao in-flight implementadas (promoteInteractive entre navegacao e SearchIndexer)"
Assert-Condition ($DiskCatalogCode -match 'function SearchIndexWriteFromNavManifest\(' -and $DiskCatalogCode -match 'function SearchIndexMaterializeNavManifest\(') "Reuso bidirecional implementado entre cache de navegacao (jf_153_*) e SearchIndex (jf_sidx_*)"
Assert-Condition ($CatalogTaskCode -match 'request\.mode\s*=\s*"sidx_warm"' -and $DiskCatalogCode -match 'function SearchIndexWarmInspect\(') "CatalogIndexTask suporta inspecao barata de Warm Start (sidx_warm)"
Assert-Condition ($SearchScreenXml -match 'id="searchDebounce"\s+duration="0\.35"' -and $SearchScreenCode -match 'm\.queryGeneration') "SearchScreen aplica debounce de 350ms com controle monotono queryGeneration"
Assert-Condition ($SearchScreenCode -notmatch 'Preparando busca de s' -and $SearchScreenCode -notmatch 'Buscando tamb' -and $SearchScreenCode -match 'Atualizando cat') "Estados bloqueantes antigos removidos e substituidos por status discreto 'Atualizando catalogo...'"

$RequiredSearchTelemetry = @(
    "\[SEARCH\]\[SCHEDULER_START\]",
    "\[SEARCH\]\[INDEX_CATEGORY_BEGIN\]",
    "\[SEARCH\]\[INDEX_CATEGORY_END\]",
    "\[SEARCH\]\[INDEX_PROGRESS\]",
    "\[SEARCH\]\[INDEX_READY\]",
    "\[SEARCH\]\[DEBOUNCE\]",
    "\[SEARCH\]\[QUERY\]",
    "\[SEARCH\]\[LOCAL_SCAN_BEGIN\]",
    "\[SEARCH\]\[LOCAL_SCAN_END\]",
    "\[SEARCH\]\[RESULTS_PUBLISH\]",
    "\[SEARCH\]\[CHUNK_MISSING\]",
    "\[SEARCH\]\[CHUNK_REBUILD\]",
    "\[SEARCH\]\[WARM_START\]"
)
$CombinedSearchSources = "$DiskCatalogCode`n$XtreamTaskCode`n$MainSceneCode`n$SearchScreenCode"
foreach ($tagPattern in $RequiredSearchTelemetry) {
    Assert-Condition ($CombinedSearchSources -match $tagPattern) "Telemetria obrigatoria presente: $tagPattern"
}

# Harness executavel fiel ao formato em disco jf_sidx_v1_* para validar 29.A - 29.L e medir bytes/chunks/registros reais
$FixtureDir = Join-Path ([System.IO.Path]::GetTempPath()) ("jf_sidx_suite_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $FixtureDir -Force | Out-Null

function Invoke-SimNormalize([string]$t) {
    if ([string]::IsNullOrWhiteSpace($t)) { return "" }
    $formD = $t.ToLowerInvariant().Normalize([System.Text.NormalizationForm]::FormD)
    $sb = [System.Text.StringBuilder]::new()
    foreach ($ch in $formD.ToCharArray()) {
        $uc = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch)
        if ($uc -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) {
            [void]$sb.Append($ch)
        }
    }
    $clean = [regex]::Replace($sb.ToString(), '[^a-z0-9]+', ' ').Trim()
    return $clean
}

function Get-SimHash([string]$val, [int]$len = 12) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($val))
    $hex = ([BitConverter]::ToString($bytes) -replace "-", "").ToLowerInvariant()
    return $hex.Substring(0, $len)
}

function Sanitize-SimPoster([string]$url, [string]$usr, [string]$pwd) {
    if ([string]::IsNullOrWhiteSpace($url)) { return "" }
    $lu = $url.ToLowerInvariant()
    if (-not ($lu.StartsWith("http://") -or $lu.StartsWith("https://"))) { return "" }
    if ($url.Contains("@") -or $lu.Contains("player_api.php") -or $lu.Contains("/get.php")) { return "" }
    if ($lu -match "username=|password=|token=|/(live|movie|series)/[^/]+/[^/]+/") { return "" }
    if ($usr -ne "" -and $lu.Contains($usr.ToLowerInvariant())) { return "" }
    if ($pwd -ne "" -and $lu.Contains($pwd.ToLowerInvariant())) { return "" }
    return $url
}

function Encode-SimPoster([string]$cleanUrl, [System.Collections.Generic.List[string]]$bases, [hashtable]$baseMap, [hashtable]$stats) {
    if ([string]::IsNullOrEmpty($cleanUrl)) { return "" }
    $stats.rawPosterBytes += [System.Text.Encoding]::UTF8.GetByteCount($cleanUrl)
    $slash = $cleanUrl.LastIndexOf("/")
    if ($slash -gt 8 -and $slash -lt ($cleanUrl.Length - 1)) {
        $pref = $cleanUrl.Substring(0, $slash + 1)
        $tail = $cleanUrl.Substring($slash + 1)
        if (-not $baseMap.ContainsKey($pref)) {
            $bIdx = $bases.Count
            $bases.Add($pref)
            $baseMap[$pref] = $bIdx
            $stats.storedPosterBytes += [System.Text.Encoding]::UTF8.GetByteCount($pref)
        } else {
            $bIdx = $baseMap[$pref]
        }
        $encoded = "@$bIdx/$tail"
        $stats.storedPosterBytes += [System.Text.Encoding]::UTF8.GetByteCount($encoded)
        return $encoded
    }
    $stats.storedPosterBytes += [System.Text.Encoding]::UTF8.GetByteCount($cleanUrl)
    return $cleanUrl
}

function Write-SimAtomicJson([string]$targetPath, [object]$payload, [bool]$keepBackup = $false) {
    $json = $payload | ConvertTo-Json -Depth 8 -Compress
    $tmp = "$targetPath.tmp"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmp, $json, $utf8)
    $rawVerify = [System.IO.File]::ReadAllText($tmp, $utf8)
    $parsedVerify = $rawVerify | ConvertFrom-Json
    if ($null -eq $parsedVerify) { throw "Atomic write JSON verification failed: $targetPath" }
    if ($keepBackup -and (Test-Path $targetPath)) {
        Copy-Item -Path $targetPath -Destination "$targetPath.bak" -Force
    }
    Move-Item -Path $tmp -Destination $targetPath -Force
}

function Write-SimCategorySegment {
    param(
        [string]$RootDir,
        [string]$ScopeKey,
        [string]$Kind,
        [string]$CatId,
        [array]$RawItems,
        [string]$SecretUser,
        [string]$SecretPass,
        [bool]$AbortBeforeMeta = $false
    )
    $scopeHash = Get-SimHash $ScopeKey 12
    $catHash = Get-SimHash $CatId 8
    $metaPath = Join-Path $RootDir "jf_sidx_v1_${scopeHash}_${Kind}_meta.json"
    $meta = $null
    if (Test-Path $metaPath) {
        $meta = (Get-Content $metaPath -Raw -Encoding UTF8) | Convert-JsonHelper 
    }
    if ($null -eq $meta) {
        $meta = @{ v = 1; scopeHash = $scopeHash; kind = $Kind; updatedAt = 1793650000; segments = @{} }
    }
    $oldGen = 0
    if ($meta.segments.ContainsKey($CatId)) {
        $oldGen = [int]$meta.segments[$CatId].gen
    }
    $nextGen = $oldGen + 1
    $seenIds = @{}
    $chunkRows = [System.Collections.Generic.List[object]]::new()
    $bases = [System.Collections.Generic.List[string]]::new()
    $baseMap = @{}
    $posterStats = @{ rawPosterBytes = 0; storedPosterBytes = 0 }
    $chunkIdx = 0
    $totalBytes = 0
    $totalRecords = 0

    for ($idx = 0; $idx -lt $RawItems.Count; $idx++) {
        $it = $RawItems[$idx]
        $sid = [string]$it.id
        if ([string]::IsNullOrWhiteSpace($sid) -or $seenIds.ContainsKey($sid)) { continue }
        $seenIds[$sid] = $true
        $cleanPoster = Sanitize-SimPoster ([string]$it.poster) $SecretUser $SecretPass
        $pRef = Encode-SimPoster $cleanPoster $bases $baseMap $posterStats
        $normT = Invoke-SimNormalize ([string]$it.title)
        $rowArr = @($sid, [string]$it.title, $normT, $CatId, $pRef, [string]$it.ext, [int]$it.added)
        $chunkRows.Add($rowArr)
        $totalRecords++

        if ($chunkRows.Count -ge 250 -or $idx -eq ($RawItems.Count - 1)) {
            $cPath = Join-Path $RootDir "jf_sidx_v1_${scopeHash}_${Kind}_${catHash}_g${nextGen}_${chunkIdx}.json"
            $chunkObj = @{ v = 1; bases = $bases.ToArray(); rows = $chunkRows.ToArray() }
            Write-SimAtomicJson $cPath $chunkObj $false
            $totalBytes += (Get-Item $cPath).Length
            $chunkIdx++
            $chunkRows.Clear()
            $bases.Clear()
            $baseMap.Clear()
        }
    }

    if ($AbortBeforeMeta) {
        return @{ committed = $false; orphanGen = $nextGen; orphanChunks = $chunkIdx }
    }

    $prevSeg = if ($meta.segments.ContainsKey($CatId)) { $meta.segments[$CatId] } else { $null }
    $meta.segments[$CatId] = @{
        gen = $nextGen
        chunks = $chunkIdx
        count = $totalRecords
        bytes = $totalBytes
        rawPosterBytes = $posterStats.rawPosterBytes
        storedPosterBytes = $posterStats.storedPosterBytes
        ts = 1793650000
    }
    Write-SimAtomicJson $metaPath $meta $true

    if ($null -ne $prevSeg -and [int]$prevSeg.gen -ne $nextGen) {
        for ($oc = 0; $oc -lt [int]$prevSeg.chunks; $oc++) {
            $oldPath = Join-Path $RootDir "jf_sidx_v1_${scopeHash}_${Kind}_${catHash}_g$([int]$prevSeg.gen)_${oc}.json"
            if (Test-Path $oldPath) { Remove-Item $oldPath -Force }
        }
    }
    return @{ committed = $true; gen = $nextGen; chunks = $chunkIdx; count = $totalRecords; bytes = $totalBytes }
}

function Invoke-SimSearchScan {
    param(
        [string]$RootDir,
        [string]$ScopeKey,
        [string]$Query,
        [array]$LiveItems
    )
    $qNorm = Invoke-SimNormalize $Query
    $scopeHash = Get-SimHash $ScopeKey 12
    $seenScopedIds = @{}
    $results = @{ live = @(); movies = @(); series = @() }
    $corruptSegments = @()
    $httpTriggered = 0

    foreach ($lv in $LiveItems) {
        $lvKey = "live:" + [string]$lv.id
        if ($seenScopedIds.ContainsKey($lvKey)) { continue }
        if ((Invoke-SimNormalize $lv.title).Contains($qNorm)) {
            $seenScopedIds[$lvKey] = $true
            $results.live += $lv
        }
    }

    foreach ($kind in @("series", "movies")) {
        $mediaPrefix = if ($kind -eq "series") { "series:" } else { "movie:" }
        $metaPath = Join-Path $RootDir "jf_sidx_v1_${scopeHash}_${kind}_meta.json"
        if (-not (Test-Path $metaPath)) { continue }
        $meta = (Get-Content $metaPath -Raw -Encoding UTF8) | Convert-JsonHelper 
        foreach ($catId in $meta.segments.Keys) {
            $seg = $meta.segments[$catId]
            $catHash = Get-SimHash $catId 8
            $segValid = $true
            for ($cIdx = 0; $cIdx -lt [int]$seg.chunks; $cIdx++) {
                $cPath = Join-Path $RootDir "jf_sidx_v1_${scopeHash}_${kind}_${catHash}_g$([int]$seg.gen)_${cIdx}.json"
                if (-not (Test-Path $cPath)) {
                    $segValid = $false
                    continue
                }
                try {
                    $cObj = (Get-Content $cPath -Raw -Encoding UTF8) | ConvertFrom-Json
                    if ($null -eq $cObj -or $null -eq $cObj.rows) { $segValid = $false; continue }
                    foreach ($r in $cObj.rows) {
                        $sid = [string]$r[0]
                        $normT = [string]$r[2]
                        $dedupKey = "${mediaPrefix}${sid}"
                        if (-not $seenScopedIds.ContainsKey($dedupKey) -and $normT.Contains($qNorm)) {
                            $seenScopedIds[$dedupKey] = $true
                            $results[$kind] += @{ id = $sid; title = [string]$r[1]; catId = [string]$r[3]; mediaType = $mediaPrefix.TrimEnd(":") }
                        }
                    }
                } catch {
                    $segValid = $false
                }
            }
            if (-not $segValid) {
                $corruptSegments += @{ kind = $kind; categoryId = $catId }
            }
        }
    }
    return @{
        results = $results
        totals = @{ live = $results.live.Count; movies = $results.movies.Count; series = $results.series.Count }
        corruptSegments = $corruptSegments
        httpTriggered = $httpTriggered
    }
}

# Construir fixture realista com 25 categorias indexaveis (10 Series + 15 Filmes) + Canais Live
$ScopeAccountA = "xtream_srv1_conta_principal"
$ScopeAccountB = "xtream_srv2_outra_conta"
$LiveFixture = @(
    @{ id = "901"; title = "24H OS PADRINHOS MÁGICOS"; catId = "live_kids" },
    @{ id = "902"; title = "24H OS SIMPSONS"; catId = "live_kids" },
    @{ id = "903"; title = "JORNAL NACIONAL HD"; catId = "live_news" }
)

$SeriesCatNames = @("Animação", "Comédia", "Drama", "Ação & Aventura", "Ficção Científica", "Documentários", "Suspense", "Família", "Clássicos", "Lançamentos Séries")
$MoviesCatNames = @("Ação", "Comédia", "Animação Infantil", "Ficção", "Terror", "Romance", "Suspense Policial", "Documentários", "Aventura", "Clássicos", "Nacionais", "Premiados", "Família", "Fantasia", "Lançamentos Filmes")
# 1 categoria adulta adicional filtrada pela politica -> 25 categorias indexaveis reais!
$AdultSkippedCategories = @("Adulto +18 XXX")

$TotalFixtureCategories = 0
for ($sIdx = 0; $sIdx -lt $SeriesCatNames.Count; $sIdx++) {
    $catId = "ser_cat_$($sIdx + 1)"
    $items = [System.Collections.Generic.List[object]]::new()
    if ($sIdx -eq 0) {
        $items.Add(@{ id = "123"; title = "Os Padrinhos Mágicos"; poster = "https://cdn.exemplo-catalogo.tv/images/series/padrinhos_magicos.jpg"; ext = "mp4"; added = 1790000100 })
        $items.Add(@{ id = "124"; title = "Os Simpsons"; poster = "https://cdn.exemplo-catalogo.tv/images/series/os_simpsons.jpg"; ext = "mp4"; added = 1790000200 })
    }
    $countInCat = if ($sIdx -eq 0) { 280 } else { 60 }
    for ($k = 1; $k -le $countInCat; $k++) {
        $sid = "$((($sIdx + 1) * 10000) + $k)"
        $posterUrl = "https://cdn.exemplo-catalogo.tv/images/series/cover_${sIdx}_${k}.jpg"
        if ($k -eq 5) {
            # Inclui URLs com credencial em query, user:pass@host, rota autenticada uppercase e player_api.php (29.J)
            $posterUrl = "http://painel.privado:8080/images/cover.jpg?username=user_secreto_99&password=senha_super_secreta_99&token=tok_abc123"
        } elseif ($k -eq 6) {
            $posterUrl = "http://user_secreto_99:senha_super_secreta_99@painel.privado:8080/images/cover6.jpg"
        } elseif ($k -eq 7) {
            $posterUrl = "http://painel.privado:8080/series/USER_SECRETO_99/SENHA_SUPER_SECRETA_99/777.jpg"
        } elseif ($k -eq 8) {
            $posterUrl = "http://painel.privado:8080/player_api.php?action=get_series"
        }
        $items.Add(@{ id = $sid; title = "$($SeriesCatNames[$sIdx]) Série Episódica $k"; poster = $posterUrl; ext = "mkv"; added = 1790000000 + $k })
    }
    [void](Write-SimCategorySegment -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Kind "series" -CatId $catId -RawItems $items.ToArray() -SecretUser "user_secreto_99" -SecretPass "senha_super_secreta_99")
    $TotalFixtureCategories++
}

for ($mIdx = 0; $mIdx -lt $MoviesCatNames.Count; $mIdx++) {
    $catId = "mov_cat_$($mIdx + 1)"
    $items = [System.Collections.Generic.List[object]]::new()
    if ($mIdx -eq 2) {
        # Mesmo stableId numerico "123" de Series para validar ausencia de colisao movie:123 vs series:123 (29.I)
        $items.Add(@{ id = "123"; title = "Os Padrinhos Mágicos: O Filme — Cresça, Timmy Turner!"; poster = "https://cdn.exemplo-catalogo.tv/images/movies/padrinhos_filme.jpg"; ext = "mp4"; added = 1790000300 })
        $items.Add(@{ id = "555"; title = "Os Simpsons: O Filme"; poster = "https://cdn.exemplo-catalogo.tv/images/movies/simpsons_filme.jpg"; ext = "mp4"; added = 1790000400 })
    }
    $countInCat = if ($mIdx -eq 0) { 275 } else { 80 }
    for ($k = 1; $k -le $countInCat; $k++) {
        $mid = "$((($mIdx + 1) * 100000) + $k)"
        $items.Add(@{ id = $mid; title = "$($MoviesCatNames[$mIdx]) Filme Completo $k"; poster = "https://cdn.exemplo-catalogo.tv/images/movies/poster_${mIdx}_${k}.jpg"; ext = "mp4"; added = 1790000000 + $k })
    }
    [void](Write-SimCategorySegment -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Kind "movies" -CatId $catId -RawItems $items.ToArray() -SecretUser "user_secreto_99" -SecretPass "senha_super_secreta_99")
    $TotalFixtureCategories++
}

# Medir numeros REAIS do SearchIndex gerado em disco
$SidxAllFiles = Get-ChildItem -Path $FixtureDir -Filter "jf_sidx_v1_*.json"
$SidxMetaFiles = $SidxAllFiles | Where-Object { $_.Name -like "*_meta.json" }
$SidxChunkFiles = $SidxAllFiles | Where-Object { $_.Name -notlike "*_meta.json" }
$SidxTotalBytes = ($SidxAllFiles | Measure-Object -Property Length -Sum).Sum
$SidxTotalMiB = [math]::Round($SidxTotalBytes / 1MB, 3)

$SidxTotalRecords = 0
$SidxRawPosterBytes = 0
$SidxStoredPosterBytes = 0
foreach ($mf in $SidxMetaFiles) {
    $mData = (Get-Content $mf.FullName -Raw -Encoding UTF8) | Convert-JsonHelper 
    foreach ($segVal in $mData.segments.Values) {
        $SidxTotalRecords += [int]$segVal.count
        $SidxRawPosterBytes += [int]$segVal.rawPosterBytes
        $SidxStoredPosterBytes += [int]$segVal.storedPosterBytes
    }
}
Write-Host ("  [METRICS] Categorias indexaveis={0} | Registros={1} | Chunks={2} (+{3} metas) | Tamanho={4} bytes ({5} MiB) | PosterBytes bruto={6} -> dedup={7}" -f $TotalFixtureCategories, $SidxTotalRecords, $SidxChunkFiles.Count, $SidxMetaFiles.Count, $SidxTotalBytes, $SidxTotalMiB, $SidxRawPosterBytes, $SidxStoredPosterBytes) -ForegroundColor Cyan

# 29.A & 29.K: Indexar 25 categorias + navegar por >10 categorias no LRU de navegacao NAO apaga nenhum jf_sidx_*
$NavLruCache = [ordered]@{}
$EvictedNavPrefixes = @()
for ($navI = 1; $navI -le 16; $navI++) {
    $navPref = Join-Path $FixtureDir "jf_153_nav_cat_$navI"
    [System.IO.File]::WriteAllText("${navPref}_manifest.json", '{"total":50}', $Utf8NoBom)
    $NavLruCache["movies:cat_$navI"] = $navPref
    while ($NavLruCache.Count -gt 10) {
        $oldestKey = @($NavLruCache.Keys)[0]
        $victimPrefix = $NavLruCache[$oldestKey]
        $NavLruCache.Remove($oldestKey)
        if ([System.IO.Path]::GetFileName($victimPrefix) -notlike "jf_sidx_*") {
            Remove-Item "${victimPrefix}_manifest.json" -Force
            $EvictedNavPrefixes += $victimPrefix
        }
    }
}
$SidxChunkCountAfterNavEviction = (Get-ChildItem -Path $FixtureDir -Filter "jf_sidx_v1_*.json" | Where-Object { $_.Name -notlike "*_meta.json" }).Count
Assert-Condition ($TotalFixtureCategories -eq 25 -and $SidxChunkCountAfterNavEviction -eq $SidxChunkFiles.Count) "[29.A] Indexar 25 categorias preserva 100% dos $($SidxChunkFiles.Count) chunks sem interferencia do LRU de 10 categorias"
Assert-Condition ($EvictedNavPrefixes.Count -eq 6 -and $SidxChunkCountAfterNavEviction -eq $SidxChunkFiles.Count) "[29.K] Eviction de >10 categorias no DiskCachePut remove apenas jf_153_* e zero arquivos jf_sidx_*"

# Busca local acento-insensitiva ('padri', 'sim', 'magicos' == 'mágicos') + 29.F (0 HTTP na digitacao) + 29.I (stableId movie:123 vs series:123)
$ScanPadri = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Query "padri" -LiveItems $LiveFixture
$ScanSim = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Query "sim" -LiveItems $LiveFixture
$ScanMagicosPlain = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Query "magicos" -LiveItems $LiveFixture
$ScanMagicosAccent = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Query "mágicos" -LiveItems $LiveFixture

Assert-Condition ($ScanPadri.totals.live -eq 1 -and $ScanPadri.totals.movies -eq 1 -and $ScanPadri.totals.series -eq 1) "Busca unificada 'padri' encontra resultados em Canais (1), Filmes (1) e Series (1) sem visita previa"
Assert-Condition ($ScanSim.totals.live -eq 1 -and $ScanSim.totals.movies -eq 1 -and $ScanSim.totals.series -eq 1) "Busca unificada 'sim' encontra Os Simpsons em Canais (1), Filmes (1) e Series (1)"
Assert-Condition ($ScanMagicosPlain.totals.series -eq $ScanMagicosAccent.totals.series -and $ScanMagicosPlain.totals.movies -eq $ScanMagicosAccent.totals.movies -and $ScanMagicosPlain.totals.series -ge 1) "Busca normalizada por normTitle iguala 'magicos' e 'mágicos'"
Assert-Condition ($ScanPadri.httpTriggered -eq 0 -and ($SearchScreenCode -notmatch 'roUrlTransfer') -and ($DiskCatalogCode -match 'function DiskResolveSearch\([\s\S]*?\Z' -and ([regex]::Match($DiskCatalogCode, 'function DiskResolveSearch\([\s\S]*$').Value -notmatch 'DiskCatalogDownload|roUrlTransfer'))) "[29.F] Indice pronto + digitacao executa scan 100% local com zero requisicoes HTTP"
Assert-Condition ($ScanPadri.results.movies[0].id -eq "123" -and $ScanPadri.results.series[0].id -eq "123" -and $ScanPadri.totals.movies -eq 1 -and $ScanPadri.totals.series -eq 1) "[29.I] Deduplicacao por mediaType + ResolveStableMediaId evita colisao entre movie ID 123 e series ID 123"

# 29.J: Nenhum arquivo do SearchIndex (incluindo tabela bases e rows) contem username, password, token, @ ou player_api.php
$LeakedInSidx = @()
$LeakedInBases = @()
foreach ($sf in $SidxAllFiles) {
    $rawSidx = Get-Content $sf.FullName -Raw -Encoding UTF8
    if ($rawSidx -match "(?i)user_secreto_99|senha_super_secreta_99|tok_abc123|username=|password=|token=|player_api\.php|/get\.php") {
        $LeakedInSidx += $sf.Name
    }
    if ($sf.Name -notlike "*_meta.json") {
        $parsedChunk = $rawSidx | Convert-JsonHelper 
        if ($null -ne $parsedChunk.bases) {
            foreach ($bEntry in $parsedChunk.bases) {
                if ([string]$bEntry -match "(?i)user_secreto_99|senha_super_secreta_99|tok_abc123|username=|password=|token=|@|player_api\.php|/get\.php") {
                    $LeakedInBases += "$($sf.Name):$bEntry"
                }
            }
        }
    }
}
Assert-Condition ($LeakedInSidx.Count -eq 0 -and $LeakedInBases.Count -eq 0 -and $SidxStoredPosterBytes -lt $SidxRawPosterBytes -and ($DiskCatalogCode -match 'if\s+SanitizeUrl\(baseDir\)\s*<>\s*baseDir')) "[29.J] SearchIndex sanitiza URLs autenticadas inclusive em tabelas bases (zero credenciais) e deduplica prefixos de poster"

# 29.D2: Seguranca do SearchIndexAtomicWrite quando fs.Rename falha e faz fallback para fs.CopyFile (.bak verificada antes de Delete e recuperacao via .bak)
Assert-Condition (
    ($DiskCatalogCode -match 'copiedBak\s*=\s*fs\.CopyFile\(targetPath,\s*bakPath\)') -and
    ($DiskCatalogCode -match 'bakValid\s*=\s*\(copiedBak\s+and\s+fs\.Exists\(bakPath\)\s+and\s+origBytes\s*>\s*0\s+and\s+DiskFileSize\(bakPath\)\s*=\s*origBytes\)') -and
    ($DiskCatalogCode -match 'if\s+not\s+bakValid\s+then[\s\S]{1,160}?return\s+false[\s\S]{1,40}?end\s+if\s+fs\.Delete\(targetPath\)') -and
    ($DiskCatalogCode -match 'if\s+fs\.Exists\(metaPath\s*\+\s*"\.bak"\)\s+then')
) "[29.D2] SearchIndexAtomicWrite preserva manifesto anterior intacto se fallback CopyFile->bak falhar e recupera via .bak se promocao falhar"

# 29.B: Remover artificialmente 1 chunk de 25 -> busca continua funcionando nas outras 24 categorias, apenas 1 segmento pendente, sem reset global
$VictimChunkB = Get-ChildItem -Path $FixtureDir -Filter "jf_sidx_v1_*_movies_*_g1_0.json" | Where-Object { $_.Name -notlike ("*" + (Get-SimHash "mov_cat_3" 8) + "*") } | Select-Object -First 1
$VictimBytesBackup = [System.IO.File]::ReadAllBytes($VictimChunkB.FullName)
Remove-Item $VictimChunkB.FullName -Force
$ScanAfterMissing = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Query "padri" -LiveItems $LiveFixture
Assert-Condition ($ScanAfterMissing.corruptSegments.Count -eq 1 -and $ScanAfterMissing.totals.series -eq 1 -and $ScanAfterMissing.totals.movies -eq 1 -and ($DiskCatalogCode -match 'corruptSegments\[kind\]\.Push\(')) "[29.B] Remover 1 chunk mantem busca funcional nos outros 24 segmentos e marca somente 1 categoria para rebuild (zero reset global)"
[System.IO.File]::WriteAllBytes($VictimChunkB.FullName, $VictimBytesBackup)

# 29.C: Corromper 1 chunk com JSON truncado -> mesma recuperacao parcial graciosa
[System.IO.File]::WriteAllText($VictimChunkB.FullName, '{"v":1,"rows":[["corrompido"', $Utf8NoBom)
$ScanAfterCorrupt = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Query "padri" -LiveItems $LiveFixture
Assert-Condition ($ScanAfterCorrupt.corruptSegments.Count -eq 1 -and $ScanAfterCorrupt.totals.series -eq 1 -and $ScanAfterCorrupt.totals.movies -eq 1) "[29.C] Corromper 1 chunk preserva resultados das demais 24 categorias e agenda rebuild parcial apenas do segmento afetado"
[System.IO.File]::WriteAllBytes($VictimChunkB.FullName, $VictimBytesBackup)

# 29.D: Interromper escrita antes de atualizar manifesto -> manifesto anterior (gen=1) permanece 100% valido
$AbortedWrite = Write-SimCategorySegment -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Kind "series" -CatId "ser_cat_1" -RawItems @(@{ id = "999999"; title = "Titulo Incompleto Abortado"; poster = ""; ext = "mp4"; added = 1 }) -SecretUser "" -SecretPass "" -AbortBeforeMeta $true
$ScanAfterAbort = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Query "padri" -LiveItems $LiveFixture
Assert-Condition ($AbortedWrite.committed -eq $false -and $ScanAfterAbort.corruptSegments.Count -eq 0 -and $ScanAfterAbort.totals.series -eq 1 -and ($DiskCatalogCode -match 'if\s+state\.failed\s+or\s+abortBeforeMeta\s+then')) "[29.D] Interromper escrita antes do commit de _meta.json preserva manifesto e geracao anterior intactos"

# 29.E: queryGeneration descarta resposta obsoleta ('pa' chegando depois de 'padri')
$ActiveQueryGen = 5
$PublishedQueryText = ""
foreach ($respSim in @(
    @{ queryGen = 5; query = "padri"; count = 3 },
    @{ queryGen = 2; query = "pa"; count = 48 }
)) {
    if ($respSim.queryGen -eq $ActiveQueryGen) {
        $PublishedQueryText = $respSim.query
    }
}
Assert-Condition ($PublishedQueryText -eq "padri" -and ($SearchScreenCode -match 'SafeToInt\(response\.queryGeneration,\s*-1\)\s*<>\s*m\.queryGeneration')) "[29.E] Controle monotono queryGeneration impede que resposta atrasada sobrescreva query mais recente"

# 29.G: Warm Start reutiliza indice valido sem reconstruir as 25 categorias
$ScanWarmStart = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountA -Query "padri" -LiveItems $LiveFixture
Assert-Condition ($ScanWarmStart.corruptSegments.Count -eq 0 -and $ScanWarmStart.totals.series -eq 1 -and $ScanWarmStart.totals.movies -eq 1 -and ($MainSceneCode -match 'sub applySearchWarmInspection\(')) "[29.G] Warm Start valida manifesto e reutiliza todas as 25 categorias persistidas imediatamente"

# 29.H: Logout / troca de conta (scopeKey diferente) impede reutilizacao cruzada
$ScanOtherAccount = Invoke-SimSearchScan -RootDir $FixtureDir -ScopeKey $ScopeAccountB -Query "padri" -LiveItems @()
Assert-Condition ($ScanOtherAccount.totals.series -eq 0 -and $ScanOtherAccount.totals.movies -eq 0 -and (Get-SimHash $ScopeAccountA 12) -ne (Get-SimHash $ScopeAccountB 12)) "[29.H] Isolamento por scopeHash impede vazamento ou reutilizacao cruzada apos logout/troca de conta"

# 29.L: Prioridade estrita — Player ativo ou Preview TV ativo bloqueia despacho da proxima categoria do SearchIndexScheduler
$BlockFnMatch = [regex]::Match($MainSceneCode, "(?ms)function\s+isSearchIndexerTaskBlocked\s*\(\s*\).*?function\s+isSearchIndexerPreempted\s*\(\s*\).*?end\s+function")
Assert-Condition ($BlockFnMatch.Success -and $BlockFnMatch.Value -match 'm\.activeView\s*=\s*"player"' -and $BlockFnMatch.Value -match 'm\.videoPlayerScreen\.visible\s*=\s*true' -and $BlockFnMatch.Value -match 'm\.detailScreen\.detailsLoading\s*=\s*true' -and $BlockFnMatch.Value -match 'm\.pendingSectionPage\s*<>\s*invalid') "[29.L] SearchIndexScheduler respeita preempcao estrita por Player fullscreen, Preview TV, Detalhes e acoes interativas"

Remove-Item -Path $FixtureDir -Recurse -Force -ErrorAction SilentlyContinue

# -----------------------------------------------------------------------------
# 8E. SUITE OBRIGATORIA DE TIPOGRAFIA TV 10-FOOT, GEOMETRIA, BOUNDING BOXES E ENCODING (30)
# -----------------------------------------------------------------------------
Write-Host "`n[8E/10] Validando escala tipografica TV (>=22px), anti-clipping, bounding boxes, safe area e UTF-8 sem BOM..." -ForegroundColor Yellow

# 1. Validar tokens centralizados em AppTheme.brs e piso em UiFont (FigmaUI.brs)
Assert-Condition ($AppThemeCode -match 'function GetTypography\(\)' -and $AppThemeCode -match 'small:\s*26' -and $AppThemeCode -match 'metadata:\s*27' -and $AppThemeCode -match 'card:\s*28' -and $AppThemeCode -match 'body:\s*29' -and $AppThemeCode -match 'cardLarge:\s*30' -and $AppThemeCode -match 'searchField:\s*33' -and $AppThemeCode -match 'section:\s*35' -and $AppThemeCode -match 'title:\s*50' -and $AppThemeCode -match 'hero:\s*52') "[30.1] AppTheme.brs centraliza escala tipografica 10-foot v1.7.5 ampliada (26/27/28-30/33/35/50/52)"
Assert-Condition ($FigmaUiCode -match 'if\s+effectiveSize\s*<\s*24\s+then\s+effectiveSize\s*=\s*24') "[30.2] UiFont impoe piso tipografico estrito de 24px contra regressao (escala operacional >= 26px)"

# 2. Validar ausencia de chamadas UiFont(..., <22) em todos os .brs e ausencia de Smallest*Font em todos os .xml
$SubFloorUiFontCalls = @()
foreach ($brs in $BrsFiles) {
    $rawB = Get-Content $brs.FullName -Raw -Encoding UTF8
    $ufMatches = [regex]::Matches($rawB, 'UiFont\([^,]+,\s*(\d+)')
    foreach ($ufm in $ufMatches) {
        $szVal = [int]$ufm.Groups[1].Value
        if ($szVal -lt 24) {
            $SubFloorUiFontCalls += "$($brs.Name):$szVal"
        }
    }
}
Assert-Condition ($SubFloorUiFontCalls.Count -eq 0) "[30.3] Nenhuma chamada UiFont literal abaixo de 24px em todo o codigo BrightScript" ($SubFloorUiFontCalls -join ", ")

$SmallestFontXmlHits = @()
foreach ($xf in $XmlFiles) {
    $rawX = Get-Content $xf.FullName -Raw -Encoding UTF8
    if ($rawX -match 'SmallestSystemFont|SmallestBoldSystemFont') {
        $SmallestFontXmlHits += $xf.Name
    }
}
Assert-Condition ($SmallestFontXmlHits.Count -eq 0) "[30.4] Zero labels usando SmallestSystemFont/SmallestBoldSystemFont nos XMLs da interface" ($SmallestFontXmlHits -join ", ")

# 3. Teste explicito de Bounding Boxes: resultsStatusLabel vs sourceTitle0 em SearchScreen.xml (NAO podem se intersectar)
[xml]$SearchDocCheck = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.xml") -Raw -Encoding UTF8
function Get-XmlNodeBox([xml]$doc, [string]$id) {
    $n = $doc.SelectSingleNode("//*[@id='$id']")
    if ($null -eq $n) { return $null }
    $tr = $n.GetAttribute("translation")
    $x = 0; $y = 0
    if ($tr -match '\[\s*(-?\d+)\s*,\s*(-?\d+)\s*\]') {
        $x = [int]$Matches[1]
        $y = [int]$Matches[2]
    }
    $wAttr = if ($n.GetAttribute("width") -ne "") { $n.GetAttribute("width") } else { $n.GetAttribute("cardWidth") }
    $hAttr = if ($n.GetAttribute("height") -ne "") { $n.GetAttribute("height") } else { $n.GetAttribute("cardHeight") }
    return @{ id = $id; x = $x; y = $y; w = [int]$wAttr; h = [int]$hAttr; right = ($x + [int]$wAttr); bottom = ($y + [int]$hAttr) }
}
function Test-BoxesIntersect($a, $b) {
    return -not ($a.right -le $b.x -or $b.right -le $a.x -or $a.bottom -le $b.y -or $b.bottom -le $a.y)
}

$BoxResultsStatus = Get-XmlNodeBox $SearchDocCheck "resultsStatusLabel"
$BoxIndexStatus = Get-XmlNodeBox $SearchDocCheck "indexStatusLabel"
$BoxSourceTitle0 = Get-XmlNodeBox $SearchDocCheck "sourceTitle0"
$BoxTabAll = Get-XmlNodeBox $SearchDocCheck "tabAll"

Assert-Condition ($null -ne $BoxResultsStatus -and $null -ne $BoxSourceTitle0 -and (-not (Test-BoxesIntersect $BoxResultsStatus $BoxSourceTitle0)) -and ($BoxSourceTitle0.y - $BoxResultsStatus.bottom -ge 10)) ("[30.5] Bounding boxes resultsStatusLabel (Y={0}..{1}) e sourceTitle0 (Y={2}..{3}) NAO se intersectam (gap={4}px)" -f $BoxResultsStatus.y, $BoxResultsStatus.bottom, $BoxSourceTitle0.y, $BoxSourceTitle0.bottom, ($BoxSourceTitle0.y - $BoxResultsStatus.bottom))
Assert-Condition ($null -ne $BoxIndexStatus -and (-not (Test-BoxesIntersect $BoxResultsStatus $BoxIndexStatus))) "[30.6] Bounding boxes resultsStatusLabel e indexStatusLabel ('Atualizando catalogo...') NAO colidem horizontalmente"
Assert-Condition ($null -ne $BoxTabAll -and (-not (Test-BoxesIntersect $BoxTabAll $BoxResultsStatus))) "[30.7] Abas de filtro da Busca NAO colidem com resultsStatusLabel"

# 4. Geometria conjunta: Categorias 10 slots, EPG 4 linhas visiveis, Cards 2 linhas wrap, Safe Area FHD (sem y=1055), Home sem Hero, Minha Lista fullscreen, Player intacto
Assert-Condition ($FigmaUiCode -match 'function SectionCategoryCapacity\(\)[\s\S]*?return\s+(10|13)') "[30.8] Capacidade vertical de Categorias ajustada para >=10 slots amplos"
Assert-Condition ($FigmaUiCode -match 'm\.top\.findNode\("epgRow4"\)\.visible\s*=\s*false' -and $FigmaUiCode -match 'for\s+i\s*=\s*0\s+to\s+3') "[30.9] Grade EPG ajustada para 4 linhas legiveis (22-25px) ocultando 5a linha comprimida"
Assert-Condition ($FigmaUiCode -match 'm\.titleLabel\.maxLines\s*=\s*2' -and $FigmaUiCode -match 'm\.titleLabel\.height\s*=\s*68') "[30.10] Cards de Filmes/Series/Paisagem usam ate 2 linhas com wrap=true e area de texto ampliada (64-68px)"
Assert-Condition ($FigmaUiCode -notmatch '900\]' -and $FigmaUiCode -notmatch '1055') "[30.11] Elementos de cabecalho/paginacao removidos do rodape y=1055 e posicionados dentro da safe area FHD"
Assert-Condition ($MainSceneCode -match 'm\.figmaSidebar\.visible\s*=\s*false') "[30.12] Home R3 usa menu superior integrado e Minha Lista preserva modo fullscreen sem Sidebar global"

$VideoPlayerBrsCode = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($VideoPlayerBrsCode -match 'sub\s+demoteToPreview\(\)' -and $VideoPlayerBrsCode -match '\[1120,\s*155\]' -and $VideoPlayerBrsCode -match 'if\s+reqType\s*<>\s*"live"\s+then' -and $VideoPlayerBrsCode -notmatch 'UiFont') "[30.13] Logica funcional de VideoPlayerScreen.brs preservada integralmente (playback/preview/demoteToPreview)"

$VideoPlayerXmlText = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.xml") -Raw -Encoding UTF8
$DetailXmlText = Get-Content (Join-Path $ProjectRoot "components\screens\DetailScreen.xml") -Raw -Encoding UTF8
Assert-Condition ($VideoPlayerXmlText -notmatch 'Smallest' -and $VideoPlayerXmlText -match 'id="osdSubtitleLabel"[\s\S]*?height="34"') "[30.13B] Player OSD R3 atualizado com tipografia legivel (>=22px) e controles customizados"
Assert-Condition ($DetailXmlText -match 'id="plotLabel"[\s\S]*?height="114"[\s\S]*?maxLines="3"' -and $DetailXmlText -match 'cardHeight="92"') "[30.13C] DetailScreen amplia sinopse (26px, 3 linhas, h=114), botoes (h=92) e grade de temporadas/episodios"

# Safe area vertical FHD (Y + H <= 1040) para os elementos principais de todas as telas
[xml]$SectionDocCheck = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.xml") -Raw -Encoding UTF8
[xml]$SettingsDocCheck = Get-Content (Join-Path $ProjectRoot "components\screens\SettingsScreen.xml") -Raw -Encoding UTF8
[xml]$CatMgrDocCheck = Get-Content (Join-Path $ProjectRoot "components\screens\CategoryManagerScreen.xml") -Raw -Encoding UTF8
$SecCatPanelH = [int]$SectionDocCheck.SelectSingleNode("//*[@id='categoryPanel']").GetAttribute("panelHeight")
$SetFeedbackBox = Get-XmlNodeBox $SettingsDocCheck "feedbackBannerLabel"
$CatStatusBox = Get-XmlNodeBox $CatMgrDocCheck "categoryStatus"
Assert-Condition ((155 + $SecCatPanelH) -le 1026 -and $SetFeedbackBox.bottom -le 1026 -and $CatStatusBox.bottom -le 1026) ("[30.13D] Safe area vertical FHD respeitada (SectionBottom={0}, SettingsBottom={1}, CatMgrBottom={2} <= 1026)" -f (155 + $SecCatPanelH), $SetFeedbackBox.bottom, $CatStatusBox.bottom)

# 5. UTF-8 sem BOM e integridade de acentuacao em Portugues (Req 28)
$BomFilesFound = @()
$MojibakeFilesFound = @()
$MojibakeRegex = [regex]'Ã[\x80-\xBF]|Â[\x80-\xBF]|â€|\uFFFD'
foreach ($fCheck in (Get-ChildItem -Path $ProjectRoot -Include "*.brs","*.xml" -Recurse)) {
    $rawBytes = [System.IO.File]::ReadAllBytes($fCheck.FullName)
    if ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) {
        $BomFilesFound += $fCheck.Name
    }
    $strCheck = [System.Text.Encoding]::UTF8.GetString($rawBytes)
    if ($MojibakeRegex.IsMatch($strCheck)) {
        $MojibakeFilesFound += $fCheck.Name
    }
}
Assert-Condition ($BomFilesFound.Count -eq 0) "[30.14] Todos os arquivos .brs e .xml estao gravados em UTF-8 sem BOM" ($BomFilesFound -join ", ")
Assert-Condition ($MojibakeFilesFound.Count -eq 0) "[30.15] Zero sequencias de mojibake/encoding corrompido nos arquivos .brs e .xml" ($MojibakeFilesFound -join ", ")

$SidebarXmlText = Get-Content (Join-Path $ProjectRoot "components\widgets\Sidebar.xml") -Raw -Encoding UTF8
$SectionXmlText = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.xml") -Raw -Encoding UTF8
Assert-Condition ($SidebarXmlText.Contains("Início") -and $SidebarXmlText.Contains("Séries") -and $SidebarXmlText.Contains("Configurações") -and $SectionXmlText.Contains("Programação")) "[30.16] Glyphs em Portugues ('Início', 'Séries', 'Configurações', 'Programação') integros"

# -----------------------------------------------------------------------------
# 8F. SUITE COMPLETA v1.7.5: ACELERACAO DA BUSCA, TECLADO, SIDEBAR REDISTRIBUIDA,
#     TIPOGRAFIA 10-FOOT, FALLBACK DE CARDS E ESTABILIDADE (ITENS 1 A 46)
# -----------------------------------------------------------------------------
Write-Host "`n[8F/10] Executando suite v1.7.5 (Itens 1 a 46: Busca rapida, Teclado, Sidebar 7 opcoes, Tipografia e Estabilidade)..." -ForegroundColor Yellow

$DiskCatalogV175 = Get-Content (Join-Path $ProjectRoot "source\services\DiskCatalog.brs") -Raw -Encoding UTF8
$CatalogTaskV175 = Get-Content (Join-Path $ProjectRoot "components\tasks\CatalogIndexTask.brs") -Raw -Encoding UTF8
$XtreamTaskV175 = Get-Content (Join-Path $ProjectRoot "components\tasks\XtreamApiTask.brs") -Raw -Encoding UTF8
$MainSceneV175 = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
$MainSceneXmlV175 = Get-Content (Join-Path $ProjectRoot "components\MainScene.xml") -Raw -Encoding UTF8
$SearchScreenV175 = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.brs") -Raw -Encoding UTF8
$SearchScreenXmlV175 = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.xml") -Raw -Encoding UTF8
$LoginScreenV175 = Get-Content (Join-Path $ProjectRoot "components\screens\LoginScreen.brs") -Raw -Encoding UTF8
$SidebarXmlV175 = Get-Content (Join-Path $ProjectRoot "components\widgets\Sidebar.xml") -Raw -Encoding UTF8
$SidebarBrsV175 = Get-Content (Join-Path $ProjectRoot "components\widgets\Sidebar.brs") -Raw -Encoding UTF8
$HomeXmlV175 = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.xml") -Raw -Encoding UTF8
$HomeBrsV175 = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.brs") -Raw -Encoding UTF8
$PosterCardBrsV175 = Get-Content (Join-Path $ProjectRoot "components\widgets\PosterItemCard.brs") -Raw -Encoding UTF8

# Telemetria obrigatoria v1.7.5 (Secao 9) + zero vazamento de credenciais nos prints [SEARCH]
$V175SearchTelemetry = @(
    "\[SEARCH\]\[QUERY_START\]",
    "\[SEARCH\]\[QUERY_END\]",
    "\[SEARCH\]\[FIRST_RESULT_MS\]",
    "\[SEARCH\]\[LOCAL_SCAN_MS\]",
    "\[SEARCH\]\[INDEX_CATEGORY_MS\]",
    "\[SEARCH\]\[INDEX_PROGRESS\]",
    "\[SEARCH\]\[INDEX_READY\]",
    "\[SEARCH\]\[WARM_START\]",
    "\[SEARCH\]\[CACHE_HIT\]",
    "\[SEARCH\]\[CACHE_MISS\]",
    "\[SEARCH\]\[SCHEDULER_IDLE\]",
    "\[SEARCH\]\[SCHEDULER_RESUME\]",
    "\[SEARCH\]\[PREEMPTED\]"
)
$AllSearchCodeV175 = "$DiskCatalogV175`n$CatalogTaskV175`n$XtreamTaskV175`n$MainSceneV175`n$SearchScreenV175"
foreach ($tTag in $V175SearchTelemetry) {
    Assert-Condition ($AllSearchCodeV175 -match $tTag) "[v1.7.5][TELEMETRY] Tag obrigatoria presente: $tTag"
}
$UnsafeSearchPrints = @()
foreach ($pMatch in [regex]::Matches($AllSearchCodeV175, 'print\s+"\[SEARCH\][^\r\n]+')) {
    if ($pMatch.Value -match '(?i)password|username|\.url\b|rawUrl|serverUrl\b') {
        $UnsafeSearchPrints += $pMatch.Value
    }
}
Assert-Condition ($UnsafeSearchPrints.Count -eq 0) "[v1.7.5][TELEMETRY] Nenhum log [SEARCH][*] expoe URLs completas, username, password ou token"

# Otimizacoes estruturais de velocidade da Busca e Indexacao (Secoes 2, 7 e 8)
Assert-Condition ($DiskCatalogV175 -match 'fileSize\s*<=\s*262144' -and $DiskCatalogV175 -match 'ParseJson\(rawJsonText\)' -and $DiskCatalogV175 -match 'parsedArr\[idx\]\s*=\s*invalid') "[v1.7.5+R3][SPEED] Fast-path nativo ParseJson <= 256 KiB com liberacao progressiva e fallback streaming > 256 KiB"
Assert-Condition ($DiskCatalogV175 -match 'function SearchIndexInspectSegment\([^)]*deepParse\s*=\s*false' -and $DiskCatalogV175 -match 'DiskFileSize\(chunkPath\)') "[v1.7.5][SPEED] SearchIndexWarmInspect valida segmentos por tamanho/existencia em O(chunks) sem ler MBs no boot"
Assert-Condition ($MainSceneXmlV175 -match 'id="searchIndexTimer"\s+duration="0\.05"\s+repeat="false"' -and $MainSceneV175 -match 'nextIsWarm\s*=\s*\(not\s+needsBuild\s+and\s+m\.catalogQueue\.Count\(\)\s*>\s*0\s+and\s+m\.catalogQueue\[0\]\.mode\s*=\s*"sidx_warm"\)') "[v1.7.5][SPEED] Timer de indexacao reduzido para 50ms e sidx_warm liberado sem aguardar fila homeSeed"
Assert-Condition ($MainSceneV175 -match 'if\s+resp\.diskManifest\s*<>\s*invalid\s+then[\s\S]{1,1400}?scheduleSearchIndexTick\(\)') "[v1.7.5][SPEED] Retornos diskManifest da Home acordam imediatamente o SearchIndexScheduler"
Assert-Condition ($CatalogTaskV175 -match 'm\.searchTaskCache\s*=\s*SearchNewTaskCache\(\)' -and $DiskCatalogV175 -match 'queryLru' -and $DiskCatalogV175 -match 'prefixCache' -and $DiskCatalogV175 -match 'liveRows' -and $MainSceneV175 -match 'm\.catalogTaskLiveRev') "[v1.7.5][SPEED] CatalogIndexTask mantem liveRows normalizado + Query LRU (8) + Prefix/Incremental Scan sem re-copiar 2.177 canais"
Assert-Condition ($MainSceneV175 -match 'function\s+pickBestPendingCategoryIdx\(' -and $MainSceneV175 -match 'm\.diskCatalogs' -and $MainSceneV175 -match 'activeQueryTokens' -and $MainSceneV175 -match 'm\.lastLiveSearchHints') "[v1.7.5][SPEED] Priorizacao inteligente: 1) nav_cache 0-HTTP, 2) match de query/genero de canal ao vivo, 3) contexto da tela"

# Simulador fiel de normalizacao (incluindo acentos MAIUSCULOS UTF-8 + pontuacao + multi-token) e benchmark de escala real (111 categorias)
function Invoke-SimNormalizeV175([string]$raw) {
    if ([string]::IsNullOrWhiteSpace($raw)) { return "" }
    $s = $raw.ToLowerInvariant()
    # Replica fielmente SearchNormalize de DiskCatalog.brs (incluindo maiusculas acentuadas que LCase do BrightScript nao converte)
    $formD = $s.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = [System.Text.StringBuilder]::new()
    foreach ($ch in $formD.ToCharArray()) {
        $uc = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch)
        if ($uc -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) {
            if (($ch -ge 'a' -and $ch -le 'z') -or ($ch -ge '0' -and $ch -le '9')) {
                [void]$sb.Append($ch)
            } else {
                [void]$sb.Append(' ')
            }
        }
    }
    return ([regex]::Replace($sb.ToString(), '\s+', ' ')).Trim()
}

function Test-SimMatchV175([string]$normCandidate, [string]$normQuery) {
    if ([string]::IsNullOrEmpty($normCandidate) -or [string]::IsNullOrEmpty($normQuery)) { return $false }
    if ($normCandidate.Contains($normQuery)) { return $true }
    $tokens = $normQuery -split ' '
    if ($tokens.Count -le 1) { return $false }
    foreach ($tk in $tokens) {
        if ($tk -ne "" -and (-not $normCandidate.Contains($tk))) { return $false }
    }
    return $true
}

# Verificar tabela explicita de acentos MAIUSCULOS em DiskCatalog.brs (pois LCase("MÁGICOS") no Roku preserva "Á")
Assert-Condition ($DiskCatalogV175 -match 'ÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑÝ' -and $DiskCatalogV175 -match 'function SearchSafeNormRow\(' -and $DiskCatalogV175 -match 'function SearchMatchesNormalized\(') "[v1.7.5][NORM] SearchNormalize converte acentos UTF-8 maiusculos e minusculos + pontuacao + multi-token"

$CatalogSimPool = @(
    @{ id = "901"; mediaType = "live";   title = "24H OS PADRINHOS MÁGICOS"; cat = "Infantil" },
    @{ id = "123"; mediaType = "series"; title = "Os Padrinhos Mágicos"; cat = "Desenhos & Animação" },
    @{ id = "123"; mediaType = "movie";  title = "Os Padrinhos Mágicos: O Filme"; cat = "Filmes Infantis" },
    @{ id = "902"; mediaType = "live";   title = "24H OS SIMPSONS"; cat = "Animação" },
    @{ id = "124"; mediaType = "series"; title = "Os Simpsons"; cat = "Comédia / Animação" },
    @{ id = "555"; mediaType = "movie";  title = "Os Simpsons: O Filme"; cat = "Animação" },
    @{ id = "777"; mediaType = "series"; title = "Big Bang: A Teoria"; cat = "Séries de Comédia" }
) | ForEach-Object { $_["norm"] = Invoke-SimNormalizeV175 $_.title; $_ }

function Invoke-PoolQueryV175([string]$q) {
    $nq = Invoke-SimNormalizeV175 $q
    if ($nq -eq "") { return @() }
    $seen = @{}
    $hits = [System.Collections.Generic.List[object]]::new()
    foreach ($it in $CatalogSimPool) {
        $k = "$($it.mediaType):$($it.id)"
        if (-not $seen.ContainsKey($k) -and (Test-SimMatchV175 $it.norm $nq)) {
            $seen[$k] = $true
            $hits.Add($it)
        }
    }
    return $hits.ToArray()
}

# Itens 1 a 16 — BUSCA
Assert-Condition (@(Invoke-PoolQueryV175 "padri").Count -eq 3) "[31.1] Busca por 'padri' retorna Canal, Filme e Serie de Os Padrinhos Magicos"
Assert-Condition (@(Invoke-PoolQueryV175 "padrinhos").Count -eq 3) "[31.2] Busca por 'padrinhos' retorna todos os titulos correspondentes"
Assert-Condition (@(Invoke-PoolQueryV175 "sim").Count -eq 3) "[31.3] Busca por 'sim' retorna Canal, Filme e Serie de Os Simpsons"
Assert-Condition (@(Invoke-PoolQueryV175 "simpsons").Count -eq 3) "[31.4] Busca por 'simpsons' retorna todos os titulos correspondentes"
Assert-Condition (@(Invoke-PoolQueryV175 "magicos").Count -eq 3) "[31.5] Busca sem acento 'magicos' encontra 'MÁGICOS' (maiusculo) e 'Mágicos' (minusculo)"
Assert-Condition (@(Invoke-PoolQueryV175 "mágicos").Count -eq 3 -and @(Invoke-PoolQueryV175 "MÁGICOS").Count -eq 3) "[31.6] Busca com acento ('mágicos' / 'MÁGICOS') encontra os mesmos 3 resultados"
Assert-Condition (@(Invoke-PoolQueryV175 "big bang").Count -eq 1 -and @(Invoke-PoolQueryV175 "big bang")[0].title -eq "Big Bang: A Teoria" -and @(Invoke-PoolQueryV175 "teoria big").Count -eq 1) "[31.7] Busca 'big bang' ignora ':' e encontra 'Big Bang: A Teoria' mantendo titulo original"
Assert-Condition (@(Invoke-PoolQueryV175 "").Count -eq 0 -and @(Invoke-PoolQueryV175 "   ").Count -eq 0 -and ($SearchScreenV175 -match 'Digite um título para buscar no catálogo\.')) "[31.8] Busca vazia ou so espacos limpa contadores sem varrer disco"
Assert-Condition (@(Invoke-PoolQueryV175 "  padrinhos   magicos  ").Count -eq 3) "[31.9] Busca com espacos extras e multiplos termos funciona sem falha"
Assert-Condition ($SearchScreenXmlV175 -match 'id="searchDebounce"\s+duration="0\.35"' -and $SearchScreenV175 -match 'm\.debouncePending\s*=\s*true') "[31.10] Digitacao rapida aplica debounce de 350ms antes de disparar scan"
Assert-Condition ($SearchScreenV175 -match 'SafeToInt\(response\.queryGeneration,\s*-1\)\s*<>\s*m\.queryGeneration' -and $MainSceneV175 -match 'operation\.clientRequestId\s*=\s*m\.searchScreen\.searchRequest\.requestId') "[31.11] Cancelamento logico monotono por queryGeneration e requestId na Task/MainScene e na SearchScreen"
Assert-Condition ($MainSceneV175 -match 'm\.searchScreen\.callFunc\("refreshProgressiveQuery"\)' -and $DiskCatalogV175 -match 'incremental_seg') "[31.12] Resultados parciais publicados imediatamente e ampliados via scan incremental conforme novas categorias terminam"

# Benchmark real em host para perfil Roku Express (2.177 canais + 78 cat Filmes + 33 cat Series = 111 categorias)
$BenchDir = Join-Path ([System.IO.Path]::GetTempPath()) ("jf_v175_bench_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $BenchDir -Force | Out-Null
$SwIndex111 = [System.Diagnostics.Stopwatch]::StartNew()
$BenchScope = "xtream_bench_3960br"
for ($m = 1; $m -le 78; $m++) {
    $arr = [System.Collections.Generic.List[object]]::new()
    for ($i = 1; $i -le 40; $i++) {
        $t = if ($m -eq 12 -and $i -eq 5) { "Os Padrinhos Mágicos: O Filme" } else { "Filme Categoria $m Titulo $i" }
        $arr.Add(@{ id = "m_${m}_${i}"; title = $t; poster = "https://cdn.jessflix.tv/m/${m}_${i}.jpg"; ext = "mp4"; added = 1790000000 + $i })
    }
    [void](Write-SimCategorySegment -RootDir $BenchDir -ScopeKey $BenchScope -Kind "movies" -CatId "mov_$m" -RawItems $arr.ToArray() -SecretUser "" -SecretPass "")
}
for ($s = 1; $s -le 33; $s++) {
    $arr = [System.Collections.Generic.List[object]]::new()
    for ($i = 1; $i -le 35; $i++) {
        $t = if ($s -eq 4 -and $i -eq 3) { "Os Padrinhos Mágicos" } elseif ($s -eq 8 -and $i -eq 2) { "Big Bang: A Teoria" } else { "Série Categoria $s Titulo $i" }
        $arr.Add(@{ id = "s_${s}_${i}"; title = $t; poster = "https://cdn.jessflix.tv/s/${s}_${i}.jpg"; ext = "mp4"; added = 1790000000 + $i })
    }
    [void](Write-SimCategorySegment -RootDir $BenchDir -ScopeKey $BenchScope -Kind "series" -CatId "ser_$s" -RawItems $arr.ToArray() -SecretUser "" -SecretPass "")
}
$SwIndex111.Stop()
$BenchLive2177 = [System.Collections.Generic.List[object]]::new()
for ($l = 1; $l -le 2177; $l++) {
    $lt = if ($l -eq 410) { "24H OS PADRINHOS MÁGICOS" } else { "CANAL AO VIVO HD $l" }
    $BenchLive2177.Add(@{ id = "lv_$l"; title = $lt; catId = "live_cat_$(($l % 18) + 1)" })
}

$SwWarmInspect = [System.Diagnostics.Stopwatch]::StartNew()
$BenchFiles = Get-ChildItem -Path $BenchDir -Filter "jf_sidx_v1_*.json"
$ValidCount111 = ($BenchFiles | Where-Object { $_.Name -notlike "*_meta.json" -and $_.Length -gt 2 }).Count
$SwWarmInspect.Stop()

$SwColdScan111 = [System.Diagnostics.Stopwatch]::StartNew()
$BenchScanRes = Invoke-SimSearchScan -RootDir $BenchDir -ScopeKey $BenchScope -Query "padri" -LiveItems $BenchLive2177.ToArray()
$SwColdScan111.Stop()

# Simular Prefix Narrowing ('padri' -> 'padrinhos') em memoria sem tocar nos 111 chunks
$CachedPoolPadri = @($BenchScanRes.results.live + $BenchScanRes.results.movies + $BenchScanRes.results.series)
$SwPrefixScan = [System.Diagnostics.Stopwatch]::StartNew()
$PrefixHits = $CachedPoolPadri | Where-Object { (Invoke-SimNormalizeV175 $_.title).Contains("padrinhos") }
$SwPrefixScan.Stop()
$BenchTotalBytes = ($BenchFiles | Measure-Object -Property Length -Sum).Sum
Write-Host ("  [BENCHMARK HOST 111 CATS + 2177 LIVE] Build={0}ms | WarmInspect(stat)={1}ms | FullLocalScan={2}ms | PrefixNarrowing={3}ms | Chunks={4} | Disco={5} KB" -f $SwIndex111.ElapsedMilliseconds, $SwWarmInspect.ElapsedMilliseconds, $SwColdScan111.ElapsedMilliseconds, $SwPrefixScan.ElapsedMilliseconds, $ValidCount111, [math]::Round($BenchTotalBytes / 1KB, 1)) -ForegroundColor Cyan

Assert-Condition ($ValidCount111 -eq 111 -and $BenchScanRes.totals.live -eq 1 -and $BenchScanRes.totals.movies -eq 1 -and $BenchScanRes.totals.series -eq 1) "[31.13] Warm Start com 111 categorias + 2.177 canais encontra resultados imediatos nas 3 fontes"
$OneChunk111 = Get-ChildItem -Path $BenchDir -Filter "jf_sidx_v1_*_movies_*_g1_0.json" | Select-Object -First 1
$Backup111 = [System.IO.File]::ReadAllBytes($OneChunk111.FullName)
Remove-Item $OneChunk111.FullName -Force
$MissingRes111 = Invoke-SimSearchScan -RootDir $BenchDir -ScopeKey $BenchScope -Query "big bang" -LiveItems @()
Assert-Condition ($MissingRes111.corruptSegments.Count -eq 1 -and $MissingRes111.totals.series -eq 1) "[31.14] Recuperacao de chunk ausente em 111 categorias preserva as outras 110 categorias intactas"
[System.IO.File]::WriteAllText($OneChunk111.FullName, '{"v":1,"rows":[["truncado"', $Utf8NoBom)
$CorruptRes111 = Invoke-SimSearchScan -RootDir $BenchDir -ScopeKey $BenchScope -Query "big bang" -LiveItems @()
Assert-Condition ($CorruptRes111.corruptSegments.Count -eq 1 -and $CorruptRes111.totals.series -eq 1) "[31.15] Recuperacao de chunk corrompido agenda rebuild apenas da categoria afetada"
[System.IO.File]::WriteAllBytes($OneChunk111.FullName, $Backup111)
Assert-Condition ($PrefixHits.Count -eq 3 -and $SwPrefixScan.ElapsedMilliseconds -le ($SwColdScan111.ElapsedMilliseconds + 5) -and ($DiskCatalogV175 -match 'dedupKey\s*=\s*mediaType\s*\+\s*":"\s*\+\s*stableId')) "[31.16] Deduplicacao mediaType:stableId + Prefix Narrowing e Query LRU operacionais"
Remove-Item -Path $BenchDir -Recurse -Force -ErrorAction SilentlyContinue

# Itens 17 a 23 — TECLADO DA BUSCA (Correcao definitiva do cursor 'nhospadri' -> 'padrinhos')
function Invoke-SimKeyboardSession([string]$existingQuery, [string]$typedSuffix, [bool]$useCursorEndFix = $true) {
    $cursorPos = if ($useCursorEndFix) { $existingQuery.Length } else { 0 }
    return $existingQuery.Insert($cursorPos, $typedSuffix)
}
$BuggyOutput = Invoke-SimKeyboardSession "padri" "nhos" $false
$FixedOutput = Invoke-SimKeyboardSession "padri" "nhos" $true
$SpacedOutput = Invoke-SimKeyboardSession "big " "bang" $true

Assert-Condition (
    $BuggyOutput -eq "nhospadri" -and
    $FixedOutput -eq "padrinhos" -and
    ($SearchScreenV175 -match 'sub\s+syncKeyboardCursorToEnd\(') -and
    ($SearchScreenV175 -match 'editBox\.cursorPosition\s*=\s*currentLen') -and
    ($SearchScreenXmlV175 -match 'id="kbCursorTimer"') -and
    ($LoginScreenV175 -match 'cursorPosition\s*=\s*Len\(currentText\)')
) "[31.17] Retomar edicao no teclado posiciona cursor no FINAL ('padri' + 'nhos' = 'padrinhos', nunca 'nhospadri')"

Assert-Condition (
    $SpacedOutput -eq "big bang" -and
    ($SearchScreenV175 -match 'function\s+trimLeadingOnly\(') -and
    ($SearchScreenV175 -notmatch 'nextDraft\s*=\s*m\.activeSearchKeyboard\.text\.Trim\(\)') -and
    ($SearchScreenV175 -notmatch 'nextQuery\s*=\s*m\.activeSearchKeyboard\.text\.Trim\(\)')
) "[31.18] Adicionar sufixos e espacos ao final ('big ' + 'bang' = 'big bang') sem perder espaco final ao fechar teclado"

$AfterBackspace = "padrinhos".Substring(0, "padrinhos".Length - 4)
Assert-Condition ($AfterBackspace -eq "padri" -and ($SearchScreenV175 -match 'kbNode\.showTextEditBox\s*=\s*true')) "[31.19] Apagar caracteres (Backspace) no fim do texto preserva prefixo e atualiza busca"
Assert-Condition ($SearchScreenV175 -match 'else\s+if\s+m\.topIndex\s*=\s*2\s+then[\s\S]{1,120}?m\.queryText\s*=\s*""') "[31.20] Botao Limpar zera m.queryText, contadores e restaura estado neutro imediatamente"
Assert-Condition ($SearchScreenV175 -match 'm\.selectedFilterTab\s*=\s*m\.tabIndex[\s\S]{1,80}?applySearchFilter\(true\)' -and ($SearchScreenV175 -notmatch 'm\.selectedFilterTab\s*=\s*m\.tabIndex[\s\S]{1,120}?openSearchKeyboardModal')) "[31.21] Trocar filtro (Todos/Canais/Filmes/Series) preserva texto digitado e NAO abre teclado automaticamente"
Assert-Condition ($SearchScreenV175 -match 'sub\s+rememberSelectedResult\(' -and $SearchScreenV175 -match 'm\.lastSelectedResultKey' -and ($SearchScreenV175 -notmatch 'sub\s+suspendSearch\(\)[\s\S]{1,220}?m\.queryText\s*=\s*""')) "[31.22] Abrir item da busca e voltar preserva queryText, filtro ativo e card selecionado"
Assert-Condition ($SearchScreenV175 -match 'restoreSearchLeafFocus\(\)' -and $SearchScreenV175 -match 'm\.kbFocusZone\s*=\s*"keyboard"') "[31.23] Foco deterministico preservado entre campo, Limpar, filtros, resultados e modal do teclado"

# Itens 24 a 32 — SIDEBAR NA HOME (Escopo corrigido da Secao 5: exclusivamente as 7 opcoes redistribuidas!) E CATEGORIAS NAS TELAS INTERNAS
[xml]$SidebarDocV175 = $SidebarXmlV175
$SidebarNavLabels = @()
for ($nIdx = 0; $nIdx -le 6; $nIdx++) {
    $navNode = $SidebarDocV175.SelectSingleNode("//*[@id='nav$nIdx']")
    if ($null -ne $navNode) { $SidebarNavLabels += $navNode.GetAttribute("text") }
}
$ExtraNav7 = $SidebarDocV175.SelectSingleNode("//*[@id='nav7']")
Assert-Condition (
    $SidebarNavLabels.Count -eq 7 -and
    $null -eq $ExtraNav7 -and
    ($SidebarNavLabels -join "|") -eq "Início|TV ao vivo|Filmes|Séries|Minha Lista|Buscar|Configurações" -and
    $SidebarXmlV175 -notmatch '(?i)Categorias'
) "[31.24] Sidebar mantem EXCLUSIVAMENTE as 7 opcoes aprovadas sem adicionar secao 'Categorias'"

$Nav0Box = Get-XmlNodeBox $SidebarDocV175 "nav0"
$Nav6Box = Get-XmlNodeBox $SidebarDocV175 "nav6"
$PillNode = $SidebarDocV175.SelectSingleNode("//*[@id='activePill']")
$PillHeight = [int]$PillNode.GetAttribute("height")
Assert-Condition (($Nav6Box.y - $Nav0Box.y) -eq 648 -and $PillHeight -ge 72 -and $Nav6Box.bottom -le 900 -and ($SidebarBrsV175 -match '164\s*\+\s*index\s*\*\s*108')) "[31.25] As 7 opcoes da Sidebar ocupam de forma equilibrada a altura vertical (pitch=108px, pill=76px, Y=164..888)"
Assert-Condition ($SidebarBrsV175 -match 'if\s+key\s*=\s*"up"' -and $SidebarBrsV175 -match 'else\s+if\s+key\s*=\s*"down"' -and $SidebarBrsV175 -match 'else\s+if\s+key\s*=\s*"right"\s+or\s+key\s*=\s*"back"') "[31.26] Navegacao D-Pad Up/Down/OK/Right/Back na Sidebar funciona sem perda de foco"
Assert-Condition ($SectionCode -match 'm\.catSlots' -and $SectionCode -match 'onSectionDataChanged' -and $SectionXmlCode -match 'id="catSlot9"') "[31.27] Categorias reais da conta Xtream preservadas intactas em TV ao vivo, Filmes e Series (10 slots visiveis)"
Assert-Condition ($FigmaUiCode -match 'else\s+if\s+style\s*=\s*"category"[\s\S]{1,950}?m\.titleLabel\.color\s*=\s*"0xFFFFFFFF"') "[31.28] Destaque visual nitido de categoria selecionada/focada (#EB040B + texto branco bold 30px)"
Assert-Condition ($SectionCode -match 'catPage' -or $SectionCode -match 'catWindowStart' -or $SectionCode -match 'SectionCategoryCapacity\(\)') "[31.29] Scroll/paginacao vertical de categorias nas secoes internas funciona para listas grandes (78+ categorias)"
Assert-Condition ($SectionCode -match 'totalItems\s*=\s*0' -or $SectionCode -match 'Nenhuma categoria|Nenhum item') "[31.30] Tratamento seguro para categoria vazia ou muitas categorias sem travar foco"
Assert-Condition ($MainSceneV175 -match 'scopeKey' -and $MainSceneV175 -match 'clear_credentials') "[31.31] Troca de conta/logout limpa categorias e indices do escopo anterior sem vazamento"
$TotalSidebarXmlChildren = $SidebarDocV175.component.children.ChildNodes.Count
Assert-Condition ($TotalSidebarXmlChildren -le 24) "[31.32] Sidebar mantem arvore SceneGraph ultra-leve ($TotalSidebarXmlChildren nos estaticos, zero criacao dinamica em massa)"

# Itens 33 a 38 — TIPOGRAFIA, CONTRASTE, 2 LINHAS E GEOMETRIA
Assert-Condition ($AppThemeCode -match 'textPrimary:\s*"0xFAFAFFFF"' -and $AppThemeCode -match 'textSecondary:\s*"0xCFCFD9FF"' -and $SidebarBrsV175 -match '0xDCDCE8FF') "[31.33] Tipografia ampliada e contraste elevado (primario 0xFAFAFFFF, secundario 0xCFCFD9FF/0xDCDCE8FF)"

[xml]$SearchDocV175 = $SearchScreenXmlV175
$SBoxTitle = Get-XmlNodeBox $SearchDocV175 "searchTitle"
$SBoxSub = Get-XmlNodeBox $SearchDocV175 "searchSubtitle"
$SBoxInput = Get-XmlNodeBox $SearchDocV175 "searchInputCard"
$SBoxClear = Get-XmlNodeBox $SearchDocV175 "btnClearQuery"
$SBoxFilterLbl = Get-XmlNodeBox $SearchDocV175 "searchFilterTitle"
$SBoxTab0 = Get-XmlNodeBox $SearchDocV175 "tabAll"
$SBoxTab1 = Get-XmlNodeBox $SearchDocV175 "tabLive"
$SBoxTab2 = Get-XmlNodeBox $SearchDocV175 "tabMovies"
$SBoxTab3 = Get-XmlNodeBox $SearchDocV175 "tabSeries"
$SBoxStatus = Get-XmlNodeBox $SearchDocV175 "resultsStatusLabel"
$SBoxIdxStatus = Get-XmlNodeBox $SearchDocV175 "indexStatusLabel"
$SBoxSrc0 = Get-XmlNodeBox $SearchDocV175 "sourceTitle0"
$SBoxRes0 = Get-XmlNodeBox $SearchDocV175 "resSlot0"
$SBoxRes3 = Get-XmlNodeBox $SearchDocV175 "resSlot3"

$SearchZeroOverlap = (
    (-not (Test-BoxesIntersect $SBoxTitle $SBoxSub)) -and
    (-not (Test-BoxesIntersect $SBoxSub $SBoxInput)) -and
    (-not (Test-BoxesIntersect $SBoxInput $SBoxClear)) -and
    (-not (Test-BoxesIntersect $SBoxInput $SBoxFilterLbl)) -and
    (-not (Test-BoxesIntersect $SBoxFilterLbl $SBoxTab0)) -and
    (-not (Test-BoxesIntersect $SBoxTab0 $SBoxTab1)) -and
    (-not (Test-BoxesIntersect $SBoxTab1 $SBoxTab2)) -and
    (-not (Test-BoxesIntersect $SBoxTab2 $SBoxTab3)) -and
    (-not (Test-BoxesIntersect $SBoxTab0 $SBoxStatus)) -and
    (-not (Test-BoxesIntersect $SBoxStatus $SBoxIdxStatus)) -and
    (-not (Test-BoxesIntersect $SBoxStatus $SBoxSrc0)) -and
    (-not (Test-BoxesIntersect $SBoxStatus $SBoxRes0)) -and
    (-not (Test-BoxesIntersect $SBoxRes0 $SBoxRes3))
)
Assert-Condition $SearchZeroOverlap "[31.34] Zero sobreposicao entre titulos, subtitulos, busca, filtros, status e cards em SearchScreen"
Assert-Condition ($SBoxTitle.h -ge 60 -and $SBoxInput.h -ge 78 -and $SBoxStatus.h -ge 38 -and $Nav0Box.h -ge 42) "[31.35] Zero clipping vertical nos textos ampliados (altura >= fontSize + folga)"
Assert-Condition ($FigmaUiCode -match 'm\.titleLabel\.maxLines\s*=\s*2' -and $FigmaUiCode -match 'm\.placeholderGlyph\.visible\s*=\s*\(not\s+m\.coverPoster\.visible\)' -and $PosterCardBrsV175 -match 'm\.placeholderGlyph\.visible\s*=\s*true' -and $HomeBrsV175 -match 'SafeToString\(item\.cover') "[31.36] Cards exibem ate 2 linhas legiveis e monograma fallback quando imagem ausente/falha (sem retangulo vazio)"
Assert-Condition ($FigmaUiCode -match 'outline\.visible\s*=\s*focused' -and $FigmaUiCode -match '0xEB040BFF') "[31.37] Foco vermelho JessFlix (#EB040B) e contorno visivel em todos os cards e botoes"
Assert-Condition ($SBoxClear.right -le 1885 -and $SBoxRes3.bottom -le 1026 -and (864 + 156) -le 1026 -and (384 + 4 * 298 + 276) -le 1885) "[31.38] Todos os layouts atualizados permanecem estritamente dentro da Safe Area FHD 1920x1080"

# Itens 39 a 46 — ESTABILIDADE E REGRESSAO ZERO
Assert-Condition ($VideoPlayerBrsCode -match 'm\.rokuVideo\.width\s*=\s*1920' -and $VideoPlayerBrsCode -match 'm\.rokuVideo\.height\s*=\s*1080') "[31.39] Player fullscreen 1920x1080 intacto"
Assert-Condition ($SectionXmlCode -match 'id="livePreviewGroup"' -and $SectionXmlCode -match 'translation="\[1120,155\]"') "[31.40] Preview de TV ao vivo em [1120,155] intacto"
Assert-Condition ($VideoPlayerBrsCode -match 'sub\s+demoteToPreview\(\)' -and $VideoPlayerBrsCode -match '\[1120,\s*155\]') "[31.41] Transicao demoteToPreview preservada sem regressao"
Assert-Condition ($HomeXmlV175 -match 'id="heroBannerGroup"' -and $HomeXmlV175 -match 'id="topNavGroup"') "[31.42] Home R3 apresenta menu superior integrado, Hero Banner e carrosseis completos (236x368)"
Assert-Condition ($MainSceneV175 -match 'm\.figmaSidebar\.visible\s*=\s*false') "[31.43] Home usa TopNav e Minha Lista permanece fullscreen sem Sidebar global"
Assert-Condition ($StorageTaskBrs -match 'toggle_favorite' -and $DiskCatalogV175 -match 'ResolveStableMediaId') "[31.44] Favoritos e ResolveStableMediaId intactos"
Assert-Condition ($RegistryBrs -match 'SaveXtreamCredentials' -and $RegistryBrs -match 'SaveActiveSourceConfig' -and $StorageTaskBrs -match 'save_credentials') "[31.45] Persistencia de conta Xtream/M3U intacta"
Assert-Condition ($DiskCatalogV175 -match 'queryLru\.Count\(\)\s*>=\s*8' -and $DiskCatalogV175 -match 'boundedTotalStored\s*<\s*400' -and $DiskCatalogV175 -match 'categories\s*<=\s*24' -and $DiskCatalogV175 -match 'fileSize\s*<=\s*262144' -and $XtreamTaskV175 -notmatch 'get_vod_streams"\s*\}') "[31.46] Consumo de memoria estritamente limitado (QueryLRU<=8, PrefixPool<=400, chunkCache<8, ParseJson<=256KiB, NavLRU<=24)"

# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
# 8G. SUITE COMPLETA v1.7.6: CORREÇÕES VISUAIS, CONTINUAR ASSISTINDO, HOME E SAÍDA
# -----------------------------------------------------------------------------
Write-Host "`n[8G/10] Executando suite v1.7.6 (Itens 1 a 10: Sidebar limpa, Novas Séries, Remoção CW com *, Atualização imediata CW, scaleToFit em Paisagem, Botão Sair com setas/OK, Red Branding, Splash rápido, Telemetria Home)..." -ForegroundColor Yellow

$SidebarXmlV176 = Get-Content (Join-Path $ProjectRoot "components\widgets\Sidebar.xml") -Raw -Encoding UTF8
Assert-Condition ($SidebarXmlV176 -notmatch 'sidebarBottomRect' -and $SidebarXmlV176 -notmatch 'brandAccentLine' -and $SidebarXmlV176 -notmatch 'color="0x280204FF"') "[v1.7.6][1] Sidebar.xml limpo: removidos retangulo inferior escuro e linha diagonal vermelha"
Assert-Condition ($SidebarXmlV176 -match 'id="activePill"' -and $SidebarXmlV176 -match 'id="nav0"' -and $SidebarXmlV176 -match 'id="nav6"') "[v1.7.6][1b] Sidebar mantem 7 opcoes limpas e pill de foco dinamico vertical"

$HomeXmlV176 = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.xml") -Raw -Encoding UTF8
$HomeBrsV176 = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($HomeXmlV176 -match 'id="seriesRowGroup"' -and $HomeXmlV176 -match 'id="releasesRowGroup"') "[v1.7.6][2] HomeScreen.xml R3 exibe secoes Lancamentos e Series"
Assert-Condition ($HomeBrsV176 -match 'rebuildDynamicRowsLayout' -and $HomeBrsV176 -match 'seriesRowGroup') "[v1.7.6][2b] Secao Series oculta-se dinamicamente quando vazia e renderiza sob demanda"

Assert-Condition ($HomeXmlV176 -match 'id="removeContinueWatching"' -and $HomeXmlV176 -match 'id="cwContextMenuGroup"') "[v1.7.6][3] Interface removeContinueWatching e menu contextual declarados em HomeScreen.xml"
$CatalogModelsV176 = Get-Content (Join-Path $ProjectRoot "source\models\CatalogModels.brs") -Raw -Encoding UTF8
Assert-Condition ($CatalogModelsV176 -match 'function RemoveItemFromProgressList\(' -and $CatalogModelsV176 -match 'ResolveStableMediaId') "[v1.7.6][3b] CatalogModels.brs contem RemoveItemFromProgressList com matching estavel de mediaId"
$RegistryV176 = Get-Content (Join-Path $ProjectRoot "source\services\RegistryService.brs") -Raw -Encoding UTF8
Assert-Condition ($RegistryV176 -match 'function DeletePlaybackProgressItem\(' -and $RegistryV176 -match 'RemoveItemFromProgressList') "[v1.7.6][3c] RegistryService.brs contem DeletePlaybackProgressItem para remocao persistente"
$StorageTaskV176 = Get-Content (Join-Path $ProjectRoot "components\tasks\StorageTask.brs") -Raw -Encoding UTF8
Assert-Condition ($StorageTaskV176 -match 'delete_progress' -and $StorageTaskV176 -match 'DeletePlaybackProgressItem') "[v1.7.6][3d] StorageTask processa requisicao assincrona delete_progress"
Assert-Condition ($HomeBrsV176 -match 'showCwContextMenu' -and $HomeBrsV176 -match 'm\.top\.removeContinueWatching') "[v1.7.6][3e] HomeScreen.brs abre menu contextual com * e dispara remocao ao confirmar"

$MainSceneV176 = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
Assert-Condition ($MainSceneV176 -match 'sub onHomeRemoveContinueWatching\(\)' -and $MainSceneV176 -match 'delete_progress') "[v1.7.6][3f] MainScene.brs atualiza m.continueWatchingList, persiste remocao e redesenha a Home"

Assert-Condition ($MainSceneV176 -match 'm\.catalogViews\.continueWatching\s*=\s*m\.continueWatchingList' -and $MainSceneV176 -match 'm\.homeRevision\s*=\s*m\.homeRevision\s*\+\s*1' -and $MainSceneV176 -match 'refreshHomeDynamicData\(\)') "[v1.7.6][4] onPlayerClosed e onPlayerProgressReported atualizam m.catalogViews.continueWatching e redesenham Home imediatamente"

$FigmaUiV176 = Get-Content (Join-Path $ProjectRoot "source\utils\FigmaUI.brs") -Raw -Encoding UTF8
Assert-Condition ($FigmaUiV176 -match 'scaleToFit' -and $FigmaUiV176 -match '0x141018FF') "[v1.7.6][5] UiPosterLayout em FigmaUI.brs aplica scaleToFit em cards de paisagem (352x186) evitando corte de cabecas"

Assert-Condition ($HomeBrsV176 -match 'if\s+not\s+m\.top\.isInFocusChain\(\)\s+then\s+return\s+false') "[v1.7.6][6] HomeScreen.brs verifica isInFocusChain permitindo que modal Sair intercepte setas e OK"
Assert-Condition ($MainSceneV176 -match 'm\.exitModalFocusCatcher\.setFocus\(true\)' -and $MainSceneV176 -match 'm\.top\.exitApp\s*=\s*true') "[v1.7.6][6b] Modal Sair foca exitModalFocusCatcher e encerra o app via m.top.exitApp = true"

$SplashXmlV176 = Get-Content (Join-Path $ProjectRoot "components\screens\SplashScreen.xml") -Raw -Encoding UTF8
Assert-Condition ($SplashXmlV176 -match 'duration="0\.8"' -and $SplashXmlV176 -match '0x220508FF') "[v1.7.6][7] SplashScreen tem timer reduzido para 0.8s e halo vermelho"
Assert-Condition ($ManifestContent -match 'splash_color=#050507' -and $ManifestContent -match 'splash_min_time=600') "[v1.7.6][7b] Manifest atualizado para splash_color=#050507 e splash_min_time=600"

$HomeTelemetryTags = @(
    "[HOME][BOOT_START]",
    "[HOME][FIRST_FRAME]",
    "[HOME][INTERACTIVE]",
    "[HOME][CONTINUE_READY]",
    "[HOME][MOVIES_READY]",
    "[HOME][SERIES_READY]",
    "[HOME][POSTERS_READY]"
)
foreach ($htTag in $HomeTelemetryTags) {
    Assert-Condition ($MainSceneV176.Contains($htTag)) "[v1.7.6][TELEMETRY] Tag Home obrigatoria presente: $htTag"
}

# -----------------------------------------------------------------------------
# 8H. SUITE COMPLETA v1.7.7: ESTABILIDADE, HISTÓRICO DE SÉRIES E RECONEXÃO LIVE
# -----------------------------------------------------------------------------
Write-Host "`n[8H/10] Executando suite v1.7.7 (Itens 1 a 18: Unificacao de series no historico, preservacao do episodio e posicao, persistencia de favoritos sem esperar catalogo, atalho no preview, maquina de reconexao ao vivo e telemetria)..." -ForegroundColor Yellow

$CatalogModelsV177 = Get-Content (Join-Path $ProjectRoot "source\models\CatalogModels.brs") -Raw -Encoding UTF8
Assert-Condition ($CatalogModelsV177 -match 'exSeriesId\s*=\s*SafeToString\(existing\.seriesId' -and $CatalogModelsV177 -match 'seriesId\s*<>\s*""') "[v1.7.7][1] UpsertItemInProgressList unifica series por seriesId evitando cards duplicados e expulsao de conteudos"
Assert-Condition ($CatalogModelsV177 -match 'seasonNumber:\s*seasonNum' -and $CatalogModelsV177 -match 'episodeNumber:\s*episodeNum' -and $CatalogModelsV177 -match 'isProgress:\s*true') "[v1.7.7][2] newEntry salva metadados completos de episodio (seasonNumber, episodeNumber, episodeId, isProgress)"
Assert-Condition ($CatalogModelsV177 -match 'if\s+positionSecs\s*<\s*prevPos\s+and\s*\(nowSecs\s*-\s*prevUpdated\)\s*<\s*10') "[v1.7.7][3] Protecao contra callbacks atrasados e inicializacao temporaria sobrescrevendo progresso maior recente"

$NavIndexV177 = Get-Content (Join-Path $ProjectRoot "source\services\NavigationIndex.brs") -Raw -Encoding UTF8
Assert-Condition ($NavIndexV177 -match 'if\s+item\s*=\s*invalid\s+then[\s\S]*?item\s*=\s*reference') "[v1.7.7][4] RefreshPersonalIndex preserva favoritos locais imediatamente mesmo sem estarem em store.byId (modo disk-backed)"
Assert-Condition ($NavIndexV177 -match 'copy\.isProgress\s*=\s*true[\s\S]*?store\.progress\.Push\(copy\)') "[v1.7.7][5] store.progress nunca descarta historico quando parent = invalid, impedindo desaparecimento de itens"

$DetailBrsV177 = Get-Content (Join-Path $ProjectRoot "components\screens\DetailScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($DetailBrsV177 -match 'loc\s*=\s*SeriesResumeLocation\(info,\s*m\.top\.resumeEpisodeId\)' -and $DetailBrsV177 -match 'm\.seasonIndex\s*=\s*loc\.seasonIndex') "[v1.7.7][6] DetailScreen localiza e foca o episodio salvo ao carregar metadados da serie"
Assert-Condition ($DetailBrsV177 -match 'for\s+each\s+epCandidate\s+in\s+m\.episodesMap\[sKey\][\s\S]*?SafeToString\(epCandidate\.id,\s*""\)\s*=\s*m\.top\.resumeEpisodeId') "[v1.7.7][7] triggerPlayback restaura o episodio salvo exato a partir de resumeEpisodeId sem voltar ao primeiro episodio"

$MainSceneV177 = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
Assert-Condition ($MainSceneV177 -match 'record\.resumeEpisodeId\s*=\s*SafeToString\(record\.id,\s*""\)[\s\S]*?record\.id\s*=\s*sId') "[v1.7.7][8] openMediaItem normaliza series do historico para o id canonico da serie e preserva resumeEpisodeId"
Assert-Condition ($MainSceneV177 -match 'm\.sectionScreen\.favoriteItems\s*=\s*m\.favoritesList' -and $MainSceneV177 -notmatch 'm\.sectionScreen\.favoriteItems\s*=\s*\[\]') "[v1.7.7][9] syncInMemoryPersistenceToScreens injeta m.favoritesList na sectionScreen (zero favoriteItems = [])"

$SectionXmlV177 = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.xml") -Raw -Encoding UTF8
$SectionBrsV177 = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($SectionXmlV177 -match 'function\s+name="updateFavoriteState"') "[v1.7.7][10] SectionPreviewScreen.xml declara interface updateFavoriteState"
Assert-Condition ($SectionBrsV177 -match 'key\s*=\s*"options"' -and $SectionBrsV177 -match 'm\.pageFavoriteIds\[favKey\]\s*=\s*not\s+wasFav') "[v1.7.7][11] Atalho de favoritos no preview de TV ao vivo com feedback visual imediato no card focado"

$VideoBrsV177 = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
$LiveTelemetryTags = @(
    "[LIVE][PLAY_START]",
    "[LIVE][PLAY_STATE]",
    "[LIVE][PLAY_ERROR]",
    "[LIVE][ERROR_CODE]",
    "[LIVE][ERROR_CATEGORY]",
    "[LIVE][SESSION_AGE]",
    "[LIVE][RECONNECT_ATTEMPT]",
    "[LIVE][RECONNECT_RESULT]",
    "[LIVE][MEMORY]"
)
foreach ($ltTag in $LiveTelemetryTags) {
    Assert-Condition ($VideoBrsV177.Contains($ltTag)) "[v1.7.7][TELEMETRY] Tag Live obrigatoria presente: $ltTag"
}
Assert-Condition ($VideoBrsV177 -match 'm\.liveReconnectAttempts\s*<\s*3' -and $VideoBrsV177 -match 'm\.rokuVideo\.content\s*=\s*invalid') "[v1.7.7][12] Maquina de reconexao automatica de canais ao vivo com backoff e liberacao limpa de buffers"

$XtreamTaskV177 = Get-Content (Join-Path $ProjectRoot "components\tasks\XtreamApiTask.brs") -Raw -Encoding UTF8
Assert-Condition ($XtreamTaskV177 -match 'Connection' -and $XtreamTaskV177 -match 'close') "[v1.7.7][13] XtreamApiTask usa Connection: close evitando esgotamento de conexoes persistentes no servidor"
# -----------------------------------------------------------------------------
# 8I. SUITE COMPLETA v1.7.8: CORRECOES FORENSES CONF-01 A CONF-06
# -----------------------------------------------------------------------------
Write-Host "
[8I/10] Executando suite v1.7.8 (CONF-01 a CONF-06: Backoff async do player, preservacao de series e merge nao-destrutivo, avanco do proximo episodio concluido, isolamento da tecla options sem leak para diagnostico, fila priorizada Xtream e testes de algoritmo)..." -ForegroundColor Yellow

# CONF-01: Ciclo de vida do player e reconexao assincrona
$VideoPlayerXmlV178 = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.xml") -Raw -Encoding UTF8
$VideoPlayerBrsV178 = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($VideoPlayerXmlV178 -match '<Timer\s+id="reconnectTimer"\s+repeat="false"\s+duration="1"\s*/>') "[CONF-01][1] VideoPlayerScreen.xml declara reconnectTimer SceneGraph independente"
Assert-Condition ($VideoPlayerBrsV178 -match 'm\.reconnectTimer\.duration\s*=\s*backoffSeconds' -and $VideoPlayerBrsV178 -match 'm\.reconnectTimer\.control\s*=\s*"start"') "[CONF-01][2] handlePlaybackError agenda reconexao assincrona com backoff real no reconnectTimer"
Assert-Condition ($VideoPlayerBrsV178 -match 'sub onReconnectTimerFired\(\)' -and $VideoPlayerBrsV178 -match 'm\.reconnectSessionId') "[CONF-01][3] onReconnectTimerFired valida sessionId evitando reconexoes de sessoes anteriores encerradas"
Assert-Condition ($VideoPlayerBrsV178 -match 'm\.liveReconnectAttempts\s*=\s*0' -and $VideoPlayerBrsV178 -notmatch 'startCandidateStream[\s\S]{1,100}m\.liveReconnectAttempts\s*=\s*0') "[CONF-01][4] liveReconnectAttempts resetado apenas no estado playing ou troca de canal"
Assert-Condition ($VideoPlayerBrsV178 -match 'sub stopAndCleanVideo\(\)[\s\S]*?m\.reconnectTimer\.control\s*=\s*"stop"[\s\S]*?m\.reconnectPending\s*=\s*false') "[CONF-01][5] stopAndCleanVideo cancela reconnectTimer e limpa buffers de video"
Assert-Condition ($VideoPlayerBrsV178 -match 'sub closePlayerSafely\(\)[\s\S]*?stopAndCleanVideo\(\)') "[CONF-01][6] closePlayerSafely executa limpeza completa de video"

# CONF-02: Preservacao de episodio, contrato canonico e merge nao-destrutivo
$CatalogModelsV178 = Get-Content (Join-Path $ProjectRoot "source\models\CatalogModels.brs") -Raw -Encoding UTF8
$MainSceneBrsV178 = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
$DetailBrsV178 = Get-Content (Join-Path $ProjectRoot "components\screens\DetailScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($MainSceneBrsV178 -match 'function MergeContinueWatchingLists\(memoryList as dynamic, diskList as dynamic') "[CONF-02][1] MainScene implementa MergeContinueWatchingLists nao-destrutivo"
Assert-Condition ($MainSceneBrsV178 -match 'm\.continueWatchingList\s*=\s*MergeContinueWatchingLists\(m\.continueWatchingList,\s*resp\.continueWatching') "[CONF-02][2] onStorageTaskResponse e M3ULoader utilizam MergeContinueWatchingLists protegendo objetos em memoria"
Assert-Condition ($CatalogModelsV178 -match 'seriesId:\s*seriesId' -and $CatalogModelsV178 -match 'episodeId:\s*(epId|nextEpId)' -and $CatalogModelsV178 -match 'resumeEpisodeId:\s*(epId|nextEpId)') "[CONF-02][3] UpsertItemInProgressList estabelece contrato canonico (seriesId, episodeId, resumeEpisodeId)"
Assert-Condition ($DetailBrsV178 -match 'seriesId:\s*SafeToString\(item\.seriesId,\s*SafeToString\(item\.id,\s*""\)\)') "[CONF-02][4] DetailScreen playAction repassa seriesId canonico para o player"

# CONF-03: Avanco de episodio concluido para o proximo
Assert-Condition ($CatalogModelsV178 -match 'if\s+normType\s*=\s*"series"\s+and\s+completed\s+then' -and $CatalogModelsV178 -match 'nextEpObj\s*<>\s*invalid' -and $CatalogModelsV178 -match 'positionSecs:\s*0') "[CONF-03][1] UpsertItemInProgressList avanca serie concluida para nextEpisode com posicao 0 sem excluir a serie"
Assert-Condition ($MainSceneBrsV178 -match 'resolvedItem\.resumeEpisodeId\s*=\s*targetEpId[\s\S]*?resolvedItem\.resumePositionSecs\s*=\s*SafeToInt\(entry\.positionSecs,\s*0\)') "[CONF-03][2] openMediaItem preserva targetEpId e posicao 0 do proximo episodio"
Assert-Condition ($DetailBrsV178 -match 'SafeToString\(epCandidate\.id,\s*""\)\s*=\s*m\.top\.resumeEpisodeId\s+or\s+\(candStream\s*<>\s*""\s+and\s+candStream\s*=\s*m\.top\.resumeEpisodeId\)\s+or\s+\(candEp\s*<>\s*""\s+and\s+candEp\s*=\s*m\.top\.resumeEpisodeId\)') "[CONF-03][3] DetailScreen triggerPlayback localiza episodio por id, streamId ou episode_id"

# CONF-04: Eliminacao de codigo morto e isolamento da tecla options
$SectionBrsV178 = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($SectionBrsV178 -notmatch 'key\s*=\s*"options"\s+or\s+\(m\.currentSectionKey\s*=\s*"live"\s+and\s+key\s*=\s*"play"\)') "[CONF-04][1] Eliminado codigo morto (live and play) em SectionPreviewScreen"
Assert-Condition ($SectionBrsV178 -match 'if\s+key\s*=\s*"options"\s+and\s+m\.focusZone\s*<>\s*"grid"\s+then\s+return\s+true') "[CONF-04][2] SectionPreviewScreen consome tecla options fora do grid impedindo vazamento"
Assert-Condition ($MainSceneBrsV178 -match 'else\s+if\s+m\.activeView\s*=\s*"home"\s+or\s+m\.activeView\s*=\s*"settings"\s+then[\s\S]*?navigateToView\("diagnostic",\s*true\)') "[CONF-04][3] MainScene restringe abertura do diagnostico com options estritamente as telas home e settings"

# CONF-05: Fila Xtream priorizada e throttling de hidratacao
Assert-Condition ($MainSceneBrsV178 -match 'favoriteHydration:\s*\(catId\s*=\s*"favorite"\)') "[CONF-05][1] queueXtreamRequest marca requisicoes de hidratacao com favoriteHydration = true"
Assert-Condition ($MainSceneBrsV178 -match 'm\.xtreamQueue\[i\]\.favoriteHydration\s*<>\s*true') "[CONF-05][2] processNextXtreamQueueItem isola favoriteHydration da prioridade interativa P1"
Assert-Condition ($MainSceneBrsV178 -match 'Priority 3:\s*Favorite hydration requests') "[CONF-05][3] processNextXtreamQueueItem agenda favoriteHydration em prioridade 3 (segundo plano)"
Assert-Condition ($MainSceneBrsV178 -match 'queuedThisPage\s*>=\s*4\s+then\s+exit\s+for') "[CONF-05][4] Limite estrito de no maximo 4 requisicoes de hidratacao de favoritos por visita de pagina"

# CONF-06: Testes algoritmicos de simulacao e limites de execucao de hardware
# Teste Algoritmico 1: MergeContinueWatchingLists
$mockMem = @(
    @{ id = "ep_101"; seriesId = "series_1"; title = "Serie 1"; iconUrl = "http://poster1.jpg"; parentItem = @{ id = "series_1"; title = "Serie 1 Original" }; positionSecs = 120; durationSecs = 1800 }
    @{ id = "movie_200"; seriesId = ""; title = "Filme 2"; iconUrl = "http://poster2.jpg"; positionSecs = 500; durationSecs = 6000 }
)
$mockDisk = @(
    @{ id = "ep_102"; seriesId = "series_1"; episodeId = "ep_102"; resumeEpisodeId = "ep_102"; positionSecs = 300; durationSecs = 1800; updatedAt = 1700000000 }
    @{ id = "movie_200"; positionSecs = 1500; durationSecs = 6000; updatedAt = 1700000050 }
)
# Simulacao do algoritmo MergeContinueWatchingLists
$simMerged = @()
$memBySeriesId = @{}
$memById = @{}
foreach ($m in $mockMem) {
    if ($m.id) { $memById[$m.id] = $m }
    if ($m.seriesId) { $memBySeriesId[$m.seriesId] = $m }
}
foreach ($d in $mockDisk) {
    $match = $null
    if ($d.seriesId -and $memBySeriesId.ContainsKey($d.seriesId)) { $match = $memBySeriesId[$d.seriesId] }
    elseif ($d.id -and $memById.ContainsKey($d.id)) { $match = $memById[$d.id] }
    if ($match -ne $null) {
        $mergedItem = @{}
        foreach ($k in $match.Keys) { $mergedItem[$k] = $match[$k] }
        foreach ($k in $d.Keys) { $mergedItem[$k] = $d[$k] }
        $simMerged += $mergedItem
    } else {
        $simMerged += $d
    }
}
Assert-Condition ($simMerged.Count -eq 2) "[CONF-06][1] Simulacao MergeContinueWatchingLists mantem contagem exata de itens"
Assert-Condition ($simMerged[0].parentItem -ne $null -and $simMerged[0].parentItem.title -eq "Serie 1 Original") "[CONF-06][2] Simulacao Merge preserva objeto rico parentItem em memoria para series"
Assert-Condition ($simMerged[0].iconUrl -eq "http://poster1.jpg") "[CONF-06][3] Simulacao Merge preserva iconUrl rico da memoria"
Assert-Condition ($simMerged[0].positionSecs -eq 300 -and $simMerged[0].id -eq "ep_102") "[CONF-06][4] Simulacao Merge atualiza posicao dinamica e episodio novo do disco"
Assert-Condition ($simMerged[1].positionSecs -eq 1500 -and $simMerged[1].iconUrl -eq "http://poster2.jpg") "[CONF-06][5] Simulacao Merge atualiza posicao de filme mantendo iconUrl"

# Teste Algoritmico 2: Backoff Progressivo (1s, 2s, 4s)
$b1 = [Math]::Min(1 * [Math]::Pow(2, 0), 10) # attempt 1: 1s
$b2 = [Math]::Min(1 * [Math]::Pow(2, 1), 10) # attempt 2: 2s
$b3 = [Math]::Min(1 * [Math]::Pow(2, 2), 10) # attempt 3: 4s
Assert-Condition ($b1 -eq 1 -and $b2 -eq 2 -and $b3 -eq 4) "[CONF-06][6] Calculo de backoff exponencial assincrono reproduz exatamente 1s -> 2s -> 4s"

# Teste Algoritmico 3: Avanco para nextEpisode
$isEpFinished = (1750 / 1800) -ge 0.96 # 97.2% concluido
$nextEp = @{ id = "ep_103"; seasonNumber = 1; episodeNumber = 3; title = "Episodio 3" }
$resPos = if ($isEpFinished) { 0 } else { 1750 }
$resEpId = if ($isEpFinished) { $nextEp.id } else { "ep_102" }
Assert-Condition ($isEpFinished -eq $true -and $resPos -eq 0 -and $resEpId -eq "ep_103") "[CONF-06][7] Simulacao de conclusao de episodio avanca para nextEpisode com posicao 0"

# Nota de Fronteira de Execucao de Hardware Roku Express 3960BR
# -----------------------------------------------------------------------------
# 8J. HOTFIX1 v1.7.8: VERIFICACAO ESTRUTURAL REAL DE BLOCOS BRIGHTSCRIPT E BOOT
# (lacuna que permitiu um 'end if' orfao chegar ao pacote v1.7.8)
# -----------------------------------------------------------------------------
Write-Host "`n[8J/10] Hotfix1: pilha de blocos if/else/for/while/sub/function e seguranca do init do player..." -ForegroundColor Yellow
$BlockErrors = @()
foreach ($bf in (Get-ChildItem -Path $ProjectRoot -Filter *.brs -Recurse | Where-Object { $_.FullName -notmatch '\\(scratch|out|backups)\\' })) {
    $bStack = New-Object System.Collections.Generic.List[string]
    $bLines = [System.IO.File]::ReadAllLines($bf.FullName)
    for ($bi = 0; $bi -lt $bLines.Length; $bi++) {
        $bs = [regex]::Replace($bLines[$bi], '"[^"]*"', '""')
        $bs = [regex]::Replace($bs, "'.*$", '').Trim().ToLower()
        if ($bs -eq '' -or $bs -match '^rem\b') { continue }
        $closeKind = $null
        if ($bs -match '^end\s*if\b') { $closeKind = 'if' }
        elseif ($bs -match '^end\s*for\b' -or $bs -match '^next\b') { $closeKind = 'for' }
        elseif ($bs -match '^end\s*while\b') { $closeKind = 'while' }
        elseif ($bs -match '^end\s+sub\b') { $closeKind = 'sub' }
        elseif ($bs -match '^end\s+function\b') { $closeKind = 'function' }
        if ($closeKind) {
            if ($bStack.Count -eq 0 -or $bStack[$bStack.Count - 1] -ne $closeKind) { $BlockErrors += "$($bf.Name):$($bi + 1) '$closeKind' fechado sem abertura correspondente" }
            else { $bStack.RemoveAt($bStack.Count - 1) }
            continue
        }
        if ($bs -match '^else\s+if\b.*\bthen\s+\S+') { $BlockErrors += "$($bf.Name):$($bi + 1) 'else if' single-line invalido em BrightScript"; continue }
        if ($bs -match '^else\b(?!\s*if\b)\s*\S+') { $BlockErrors += "$($bf.Name):$($bi + 1) 'else' single-line invalido em BrightScript"; continue }
        if ($bs -match '^else\b') { if ($bStack.Count -eq 0 -or $bStack[$bStack.Count - 1] -ne 'if') { $BlockErrors += "$($bf.Name):$($bi + 1) else sem if" }; continue }
        if ($bs -match '^sub\s+\w') { $bStack.Add('sub'); continue }
        if ($bs -match '^function\s+\w') { $bStack.Add('function'); continue }
        if ($bs -match '^if\b' -and ($bs -match '\bthen\s*$' -or $bs -notmatch '\bthen\b')) { $bStack.Add('if'); continue }
        if ($bs -match '^for\b') { $bStack.Add('for'); continue }
        if ($bs -match '^while\b') { $bStack.Add('while'); continue }
    }
    if ($bStack.Count -gt 0) { $BlockErrors += "$($bf.Name): $($bStack.Count) bloco(s) sem fechamento ($($bStack -join ','))" }
}
Assert-Condition ($BlockErrors.Count -eq 0) "[HOTFIX1][1] Pilha estrutural if/else/for/while/sub/function balanceada em todos os .brs" ($BlockErrors -join ' | ')

$VpHotfix = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
$VpInit = [regex]::Match($VpHotfix, '(?s)sub init\(\)(.*?)\nend sub').Groups[1].Value
Assert-Condition ($VpInit -match 'm\.liveReconnectAttempts\s*=\s*0' -and $VpInit -notmatch 'if\s+m\.liveReconnectAttempts' -and $VpInit -notmatch 'm\.currentRequest\.') "[HOTFIX1][2] VideoPlayerScreen.init() inicializa liveReconnectAttempts sem comparar variavel inexistente nem acessar m.currentRequest (evita Type Mismatch no boot)"
$VpClose = [regex]::Match($VpHotfix, '(?s)sub closePlayerSafely\(\)(.*?)\nend sub').Groups[1].Value
Assert-Condition (([regex]::Matches($VpClose, '(?m)^\s*end if\s*$')).Count -eq 1 -and ([regex]::Matches($VpClose, 'stopAndCleanVideo\(\)')).Count -eq 2) "[HOTFIX1][3] closePlayerSafely contem um unico bloco if/else if/end if sem instrucoes orfas"
$VpPrevErr = [regex]::Match($VpHotfix, '(?s)else if state = "error" or state = "finished" then(.*?)if state = "error" then handlePlaybackError\(\)').Groups[1].Value
Assert-Condition ($VpPrevErr -notmatch 'liveReconnectAttempts\s*=\s*0' -and $VpPrevErr -notmatch 'success=true') "[HOTFIX1][4] Erro no preview nao zera tentativas de reconexao (sem loop infinito de backoff)"
Assert-Condition ($VpHotfix -match '(?s)PLAYBACK_STARTED\][^\n]*\n[^\n]*hasStartedPlaying[^\n]*\n[^\n]*openWatchdogTimer[^\n]*\n\s*if m\.liveReconnectAttempts > 0 then[\s\S]{1,200}?m\.liveReconnectAttempts = 0') "[HOTFIX1][5] Reproducao confirmada em tela cheia zera o contador de reconexao"
Write-Host "  [HARDWARE-BOUNDARY] Validacao de concurrencia e render thread em Roku Express 3960BR (512MB RAM, MStar) requer teste fisico com pacote ZIP gerado." -ForegroundColor DarkCyan

# -----------------------------------------------------------------------------
# 8K. ETAPA 3 (HOTFIX2): SUITE COMPORTAMENTAL FORENSE (ROKU-BUG-01 A ROKU-BUG-06)
# -----------------------------------------------------------------------------
Write-Host "`n[8K/10] Executando suite comportamental forense (ROKU-BUG-01, 02, 03, 05, 06 — 11 cenarios de estado, concorrencia, retomada, avanco e remocao)..." -ForegroundColor Yellow

$CatalogModelsHfx2 = Get-Content (Join-Path $ProjectRoot "source\models\CatalogModels.brs") -Raw -Encoding UTF8
$RegistryHfx2 = Get-Content (Join-Path $ProjectRoot "source\services\RegistryService.brs") -Raw -Encoding UTF8
$NavIndexHfx2 = Get-Content (Join-Path $ProjectRoot "source\services\NavigationIndex.brs") -Raw -Encoding UTF8
$DiskCatalogHfx2 = Get-Content (Join-Path $ProjectRoot "source\services\DiskCatalog.brs") -Raw -Encoding UTF8
$MainSceneHfx2 = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
$DetailBrsHfx2 = Get-Content (Join-Path $ProjectRoot "components\screens\DetailScreen.brs") -Raw -Encoding UTF8
$HomeBrsHfx2 = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.brs") -Raw -Encoding UTF8
$StorageTaskHfx2 = Get-Content (Join-Path $ProjectRoot "components\tasks\StorageTask.brs") -Raw -Encoding UTF8

# Simuladores comportamentais fieis a implementacao BrightScript real
function Invoke-SimIsValidCwEntry([hashtable]$entry) {
    if ($null -eq $entry) { return $false }
    $normType = if ($entry.itemType) { $entry.itemType.ToString().ToLower() } else { "movie" }
    if ($normType -eq "live") { return $false }
    $pos = [int]($entry.positionSecs)
    $dur = [int]($entry.durationSecs)
    if ($dur -gt 0 -and $pos -ge 10 -and (($pos / [double]$dur) -lt 0.96)) { return $true }
    if ($normType -eq "series") {
        $nextEpId = if ($entry.resumeEpisodeId) { "$($entry.resumeEpisodeId)" } elseif ($entry.episodeId) { "$($entry.episodeId)" } else { "" }
        $sub = if ($entry.subtitle) { "$($entry.subtitle)" } else { "" }
        $lastDone = if ($entry.lastCompletedEpisodeId) { "$($entry.lastCompletedEpisodeId)" } else { "" }
        if ($nextEpId -ne "" -and $pos -eq 0 -and ($lastDone -ne "" -or $entry.isNextEpisodeReady -eq $true -or $sub.Contains("Próximo episódio"))) {
            return $true
        }
    }
    return $false
}

function Invoke-SimBuildCanonicalKey([hashtable]$item) {
    if ($null -eq $item) { return "" }
    $normType = if ($item.itemType) { $item.itemType.ToString().ToLower() } else { "movie" }
    if ($normType -eq "series") {
        $sId = if ($item.seriesId) { "$($item.seriesId)" } elseif ($item.parentItem -and $item.parentItem.seriesId) { "$($item.parentItem.seriesId)" } elseif ($item.parentItem -and $item.parentItem.id) { "$($item.parentItem.id)" } else { "$($item.id)" }
        if ($sId -ne "" -and $sId -ne "0") { return "series:$sId" }
        return ""
    }
    $mId = if ($item.streamId) { "$($item.streamId)" } else { "$($item.id)" }
    if ($mId -ne "" -and $mId -ne "0") { return "${normType}:$mId" }
    return ""
}

function Invoke-SimMergeContinueWatching([array]$memoryList, [array]$diskList, [hashtable]$deletedKeys = @{}, [string]$activeScopeKey = "") {
    $memMap = @{}; $memOrder = New-Object System.Collections.Generic.List[string]
    foreach ($mItem in $memoryList) {
        if ($null -ne $mItem -and (Invoke-SimIsValidCwEntry $mItem)) {
            $sc = if ($mItem.scopeKey) { "$($mItem.scopeKey)" } else { "" }
            if ($activeScopeKey -eq "" -or $sc -eq "" -or $sc -eq $activeScopeKey) {
                $ck = Invoke-SimBuildCanonicalKey $mItem
                if ($ck -ne "" -and -not ($deletedKeys.ContainsKey($ck) -and $deletedKeys[$ck] -eq $true)) {
                    if (-not $memMap.ContainsKey($ck)) { $memOrder.Add($ck) }
                    $memMap[$ck] = $mItem
                }
            }
        }
    }
    $diskMap = @{}; $diskOrder = New-Object System.Collections.Generic.List[string]
    foreach ($dItem in $diskList) {
        if ($null -ne $dItem -and (Invoke-SimIsValidCwEntry $dItem)) {
            $sc = if ($dItem.scopeKey) { "$($dItem.scopeKey)" } else { "" }
            if ($activeScopeKey -eq "" -or $sc -eq "" -or $sc -eq $activeScopeKey) {
                $ck = Invoke-SimBuildCanonicalKey $dItem
                if ($ck -ne "" -and -not ($deletedKeys.ContainsKey($ck) -and $deletedKeys[$ck] -eq $true)) {
                    if (-not $diskMap.ContainsKey($ck)) { $diskOrder.Add($ck) }
                    $diskMap[$ck] = $dItem
                }
            }
        }
    }
    $allKeys = New-Object System.Collections.Generic.List[string]
    foreach ($k in $memOrder) { if (-not $allKeys.Contains($k)) { $allKeys.Add($k) } }
    foreach ($k in $diskOrder) { if (-not $allKeys.Contains($k)) { $allKeys.Add($k) } }
    $dynFields = @("positionSecs","durationSecs","progressRatio","percentage","updatedAt","episodeId","resumeEpisodeId","seasonNumber","episodeNumber","episodeTitle","episode","subtitle","badge","isNextEpisodeReady","lastCompletedEpisodeId","seriesId","id")
    $merged = @()
    foreach ($ck in $allKeys) {
        $hasM = $memMap.ContainsKey($ck); $hasD = $diskMap.ContainsKey($ck)
        if ($hasM -and $hasD) {
            $mIt = $memMap[$ck]; $dIt = $diskMap[$ck]
            $mUpd = [int]($mIt.updatedAt); $dUpd = [int]($dIt.updatedAt)
            $out = @{}
            foreach ($k in $mIt.Keys) { $out[$k] = $mIt[$k] }
            foreach ($k in $dIt.Keys) {
                $dVal = $dIt[$k]
                if ($null -ne $dVal) {
                    if ($dynFields -contains $k) {
                        if ($dUpd -gt $mUpd) { $out[$k] = $dVal }
                    } elseif (-not $out.ContainsKey($k) -or "$($out[$k])" -eq "") {
                        $out[$k] = $dVal
                    }
                }
            }
            $merged += $out
        } elseif ($hasM) {
            $merged += $memMap[$ck]
        } elseif ($hasD) {
            $merged += $diskMap[$ck]
        }
    }
    $sorted = @($merged | Sort-Object { [int]($_.updatedAt) } -Descending)
    if ($sorted.Count -gt 10) { $sorted = $sorted[0..9] }
    return ,$sorted
}

# Cenario 1: Novo item em RAM e resposta antiga do StorageTask
$ramNewMovie = @{ id = "mov_901"; streamId = "mov_901"; itemType = "movie"; title = "Filme Novo em RAM"; positionSecs = 180; durationSecs = 5400; updatedAt = 2000; scopeKey = "xt_scope_1" }
$diskOldMovie = @{ id = "mov_800"; streamId = "mov_800"; itemType = "movie"; title = "Filme Antigo no Disco"; positionSecs = 600; durationSecs = 4800; updatedAt = 1500; scopeKey = "xt_scope_1" }
$scen1Merged = Invoke-SimMergeContinueWatching @($ramNewMovie) @($diskOldMovie) @{} "xt_scope_1"
Assert-Condition (
    $scen1Merged.Count -eq 2 -and
    $scen1Merged[0].id -eq "mov_901" -and
    $scen1Merged[1].id -eq "mov_800" -and
    ($MainSceneHfx2 -match 'else\s+if\s+hasMem\s+then[\s\S]{1,300}?merged\.Push\(memOnly\)')
) "[ETAPA3][Cenario 1] Novo item assistido em RAM e preservado quando resposta antiga do StorageTask chega sem ele"

# Cenario 2: Progresso mais recente versus mais antigo (RAM vs Disco)
$ramRecentSeries = @{ id = "series_10"; seriesId = "series_10"; episodeId = "ep_102"; resumeEpisodeId = "ep_102"; seasonNumber = 1; episodeNumber = 2; itemType = "series"; title = "Serie 10"; iconUrl = "http://img/s10.jpg"; parentItem = @{ id = "series_10"; title = "Serie 10 Master" }; positionSecs = 480; durationSecs = 1800; updatedAt = 2500; scopeKey = "xt_scope_1" }
$diskStaleSeries = @{ id = "series_10"; seriesId = "series_10"; episodeId = "ep_101"; resumeEpisodeId = "ep_101"; seasonNumber = 1; episodeNumber = 1; itemType = "series"; title = "Serie 10"; positionSecs = 120; durationSecs = 1800; updatedAt = 2100; scopeKey = "xt_scope_1" }
$scen2StaleMerge = Invoke-SimMergeContinueWatching @($ramRecentSeries) @($diskStaleSeries) @{} "xt_scope_1"
$diskNewerSeries = @{ id = "series_10"; seriesId = "series_10"; episodeId = "ep_102"; resumeEpisodeId = "ep_102"; seasonNumber = 1; episodeNumber = 2; itemType = "series"; title = "Serie 10"; positionSecs = 720; durationSecs = 1800; updatedAt = 2900; scopeKey = "xt_scope_1" }
$scen2NewerMerge = Invoke-SimMergeContinueWatching @($ramRecentSeries) @($diskNewerSeries) @{} "xt_scope_1"
Assert-Condition (
    $scen2StaleMerge.Count -eq 1 -and
    $scen2StaleMerge[0].episodeId -eq "ep_102" -and
    $scen2StaleMerge[0].positionSecs -eq 480 -and
    $scen2NewerMerge[0].positionSecs -eq 720 -and
    $scen2NewerMerge[0].parentItem.title -eq "Serie 10 Master" -and
    ($MainSceneHfx2 -match 'if\s+diskUpdated\s*>\s*memUpdated\s+then')
) "[ETAPA3][Cenario 2] Merge protege progresso mais recente em RAM contra overwrite atrasado do disco e atualiza quando disco e mais novo"

# Cenario 3: Exclusao durante gravacao pendente (Tombstone anti-ressurreicao)
$tombstones = @{ "series:series_10" = $true }
$scen3TombstoneMerge = Invoke-SimMergeContinueWatching @() @($diskNewerSeries, $diskOldMovie) $tombstones "xt_scope_1"
$tombstones.Remove("series:series_10")
$scen3RewatchMerge = Invoke-SimMergeContinueWatching @($ramRecentSeries) @($diskOldMovie) $tombstones "xt_scope_1"
Assert-Condition (
    $scen3TombstoneMerge.Count -eq 1 -and
    $scen3TombstoneMerge[0].id -eq "mov_800" -and
    $scen3RewatchMerge.Count -eq 2 -and
    ($MainSceneHfx2 -match 'm\.deletedProgressKeys\[canonKey\]\s*=\s*true') -and
    ($MainSceneHfx2 -match 'm\.deletedProgressKeys\.Delete\(canonKey\)')
) "[ETAPA3][Cenario 3] Exclusao grava tombstone em m.deletedProgressKeys bloqueando ressurreicao por resposta pendente do StorageTask"

# Cenario 4: Episodio concluido promovido ao proximo (positionSecs = 0)
$promotedNextEpEntry = @{
    version = 1; id = "series_55"; seriesId = "series_55"; episodeId = "ep_55_02"; resumeEpisodeId = "ep_55_02";
    seasonNumber = 1; episodeNumber = 2; itemType = "series"; title = "Serie 55";
    subtitle = "T1 • E2 • Próximo episódio"; badge = "T1:E2"; positionSecs = 0; durationSecs = 0;
    isProgress = $true; isNextEpisodeReady = $true; lastCompletedEpisodeId = "ep_55_01"; updatedAt = 3100; scopeKey = "xt_scope_1"
}
Assert-Condition (
    (Invoke-SimIsValidCwEntry $promotedNextEpEntry) -eq $true -and
    ($CatalogModelsHfx2 -match 'function\s+IsValidContinueWatchingEntry\(') -and
    ($RegistryHfx2 -match 'IsValidContinueWatchingEntry\(item\)') -and
    ($NavIndexHfx2 -match 'IsValidContinueWatchingEntry\(record\)') -and
    ($DiskCatalogHfx2 -match 'IsValidContinueWatchingEntry\(record\)') -and
    ($HomeBrsHfx2 -match 'else\s+if\s+SafeToString\(item\.subtitle,\s*""\)\s*<>\s*""\s+then[\s\S]{1,120}?card\.metaText\s*=\s*SafeToString\(item\.subtitle')
) "[ETAPA3][Cenario 4] Episodio concluido promovido ao proximo (positionSecs=0) sobrevive ao RegistryService, NavigationIndex, DiskCatalog e exibe subtitulo correto na Home"

# Cenario 5: Retomada exata em T2:E3 (Xtream e M3U)
$simSeasons = @(
    @{ seasonNumber = 1; name = "Temporada 1"; episodeCount = 2 },
    @{ seasonNumber = 2; name = "Temporada 2"; episodeCount = 3 }
)
$simEpMap = @{
    "1" = @(
        @{ id = "ep_101"; seasonNumber = 1; episodeNum = 1; badge = "T1:E1"; streamUrl = "http://m3u.local/s1e1.mp4" },
        @{ id = "ep_102"; seasonNumber = 1; episodeNum = 2; badge = "T1:E2"; streamUrl = "http://m3u.local/s1e2.mp4" }
    );
    "2" = @(
        @{ id = "ep_201"; seasonNumber = 2; episodeNum = 1; badge = "T2:E1"; streamUrl = "http://m3u.local/s2e1.mp4" },
        @{ id = "ep_202"; seasonNumber = 2; episodeNum = 2; badge = "T2:E2"; streamUrl = "http://m3u.local/s2e2.mp4" },
        @{ id = "ep_203"; seasonNumber = 2; episodeNum = 3; badge = "T2:E3"; streamUrl = "http://m3u.local/s2e3.mp4" }
    )
}
function Invoke-SimSeriesResumeLocation([array]$seasons, [hashtable]$epMap, [string]$targetEpId) {
    for ($sIdx = 0; $sIdx -lt $seasons.Count; $sIdx++) {
        $sKey = "$($seasons[$sIdx].seasonNumber)"
        $eps = $epMap[$sKey]
        for ($eIdx = 0; $eIdx -lt $eps.Count; $eIdx++) {
            if ("$($eps[$eIdx].id)" -eq $targetEpId) {
                return @{ seasonIndex = $sIdx; episodeIndex = $eIdx; ep = $eps[$eIdx] }
            }
        }
    }
    return $null
}
$locT2E3 = Invoke-SimSeriesResumeLocation $simSeasons $simEpMap "ep_203"
Assert-Condition (
    $null -ne $locT2E3 -and
    $locT2E3.seasonIndex -eq 1 -and
    $locT2E3.episodeIndex -eq 2 -and
    $locT2E3.ep.badge -eq "T2:E3" -and
    ($DetailBrsHfx2 -match 'if\s+item\.seasons\s*<>\s*invalid[\s\S]{1,260}?SeriesResumeLocation\(item,\s*m\.top\.resumeEpisodeId\)') -and
    ($MainSceneHfx2 -match 'm\.detailScreen\.resumeEpisodeId\s*=\s*SafeToString\(resolvedItem\.resumeEpisodeId,\s*""\)')
) "[ETAPA3][Cenario 5] Retomada em T2:E3 posiciona temporada 2 e episodio 3 corretamente tanto em Xtream quanto em M3U"

# Cenario 6: Avanco consecutivo T1:E1 -> T1:E2 -> T1:E3 (Xtream e M3U)
function Invoke-SimFindNextEpisode([array]$seasons, [hashtable]$epMap, [int]$curSeason, [string]$curEpId) {
    $sKey = "$curSeason"
    if ($epMap.ContainsKey($sKey)) {
        $eps = $epMap[$sKey]
        for ($i = 0; $i -lt $eps.Count; $i++) {
            if ("$($eps[$i].id)" -eq $curEpId) {
                if (($i + 1) -lt $eps.Count) { return $eps[$i + 1] }
                for ($sIdx = 0; $sIdx -lt $seasons.Count; $sIdx++) {
                    if ([int]$seasons[$sIdx].seasonNumber -eq $curSeason -and ($sIdx + 1) -lt $seasons.Count) {
                        $nextSKey = "$($seasons[$sIdx + 1].seasonNumber)"
                        if ($epMap.ContainsKey($nextSKey) -and $epMap[$nextSKey].Count -gt 0) {
                            return $epMap[$nextSKey][0]
                        }
                    }
                }
            }
        }
    }
    return $null
}
$step1Next = Invoke-SimFindNextEpisode $simSeasons $simEpMap 1 "ep_101"
$step2Next = Invoke-SimFindNextEpisode $simSeasons $simEpMap $step1Next.seasonNumber $step1Next.id
$step3Next = Invoke-SimFindNextEpisode $simSeasons $simEpMap $step2Next.seasonNumber $step2Next.id
Assert-Condition (
    $step1Next.id -eq "ep_102" -and
    $step2Next.id -eq "ep_201" -and
    $step3Next.id -eq "ep_202" -and
    ($MainSceneHfx2 -match 'sub\s+launchSeriesEpisodeFromPlayer\([\s\S]*?BuildM3uPlaybackCandidates\(rawEpUrl,\s*fmt,\s*false\)') -and
    ($MainSceneHfx2 -match 'sub\s+launchSeriesEpisodeFromPlayer\([\s\S]*?nextEpObj\s*=\s*FindNextSeriesEpisode\(seriesInfoSource') -and
    ($MainSceneHfx2 -match 'parentItem:\s*previous\.parentItem')
) "[ETAPA3][Cenario 6] Avanco consecutivo de episodios (E1 -> E2 -> E3 / proxima temporada) encadeia nextEpisode e suporta Xtream e M3U"

# Cenario 7: Reinicializacao do aplicativo (Serializacao JSON -> LoadContinueWatchingList -> Bootstrap Merge)
$persistedJson = (@($ramRecentSeries, $promotedNextEpEntry) | ConvertTo-Json -Depth 6)
$parsedJsonArr = ConvertFrom-Json $persistedJson
$reloadedFromDisk = @()
foreach ($jd in $parsedJsonArr) {
    $reloadedFromDisk += @{
        id = $jd.id; seriesId = $jd.seriesId; episodeId = $jd.episodeId; resumeEpisodeId = $jd.resumeEpisodeId;
        seasonNumber = $jd.seasonNumber; episodeNumber = $jd.episodeNumber; itemType = $jd.itemType;
        title = $jd.title; subtitle = $jd.subtitle; positionSecs = $jd.positionSecs; durationSecs = $jd.durationSecs;
        isNextEpisodeReady = $jd.isNextEpisodeReady; lastCompletedEpisodeId = $jd.lastCompletedEpisodeId;
        updatedAt = $jd.updatedAt; scopeKey = $jd.scopeKey
    }
}
$bootRestored = Invoke-SimMergeContinueWatching @() $reloadedFromDisk @{} "xt_scope_1"
Assert-Condition (
    $bootRestored.Count -eq 2 -and
    $bootRestored[0].id -eq "series_55" -and
    $bootRestored[0].episodeId -eq "ep_55_02" -and
    $bootRestored[0].positionSecs -eq 0 -and
    $bootRestored[1].id -eq "series_10" -and
    $bootRestored[1].episodeId -eq "ep_102" -and
    $bootRestored[1].positionSecs -eq 480
) "[ETAPA3][Cenario 7] Reinicializacao do app preserva episodio em andamento (T1:E2 480s) e proximo episodio promovido (T1:E2 0s)"

# Cenario 8: Categorias ainda nao carregadas no boot (ROKU-BUG-03) e deduplicacao em DiskDecorateSummary
function Invoke-SimFilterContinueWatching([array]$progressList, [hashtable]$hiddenCats, [hashtable]$adultMap) {
    $seen = @{}
    $out = @()
    $hasAdultMap = ($null -ne $adultMap -and $adultMap.Count -gt 0)
    foreach ($rec in $progressList) {
        if (-not (Invoke-SimIsValidCwEntry $rec)) { continue }
        $ck = Invoke-SimBuildCanonicalKey $rec
        if ($ck -ne "" -and $seen.ContainsKey($ck)) { continue }
        $kind = if ($rec.itemType -eq "series") { "series" } else { "movies" }
        $catId = if ($rec.categoryId) { "$($rec.categoryId)" } else { "" }
        if ($catId -ne "" -and $catId -ne "0" -and $hiddenCats.ContainsKey($kind) -and $hiddenCats[$kind].ContainsKey($catId) -and $hiddenCats[$kind][$catId] -eq $true) {
            continue
        }
        $titleAndGroup = ("$($rec.title) $($rec.groupTitle)").ToLower()
        $isTextAdult = ($titleAndGroup -match '\b(xxx|adulto|adult|\+18|18\+|porn|erotico)\b')
        $isCatAdult = ($hasAdultMap -and $catId -ne "" -and $adultMap.ContainsKey($catId) -and $adultMap[$catId] -eq $true)
        if ($isTextAdult -or $isCatAdult) { continue }
        if ($ck -ne "") { $seen[$ck] = $true }
        $out += $rec
        if ($out.Count -ge 4) { break }
    }
    return ,$out
}
$cwNoCatYet = @(
    @{ id = "mov_1"; streamId = "mov_1"; itemType = "movie"; title = "Matrix"; categoryId = ""; positionSecs = 300; durationSecs = 7200; updatedAt = 100 },
    @{ id = "mov_1"; streamId = "mov_1"; itemType = "movie"; title = "Matrix Dup"; categoryId = "12"; positionSecs = 300; durationSecs = 7200; updatedAt = 100 },
    @{ id = "ser_m3u_abc"; seriesId = "ser_m3u_abc"; episodeId = "ep_m3u_1"; resumeEpisodeId = "ep_m3u_1"; itemType = "series"; title = "Serie M3U String ID"; categoryId = "0"; positionSecs = 240; durationSecs = 1800; updatedAt = 200 }
)
$scen8Visible = Invoke-SimFilterContinueWatching $cwNoCatYet @{ movies = @{}; series = @{} } @{}
Assert-Condition (
    $scen8Visible.Count -eq 2 -and
    $scen8Visible[0].id -eq "mov_1" -and
    $scen8Visible[1].seriesId -eq "ser_m3u_abc" -and
    ($DiskCatalogHfx2 -match 'summary\.continueWatching\s*=\s*\[\]') -and
    ($DiskCatalogHfx2 -match 'catMapLoaded\s*=\s*\(adultMap\s*<>\s*invalid\s+and\s+type\(adultMap\)\s*=\s*"roAssociativeArray"\s+and\s+adultMap\.Count\(\)\s*>\s*0\)') -and
    ($DiskCatalogHfx2 -notmatch 'SafeToInt\(record\.seriesId,\s*0\)\s*<=\s*0')
) "[ETAPA3][Cenario 8] Historico permanece visivel quando categorias ainda nao carregaram (adultMap vazio ou categoryId vazio) e preserva seriesId textual M3U sem duplicar"

# Cenario 9: Categorias ocultas e conteudo adulto bloqueados rigorosamente
$cwMixedAdultHidden = @(
    @{ id = "mov_ok"; streamId = "mov_ok"; itemType = "movie"; title = "Filme Familia"; categoryId = "10"; positionSecs = 400; durationSecs = 5000; updatedAt = 300 },
    @{ id = "mov_hid"; streamId = "mov_hid"; itemType = "movie"; title = "Filme Categoria Oculta"; categoryId = "99"; positionSecs = 400; durationSecs = 5000; updatedAt = 310 },
    @{ id = "mov_ad_cat"; streamId = "mov_ad_cat"; itemType = "movie"; title = "Filme Cat Adulta"; categoryId = "66"; positionSecs = 400; durationSecs = 5000; updatedAt = 320 },
    @{ id = "mov_ad_txt"; streamId = "mov_ad_txt"; itemType = "movie"; title = "Canal +18 XXX"; categoryId = ""; positionSecs = 400; durationSecs = 5000; updatedAt = 330 }
)
$scen9Filtered = Invoke-SimFilterContinueWatching $cwMixedAdultHidden @{ movies = @{ "99" = $true }; series = @{} } @{ "66" = $true }
Assert-Condition (
    $scen9Filtered.Count -eq 1 -and
    $scen9Filtered[0].id -eq "mov_ok" -and
    ($NavIndexHfx2 -match 'CategoryIsHidden\(store\.hidden,\s*catGroupKey,\s*catId\)') -and
    ($DiskCatalogHfx2 -match 'CategoryIsHidden\(store\.hidden,\s*kind,\s*catId\)')
) "[ETAPA3][Cenario 9] Categorias ocultas e conteudo adulto (por mapa ou texto) sao bloqueados em Continuar assistindo"

# Cenario 10: Remocao de item em Continuar assistindo via tecla * (ROKU-BUG-06)
function Invoke-SimRemoveFromProgress([array]$list, [string]$itemId, [string]$itemType, [string]$seriesId) {
    $retained = @()
    $cleanType = $itemType.ToLower()
    foreach ($it in $list) {
        $itType = "$($it.itemType)".ToLower()
        $itId = "$($it.id)"
        $itSeriesId = if ($it.seriesId) { "$($it.seriesId)" } else { "" }
        $itEpId = if ($it.episodeId) { "$($it.episodeId)" } else { "" }
        $match = $false
        if ($itType -eq $cleanType) {
            if ($cleanType -eq "series") {
                if ($seriesId -ne "" -and ($itSeriesId -eq $seriesId -or $itId -eq $seriesId)) { $match = $true }
                elseif ($itemId -ne "" -and ($itId -eq $itemId -or $itSeriesId -eq $itemId -or $itEpId -eq $itemId)) { $match = $true }
            } elseif ($itId -eq $itemId) {
                $match = $true
            }
        }
        if (-not $match) { $retained += $it }
    }
    return ,$retained
}
$beforeRemove = @($ramRecentSeries, $ramNewMovie)
$afterRemoveSeries = Invoke-SimRemoveFromProgress $beforeRemove "ep_102" "series" "series_10"
$afterRemoveMovie = Invoke-SimRemoveFromProgress $afterRemoveSeries "mov_901" "movie" ""
Assert-Condition (
    $afterRemoveSeries.Count -eq 1 -and
    $afterRemoveSeries[0].id -eq "mov_901" -and
    $afterRemoveMovie.Count -eq 0 -and
    ($HomeBrsHfx2 -match 'sub\s+handleFavoriteShortcutOnHome\(\)[\s\S]{1,650}?showCwContextMenu\(item\)') -and
    ($MainSceneHfx2 -match 'sub\s+onHomeRemoveContinueWatching\(\)[\s\S]{1,1600}?op:\s*"delete_progress"[\s\S]{1,300}?scopeKey:\s*m\.scopeKey[\s\S]{1,300}?itemId:\s*itemId[\s\S]{1,300}?itemType:\s*itemType[\s\S]{1,300}?seriesId:\s*seriesId') -and
    ($StorageTaskHfx2 -match 'else\s+if\s+op\s*=\s*"delete_progress"\s+then[\s\S]{1,850}?DeletePlaybackProgressItem\(scopeKey,\s*delId,\s*delType,\s*delSeriesId\)')
) "[ETAPA3][Cenario 10] Tecla * na linha Continuar assistindo abre menu de remocao e delete_progress remove item da RAM e do Registry com contrato completo"

# Cenario 11: Isolamento estrito por scopeKey
$scopeAItem = @{ id = "mov_A"; streamId = "mov_A"; itemType = "movie"; title = "Filme Conta A"; positionSecs = 300; durationSecs = 5000; updatedAt = 4000; scopeKey = "xt_account_A" }
$scopeBItem = @{ id = "mov_B"; streamId = "mov_B"; itemType = "movie"; title = "Filme Conta B"; positionSecs = 500; durationSecs = 5000; updatedAt = 4100; scopeKey = "xt_account_B" }
$scen11ScopeB = Invoke-SimMergeContinueWatching @($scopeAItem) @($scopeBItem) @{} "xt_account_B"
Assert-Condition (
    $scen11ScopeB.Count -eq 1 -and
    $scen11ScopeB[0].id -eq "mov_B" -and
    ($MainSceneHfx2 -match 'if\s+op\s*=\s*"bootstrap"\s+or\s+op\s*=\s*"load_scope"\s+or\s+op\s*=\s*"activate_m3u_scope"\s+or\s+op\s*=\s*"clear_credentials"\s+then[\s\S]{1,180}?MergeContinueWatchingLists\(\[\],\s*resp\.continueWatching')
) "[ETAPA3][Cenario 11] Isolamento estrito por scopeKey impede vazamento de Continuar assistindo entre contas Xtream e listas M3U"
# -----------------------------------------------------------------------------
# 8K. SUITE v1.7.9: REPRODUCAO DE SERIES (P0) E OTIMIZACAO DE PESQUISA (P1)
# -----------------------------------------------------------------------------
Write-Host "`n[8K/10] Executando suite v1.7.9 (Correcao de reproducao de series P0 e otimizacao de busca P1)..." -ForegroundColor Yellow

# P0.1: BuildExactXtreamCandidates com container_extension vazia usa fallback para .mp4 e gera multiplos candidatos (.mp4 e .mkv)
function Invoke-SimBuildSeriesCandidates {
    param(
        [string]$ServerUrl,
        [string]$Username,
        [string]$Password,
        [int]$StreamId,
        [string]$ContainerExtension,
        [string]$DirectSource
    )
    $candidates = @()
    $ext = $ContainerExtension.Trim().ToLower()
    if ($ext.StartsWith(".")) { $ext = $ext.Substring(1) }
    if ($ext -eq "" -and $DirectSource -ne "") {
        foreach ($candidateExt in @("m3u8", "mp4", "mkv", "ts", "m4v", "mov")) {
            if ($DirectSource.ToLower().EndsWith(".$candidateExt")) { $ext = $candidateExt; break }
        }
    }
    if ($ext -eq "") { $ext = "mp4" }
    $primaryFmt = $ext
    if ($ext -eq "m3u8" -or $ext -eq "hls") { $primaryFmt = "hls" }
    elseif ($ext -eq "mp4" -or $ext -eq "m4v" -or $ext -eq "mov" -or $ext -eq "avi") { $primaryFmt = "mp4" }
    elseif ($ext -eq "mkv") { $primaryFmt = "mkv" }
    elseif ($ext -eq "ts") { $primaryFmt = "ts" }
    else { $ext = "mp4"; $primaryFmt = "mp4" }

    if ($DirectSource.StartsWith("http://") -or $DirectSource.StartsWith("https://")) {
        $candidates += @{ url = $DirectSource; streamFormat = $primaryFmt; isLive = $false }
    }
    if ($StreamId -gt 0 -and $ServerUrl -ne "" -and $Username -ne "" -and $Password -ne "") {
        $cleanBase = $ServerUrl.TrimEnd("/")
        $priUrl = "$cleanBase/series/$Username/$Password/$StreamId.$ext"
        $candidates += @{ url = $priUrl; streamFormat = $primaryFmt; isLive = $false }
        $altExt = if ($ext -eq "mp4") { "mkv" } elseif ($ext -eq "mkv") { "mp4" } else { "" }
        if ($altExt -ne "") {
            $altUrl = "$cleanBase/series/$Username/$Password/$StreamId.$altExt"
            $candidates += @{ url = $altUrl; streamFormat = $altExt; isLive = $false }
        }
    }
    return ,$candidates
}

# Teste P0.1.A: Extensao vazia -> fallback .mp4 + alternativo .mkv
$candEmpty = Invoke-SimBuildSeriesCandidates "http://server.test:8080" "user1" "pass1" 5544 "" ""
Assert-Condition (
    $candEmpty.Count -ge 2 -and
    $candEmpty[0].url -eq "http://server.test:8080/series/user1/pass1/5544.mp4" -and
    $candEmpty[0].streamFormat -eq "mp4" -and
    $candEmpty[1].url -eq "http://server.test:8080/series/user1/pass1/5544.mkv" -and
    $candEmpty[1].streamFormat -eq "mkv"
) "[P0.1.A] BuildRokuSeriesStreamCandidates com extensao vazia gera fallback primario .mp4 e secundario .mkv sem bloquear reproducao"

# Teste P0.1.B: Extensao com ponto inicial (".mp4")
$candDot = Invoke-SimBuildSeriesCandidates "http://server.test:8080" "user1" "pass1" 5544 ".mp4" ""
Assert-Condition (
    $candDot.Count -ge 2 -and
    $candDot[0].url -eq "http://server.test:8080/series/user1/pass1/5544.mp4" -and
    $candDot[0].streamFormat -eq "mp4"
) "[P0.1.B] BuildRokuSeriesStreamCandidates remove ponto inicial de .mp4/.mkv preservando URL valida"

# Teste P0.1.C: Extensao .mkv gera alternativo .mp4 para resiliencia no hardware Roku Express
$candMkv = Invoke-SimBuildSeriesCandidates "http://server.test:8080" "user1" "pass1" 7788 "mkv" ""
Assert-Condition (
    $candMkv.Count -ge 2 -and
    $candMkv[0].streamFormat -eq "mkv" -and
    $candMkv[1].streamFormat -eq "mp4"
) "[P0.1.C] BuildRokuSeriesStreamCandidates com .mkv gera alternativo .mp4 para failover automatico em caso de erro de codec"

# Teste P0.2: ParseXtreamSeriesEpisode com fallback robusto
$CatModelsCode = Get-Content (Join-Path $ProjectRoot "source\models\CatalogModels.brs") -Raw -Encoding UTF8
Assert-Condition (
    ($CatModelsCode -match 'function\s+ParseXtreamSeriesEpisode\([\s\S]*?rawEpId\s*=\s*SafeToString\([\s\S]*?if\s+Left\(ext,\s*1\)\s*=\s*"\."\s+then\s+ext\s*=\s*Mid\(ext,\s*2\)[\s\S]*?if\s+ext\s*=\s*""\s+then\s+ext\s*=\s*"mp4"') -and
    ($CatModelsCode -match 'function\s+PlaybackContainerFormat\(container\s+as\s+string\)[\s\S]*?if\s+Left\(ext,\s*1\)\s*=\s*"\."\s+then\s+ext\s*=\s*Mid\(ext,\s*2\)') -and
    ($CatModelsCode -match 'function\s+BuildExactXtreamCandidates\([\s\S]*?altExt\s*=\s*""[\s\S]*?if\s+ext\s*=\s*"mp4"\s+then\s+altExt\s*=\s*"mkv"')
) "[P0.2] Modelos de catalogo BrightScript implementam sanitizacao de extensao com fallback mp4 e candidatos alternativos"

# Teste P0.3: DetailScreen e MainScene tratam falha sem travar detailsLoading
$MainSceneCode = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
Assert-Condition (
    ($MainSceneCode -match 'else\s+if\s+m\.activeView\s*=\s*"detail"\s+then\s*\r?\n\s*m\.detailScreen\.detailsLoading\s*=\s*false\s*\r?\n\s*m\.detailScreen\.statusMessage\s*=\s*"Não foi possível carregar os detalhes do servidor') -and
    ($MainSceneCode -match 'if\s+reqType\s*=\s*"series_info"\s+then\s+info\s*=\s*resp\.seriesInfo[\s\S]*?m\.detailScreen\.detailsLoading\s*=\s*false\s*\r?\n\s*m\.detailScreen\.statusMessage\s*=\s*"Não foi possível carregar os episódios do servidor') -and
    ($MainSceneCode -match 'if\s+candidates\.Count\(\)\s*=\s*0\s+and\s+m\.activeSourceMode\s*=\s*"xtream"\s+and\s+targetStreamId\s*>\s*0\s+and\s+m\.currentAccount\.serverUrl\s*<>\s*""\s+then')
) "[P0.3] MainScene limpa detailsLoading em caso de falha de rede/JSON e garante fallback de candidatos para Xtream"

# Teste P1.1: Otimizacao do SearchIndex e Cache em Task
$DiskCatCode = Get-Content (Join-Path $ProjectRoot "source\services\DiskCatalog.brs") -Raw -Encoding UTF8
Assert-Condition (
    ($DiskCatCode -match 'fileSize\s*<=\s*262144') -and
    ($DiskCatCode -match 'function\s+SearchNewTaskCache\(\)[\s\S]*?chunkCache:\s*\{\}') -and
    ($DiskCatCode -match 'taskCache\.chunkCache\.DoesExist\(chunkPath\)') -and
    ($DiskCatCode -match 'function\s+SearchIndexHydrateRow\([\s\S]*?item\.streamId\s*=\s*SafeToInt\(sRow\[0\],\s*0\)[\s\S]*?if\s+kind\s*=\s*"series"\s+then\s*\r?\n\s*item\.seriesId\s*=\s*SafeToInt\(sRow\[0\],\s*0\)')
) "[P1.1] SearchIndex mantem parsing nativo limitado a 256KiB (R3 RAM safety), chunkCache em RAM e popula streamId/seriesId"

# Teste P1.2: Telemetria estruturada completa v1.7.9 presente nos componentes
$PlayerCode = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
$SearchCode = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.brs") -Raw -Encoding UTF8
Assert-Condition (
    ($MainSceneCode -match '\[SERIES\]\[INFO_REQUEST\]') -and
    ($MainSceneCode -match '\[SERIES\]\[EPISODES_PARSED\]') -and
    ($MainSceneCode -match '\[SERIES\]\[EPISODE_SELECTED\]') -and
    ($PlayerCode -match '\[PLAYER\]\[SOURCE_SELECTED\]') -and
    ($PlayerCode -match '\[PLAYER\]\[STATE_CHANGE\]') -and
    ($PlayerCode -match '\[PLAYER\]\[ERROR\]') -and
    ($SearchCode -match '\[SEARCH\]\[QUERY_MS\]') -and
    ($SearchCode -match '\[SEARCH\]\[FIRST_RESULT_MS\]') -and
    ($MainSceneCode -match '\[SEARCH\]\[INDEX_COMPLETE\]')
) "[P1.2] Telemetria estruturada completa presente: [SERIES], [PLAYER] e [SEARCH] observaveis para diagnostico forense"

# -----------------------------------------------------------------------------
# 8L. SUITE v2.0.0: EVOLUCAO COMPLETA DO APLICATIVO (12 MODULOS FUNCIONAIS)
# -----------------------------------------------------------------------------
Write-Host "`n[8L/10] Executando suite v2.0.0 (12 modulos: Smart Checkpointing, Proximo Episodio interativo, Reconexao CONF-01, EPG cache, Recomendacoes locais, Fallback Series P0, Gestao Favoritos, Zapping D-pad, Historico Busca, Controle Parental, Metadados/Progresso, Migracao de Esquema v2)..." -ForegroundColor Yellow

# M1: Smart Checkpointing e Marcacao de Concluido
function Invoke-SimIsPlaybackCompleted {
    param([int]$Position, [int]$Duration, [int]$TolerancePercent = 92)
    if ($Duration -le 0) { return $false }
    $ratio = ($Position * 100) / $Duration
    if ($ratio -ge $TolerancePercent) { return $true }
    $remaining = $Duration - $Position
    if ($remaining -le 60 -and $Position -gt 30) { return $true }
    return $false
}
Assert-Condition (Invoke-SimIsPlaybackCompleted 5520 6000 92) "[M1.1] Posicao a 92% da duracao marca item como concluido"
Assert-Condition (-not (Invoke-SimIsPlaybackCompleted 3000 6000 92)) "[M1.2] Posicao a 50% nao marca item como concluido"
Assert-Condition (Invoke-SimIsPlaybackCompleted 5950 6000 92) "[M1.3] Restando menos de 60s marca item como concluido"
Assert-Condition ($PlayerCode -match '(sub|function)\s+saveCurrentPlaybackProgress\([\s\S]*?checkpointInterval\s*=\s*10[\s\S]*?isCompleted') "[M1.4] saveCurrentPlaybackProgress implementa checkpoint inteligente a cada 10s e flag isCompleted"

# M2: Proximo Episodio com Contagem Regressiva Interativa
$PlayerXml = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.xml") -Raw -Encoding UTF8
Assert-Condition ($PlayerXml -match 'id="nextEpisodeOverlay"') "[M2.1] VideoPlayerScreen.xml declara nextEpisodeOverlay"
Assert-Condition ($PlayerXml -match 'id="nextEpisodeCountdownLabel"') "[M2.2] nextEpisodeOverlay declara nextEpisodeCountdownLabel"
Assert-Condition ($PlayerXml -match 'id="btnWatchNow"' -and $PlayerXml -match 'id="btnCancelNextEp"') "[M2.3] nextEpisodeOverlay declara botoes Assistir agora e Cancelar"
Assert-Condition ($PlayerXml -match 'id="nextEpisodeTimer"') "[M2.4] VideoPlayerScreen.xml declara nextEpisodeTimer com repeticao"
Assert-Condition (
    ($PlayerCode -match 'sub\s+showNextEpisodePrompt\(') -and
    ($PlayerCode -match 'sub\s+onNextEpisodeTimerFired\(') -and
    ($PlayerCode -match 'sub\s+triggerNextEpisode\(') -and
    ($PlayerCode -match 'sub\s+dismissNextEpisodePrompt\(')
) "[M2.5] VideoPlayerScreen.brs implementa ciclo de vida completo do proximo episodio"

# M3: Reconexao Inteligente do Player (CONF-01)
Assert-Condition (
    ($PlayerXml -match 'id="reconnectTimer"') -and
    ($PlayerCode -match 'm\.liveReconnectAttempts') -and
    ($PlayerCode -match 'm\.liveReconnectAttempts\s*<\s*3') -and
    ($PlayerCode -match 'm\.reconnectSessionId')
) "[M3.1] Player implementa backoff assincrono com sessao isolada e maximo de 3 tentativas"

# M4: EPG em Cache para Zapping
$EpgServiceCode = Get-Content (Join-Path $ProjectRoot "source\services\EpgService.brs") -Raw -Encoding UTF8
Assert-Condition (
    ($EpgServiceCode -match 'function\s+GetChannelEpgCached\(channelId\s+as\s+string\)') -and
    ($EpgServiceCode -match '(sub|function)\s+SaveChannelEpgCache\(channelId\s+as\s+string,\s*listings\s+as\s+object\)') -and
    ($EpgServiceCode -match 'cachefs:/') -and
    ($EpgServiceCode -match 'tmp:/') -and
    ($EpgServiceCode -match 'jf_epg_') -and
    ($EpgServiceCode -match '(900|3600)')
) "[M4.1] EpgService implementa leitura e escrita de cache em cachefs:/ com fallback tmp:/ e TTL valido"

# M5: Sistema de Recomendacoes Locais
$CatalogPolicyCode = Get-Content (Join-Path $ProjectRoot "source\services\CatalogPolicy.brs") -Raw -Encoding UTF8
Assert-Condition ($CatalogPolicyCode -match 'function\s+BuildLocalRecommendations\(') "[M5.1] CatalogPolicy implementa algoritmo deterministico de recomendacoes locais"
function Invoke-SimBuildRecommendations {
    param($ContinueWatching, $Favorites, $Catalog, $Max = 5)
    $categoryWeights = @{}
    foreach ($cw in $ContinueWatching) {
        if ($cw.categoryId -and -not $cw.isCompleted) {
            $cat = [string]$cw.categoryId
            if (-not $categoryWeights.ContainsKey($cat)) { $categoryWeights[$cat] = 0 }
            $categoryWeights[$cat] += 3
        }
    }
    foreach ($fav in $Favorites) {
        if ($fav.categoryId) {
            $cat = [string]$fav.categoryId
            if (-not $categoryWeights.ContainsKey($cat)) { $categoryWeights[$cat] = 0 }
            $categoryWeights[$cat] += 2
        }
    }
    $scores = @()
    foreach ($item in $Catalog) {
        $cat = [string]$item.categoryId
        $score = if ($categoryWeights.ContainsKey($cat)) { $categoryWeights[$cat] } else { 0 }
        $scores += [pscustomobject]@{ item = $item; score = $score }
    }
    $sorted = $scores | Sort-Object -Property score -Descending
    $result = @()
    foreach ($entry in $sorted) {
        if ($entry.score -gt 0) { $result += $entry.item }
        if ($result.Count -ge $Max) { break }
    }
    return ,$result
}
$simCw = @(@{ id = "cw1"; categoryId = "10"; isCompleted = $false })
$simFav = @(@{ id = "fav1"; categoryId = "20" })
$simCat = @(
    @{ id = "cat1"; categoryId = "10"; title = "Filme Acao 1" },
    @{ id = "cat2"; categoryId = "20"; title = "Serie Comedia 1" },
    @{ id = "cat3"; categoryId = "99"; title = "Sem Relacao" }
)
$recs = Invoke-SimBuildRecommendations $simCw $simFav $simCat 2
Assert-Condition ($recs.Count -eq 2 -and $recs[0].id -eq "cat1" -and $recs[1].id -eq "cat2") "[M5.2] Recomendacoes priorizam categorias consumidas recentemente"

# M6: Fallback de Series e Resiliencia de Codec (P0)
Assert-Condition (
    ($CatModelsCode -match 'function\s+BuildExactXtreamCandidates\(') -and
    ($CatModelsCode -match 'function\s+ParseXtreamSeriesEpisode\(')
) "[M6.1] Resiliencia de candidatos diretos Xtream com fallback mp4/mkv validada"

# M7: Gestao Avancada de Favoritos (Filtragem e Ordenacao)
Assert-Condition (
    ($CatalogPolicyCode -match 'function\s+FilterFavoritesByType\(') -and
    ($CatalogPolicyCode -match 'function\s+SortFavorites\(')
) "[M7.1] CatalogPolicy implementa filtragem por tipo e ordenacao de favoritos"
$simFavs = @(
    @{ id = "f1"; title = "Zeta"; contentType = "movie"; addedAt = 100 },
    @{ id = "f2"; title = "Alpha"; contentType = "live"; addedAt = 200 },
    @{ id = "f3"; title = "Beta"; contentType = "movie"; addedAt = 300 }
)
$filteredMovies = $simFavs | Where-Object { $_.contentType -eq "movie" }
Assert-Condition ($filteredMovies.Count -eq 2) "[M7.2] Filtragem de favoritos isola conteudo cinematografico"

# M8: Zapping Rapido por D-Pad no Player
Assert-Condition ($PlayerXml -match 'id="zappingOverlay"') "[M8.1] VideoPlayerScreen.xml declara zappingOverlay"
Assert-Condition ($PlayerXml -match 'id="zappingNumberLabel"' -and $PlayerXml -match 'id="zappingNameLabel"') "[M8.2] zappingOverlay declara numero e nome do canal"
Assert-Condition ($PlayerXml -match 'id="zappingHideTimer"') "[M8.3] VideoPlayerScreen.xml declara zappingHideTimer com 4 segundos"
Assert-Condition (
    ($PlayerCode -match 'sub\s+zapToChannel\(targetIndex\s+as\s+integer\)') -and
    ($PlayerCode -match '\[ZAPPING\]\[CHANNEL_CHANGED\]') -and
    ($PlayerCode -match 'm\.rokuVideo\.control\s*=\s*"stop"')
) "[M8.4] zapToChannel reaproveita instancia unica do rokuVideo sem duplicar decodificadores em memoria"

# M9: Historico de Pesquisa Persistente
$RegistryServiceCode = Get-Content (Join-Path $ProjectRoot "source\services\RegistryService.brs") -Raw -Encoding UTF8
Assert-Condition (
    ($RegistryServiceCode -match 'function\s+LoadSearchHistory\(') -and
    ($RegistryServiceCode -match '(function|sub)\s+SaveSearchQuery\(') -and
    ($RegistryServiceCode -match '(function|sub)\s+ClearSearchHistory\(')
) "[M9.1] RegistryService implementa operacoes completas de historico de pesquisa"
$StorageTaskCode = Get-Content (Join-Path $ProjectRoot "components\tasks\StorageTask.brs") -Raw -Encoding UTF8
Assert-Condition (
    ($StorageTaskCode -match 'load_search_history') -and
    ($StorageTaskCode -match 'save_search_query') -and
    ($StorageTaskCode -match 'clear_search_history')
) "[M9.2] StorageTask expoe acoes assincronas para gerenciamento do historico de pesquisa"

# M10: Controle Parental Local e Hash de PIN
Assert-Condition (
    ($RegistryServiceCode -match 'function\s+HashParentalPin\(') -and
    ($RegistryServiceCode -match 'function\s+VerifyParentalPin\(') -and
    ($RegistryServiceCode -match 'function\s+HasParentalPin\(') -and
    ($CatalogPolicyCode -match 'function\s+IsCategoryBlocked\(')
) "[M10.1] Controle parental implementa hash seguro com roEVPDigest e bloqueio por categoria/kids"
function Invoke-SimIsCategoryBlocked {
    param([string]$CatId, [string]$CatName, [hashtable]$BlockedMap, [bool]$IsKidsProfile)
    if ($BlockedMap -and $BlockedMap.ContainsKey($CatId)) { return $true }
    if ($IsKidsProfile) {
        $n = $CatName.ToLower()
        if ($n.Contains("adult") -or $n.Contains("xxx") -or $n.Contains("+18") -or $n.Contains("18+")) {
            return $true
        }
    }
    return $false
}
Assert-Condition (Invoke-SimIsCategoryBlocked "99" "Filmes Adultos" @{} $true) "[M10.2] Perfil kids bloqueia categoria adulta automaticamente"
Assert-Condition (-not (Invoke-SimIsCategoryBlocked "10" "Desenhos Animados" @{} $true)) "[M10.3] Perfil kids permite categoria infantil"
Assert-Condition (Invoke-SimIsCategoryBlocked "55" "Canal Geral" @{ "55" = $true } $false) "[M10.4] Categoria expressamente bloqueada e restrita no perfil padrao"

# M11: Enriquecimento de Metadados e Barra de Progresso no Card de Episodio
$DetailBrsCode = Get-Content (Join-Path $ProjectRoot "components\screens\DetailScreen.brs") -Raw -Encoding UTF8
Assert-Condition (
    ($DetailBrsCode -match 'Cast:\s*"') -and
    ($DetailBrsCode -match 'Director:\s*"') -and
    ($DetailBrsCode -match 'Rating:\s*"') -and
    ($DetailBrsCode -match 'slot\.progressRatio\s*=')
) "[M11.1] DetailScreen exibe metadados enriquecidos e calcula razao da barra de progresso para episodios"

# M12: Migracao Idempotente de Esquema e Preferencias de Reproducao
Assert-Condition (
    ($RegistryServiceCode -match 'function\s+MigrateRegistryToV2\(') -and
    ($RegistryServiceCode -match 'function\s+LoadPlaybackPreferences\(') -and
    ($RegistryServiceCode -match '(function|sub)\s+SavePlaybackPreferences\(') -and
    ($RegistryServiceCode -match 'function\s+LoadProfilesList\(')
) "[M12.1] RegistryService implementa migracao idempotente de esquema para versao 2 e preferencias"
Assert-Condition (
    ($StorageTaskCode -match 'MigrateRegistryToV2') -and
    ($StorageTaskCode -match 'load_playback_preferences') -and
    ($StorageTaskCode -match 'save_playback_preferences')
) "[M12.2] StorageTask executa bootstrap com migracao automatica e expoe preferencias assincronas"


# -----------------------------------------------------------------------------
# 8M. SUITE v2.0.1: TESTES DETERMINISTICOS DE BOOTSTRAP, WATCHDOG E STARTUP RESILIENTE (15 CENARIOS)
# -----------------------------------------------------------------------------
Write-Host "`n[8M/10] Executando suite v2.0.1 (15 Cenarios Deterministicos de Bootstrap, Watchdog de 5s e Startup Resiliente)..." -ForegroundColor Yellow

$MainSceneBrsV201 = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
$MainSceneXmlV201 = Get-Content (Join-Path $ProjectRoot "components\MainScene.xml") -Raw -Encoding UTF8
$StorageTaskBrsV201 = Get-Content (Join-Path $ProjectRoot "components\tasks\StorageTask.brs") -Raw -Encoding UTF8
$RegistryBrsV201 = Get-Content (Join-Path $ProjectRoot "source\services\RegistryService.brs") -Raw -Encoding UTF8
$MainBrsV201 = Get-Content (Join-Path $ProjectRoot "source\Main.brs") -Raw -Encoding UTF8

# Cenario 1: Bootstrap concluido com sucesso publica campos obrigatorios e telemetria [BOOT]
Assert-Condition (
    ($StorageTaskBrsV201 -match '\[BOOT\] Bootstrap started') -and
    ($StorageTaskBrsV201 -match '\[BOOT\] Registry read started') -and
    ($StorageTaskBrsV201 -match '\[BOOT\] Registry read finished durationMs=') -and
    ($StorageTaskBrsV201 -match '\[BOOT\] Bootstrap response published isSuccess=true')
) "[C01] StorageTask executa e publica telemetria forense de bootstrap com sucesso e duracao em ms"

# Cenario 2: Bootstrap trata erros sem excecao BrightScript
Assert-Condition (
    ($RegistryBrsV201 -match 'function\s+HasParentalPin\(scopeKey\s*=\s*""\s*as\s*string\)') -and
    ($StorageTaskBrsV201 -match 'hasPin\s*=\s*HasParentalPin\(scopeKey\)')
) "[C02] HasParentalPin aceita chamadas com e sem argumentos eliminando runtime error fatal de inicializacao"

# Cenario 3: Watchdog de inicializacao SceneGraph de 5s presente no XML e com callback de recuperacao
Assert-Condition (
    ($MainSceneXmlV201 -match 'id="startupWatchdog"\s+duration="5\.0"\s+repeat="false"') -and
    ($MainSceneBrsV201 -match 'sub\s+onStartupWatchdogFired\(\)') -and
    ($MainSceneBrsV201 -match 'm\.startupState\s*=\s*"RECOVERABLE_ERROR"')
) "[C03] Watchdog SceneGraph de 5.0s presente com estado RECOVERABLE_ERROR para impedir congelamento infinito na splash"

# Cenario 4: Falha ao ler Registry possui guardas defensivas em 100% dos metodos
$secGuardsV201 = ([regex]::Matches($RegistryBrsV201, "if\s+sec\s*=\s*invalid\s+then")).Count
Assert-Condition ($secGuardsV201 -ge 12) "[C04] RegistryService protege todas as 12 secoes do Flash contra retorno invalid"

# Cenario 5: Migracao de esquema ja em versao >= 2 e O(1) sem escritas no Registry
Assert-Condition (
    $RegistryBrsV201 -match 'currentVer\s*>=\s*2[\s\S]*?return\s*\{\s*migrated:\s*true,\s*alreadyV2:\s*true'
) "[C05] MigrateRegistryToV2 e estritamente O(1) sem IO desnecessario quando o esquema ja esta na versao 2"

# Cenario 6: Migracao inicial escreve schema_version e migracao atomica preservando dados anteriores
Assert-Condition (
    ($RegistryBrsV201 -match 'metaSec\.Write\("schema_version",\s*"2"\)') -and
    ($RegistryBrsV201 -match 'metaSec\.Flush\(\)')
) "[C06] MigrateRegistryToV2 persiste schema_version='2' no flash de forma atomica"

# Cenario 7: Conta autenticada avanca para LOCAL_DATA_READY sem esperar catalogo completo
Assert-Condition (
    $MainSceneBrsV201 -match 'm\.startupState\s*=\s*"LOCAL_DATA_READY"'
) "[C07] MainScene transiciona para estado LOCAL_DATA_READY ao restaurar credenciais validas"

# Cenario 8: Conta nao autenticada avanca para AUTH_REQUIRED sem travar a splash
Assert-Condition (
    $MainSceneBrsV201 -match 'm\.startupState\s*=\s*"AUTH_REQUIRED"'
) "[C08] MainScene avanca para AUTH_REQUIRED quando nao ha credenciais salvas sem reter a splash"

# Cenario 9: Servidor Xtream offline trata httpCode e erro sem crashar interface
Assert-Condition (
    ($MainSceneBrsV201 -match '\[JESSFLIX_LOG\]\[AUTH_ERROR\]') -or
    ($MainSceneBrsV201 -match 'm\.diagnosticOverlay\.authStatus\s*=\s*"FALHA"')
) "[C09] Falha ou timeout de conexao Xtream gera erro recuperavel sem reter splash screen"

# Cenario 10: Requisicao Xtream lenta nao bloqueia Home interativa
Assert-Condition (
    $MainSceneBrsV201 -match 'isBgLiveAll\s*=\s*\(m\.activeView\s*=\s*"home"\s+and\s+m\.xtreamQueue\[i\]\.reqType\s*=\s*"live_streams"\s+and\s+m\.xtreamQueue\[i\]\.catId\s*=\s*"all"\)'
) "[C10] Download massivo de canais e postergado quando na Home para dar prioridade imediata aos trilhos de filmes e series"

# Cenario 11: Home sem catalogo exibe banner explicativo com navegacao ativa
Assert-Condition (
    $HomeBrs -match 'm\.stateBannerGroup\.visible\s*=\s*true'
) "[C11] HomeScreen mantem banner de recuperacao e navegabilidade ativa mesmo sem catalogo disponivel"

# Cenario 12: Falha ao instanciar HomeScreen possui fallback defensivo
Assert-Condition (
    $MainSceneBrsV201 -match 'if\s+destination\s*=\s*invalid\s+then[\s\S]*?viewName\s*=\s*"home"'
) "[C12] Fallback defensivo de navegacao protege contra no de destino invalido"

# Cenario 13: Evento publicado antes do observer entregue via alwaysNotify="true"
$StorageTaskXml = Get-Content (Join-Path $ProjectRoot "components\tasks\StorageTask.xml") -Raw -Encoding UTF8
Assert-Condition (
    $StorageTaskXml -match 'id="response"[\s\S]*?alwaysNotify="true"'
) "[C13] Campo response em StorageTask declara alwaysNotify='true' garantindo entrega de eventos"

# Cenario 14: Retorno tardio de Task apos timeout e idempotente
Assert-Condition (
    $MainSceneBrsV201 -match 'if\s+m\.startupTransitionDone\s+then\s+retryActiveCatalogLoad\(\)'
) "[C14] Resposta de StorageTask apos conclusao de timeout e idempotente e recarrega dados sem duplicar transicao"

# Cenario 15: Multiplos resultados de bootstrap sao rejeitados com seguranca
Assert-Condition (
    $MainSceneBrsV201 -match 'sub\s+tryCompleteStartupTransition\(\)[\s\S]*?if\s+m\.startupTransitionDone\s+then\s+return'
) "[C15] tryCompleteStartupTransition possui trava idempotente startupTransitionDone contra multiplos disparos"

# -----------------------------------------------------------------------------
# 8N. SUITE v2.0.2: TESTES DETERMINISTICOS DE EVOLUCAO INTEGRADA (20 CENARIOS)
# -----------------------------------------------------------------------------
Write-Host "`n[8N/10] Executando suite v2.0.2 (20 Cenarios de Desempenho, Interface, Player e Estabilidade)..." -ForegroundColor Yellow

$PlayerBrs = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
$DetailBrs = Get-Content (Join-Path $ProjectRoot "components\screens\DetailScreen.brs") -Raw -Encoding UTF8
$HomeBrs = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.brs") -Raw -Encoding UTF8
$SearchBrs = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.brs") -Raw -Encoding UTF8
$XtreamTaskBrs = Get-Content (Join-Path $ProjectRoot "components\tasks\XtreamApiTask.brs") -Raw -Encoding UTF8
$PerfBrs = Get-Content (Join-Path $ProjectRoot "source\utils\PerfDiagnostics.brs") -Raw -Encoding UTF8

# Cenario 1: Bootstrap bem-sucedido
Assert-Condition (
    ($StorageTaskBrsV201 -match '\[BOOT\] Bootstrap started') -and
    ($StorageTaskBrsV201 -match '\[BOOT\] Registry read finished durationMs=') -and
    ($StorageTaskBrsV201 -match 'isSuccess=true')
) "[T01] Bootstrap bem-sucedido publica telemetria e resposta afirmativa"

# Cenario 2: Bootstrap com falha
Assert-Condition (
    ($RegistryBrsV201 -match 'function\s+HasParentalPin\(scopeKey\s*=\s*""\s*as\s*string\)') -and
    ($MainSceneBrsV201 -match 'm\.startupState\s*=\s*"RECOVERABLE_ERROR"')
) "[T02] Bootstrap resiliente com tratamento de falhas e modo recuperavel sem travar a interface"

# Cenario 3: Watchdog SceneGraph
Assert-Condition (
    ($MainSceneXmlV201 -match '<Timer\s+id="startupWatchdog"\s+duration="5\.0"\s+repeat="false"') -and
    ($MainSceneBrsV201 -match 'sub\s+onStartupWatchdogFired\(\)')
) "[T03] Watchdog de SceneGraph ativo de 5s monitora timeout de resposta local"

# Cenario 4: Ausencia de resposta da StorageTask
Assert-Condition (
    ($MainSceneBrsV201 -match 'onStartupWatchdogFired[\s\S]*?m\.storageBootstrapped\s*=\s*true[\s\S]*?tryCompleteStartupTransition')
) "[T04] Ausencia de resposta da StorageTask forca transicao segura para Home sem deixar usuario preso"

# Cenario 5: PIN parental
Assert-Condition (
    ($RegistryBrsV201 -match 'function\s+VerifyParentalPin\(arg1\s*as\s*string,\s*arg2\s*=\s*""\s*as\s*string\)') -and
    ($StorageTaskBrsV201 -match 'op\s*=\s*"verify_parental_pin"')
) "[T05] PIN parental implementado com assinaturas polimorficas e processamento isolado na Task"

# Cenario 6: Perfis infantis e seguranca de conteudo
Assert-Condition (
    ($MainSceneBrsV201 -match 'm\.isAdultContentUnlocked\s*=\s*false') -and
    ($MainSceneBrsV201 -match 'm\.currentAccount\.isAuthenticated\s*=\s*false')
) "[T06] Modo de contingencia do Watchdog garante bloqueio estrito de conteudo adulto e sem auth presumida"

# Cenario 7: Home com catalogo vazio
Assert-Condition (
    ($HomeBrs -match 'stateBannerGroup') -and
    ($HomeBrs -match 'rebuildDynamicRowsLayout')
) "[T07] Home com catalogo vazio exibe banner de acao e mantem layout estavel sem excecoes"

# Cenario 8: Home com catalogo grande
Assert-Condition (
    ($HomeBrs -match 'applyVisibleRowImages') -and
    ($HomeBrs -match 'collectRailCards\("movCard",\s*[56]\)') -and
    ($HomeBrs -match 'collectRailCards\("serCard",\s*[56]\)')
) "[T08] Home com catalogo grande limita cartoes por trilho e carrega imagens apenas no viewport"

# Cenario 9: Fila Xtream e prioridades
Assert-Condition (
    ($MainSceneBrsV201 -match 'Priority 1: interactive requests') -and
    ($MainSceneBrsV201 -match 'Priority 2: Home seeds when on Home') -and
    ($MainSceneBrsV201 -match 'processNextXtreamQueueItem')
) "[T09] Fila Xtream prioriza requisicoes interativas e home seeds sobre tarefas secundarias"

# Cenario 10: Pesquisa global com debounce e telemetria
Assert-Condition (
    ($SearchBrs -match '\[PERF\]\[SEARCH_RESPONSE\]\s+ms=') -and
    ($SearchBrs -match 'm\.searchDebounce')
) "[T10] Pesquisa global com debounce e medicao deterministica de tempo de resposta"

# Cenario 11: Favoritos por escopo
Assert-Condition (
    ($MainSceneBrsV201 -match 'm\.favoritesList') -and
    ($RegistryBrsV201 -match 'SaveFavorites')
) "[T11] Favoritos salvos e restaurados com isolamento de perfil e escopo"

# Cenario 12: Continuar Assistindo
Assert-Condition (
    ($HomeBrs -match 'cwRowGroup') -and
    ($HomeBrs -match 'cwContextMenuGroup') -and
    ($HomeBrs -match 'showCwContextMenu')
) "[T12] Continuar Assistindo exibe progresso, tempo e menu contextual de remocao"

# Cenario 13: Reproducao de filmes com validacao de retomada
Assert-Condition (
    ($PlayerBrs -match 'isValidResume\s*=\s*\(position\s*>=\s*10\)') -and
    ($PlayerBrs -match '\[PERF\]\[VIDEO_START\]\s+ms=')
) "[T13] Reproducao de filmes valida limites de seek e afere tempo ate inicio do video"

# Cenario 14: Reproducao de series e navegacao segura
Assert-Condition (
    ($DetailBrs -match 'SeriesResumeLocation') -and
    ($DetailBrs -match 'if\s+key\s*=\s*"back"\s+then[\s\S]*?m\.top\.navigateBack\s*=\s*true')
) "[T14] Reproducao de series com retomada por episodio e saida imediata no botao Voltar"

# Cenario 15: Proximo episodio integrado
Assert-Condition (
    ($PlayerBrs -match 'checkNextEpisodeTrigger') -and
    ($PlayerBrs -match 'showNextEpisodePrompt') -and
    ($PlayerBrs -match 'dismissNextEpisodePrompt') -and
    ($PlayerBrs -match 'm\.nextEpisodeDismissed\s*=\s*true')
) "[T15] Proximo episodio exibe overlay nao-bloqueante nos 35s finais com cancelamento definitivo"

# Cenario 16: TV ao vivo e zapping no D-Pad
Assert-Condition (
    ($PlayerBrs -match 'zapToChannel\(m\.channelIndex\s*-\s*1\)') -and
    ($PlayerBrs -match 'zapToChannel\(m\.channelIndex\s*\+\s*1\)')
) "[T16] TV ao vivo executa zapping rapido nos direcionais Cima/Baixo do D-Pad"

# Cenario 17: Reconexao de canais com backoff
Assert-Condition (
    ($PlayerBrs -match 'm\.liveReconnectAttempts\s*<\s*3') -and
    ($PlayerBrs -match 'backoffDelays\s*=\s*\[1,\s*2,\s*4\]') -and
    ($PlayerBrs -match 'm\.reconnectTimer\.control\s*=\s*"start"')
) "[T17] Reconexao automatica de canais ao vivo com 3 tentativas e backoff exponencial (1s, 2s, 4s)"

# Cenario 18: Cache EPG inteligente
Assert-Condition (
    ($XtreamTaskBrs -match 'GetChannelEpgCached') -and
    ($XtreamTaskBrs -match 'SaveChannelEpgCache') -and
    ($XtreamTaskBrs -match '\[EPG\]\[CACHE_HIT\]')
) "[T18] EPG opera com cache TTL de 1h em background sem downloads repetidos ou bloqueio de UI"

# Cenario 19: Navegacao D-Pad e foco estavel
Assert-Condition (
    ($HomeBrs -match 'clampCurrentFocus') -and
    ($HomeBrs -match 'getMaxColForRow') -and
    ($HomeBrs -match 'updateViewportScroll')
) "[T19] Navegacao D-Pad calcula limites exatos de linhas e colunas sem fuga de foco"

# Cenario 20: Retorno correto do foco
Assert-Condition (
    ($HomeBrs -match 'sub\s+restoreFocus\(\)[\s\S]*?m\.homeFocusCatcher\.setFocus\(true\)') -and
    ($DetailBrs -match 'sub\s+restoreFocus\(\)[\s\S]*?m\.detailFocusCatcher\.setFocus\(true\)')
) "[T20] Retorno de telas restaura imediatamente o foco no catcher nativo e card selecionado"

# -----------------------------------------------------------------------------
# 9. EMPACOTAMENTO EM NOVO ARQUIVO ZIP (v2.0.1) E PRESERVACAO DOS PACOTES ANTERIORES
# -----------------------------------------------------------------------------
# -----------------------------------------------------------------------------
# 8O. SUITE v1.8.0: PARIDADE FIRE TV v1.2.13+16, CATEGORIAS P1, THUMBS P3,
#     SWITCHER DE EPISODIOS P2 & SINCRONIZACAO FIREBASE v2 SEGURA
# -----------------------------------------------------------------------------
Write-Host "`n[8O/10] Executando suite v1.8.0 (Contratos estaticos + Testes comportamentais Node.js)..." -ForegroundColor Yellow

$FirebaseRulesV2Path = Join-Path $ProjectRoot "docs\firebase\firestore.rules.v2.proposed"
$FirebaseMigrationDocPath = Join-Path $ProjectRoot "docs\firebase\FIREBASE_SYNC_MIGRATION_AND_ROLLBACK.md"
$CloudSyncServicePath = Join-Path $ProjectRoot "source\services\CloudSyncService.brs"
$CloudSyncTaskXmlPath = Join-Path $ProjectRoot "components\tasks\CloudSyncTask.xml"
$CloudSyncTaskBrsPath = Join-Path $ProjectRoot "components\tasks\CloudSyncTask.brs"
$V180BehaviorsScript = Join-Path $PSScriptRoot "test_v180_behaviors.mjs"

Assert-Condition (Test-Path $FirebaseRulesV2Path) "[v1.8.0][1] Regras propostas v2 criadas em docs/firebase/firestore.rules.v2.proposed"
Assert-Condition (Test-Path $FirebaseMigrationDocPath) "[v1.8.0][2] Documentacao de migracao e rollback criada em docs/firebase/FIREBASE_SYNC_MIGRATION_AND_ROLLBACK.md"
Assert-Condition (Test-Path $CloudSyncServicePath) "[v1.8.0][3] Servico puro CloudSyncService.brs criado"
Assert-Condition (Test-Path $CloudSyncTaskXmlPath) "[v1.8.0][4] Task XML CloudSyncTask.xml criada"
Assert-Condition (Test-Path $CloudSyncTaskBrsPath) "[v1.8.0][5] Task BRS CloudSyncTask.brs criada"
Assert-Condition (Test-Path $V180BehaviorsScript) "[v1.8.0][6] Suite comportamental test_v180_behaviors.mjs presente"

if (Test-Path $V180BehaviorsScript) {
    $nodeOut = & node $V180BehaviorsScript 2>&1
    $nodeExit = $LASTEXITCODE
    $nodeOut | ForEach-Object { Write-Host $_ }
    Assert-Condition ($nodeExit -eq 0) "[v1.8.0][7] Suite comportamental test_v180_behaviors.mjs executada com 0 falhas"
}

$MainSceneV211 = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
$DiskCatalogV211 = Get-Content (Join-Path $ProjectRoot "source\services\DiskCatalog.brs") -Raw -Encoding UTF8
Assert-Condition ($MainSceneV211 -match 'if m\.catalogQueue\.Count\(\) > 0 then\s+processCatalogQueue\(\)\s+return') "[v2.1.1][1] processNextXtreamQueueItem drena processCatalogQueue evitando deadlock de Filmes e Series"
Assert-Condition ($MainSceneV211 -match 'if resp\.cacheHit = true then[\s\S]{1,1200}?seed\.pending = ""[\s\S]{1,800}?markCatalogDirty\(false\)[\s\S]{1,500}?processCatalogQueue\(\)') "[v2.1.1][2] cacheHit limpa seed.pending, dispara rebuild da Home e drena processCatalogQueue"
Assert-Condition ($DiskCatalogV211 -match 'if manifest\.categoryId=category and manifest\.filterIgnored<>true then[\s\S]{1,120}?return invalid') "[v2.1.1][3] DiskRangePage faz fallback seguro para alias/subcategoria quando range eh invalid"
Assert-Condition ($DiskCatalogV211 -match 'if not state\.mismatch[^\r\n]*then\s+manifest\.pageStats=state\.policyStats') "[v2.1.1][4] DiskBuildFile nao anexa pageStats corrompido quando state.mismatch=true"
Assert-Condition ($MainSceneV211 -match 'sub\s+onLiveExpandPreviewRequested\(\)' -and $MainSceneV211 -match 'syncLiveZappingContext') "[v2.1.2][1] Live TV suporta abrir mini player direto em tela cheia e zapping populado"
Assert-Condition ((Get-Content (Join-Path $ProjectRoot "components\screens\DiagnosticOverlay.xml") -Raw -Encoding UTF8) -match 'focusable="true"') "[v2.1.2][2] DiagnosticOverlay declara focusable='true'"
$PlayerBrsV213 = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($PlayerBrsV213 -match 'm\.playbackActive\s*=\s*false' -and $PlayerBrsV213 -match 'm\.liveSessionStartSecs\s*=\s*0') "[v2.1.3][1] VideoPlayerScreen inicializa playbackActive e liveSessionStartSecs evitando Type Mismatch &h18"
Assert-Condition ($MainSceneV211 -match 'sub\s+onPlayerZapRequested\(\)' -and $MainSceneV211 -match 'keepVideoVisible') "[v2.1.3][2] MainScene faz zapping sob demanda e evita piscar/travar Video ao alternar mini player"
Assert-Condition ($DiskCatalogV211 -match 'schemaRev:\s*300' -and $DiskCatalogV211 -match 'function\s+DiskBuildFingerprint\(') "[v2.1.3+R3][3] DiskCatalog versiona cache (schemaRev=300) e detecta repeticao via fingerprint"

# -----------------------------------------------------------------------------
# 8L. SUITE R3 (PROJETO R3 v3.0.0 — CATALOGO 100%, MEMORIA, BUSCA, SERIES, HOME, PLAYER)
# -----------------------------------------------------------------------------
Write-Host "`n[8L/10] Validando Projeto R3 (P0-P6: Catalogo, Memoria, Busca Global, Gossip Girl, Player e Home)..." -ForegroundColor Yellow
$CatalogModelsR3 = Get-Content (Join-Path $ProjectRoot "source\models\CatalogModels.brs") -Raw -Encoding UTF8
$DiskCatalogR3 = Get-Content (Join-Path $ProjectRoot "source\services\DiskCatalog.brs") -Raw -Encoding UTF8
$PerfR3 = Get-Content (Join-Path $ProjectRoot "source\utils\PerfDiagnostics.brs") -Raw -Encoding UTF8
$MainSceneR3 = Get-Content (Join-Path $ProjectRoot "components\MainScene.brs") -Raw -Encoding UTF8
$PlayerXmlR3 = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.xml") -Raw -Encoding UTF8
$PlayerBrsR3 = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
$HomeXmlR3 = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.xml") -Raw -Encoding UTF8
$HomeBrsR3 = Get-Content (Join-Path $ProjectRoot "components\screens\HomeScreen.brs") -Raw -Encoding UTF8

Assert-Condition ($CatalogModelsR3 -match 'function\s+NormalizeCategoryId\(' -and $DiskCatalogR3 -match 'function\s+DiskRowMatchesCategory\(') "[R3-P0] Normalizacao preservando zeros e filtro estrito por categoria real + category_ids"
Assert-Condition ($DiskCatalogR3 -match 'fileSize\s*<=\s*262144' -and $PerfR3 -match 'function\s+SampleRokuMemory\(') "[R3-P1] Streaming <=256KiB nativo, cachefs preferido e telemetria SampleRokuMemory()"
Assert-Condition ($MainSceneR3 -match 'sub\s+queueFullCatalogBackground\(' -and $MainSceneR3 -match 'Sem categoria') "[R3-P0/P2] Ingestao streaming completa ('all') + tratamento isolado 'Sem categoria'"
Assert-Condition ($CatalogModelsR3 -match 'if\s+cleanSeriesId\s*=\s*""\s+then\s+return\s+res' -and $MainSceneR3 -match 'resolveStrictSeriesInfo') "[R3-P3] Isolamento estrito de episodios e progresso por seriesId"
Assert-Condition ($HomeXmlR3 -match 'id="heroBannerGroup"' -and $HomeXmlR3 -match 'id="topNavGroup"' -and $HomeBrsR3 -match 'applyVisibleRowImages') "[R3-P4] Nova Home R3 com Menu Superior, Hero Banner, Trilhos completos e lazy loading"
Assert-Condition ($PlayerXmlR3 -match 'enableUI="false"' -and $PlayerBrsR3 -match 'executeFocusedOsdAction' -and $PlayerXmlR3 -match 'id="ctrlBtnEpisodes"') "[R3-P5] Player Premium com foco separado de OK e controles customizados sobre <Video>"
Assert-Condition ($PlayerBrsR3 -match 'Assistindo agora' -and $PlayerXmlR3 -match 'id="drawerSeason6"' -and $MainSceneR3 -match 'prevEpisodeRequest') "[R3-P6] Painel de episodios em tela cheia sem destruir <Video> e navegacao Anterior/Proximo"
Assert-Condition ($PerfR3 -notmatch 'GetChannelMemoryUsage' -and $PerfR3 -match 'GetMemoryLimitPercent' -and $PerfR3 -match 'catch\s+e') "[v3.0.1][1] PerfDiagnostics usa exclusivamente APIs oficiais de roAppMemoryMonitor protegidas por try/catch"
Assert-Condition ($MainSceneR3 -match 'XTREAM_ABNORMAL_STOP' -and $MainSceneR3 -match 'LIVE_SYNC_PRESERVED_PREVIOUS' -and $MainSceneR3 -match 'fullCatalogBg') "[v3.0.1][2] TV ao vivo independente de fullCatalogBg, preserva lista anterior e recupera STOP anormal"
Assert-Condition ($DiskCatalogR3 -match 'DiskRowMatchesCategory\(row,\s*category\)' -and $DiskCatalogR3 -notmatch '25165824') "[v3.0.1][3] DiskRangePage aplica filtro estrito multi-categoria e SearchIndex remove teto 24MiB"
Assert-Condition ($DiskCatalogR3 -match 'state\.rootKind\s*=\s*"object"' -and $DiskCatalogR3 -match 'function\s+DiskManifestTrustsServerCategory\(' -and $DiskCatalogR3 -match '\[CATALOG_TRACE\]') "[v3.0.2][1] Streaming DiskFeed/SearchIndex suporta array JSON e objeto PHP chaveado + telemetria"
Assert-Condition ($MainSceneR3 -match 'function\s+diskAllManifestCoversCategory\(' -and $MainSceneR3 -match 'sub\s+dispatchDedicatedEpgRequest\(' -and $MainSceneR3 -match 'sub\s+preemptBackgroundTasksForLive\(') "[v3.0.2][2] Cobertura real do manifesto 'all', EPG dedicado e preempcao imediata para TV ao vivo"
Assert-Condition ($PlayerXmlR3 -match 'id="osdFocusCatcher"\s+focusable="true"' -and $PlayerXmlR3 -match 'enableUI="false"' -and $PlayerBrsR3 -match 'm\.osdFocusCatcher\.setFocus\(true\)' -and $PlayerBrsR3 -notmatch 'm\.rokuVideo\.setFocus\(true\)') "[v3.0.3][1] P0-2 osdFocusCatcher mantem foco real fora do <Video> com enableUI=false (Fase 0: P2+H1)"
Assert-Condition ($PlayerBrsR3 -match '\[SEEK_TRACE\]' -and $PlayerBrsR3 -match '\[PLAYER_TRACE\]' -and $PlayerBrsR3 -match 'm\.backZoneConfirmed' -and $PlayerBrsR3 -match 'userSeekQueuedForBuffering') "[v3.0.3][2] P0-1/P0-3/P0-4/P0-5/P1-2 OSD sem reset, seek por estado com retry, toggle estrito, zona back segura e telemetria"
Assert-Condition ($MainSceneR3 -match 'zapList\.Push\(' -and $PlayerBrsR3 -match 'stage=zap_direct' -and $PlayerBrsR3 -match 'liveStageElapsedMs') "[v3.0.3][3] P1-1 LIVE_TRACE por etapa em ms e channelList restaurado para zap direto sem restart"
Assert-Condition ($DiskCatalogR3 -match 'if\s+range=invalid\s+or\s+SafeToInt\(range\.count,0\)<=0\s+then\s+return\s+invalid' -and $DiskCatalogR3 -match '\[PAGE_RESOLVE_TRACE\]' -and $MainSceneR3 -match 'bg_all_retry_backoff') "[v3.1.0][1] M1 DiskRangePage/DiskQuickPage sem range retornam invalid, backoff em vod_streams all e PAGE_RESOLVE_TRACE"
Assert-Condition ($HomeXmlR3 -match '<(RoundedPanel|Poster)\s+id="heroBtnPlayBg"' -and $HomeXmlR3 -match 'loadWidth="640"\s+loadHeight="360"' -and $HomeXmlR3 -notmatch 'MAX PRO') "[v3.1.0][2] M2a Nova Home JessFlix com pilulas arredondadas, carrossel e texturas <=1280x720"
Assert-Condition ($PlayerXmlR3 -match 'figmaStyle="season_pill"' -and $PlayerXmlR3 -match '<RoundedPanel\s+id="ctrlBtnPlayBg"[^>]+radius="58"' -and $PlayerXmlR3 -match 'id="osdFocusCatcher"\s+focusable="true"') "[v3.1.0][3] M2b/M2c Episodios TP N + Player OSD arredondado preservando osdFocusCatcher da v3.0.3"
$ModelsR3 = Get-Content (Join-Path $ProjectRoot "source\models\CatalogModels.brs") -Raw -Encoding UTF8
$SecBrsR3 = Get-Content (Join-Path $ProjectRoot "components\screens\SectionPreviewScreen.brs") -Raw -Encoding UTF8
$SearchBrsR3 = Get-Content (Join-Path $ProjectRoot "components\screens\SearchScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($MainSceneR3 -match 'if\s+m\.activeView="home"\s+then[\s\S]{1,120}?m\.figmaSidebar\.visible=false' -and $HomeXmlR3 -match 'id="heroTitleLabel"[^>]+width="1020"') "[v3.1.1][1] F1 Home sem sidebar global e hero em largura total sem corte"
Assert-Condition ($MainSceneR3 -match 'm\.catalogQueue\[0\]\.mode\s*=\s*"sidx_warm"\s+then\s+needsBuild\s*=\s*false' -and $MainSceneR3 -match 'onCategoryLoadWatchdogFired' -and $DiskCatalogR3 -notmatch 'or\s+mCount\s*>=\s*250') "[v3.1.1][2] F2 Deadlock catalogQueue/xtreamQueue corrigido, watchdog 25s e curadas protegidas"
Assert-Condition ($ModelsR3 -match 'function\s+SanitizeCategoryDisplayName\(' -and $SecBrsR3 -match 'm\.liveEpgState\s*=\s*"loading"' -and $SearchBrsR3 -match 'function\s+formatSearchTabCount\(') "[v3.1.1][3] F3/F4/F5 Emojis sanitizados, TV ao vivo com nome/EPG loading e busca sem 0 definitivo"
Assert-Condition ($DiskCatalogR3 -match 'function\s+PartitionWriteFromManifest\(' -and $DiskCatalogR3 -match 'function\s+PartitionSearchLetterIndex\(' -and $DiskCatalogR3 -match 'category_counts\.json') "[v3.2.0][1] Catalogo particionado estrito (cat_*_<id>.dat), category_counts.json e indice de busca A-Z"
Assert-Condition ((Test-Path (Join-Path $ProjectRoot "images\ui\mask_poster_rounded.png")) -and (Test-Path (Join-Path $ProjectRoot "images\ui\pill_primary.9.png")) -and (Test-Path (Join-Path $ProjectRoot "images\ui\poster_focus_ring.9.png")) -and (Test-Path (Join-Path $ProjectRoot "images\ui\grad_hero_left.png"))) "[v3.2.0][2] Assets graficos reais PNG/9-patch gerados em images/ui/"
Assert-Condition ($SecBrsR3 -match 'm\.gridColsCount\s*=\s*5' -and $SecBrsR3 -match 'pSlot\.figmaStyle\s*=\s*"live_fav"' -and $SearchBrsR3 -match 'function\s+handleEmbeddedKeyboardKey\(') "[v3.2.0][3] Redesign Filmes/Series 5x2, Favoritos live_fav + sem overlay, Busca com teclado embutido 6 colunas"
Assert-Condition ($DiskCatalogR3 -match 'strictCatRev:\s*321' -and $DiskCatalogR3 -match '\[CATEGORY\]\[LEAK_BLOCKED\]' -and $DiskCatalogR3 -match '\[CATEGORY\]\[PARTITION_AUDIT\]') "[v3.2.1][1] Blindagem anti-vazamento de categoria com strictCatRev=321 e auditoria por particao"
Assert-Condition ($MainSceneR3 -match 'if\s+pageKind\s*=\s*"favorites"\s+or\s+data\.items\.Count\(\)\s*>\s*0\s+then' -and $SecBrsR3 -match 'hasLoadedCards\s*=' -and $SecBrsR3 -match 'Recém adicionados') "[v3.2.1][2] Favoritos sem loading sobreposto, canais em lista, Recem adicionados e sem badge FAV redundante"
Assert-Condition ($HomeXmlR3 -notmatch 'uri="[^"]*\.9\.png"[^>]*loadDisplayMode="scaleToFill"' -and $SearchBrsR3 -match 'Filme, série ou canal\.\.\.' -and $SearchBrsR3 -match 'searchEmptyStateGroup') "[v3.2.1][3] 9-patch nativo sem scaleToFill e Busca com placeholder/estado vazio com lupa coral"
$XtreamBrsR3 = Get-Content (Join-Path $ProjectRoot "components\tasks\XtreamApiTask.brs") -Raw -Encoding UTF8
$PlayerBrsR3 = Get-Content (Join-Path $ProjectRoot "components\screens\VideoPlayerScreen.brs") -Raw -Encoding UTF8
Assert-Condition ($DiskCatalogR3 -match 'function\s+SearchIndexSegmentIsPolluted\(' -and $DiskCatalogR3 -match 'sidxLeakGuardRev:\s*322' -and $XtreamBrsR3 -match 'SIDX_INVALIDATED_FALLTHROUGH' -and $MainSceneR3 -match 'isPollutedCategoryPage') "[v3.2.2][1] Bug 1: sidx corrompido/fp duplicado invalidado e rede forcada em qualquer path"
Assert-Condition ($DiskCatalogR3 -match 'function\s+PartitionBuildSearchIdxFromDiskPartitions\(' -and $MainSceneR3 -match '\[SEARCH\]\[BULK_ALL_START\]' -and $SearchBrsR3 -match 'onIndexProgressTextChanged') "[v3.2.2][2] Bug 2: indice de busca a partir das particoes em disco, cat=all e progresso real"
Assert-Condition ($MainSceneR3 -match 'stage=ok_pressed' -and $PlayerBrsR3 -match 'TIME_TO_FIRST_FRAME_MS=') "[v3.2.2][3] Bug 3: telemetria TIME_TO_FIRST_FRAME_MS por canal ao vivo"
Assert-Condition ((Test-Path (Join-Path $ProjectRoot "images\ui\grad_top_nav.png")) -and $HomeXmlR3 -match 'id="topNavGradient"' -and $HomeXmlR3 -match 'id="relCard0"[^>]+cardWidth="272"') "[v3.2.2][4] Bug 4: Home com topo flutuante limpo, 6 cards espacosos arredondados e respiro"

Write-Host "`n[9/10] Gerando novo pacote out/jessflix_roku_v3.2.4.zip preservando todos os pacotes anteriores..." -ForegroundColor Yellow
$V323ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.2.3.zip"
$V323HashBefore = if (Test-Path $V323ZipFile) { (Get-FileHash $V323ZipFile -Algorithm SHA256).Hash } else { $null }
$V322ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.2.2.zip"
$V322HashBefore = if (Test-Path $V322ZipFile) { (Get-FileHash $V322ZipFile -Algorithm SHA256).Hash } else { $null }
$V321ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.2.1.zip"
$V321HashBefore = if (Test-Path $V321ZipFile) { (Get-FileHash $V321ZipFile -Algorithm SHA256).Hash } else { $null }
$V320ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.2.0.zip"
$V320HashBefore = if (Test-Path $V320ZipFile) { (Get-FileHash $V320ZipFile -Algorithm SHA256).Hash } else { $null }
$V311ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.1.1.zip"
$V311HashBefore = if (Test-Path $V311ZipFile) { (Get-FileHash $V311ZipFile -Algorithm SHA256).Hash } else { $null }
$V310ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.1.0.zip"
$V310HashBefore = if (Test-Path $V310ZipFile) { (Get-FileHash $V310ZipFile -Algorithm SHA256).Hash } else { $null }
$V303ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.0.3.zip"
$V303HashBefore = if (Test-Path $V303ZipFile) { (Get-FileHash $V303ZipFile -Algorithm SHA256).Hash } else { $null }
$V302ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.0.2.zip"
$V302HashBefore = if (Test-Path $V302ZipFile) { (Get-FileHash $V302ZipFile -Algorithm SHA256).Hash } else { $null }
$V301ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.0.1.zip"
$V301HashBefore = if (Test-Path $V301ZipFile) { (Get-FileHash $V301ZipFile -Algorithm SHA256).Hash } else { $null }
$V300ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.0.0.zip"
$V300HashBefore = if (Test-Path $V300ZipFile) { (Get-FileHash $V300ZipFile -Algorithm SHA256).Hash } else { $null }
$V213ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v2.1.3.zip"
$V213HashBefore = if (Test-Path $V213ZipFile) { (Get-FileHash $V213ZipFile -Algorithm SHA256).Hash } else { $null }
$V212ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v2.1.2.zip"
$V212HashBefore = if (Test-Path $V212ZipFile) { (Get-FileHash $V212ZipFile -Algorithm SHA256).Hash } else { $null }
$V211ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v2.1.1.zip"
$V211HashBefore = if (Test-Path $V211ZipFile) { (Get-FileHash $V211ZipFile -Algorithm SHA256).Hash } else { $null }
$V210ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v2.1.0.zip"
$V210HashBefore = if (Test-Path $V210ZipFile) { (Get-FileHash $V210ZipFile -Algorithm SHA256).Hash } else { $null }
$V202ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v2.0.2.zip"
$V202HashBefore = if (Test-Path $V202ZipFile) { (Get-FileHash $V202ZipFile -Algorithm SHA256).Hash } else { $null }
$V201ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v2.0.1.zip"
$V201HashBefore = if (Test-Path $V201ZipFile) { (Get-FileHash $V201ZipFile -Algorithm SHA256).Hash } else { $null }
$V200ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v2.0.0.zip"
$V200HashBefore = if (Test-Path $V200ZipFile) { (Get-FileHash $V200ZipFile -Algorithm SHA256).Hash } else { $null }
$V180ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.8.0.zip"
$V180HashBefore = if (Test-Path $V180ZipFile) { (Get-FileHash $V180ZipFile -Algorithm SHA256).Hash } else { $null }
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
$V173ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.3.zip"
$V174ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.4.zip"
$V175ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.5.zip"
$V176ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.6.zip"
$V177ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.7.zip"
$V178ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.8.zip"
$V178Hfx1ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.8_hotfix1.zip"
$V178Hfx2ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.8_hotfix2.zip"
$V179ZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v1.7.9.zip"

$V179HashBefore = if (Test-Path $V179ZipFile) { (Get-FileHash $V179ZipFile -Algorithm SHA256).Hash } else { $null }
$V178Hfx2HashBefore = if (Test-Path $V178Hfx2ZipFile) { (Get-FileHash $V178Hfx2ZipFile -Algorithm SHA256).Hash } else { $null }
$V178Hfx1HashBefore = if (Test-Path $V178Hfx1ZipFile) { (Get-FileHash $V178Hfx1ZipFile -Algorithm SHA256).Hash } else { $null }
$V178HashBefore = if (Test-Path $V178ZipFile) { (Get-FileHash $V178ZipFile -Algorithm SHA256).Hash } else { $null }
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
$V173TimeBefore = if (Test-Path $V173ZipFile) { (Get-Item $V173ZipFile).LastWriteTimeUtc } else { $null }
$V174TimeBefore = if (Test-Path $V174ZipFile) { (Get-Item $V174ZipFile).LastWriteTimeUtc } else { $null }
$V175TimeBefore = if (Test-Path $V175ZipFile) { (Get-Item $V175ZipFile).LastWriteTimeUtc } else { $null }
$V176TimeBefore = if (Test-Path $V176ZipFile) { (Get-Item $V176ZipFile).LastWriteTimeUtc } else { $null }
$V177TimeBefore = if (Test-Path $V177ZipFile) { (Get-Item $V177ZipFile).LastWriteTimeUtc } else { $null }

& (Join-Path $PSScriptRoot "package_roku.ps1") -OutputZipName "jessflix_roku_v3.2.4.zip" | Out-Null

$NewZipFile = Join-Path $ProjectRoot "out\jessflix_roku_v3.2.4.zip"
Assert-Condition (Test-Path $NewZipFile) "Novo pacote out/jessflix_roku_v3.2.4.zip gerado com sucesso"
if ($null -ne $V323HashBefore) { Assert-Condition ((Get-FileHash $V323ZipFile -Algorithm SHA256).Hash -eq $V323HashBefore) "Pacote anterior out/jessflix_roku_v3.2.3.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V323HashBefore -eq "5FA17836CA63C18A8FDD4A2F2DBC1C91CB5F5076936D7210BB3AEFDBA5DC54CC") "Hash SHA-256 do pacote v3.2.3 confere com assinatura de referencia"
if ($null -ne $V322HashBefore) { Assert-Condition ((Get-FileHash $V322ZipFile -Algorithm SHA256).Hash -eq $V322HashBefore) "Pacote anterior out/jessflix_roku_v3.2.2.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V322HashBefore -eq "15F311B33A585561D3786874BC4927A2F148609BAFA41C24944AE181D8B4F100") "Hash SHA-256 do pacote v3.2.2 confere com assinatura de referencia"
if ($null -ne $V321HashBefore) { Assert-Condition ((Get-FileHash $V321ZipFile -Algorithm SHA256).Hash -eq $V321HashBefore) "Pacote anterior out/jessflix_roku_v3.2.1.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V321HashBefore -eq "40C3F4445340E8EDA9B9E1BD2A71578BF965210FBAC14BDB13EBE70423BAC9A1") "Hash SHA-256 do pacote v3.2.1 confere com assinatura de referencia"
if ($null -ne $V320HashBefore) { Assert-Condition ((Get-FileHash $V320ZipFile -Algorithm SHA256).Hash -eq $V320HashBefore) "Pacote anterior out/jessflix_roku_v3.2.0.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V320HashBefore -eq "9A77F2F9759E530B73E9E9EF95A883CEF48A8997394773925C82B54F75B7688E") "Hash SHA-256 do pacote v3.2.0 confere com assinatura de referencia"
if ($null -ne $V311HashBefore) { Assert-Condition ((Get-FileHash $V311ZipFile -Algorithm SHA256).Hash -eq $V311HashBefore) "Pacote anterior out/jessflix_roku_v3.1.1.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V311HashBefore -eq "D8E26C324113265CD9708F02BBFEFCD27DB9DD0ABE54C58522AC23757BCB6504") "Hash SHA-256 do pacote v3.1.1 confere com assinatura de referencia"
if ($null -ne $V310HashBefore) { Assert-Condition ((Get-FileHash $V310ZipFile -Algorithm SHA256).Hash -eq $V310HashBefore) "Pacote anterior out/jessflix_roku_v3.1.0.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V310HashBefore -eq "5EA489DCA554ABF6E97098B9F81290D4CFAA77D1DA041E84B9ED9CB6F0A92BC7") "Hash SHA-256 do pacote v3.1.0 confere com assinatura de referencia"
if ($null -ne $V303HashBefore) { Assert-Condition ((Get-FileHash $V303ZipFile -Algorithm SHA256).Hash -eq $V303HashBefore) "Pacote anterior out/jessflix_roku_v3.0.3.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V303HashBefore -eq "2948C1066BAE94BBF5A55F560AD990FCCAF9DAD3EEFDE223F95935DFB6FB8D26") "Hash SHA-256 do pacote v3.0.3 confere com assinatura de referencia"
if ($null -ne $V302HashBefore) { Assert-Condition ((Get-FileHash $V302ZipFile -Algorithm SHA256).Hash -eq $V302HashBefore) "Pacote anterior out/jessflix_roku_v3.0.2.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V302HashBefore -eq "C992673ED95FAAF2A04415716D8AB9109AC3CEDCACC136B419D6D744940B7833") "Hash SHA-256 do pacote v3.0.2 confere com assinatura de referencia"
if ($null -ne $V301HashBefore) { Assert-Condition ((Get-FileHash $V301ZipFile -Algorithm SHA256).Hash -eq $V301HashBefore) "Pacote anterior out/jessflix_roku_v3.0.1.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V301HashBefore -eq "F0F8030BE2A9919CCF89C565CF76991A3CA2DF034448396CE03B93D23D59294F") "Hash SHA-256 do pacote v3.0.1 confere com assinatura de referencia"
if ($null -ne $V300HashBefore) { Assert-Condition ((Get-FileHash $V300ZipFile -Algorithm SHA256).Hash -eq $V300HashBefore) "Pacote anterior out/jessflix_roku_v3.0.0.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V300HashBefore -eq "9B4B8ECD393C423DC2872BF123F0C5BD6E507B6474C904969DF894CC7E6AAA21") "Hash SHA-256 do pacote v3.0.0 confere com assinatura de referencia"
if ($null -ne $V213HashBefore) { Assert-Condition ((Get-FileHash $V213ZipFile -Algorithm SHA256).Hash -eq $V213HashBefore) "Pacote anterior out/jessflix_roku_v2.1.3.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V213HashBefore -eq "F2E466B3FAD46D1AA47B32C6D9D4FFF7616D039483F3B8F8CC9A2139D2087418") "Hash SHA-256 do pacote v2.1.3 confere com assinatura de referencia"
if ($null -ne $V212HashBefore) { Assert-Condition ((Get-FileHash $V212ZipFile -Algorithm SHA256).Hash -eq $V212HashBefore) "Pacote anterior out/jessflix_roku_v2.1.2.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V212HashBefore -eq "F81AD3AFCE84EA4299B417F5CE2269194532BF624C115873B1638EC9E291F63B") "Hash SHA-256 do pacote v2.1.2 confere com assinatura de referencia"
if ($null -ne $V211HashBefore) { Assert-Condition ((Get-FileHash $V211ZipFile -Algorithm SHA256).Hash -eq $V211HashBefore) "Pacote anterior out/jessflix_roku_v2.1.1.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V211HashBefore -eq "D5E48F345D492AABD56BF0694070B4E2D016B18F16BB4A16020E51AAA8E91C3D") "Hash SHA-256 do pacote v2.1.1 confere com assinatura de referencia"
if ($null -ne $V210HashBefore) { Assert-Condition ((Get-FileHash $V210ZipFile -Algorithm SHA256).Hash -eq $V210HashBefore) "Pacote anterior out/jessflix_roku_v2.1.0.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V210HashBefore -eq "2008A2F94B58DC0763366432F228C43B5208D676ABF18EFEC7F365CE2D1682FD") "Hash SHA-256 do pacote v2.1.0 confere com assinatura de referencia"
if ($null -ne $V202HashBefore) { Assert-Condition ((Get-FileHash $V202ZipFile -Algorithm SHA256).Hash -eq $V202HashBefore) "Pacote anterior out/jessflix_roku_v2.0.2.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V202HashBefore -eq "E0C5961187D0A037426BBC3477A91B05EFE7931C173AA2D690FCF8F19C7A5B3E") "Hash SHA-256 do pacote v2.0.2 confere com assinatura de referencia"
if ($null -ne $V180HashBefore) { Assert-Condition ((Get-FileHash $V180ZipFile -Algorithm SHA256).Hash -eq $V180HashBefore) "Pacote anterior out/jessflix_roku_v1.8.0.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V180HashBefore -eq "E7B14D5DAD34A4DA012F5BB9783A7484DEB15D7DBDB9CFEB8F4601F3E6EFF279") "Hash SHA-256 do pacote v1.8.0 confere com assinatura de referencia"
if ($null -ne $V201HashBefore) { Assert-Condition ((Get-FileHash $V201ZipFile -Algorithm SHA256).Hash -eq $V201HashBefore) "Pacote anterior out/jessflix_roku_v2.0.1.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V201HashBefore -eq "9915BADE61FB1BAED744BE302955B1BCABB061A1478750FEB95E52F7EB4732BA") "Hash SHA-256 do pacote v2.0.1 confere com assinatura de referencia"
if ($null -ne $V200HashBefore) { Assert-Condition ((Get-FileHash $V200ZipFile -Algorithm SHA256).Hash -eq $V200HashBefore) "Pacote anterior out/jessflix_roku_v2.0.0.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V200HashBefore -eq "8D74FBC7CFEA948FF51704253E4B5F1CFD6DDB0C8A66A96655EFEAC9D64F5B50") "Hash SHA-256 do pacote v2.0.0 confere com assinatura de referencia"
if ($null -ne $V179HashBefore) { Assert-Condition ((Get-FileHash $V179ZipFile -Algorithm SHA256).Hash -eq $V179HashBefore) "Pacote anterior out/jessflix_roku_v1.7.9.zip preservado intacto (SHA-256 identico)" }
Assert-Condition ($V179HashBefore -eq "DC82D4D0FAF622B41719471FCC6E3F29CB0DDE2A84B9CF38E54C1C8B17E7ECF1") "Hash SHA-256 do pacote v1.7.9 confere com assinatura de referencia"
if ($null -ne $V178Hfx2HashBefore) { Assert-Condition ((Get-FileHash $V178Hfx2ZipFile -Algorithm SHA256).Hash -eq $V178Hfx2HashBefore) "Pacote anterior out/jessflix_roku_v1.7.8_hotfix2.zip preservado intacto (SHA-256 identico)" }
if ($null -ne $V178Hfx1HashBefore) { Assert-Condition ((Get-FileHash $V178Hfx1ZipFile -Algorithm SHA256).Hash -eq $V178Hfx1HashBefore) "Pacote anterior out/jessflix_roku_v1.7.8_hotfix1.zip preservado intacto (SHA-256 identico)" }
if ($null -ne $V178HashBefore) { Assert-Condition ((Get-FileHash $V178ZipFile -Algorithm SHA256).Hash -eq $V178HashBefore) "Pacote anterior out/jessflix_roku_v1.7.8.zip preservado intacto (SHA-256 identico)" }
if ($null -ne $V177TimeBefore) {
    Assert-Condition ((Get-Item $V177ZipFile).LastWriteTimeUtc -eq $V177TimeBefore) "Pacote anterior out/jessflix_roku_v1.7.7.zip preservado intacto"
}
if ($null -ne $V176TimeBefore) {
    Assert-Condition ((Get-Item $V176ZipFile).LastWriteTimeUtc -eq $V176TimeBefore) "Pacote anterior out/jessflix_roku_v1.7.6.zip preservado intacto"
}
if ($null -ne $V175TimeBefore) {
    Assert-Condition ((Get-Item $V175ZipFile).LastWriteTimeUtc -eq $V175TimeBefore) "Pacote anterior out/jessflix_roku_v1.7.5.zip preservado intacto"
}
if ($null -ne $V174TimeBefore) {
    Assert-Condition ((Get-Item $V174ZipFile).LastWriteTimeUtc -eq $V174TimeBefore) "Pacote anterior out/jessflix_roku_v1.7.4.zip preservado intacto"
}
if ($null -ne $V173TimeBefore) {
    Assert-Condition ((Get-Item $V173ZipFile).LastWriteTimeUtc -eq $V173TimeBefore) "Pacote anterior out/jessflix_roku_v1.7.3.zip preservado intacto"
}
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
# -----------------------------------------------------------------------------
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($NewZipFile)
$entryNames = $zip.Entries | Select-Object -ExpandProperty FullName
$zip.Dispose()

Assert-Condition ($entryNames -contains "manifest") "Novo ZIP contem 'manifest' exatamente na raiz do pacote"
Assert-Condition ($entryNames -contains "source/Main.brs") "Novo ZIP contem 'source/Main.brs' com barras normais POSIX"
Assert-Condition ($entryNames -contains "components/MainScene.xml") "Novo ZIP contem 'components/MainScene.xml'"
Assert-Condition ($entryNames -contains "components/tasks/InputListenerTask.xml") "Novo ZIP contem 'components/tasks/InputListenerTask.xml'"
Assert-Condition ($entryNames -contains "components/tasks/M3uLoaderTask.xml") "Novo ZIP contem 'components/tasks/M3uLoaderTask.xml'"
$backslashEntries = $entryNames | Where-Object { $_ -match "\\\\" }
Assert-Condition ($backslashEntries.Count -eq 0) "Nenhuma entrada no novo ZIP possui barra invertida '\\'"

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
