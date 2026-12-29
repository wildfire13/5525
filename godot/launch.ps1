[CmdletBinding()]
param([switch]$Check,[switch]$SmokeTest)
$ErrorActionPreference = 'Stop'
$projectRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$script:ProjectGodotFallback = ''
function Read-RuntimePaths {
    $shared = [Environment]::GetEnvironmentVariable('AKI_SHARED_ENV_FILE')
    $explicitShared = ($null -ne $shared)
    if ($explicitShared) {
        $absolute = [IO.Path]::IsPathRooted($shared)
        if ([Environment]::OSVersion.Platform -eq 'Win32NT') {
            $absolute = $shared -match '^(?:[A-Za-z]:[\\/]|[\\/]{2})'
        }
        if (!$absolute) {
            throw 'Set AKI_SHARED_ENV_FILE to an absolute filename.'
        }
    } elseif ([Environment]::OSVersion.Platform -eq 'Win32NT') {
        $shared = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'windows-shared-env.txt') -Raw).Trim()
    }
    $keys = @('GODOT_BIN','NATIVE5525_NODE','NATIVE5525_PYTHON')
    $selected = @{}
    $projectEnv = Join-Path $projectRoot '.env'
    foreach ($file in @($shared, $projectEnv)) {
        if (!$file) { continue }
        if ($selected.Count -eq $keys.Count -and ($explicitShared -or $file -ne $projectEnv)) { continue }
        if ([IO.Directory]::Exists($file)) { throw 'Set the dotenv path to a file.' }
        if (![IO.File]::Exists($file)) { continue }
        $entries = @{}
        foreach ($line in [IO.File]::ReadLines($file)) {
            $parts = $line -split '=', 2
            $key = $parts[0].Trim()
            if ($parts.Count -lt 2 -or $key -cnotin $keys) { continue }
            $value = $parts[1].Trim()
            if ($value.StartsWith('"') -or $value.StartsWith("'")) {
                if ($value.Length -lt 2 -or $value[-1] -ne $value[0]) { throw "Invalid .env quotes: $key" }
                $value = $value.Substring(1, $value.Length - 2)
            }
            if ($selected.ContainsKey($key)) {
                if (!$explicitShared -and $file -eq $projectEnv -and $key -ceq 'GODOT_BIN' -and ![string]::IsNullOrWhiteSpace($value)) {
                    $script:ProjectGodotFallback = [IO.Path]::GetFullPath([IO.Path]::Combine([IO.Path]::GetDirectoryName($file), $value))
                }
                continue
            }
            if ($entries.ContainsKey($key)) { throw "Duplicate .env setting: $key" }
            $entries[$key] = $value
        }
        foreach ($key in $entries.Keys) {
            $selected[$key] = @($entries[$key], [IO.Path]::GetDirectoryName($file))
        }
    }
    foreach ($key in $keys) {
        if ($selected.ContainsKey($key)) { $value, $base = $selected[$key] }
        else {
            $value = [Environment]::GetEnvironmentVariable($key)
            if ($null -eq $value) { continue }
            $base = $projectRoot
        }
        if ([string]::IsNullOrWhiteSpace($value)) { throw "Set $key to an executable path." }
        $path = [IO.Path]::GetFullPath([IO.Path]::Combine($base, $value))
        if (![IO.File]::Exists($path)) { throw "Executable for $key was not found. Check the configured path." }
        [Environment]::SetEnvironmentVariable($key, $path)
    }
}
function Probe([string]$Program,[string[]]$Arguments) {
    $output = & $Program @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Probe failed: $Program" }
    return (($output | ForEach-Object { "$_" }) -join "`n").Trim()
}
function Command-Path([string]$Name) {
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    return ''
}
function Existing-Path([string]$Path) {
    if ($Path -and (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [System.IO.Path]::GetFullPath($Path)
    }
    return ''
}
try {
    Read-RuntimePaths
    foreach ($relative in @('godot/project.godot','native/bridge.cjs','native/godot_files.py','native/master-data.cjs','native/master_data.py','native/data/master.sqlite','native/assets/music/manifest.json','godot/assets/music/trial_overrides.json')) {
        if (-not (Test-Path -LiteralPath (Join-Path $projectRoot $relative) -PathType Leaf)) {
            throw "Missing project file: $relative. Keep the godot and native folders together."
        }
    }
    $nodeCandidates = @()
    if ($env:NATIVE5525_NODE) { $nodeCandidates = @($env:NATIVE5525_NODE) }
    else { $nodeCandidates = @((Command-Path 'node'),(Join-Path $env:ProgramFiles 'nodejs/node.exe')) }
    $nodePath = ''; $nodeVersion = ''
    foreach ($candidate in $nodeCandidates) {
        $resolved = Existing-Path $candidate
        if (-not $resolved) { continue }
        try {
            $version = Probe $resolved @('-p','process.versions.node')
            if ([int]($version.Split('.')[0]) -ge 22) { $nodePath=$resolved; $nodeVersion=$version; break }
        } catch { }
    }
    if (-not $nodePath) { throw 'Node.js 22+ was not found. Set NATIVE5525_NODE to its full executable path.' }

    $pythonCandidates = @()
    if ($env:NATIVE5525_PYTHON) { $pythonCandidates = @($env:NATIVE5525_PYTHON) }
    else {
        $pythonCandidates += (Command-Path 'python')
        $pyPath = Command-Path 'py'
        if ($pyPath) { try { $pythonCandidates += (Probe $pyPath @('-3','-c','import sys; print(sys.executable)')) } catch { } }
    }
    $pythonPath=''; $pythonInfo=$null
    foreach ($candidate in $pythonCandidates) {
        $resolved = Existing-Path $candidate
        if (-not $resolved) { continue }
        try {
            # File-based probe: Windows PowerShell strips embedded native argument quotes.
            $info = (Probe $resolved @('-X','utf8','-B',(Join-Path $projectRoot 'native/master_data.py'),'probe')) | ConvertFrom-Json
            $pythonPath=$resolved; $pythonInfo=$info; break
        } catch { }
    }
    if (-not $pythonPath) { throw 'Python 3.10+ with Pillow and SQLite JSON/foreign-key support was not found. Set NATIVE5525_PYTHON to its full executable path.' }

    # Validate the shipped master read-only before opening the game or a save.
    try {
        $null = Probe $pythonPath @('-X','utf8','-B',(Join-Path $projectRoot 'native/master_data.py'),'read','--db',(Join-Path $projectRoot 'native/data/master.sqlite'))
    } catch {
        throw 'Master data could not be read. Restore native/data/master.sqlite from the matching game distribution. Existing saves were not changed.'
    }

    $godotCandidates = @(); $godotSource = ''; $godotConfiguredValue = ''
    if (-not [string]::IsNullOrWhiteSpace($env:GODOT_BIN)) {
        $godotConfiguredValue = $env:GODOT_BIN
        $godotCandidates = @($godotConfiguredValue)
        if (-not [string]::IsNullOrWhiteSpace($script:ProjectGodotFallback) -and $script:ProjectGodotFallback -ne $godotConfiguredValue) {
            $godotCandidates += $script:ProjectGodotFallback
        }
        $godotSource = 'GODOT_BIN'
    } else {
        $localConfig = Join-Path $projectRoot 'godot/launcher.local.json'
        if (Test-Path -LiteralPath $localConfig -PathType Leaf) {
            try {
                $configuration = Get-Content -LiteralPath $localConfig -Raw -Encoding UTF8 | ConvertFrom-Json
                $godotConfiguredValue = [string]$configuration.godot_bin
                if ([string]::IsNullOrWhiteSpace($godotConfiguredValue)) {
                    throw "The file must contain a non-empty string field 'godot_bin'."
                }
                if (-not [System.IO.Path]::IsPathRooted($godotConfiguredValue)) {
                    $godotConfiguredValue = Join-Path $projectRoot $godotConfiguredValue
                }
                $godotCandidates = @($godotConfiguredValue)
                $godotSource = 'godot/launcher.local.json'
            } catch {
                throw "Invalid Godot path configuration at $localConfig. Expected JSON with a non-empty string field 'godot_bin'. $($_.Exception.Message)"
            }
        }
    }
    if (-not $godotSource) {
        $godotCandidates += (Command-Path 'godot')
        $godotCandidates += (Command-Path 'godot4')
        $runtimeRoot = Join-Path $projectRoot 'runtime/godot'
        $runtimeFolders = @($runtimeRoot)
        if (Test-Path -LiteralPath $runtimeRoot -PathType Container) {
            $runtimeFolders += @(Get-ChildItem -LiteralPath $runtimeRoot -Directory -Filter 'Godot*' | Sort-Object Name -Descending | Select-Object -ExpandProperty FullName)
        }
        $existingDemoRoot = Join-Path (Split-Path $projectRoot -Parent) '5525'
        if (Test-Path -LiteralPath $existingDemoRoot -PathType Container) {
            $runtimeFolders += @(Get-ChildItem -LiteralPath $existingDemoRoot -Directory -Filter 'Godot*' | Sort-Object Name -Descending | Select-Object -ExpandProperty FullName)
        }
        foreach ($folder in $runtimeFolders) {
            if (Test-Path -LiteralPath $folder -PathType Container) {
                $godotCandidates += @(Get-ChildItem -LiteralPath $folder -File -Filter '*_console.exe' | Sort-Object Name -Descending | Select-Object -ExpandProperty FullName)
            }
        }
    }
    $godotPath=''; $godotVersion=''
    foreach ($candidate in $godotCandidates) {
        $resolved = Existing-Path $candidate
        if (-not $resolved) { continue }
        try {
            $version = Probe $resolved @('--version')
            if ($version -match '^4\.7\.') { $godotPath=$resolved; $godotVersion=$version; break }
        } catch { }
    }
    if (-not $godotPath -and $godotSource) { throw "The configured Godot path from $godotSource was not found or is not Godot 4.7.x." }
    if (-not $godotPath) { throw 'Godot 4.7.x was not found. Set GODOT_BIN or configure godot/launcher.local.json. Nothing was downloaded.' }
    $report = [ordered]@{
        project=$projectRoot
        godot=@{path=$godotPath;version=$godotVersion}
        node=@{path=$nodePath;version=$nodeVersion}
        python=@{path=$pythonPath;version=$pythonInfo.python;pillow=$pythonInfo.pillow;sqlite=$pythonInfo.sqlite}
        installedNothing=$true
    }
    if ($Check) { $report | ConvertTo-Json -Depth 4; exit 0 }
    # The deterministic fixture switch must never reach a launched game.
    $env:NATIVE5525_TEST_LEGACY_BALANCE=$null
    $env:NATIVE5525_NODE=$nodePath
    $env:NATIVE5525_PYTHON=$pythonPath
    $env:PYTHONUTF8='1'
    $env:PYTHONDONTWRITEBYTECODE='1'
    # Source checkouts contain import recipes, not the generated .godot cache.
    # Run the incremental importer on every launch, including after a Git pull.
    $importLog = [System.IO.Path]::GetTempFileName()
    $importArgs=@('--headless','--path',(Join-Path $projectRoot 'godot'),'--editor','--import')
    $savedErrorPreference = $ErrorActionPreference
    try {
        # Windows PowerShell represents native stderr as error records. Capture
        # them without aborting before Godot finishes and supplies its exit code.
        $ErrorActionPreference = 'Continue'
        & $godotPath @importArgs > $importLog 2>&1
        $importExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $savedErrorPreference
    }
    $importOutput = Get-Content -LiteralPath $importLog -Raw
    if ($importExit -ne 0 -or $importOutput -match '(?m)(^|\s)(SCRIPT ERROR:|ERROR:)') {
        [Console]::Error.WriteLine('[5525] Asset import failed. Log: '+$importLog)
        [Console]::Error.WriteLine($importOutput)
        if ($importExit -ne 0) { exit $importExit }
        exit 1
    }
    Remove-Item -LiteralPath $importLog
    $godotArgs=@('--path',(Join-Path $projectRoot 'godot'))
    if ($SmokeTest) { $godotArgs+=@('--headless','--audio-driver','Dummy','--script','res://tests/launcher_smoke.gd') }
    & $godotPath @godotArgs
    exit $LASTEXITCODE
} catch {
    [Console]::Error.WriteLine('[5525] '+$_.Exception.Message)
    exit 1
}
