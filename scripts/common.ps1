$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:GameModeValue = 'AutoGameModeEnabled'
$script:FanKeys = 'fan_profile_cpu_0','fan_profile_gpu_0','fan_profile_cpu_2','fan_profile_gpu_2'
$script:RuntimeKeys = 'start_count','performance_mode','performance_0','performance_1'

function Resolve-LocalPath([string]$Path) {
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Resolve-PatchPaths($ConfigPath, $BackupDir, $RegistryPath, $PlanPath) {
    if (-not $ConfigPath) { $ConfigPath = Join-Path $env:APPDATA 'GHelper\config.json' }
    if (-not $BackupDir) { $BackupDir = Join-Path $script:RepoRoot 'backup' }
    if (-not $RegistryPath) { $RegistryPath = 'HKCU:\Software\Microsoft\GameBar' }
    if (-not $PlanPath) { $PlanPath = Join-Path $script:RepoRoot 'plan.json' }
    [pscustomobject]@{
        Config = (Resolve-LocalPath $ConfigPath)
        Backup = (Resolve-LocalPath $BackupDir)
        Registry = $RegistryPath
        Plan = (Resolve-LocalPath $PlanPath)
    }
}

function Assert-PatchPaths($Paths, $RegistryStateFile) {
    $files = @($Paths.Config, $Paths.Plan)
    if ($RegistryStateFile) { $files += (Resolve-LocalPath $RegistryStateFile) }
    $backupPrefix = $Paths.Backup.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    if (@($files | Sort-Object -Unique).Count -ne $files.Count) {
        throw 'Config, plan and simulated registry must use different files.'
    }
    foreach ($file in $files) {
        if ($file -eq $Paths.Backup -or $file.StartsWith($backupPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Config, plan and simulated registry must be outside the backup directory.'
        }
    }
}

function Read-Json($Path) {
    $raw = [IO.File]::ReadAllText($Path)
    if ($raw.TrimStart() -notmatch '^\{') { throw "Expected a JSON object in $Path" }
    $result = ConvertFrom-Json -InputObject $raw -ErrorAction Stop
    if ($null -eq $result) { throw "Empty JSON object input in $Path" }
    $result
}

function Write-AtomicBytes($Path, [byte[]]$Bytes) {
    $Path = (Resolve-LocalPath $Path)
    $parentPath = [IO.Path]::GetDirectoryName($Path)
    [void][IO.Directory]::CreateDirectory($parentPath)
    $temporary = Join-Path $parentPath ('.' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllBytes($temporary, $Bytes)
        if ([IO.File]::Exists($Path)) {
            [IO.File]::Replace($temporary, $Path, [System.Management.Automation.Language.NullString]::Value)
        } else {
            [IO.File]::Move($temporary, $Path)
        }
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Write-Json($Path, $Value) {
    $encoding = New-Object Text.UTF8Encoding($false)
    $json = ConvertTo-Json -InputObject $Value -Depth 100
    Write-AtomicBytes $Path ($encoding.GetBytes($json + [Environment]::NewLine))
}

function Get-Sha256($Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
}

function Get-GameModeSubkey($RegistryPath) {
    if ($RegistryPath -notmatch '^HKCU:\\(Software\\.+)$') {
        throw 'RegistryPath must be a key below HKCU:\Software.'
    }
    $Matches[1]
}

function Read-GameMode($RegistryPath, $RegistryStateFile) {
    if ($RegistryStateFile) {
        if (Test-Path -LiteralPath $RegistryStateFile) {
            $state = Read-Json $RegistryStateFile
            if ($state.exists -isnot [bool] -or ($state.exists -and $state.value -isnot [int])) {
                throw 'Invalid simulated Game Mode state.'
            }
            return $state
        }
        return [pscustomobject]@{ keyExists = $false; exists = $false; value = $null }
    }
    $subkey = Get-GameModeSubkey $RegistryPath
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($subkey, $false)
    if ($null -eq $key) {
        return [pscustomobject]@{ keyExists = $false; exists = $false; value = $null }
    }
    try {
        $exists = $key.GetValueNames() -contains $script:GameModeValue
        $value = $null
        if ($exists) {
            if ($key.GetValueKind($script:GameModeValue) -ne [Microsoft.Win32.RegistryValueKind]::DWord) {
                throw 'Game Mode value has an unexpected registry type. Resolve it before applying the patch.'
            }
            $value = $key.GetValue($script:GameModeValue)
        }
        [pscustomobject]@{ keyExists = $true; exists = $exists; value = $value }
    } finally { $key.Dispose() }
}

function Write-GameMode($RegistryPath, $RegistryStateFile, $State) {
    if ($RegistryStateFile) {
        Write-Json $RegistryStateFile $State
        return
    }
    $subkey = Get-GameModeSubkey $RegistryPath
    if ($State.exists) {
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($subkey)
    } else {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($subkey, $true)
    }
    if ($null -eq $key) { return }
    try {
        if ($State.exists) {
            $key.SetValue($script:GameModeValue, [int]$State.value, [Microsoft.Win32.RegistryValueKind]::DWord)
        } else {
            $key.DeleteValue($script:GameModeValue, $false)
        }
        $removeEmptyKey = -not $State.keyExists -and $key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0
    } finally { $key.Dispose() }
    if ($removeEmptyKey) {
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKey($subkey, $false)
    }
}

function Assert-GHelperExited {
    if (Get-Process -Name GHelper -ErrorAction SilentlyContinue) {
        throw 'GHelper is running. Right-click its tray icon, choose Exit, then run this command again.'
    }
}

function Get-GHelperExecutable($ConfigPath) {
    $command = Get-Command GHelper.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    $candidates = @(
        (Join-Path (Split-Path -Parent $ConfigPath) 'GHelper.exe')
        (Join-Path $env:LOCALAPPDATA 'GHelper\GHelper.exe')
        (Join-Path $env:ProgramFiles 'GHelper\GHelper.exe')
        (Join-Path $env:USERPROFILE 'Downloads\GHelper.exe')
        (Join-Path $env:USERPROFILE 'Downloads\GHelper\GHelper.exe')
    )
    $candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}

function Quote-PsArgument([string]$Value) {
    "'" + $Value.Replace("'", "''") + "'"
}

function Show-RestartAndVerify($Paths, $RegistryStateFile, [switch]$Restored) {
    $exe = $null
    if (-not $RegistryStateFile) { $exe = Get-GHelperExecutable $Paths.Config }
    if (-not $exe) { $exe = 'GHelper.exe' }
    Write-Host "Right-click $exe and choose Run as administrator."
    $command = '& ' + (Quote-PsArgument (Join-Path $PSScriptRoot 'verify-health.ps1')) +
        ' -ConfigPath ' + (Quote-PsArgument $Paths.Config) +
        ' -PlanPath ' + (Quote-PsArgument $Paths.Plan) +
        ' -BackupDir ' + (Quote-PsArgument $Paths.Backup) +
        ' -RegistryPath ' + (Quote-PsArgument $Paths.Registry)
    if ($RegistryStateFile) { $command += ' -RegistryStateFile ' + (Quote-PsArgument $RegistryStateFile) + ' -SkipTelemetry' }
    if ($Restored) { $command += ' -Restored' }
    Write-Host $command
}

function Get-ProfileId([string]$CpuName) {
    if ($CpuName -match '(?i)(Ryzen\s+9.*\b\d+HX\b|Core(?:\(TM\))?\s+(?:i9|Ultra\s+9).*\b\d+HX\b)') {
        return 'hx_high_tdp'
    }
    if ($CpuName -match '(?i)(Ryzen\s+[79].*\b\d+HS\b|Core(?:\(TM\))?\s+(?:(?:Ultra\s+[579]|i[579])[-\s]+)?\d+H\b)') {
        return 'hs_u_balanced'
    }
    'conservative_default'
}

function Get-Profile($Id) {
    $all = Read-Json (Join-Path $script:RepoRoot 'presets\profiles.json')
    if ($Id -cnotin @('hx_high_tdp','hs_u_balanced','conservative_default')) {
        throw "Unknown profile: $Id"
    }
    $all.PSObject.Properties[$Id].Value
}

function Get-PatchPlan($Path, $ConfigPath) {
    $plan = Read-Json $Path
    if ($plan.schemaVersion -ne 1) { throw 'Unsupported plan schema.' }
    if ($ConfigPath -and $plan.configPath -ne $ConfigPath) {
        throw 'Plan config target differs from ConfigPath. Use the original ConfigPath or regenerate the plan.'
    }
    $profile = Get-Profile $plan.profileId
    if ($plan.enableWindowsGameMode -ne $true -or
        @($plan.removeKeys).Count -ne $script:FanKeys.Count -or
        @($plan.removeKeys | Where-Object { $_ -cnotin $script:FanKeys }).Count -or
        @($plan.removeKeys | Sort-Object -Unique).Count -ne $script:FanKeys.Count) {
        throw 'Unexpected plan operations. Regenerate the plan.'
    }
    if (@($plan.settings.PSObject.Properties).Count -ne @($profile.settings.PSObject.Properties).Count) {
        throw 'Unexpected setting count in plan. Regenerate the plan.'
    }
    foreach ($entry in $profile.settings.PSObject.Properties) {
        $candidate = $plan.settings.PSObject.Properties[$entry.Name]
        if ($null -eq $candidate -or $candidate.Value -isnot [int] -or $candidate.Value -ne $entry.Value) {
            throw "Unsupported planned value for $($entry.Name). Regenerate the plan."
        }
    }
    $plan
}

function Compare-PatchSettings($Config, $Plan) {
    foreach ($entry in $Plan.settings.PSObject.Properties) {
        $actual = $Config.PSObject.Properties[$entry.Name]
        if ($null -eq $actual -or $actual.Value -isnot [int] -or $actual.Value -ne $entry.Value) {
            "Mismatch $($entry.Name): expected $($entry.Value), found $($actual.Value)"
        }
    }
    foreach ($key in $script:FanKeys) {
        if ($null -ne $Config.PSObject.Properties[$key]) { "Residual fan profile: $key" }
    }
}

function Get-Backup($Directory, $Paths, $RegistryStateFile) {
    $manifestPath = Join-Path $Directory 'manifest-sha256.json'
    $manifest = Read-Json $manifestPath
    $configFile = Join-Path $Directory 'config.json'
    $registryFile = Join-Path $Directory 'game-mode.json'
    if ($manifest.schemaVersion -ne 1 -or $manifest.configPath -ne $Paths.Config -or
        $manifest.registryPath -ne $Paths.Registry -or $manifest.registryStateFile -ne $RegistryStateFile) {
        throw 'Backup belongs to a different config or registry target.'
    }
    if ((Get-Sha256 $configFile) -ne $manifest.configSha256 -or
        (Get-Sha256 $registryFile) -ne $manifest.gameModeSha256) {
        throw 'Backup SHA-256 mismatch. No settings were changed.'
    }
    $state = Read-Json $registryFile
    if ($state.keyExists -isnot [bool] -or $state.exists -isnot [bool] -or
        ($state.exists -and (-not $state.keyExists -or $state.value -isnot [int]))) {
        throw 'Invalid Game Mode backup.'
    }
    [pscustomobject]@{ Config = $configFile; State = $state; ConfigSha256 = $manifest.configSha256 }
}

function Save-Backup($Directory, $Paths, $RegistryStateFile, [byte[]]$ConfigBytes, $GameMode) {
    $parentPath = Split-Path -Parent $Directory
    [void][IO.Directory]::CreateDirectory($parentPath)
    $staging = Join-Path $parentPath ('.patch-' + [guid]::NewGuid().ToString('N') + '.tmp')
    [void][IO.Directory]::CreateDirectory($staging)
    $configFile = Join-Path $staging 'config.json'
    $registryFile = Join-Path $staging 'game-mode.json'
    try {
        [IO.File]::WriteAllBytes($configFile, $ConfigBytes)
        Write-Json $registryFile $GameMode
        Write-Json (Join-Path $staging 'manifest-sha256.json') ([ordered]@{
            schemaVersion = 1
            configPath = $Paths.Config
            registryPath = $Paths.Registry
            registryStateFile = $RegistryStateFile
            configSha256 = Get-Sha256 $configFile
            gameModeSha256 = Get-Sha256 $registryFile
        })
        [IO.Directory]::Move($staging, $Directory)
    } finally {
        if ([IO.Directory]::Exists($staging)) {
            foreach ($file in [IO.Directory]::GetFiles($staging)) { [IO.File]::Delete($file) }
            [IO.Directory]::Delete($staging)
        }
    }
}

function Set-PatchState($Paths, $RegistryStateFile, [byte[]]$NewConfig, $NewGameMode,
    [byte[]]$OldConfig, $OldGameMode, [scriptblock]$Validate) {
    $configWritten = $false
    $registryAttempted = $false
    try {
        Write-AtomicBytes $Paths.Config $NewConfig
        $configWritten = $true
        $registryAttempted = $true
        Write-GameMode $Paths.Registry $RegistryStateFile $NewGameMode
        $current = Read-GameMode $Paths.Registry $RegistryStateFile
        if ($current.exists -ne $NewGameMode.exists -or $current.value -ne $NewGameMode.value) {
            throw 'Game Mode readback mismatch.'
        }
        & $Validate
    } catch {
        $cause = $_.Exception.Message
        $rollbackErrors = @()
        if ($configWritten) {
            try {
                if ($null -eq $OldConfig) { [IO.File]::Delete($Paths.Config) }
                else { Write-AtomicBytes $Paths.Config $OldConfig }
            } catch { $rollbackErrors += $_.Exception.Message }
        }
        if ($registryAttempted) {
            try { Write-GameMode $Paths.Registry $RegistryStateFile $OldGameMode } catch { $rollbackErrors += $_.Exception.Message }
        }
        if ($rollbackErrors.Count) { throw "$cause Rollback errors: $($rollbackErrors -join '; '). Keep GHelper closed and use the original backup." }
        throw "$cause Settings rolled back."
    }
}

function Lock-PatchConfig($ConfigPath) {
    $lockPath = $ConfigPath + '.rog-patch.tmp'
    [IO.FileStream]::new($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite,
        [IO.FileShare]::None, 4096, [IO.FileOptions]::DeleteOnClose)
}

function Get-SystemMetrics {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $perf = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory
    $cpu = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'"
    [pscustomobject]@{
        UptimeDays = [Math]::Round(((Get-Date) - $os.LastBootUpTime).TotalDays, 2)
        PhysicalTotalMiB = [Math]::Round($os.TotalVisibleMemorySize / 1024)
        AvailableMemoryMiB = [int]$perf.AvailableMBytes
        PhysicalUsedPct = [Math]::Round(100 - (100 * $perf.AvailableMBytes * 1024 / $os.TotalVisibleMemorySize), 1)
        CommitUsedMiB = [Math]::Round($perf.CommittedBytes / 1MB)
        CommitLimitMiB = [Math]::Round($perf.CommitLimit / 1MB)
        CommitUsedPct = [int]$perf.PercentCommittedBytesInUse
        CpuTotalPct = [int]$cpu.PercentProcessorTime
    }
}

function Convert-NvidiaNumber([string]$Value) {
    $number = 0.0
    if ([double]::TryParse($Value.Trim(), [Globalization.NumberStyles]::Float,
        [Globalization.CultureInfo]::InvariantCulture, [ref]$number)) { $number }
}

function Get-GpuMetrics {
    $nvidia = Get-Command nvidia-smi.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $nvidia) { return }
    $fields = 'index,name,temperature.gpu,power.draw,memory.total,memory.used,memory.free,utilization.gpu'
    $ErrorActionPreference = 'Continue'
    $rows = @(& $nvidia.Source "--query-gpu=$fields" '--format=csv,noheader,nounits' 2>$null)
    $code = $LASTEXITCODE
    if ($code -ne 0) { return }
    foreach ($row in $rows) {
        $parts = $row -split ','
        if ($parts.Count -ne 8) { continue }
        [pscustomobject]@{
            Index = Convert-NvidiaNumber $parts[0]
            Name = $parts[1].Trim()
            TemperatureC = Convert-NvidiaNumber $parts[2]
            PowerW = Convert-NvidiaNumber $parts[3]
            TotalMiB = Convert-NvidiaNumber $parts[4]
            UsedMiB = Convert-NvidiaNumber $parts[5]
            FreeMiB = Convert-NvidiaNumber $parts[6]
            UtilizationPct = Convert-NvidiaNumber $parts[7]
        }
    }
}

function Get-TopMemoryProcesses([int]$Count) {
    Get-Process | Group-Object -Property ProcessName | ForEach-Object {
        [pscustomobject]@{
            Process = $_.Name
            Instances = $_.Count
            WorkingSetMiB = [Math]::Round(($_.Group | Measure-Object -Property WorkingSet64 -Sum).Sum / 1MB, 1)
        }
    } | Sort-Object -Property WorkingSetMiB -Descending | Select-Object -First $Count
}

function Show-HighCpuCandidates {
    $now = Get-Date
    $candidates = @(Get-Process | ForEach-Object {
        if ($_.Id -in @(0,4)) { return }
        try {
            $age = ($now - $_.StartTime).TotalSeconds
            if ($age -ge 1800 -and $_.CPU -ge 600 -and $_.CPU / $age -ge 0.10) {
                [pscustomobject]@{ Process = $_.ProcessName; PID = $_.Id; CpuSeconds = [Math]::Round($_.CPU); AgeHours = [Math]::Round($age / 3600, 1) }
            }
        } catch { }
    } | Sort-Object -Property CpuSeconds -Descending | Select-Object -First 10)
    if ($candidates.Count) {
        Write-Warning 'Review these long-lived processes with substantial accumulated CPU time. Use Task Manager to confirm current activity.'
        $candidates | Format-Table -AutoSize | Out-Host
    }
}
