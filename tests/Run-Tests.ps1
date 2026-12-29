[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$scripts = Join-Path $root 'scripts'
. (Join-Path $scripts 'common.ps1')
$engine = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$tempRoot = [IO.Path]::GetFullPath($env:TEMP)
$sandbox = Join-Path $tempRoot ('rog-ghelper-tests-' + [guid]::NewGuid().ToString('N'))
$passed = 0
$failed = $false

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}

function Pass([string]$Name) {
    $script:passed++
    Write-Host "PASS $Name"
}

function Run-Step([string]$Name, [string[]]$Options = @(), [int]$Expected = 0, [string]$MatchText) {
    $target = Join-Path $scripts $Name
    $ErrorActionPreference = 'Continue'
    $commonOptions = $shared
    if ($Options -contains '-ConfigPath') { $commonOptions = $shared[2..($shared.Count - 1)] }
    $messages = @(& $engine -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $target @commonOptions @Options 2>&1)
    $actual = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    $output = ($messages | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
    Assert-True ($actual -eq $Expected) "$Name exited $actual (expected $Expected). $output"
    if ($MatchText) {
        Assert-True ($output -match $MatchText) "$Name did not report $MatchText. $output"
    }
}

try {
    [void][IO.Directory]::CreateDirectory($sandbox)
    $scriptFiles = @(Get-ChildItem -Path (Join-Path $root 'scripts\*.ps1'),(Join-Path $root 'tests\*.ps1') -File)
    Assert-True ($scriptFiles.Count -ge 9) 'Missing expected scripts.'
    foreach ($file in $scriptFiles) {
        $bytes = [IO.File]::ReadAllBytes($file.FullName)
        Assert-True ($bytes.Length -gt 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191) "Missing UTF-8 BOM: $file"
        $tokens = $null
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
        Assert-True ($parseErrors.Count -eq 0) "Syntax errors in $file : $($parseErrors -join '; ')"
    }
    Pass 'PowerShell 5.1 parsing and UTF-8 BOM'

    $profiles = Read-Json (Join-Path $root 'presets\profiles.json')
    Assert-True (@($profiles.PSObject.Properties).Count -eq 3) 'Unexpected preset count.'
    foreach ($entry in $profiles.PSObject.Properties) {
        $preset = $entry.Value
        Assert-True ($preset.removeCustomFanProfiles -eq $true -and $preset.enableWindowsGameMode -eq $true) 'Missing required preset flags.'
        Assert-True ($preset.settings.auto_apply_0 -eq 0 -and $preset.settings.auto_apply_2 -eq 0) 'Fan apply flags must be off.'
        Assert-True (($preset.runtimeKeysExemptFromStrictCompare -join ',') -ceq ($script:RuntimeKeys -join ',')) 'Unexpected runtime key policy.'
        Assert-True ($preset.description_en -and $preset.description_zh) 'Missing translations.'
    }
    Pass 'Preset JSON and safety defaults'

    $cases = @(
        @{ Id = 'hx_high_tdp'; CPU = 'AMD Ryzen 9 7945HX with Radeon Graphics'; Key = $true; Exists = $true; Value = 0 }
        @{ Id = 'hs_u_balanced'; CPU = 'Intel(R) Core(TM) Ultra 7 155H'; Key = $true; Exists = $false; Value = $null }
        @{ Id = 'conservative_default'; CPU = 'Unclassified sample CPU'; Key = $false; Exists = $false; Value = $null }
    )
    foreach ($case in $cases) {
        $caseDir = Join-Path $sandbox $case.Id
        [void][IO.Directory]::CreateDirectory($caseDir)
        $config = Join-Path $caseDir 'config.json'
        $backup = Join-Path $caseDir 'backup'
        $plan = Join-Path $caseDir 'plan.json'
        $hardware = Join-Path $caseDir 'hardware.json'
        $registry = Join-Path $caseDir 'registry.json'
        $log = Join-Path $caseDir 'log.txt'
        $shared = @('-ConfigPath',$config,'-BackupDir',$backup,'-RegistryPath','HKCU:\Software\RogPatchTestFixture',
            '-PlanPath',$plan,'-RegistryStateFile',$registry)
        $initial = [ordered]@{
            start_count = 5; performance_mode = 1; performance_0 = 2; performance_1 = 1
            limit_total_1 = 98; auto_apply_1 = 1; auto_boost_1 = 4; fan_profile_gpu_1 = 'retain turbo'
            gpu_mode = 3; charge_limit = 80; aura_sample_setting = 'retain lighting'
            display_refresh = 165; unrelated = [ordered]@{ text = '中文'; values = @(1,2) }
            fan_profile_cpu_0 = 'remove'; fan_profile_gpu_0 = 'remove'
            fan_profile_cpu_2 = 'remove'; fan_profile_gpu_2 = 'remove'
        }
        Write-Json $config $initial
        Write-Json $registry ([ordered]@{ keyExists = $case.Key; exists = $case.Exists; value = $case.Value })
        Write-Json $hardware ([ordered]@{
            Model = 'ROG Sample'; CPU = $case.CPU; PhysicalCores = 8; LogicalCores = 16
            MemoryGiB = 16; MemoryDevices = 1; MemoryChannels = 1
            GPU = @(@{ Name = 'Sample GPU'; TotalMiB = 8192 })
            Displays = @(@{ Width = 2560; Height = 1440; RefreshHz = 165 })
        })
        $before = Get-Sha256 $config
        $registryBefore = Get-Sha256 $registry
        Run-Step 'detect-and-plan.ps1' @('-HardwarePath',$hardware) 0 '1440p'
        $made = Read-Json $plan
        Assert-True ($made.profileId -ceq $case.Id) "Wrong profile for $($case.CPU)."
        Assert-True ((Get-Sha256 $config) -eq $before -and (Get-Sha256 $registry) -eq $registryBefore) 'Detect changed settings.'
        Push-Location -LiteralPath $caseDir
        try {
            $relative = Resolve-PatchPaths '.\config.json' '.\backup' 'HKCU:\Software\RogPatchTestFixture' '.\plan.json'
            Assert-True ($relative.Config -eq $config -and $relative.Backup -eq $backup -and $relative.Plan -eq $plan) 'Relative paths did not resolve from the PowerShell location.'
        } finally { Pop-Location }
        $null = Get-PatchPlan $plan $config
        $wrongConfig = Join-Path $caseDir 'unexpected-config.json'
        Run-Step 'apply-patch.ps1' @('-ConfigPath',$wrongConfig) 1 'Plan config target differs'
        Pass "Isolated plan selection for $($case.Id)"

        Run-Step 'apply-patch.ps1' @() 0 'Run as administrator'
        $applied = Read-Json $config
        $enabled = Read-Json $registry
        Assert-True ($enabled.exists -eq $true -and $enabled.value -eq 1) 'Game Mode not enabled.'
        Assert-True (@(Compare-PatchSettings $applied $made).Count -eq 0) 'Patched settings differ.'
        foreach ($key in $initial.Keys) {
            if ($key -cin $script:FanKeys) { continue }
            Assert-True ((ConvertTo-Json -InputObject $applied.$key -Compress -Depth 10) -ceq
                (ConvertTo-Json -InputObject $initial[$key] -Compress -Depth 10)) "Unexpected change to $key."
        }
        $manifest = Join-Path $backup 'manifest-sha256.json'
        $backupConfig = Join-Path $backup 'config.json'
        $gameModeBackup = Join-Path $backup 'game-mode.json'
        $backupHashes = @($manifest,$backupConfig,$gameModeBackup | ForEach-Object { Get-Sha256 $_ })
        Assert-True ((Get-Sha256 $backupConfig) -eq $before) 'Original backup bytes differ.'

        $applied.start_count++
        Write-Json $config $applied
        $verifyOptions = @('-SkipTelemetry','-LogPath',$log)
        [IO.File]::WriteAllText($log, 'GPU PowerLimit 60 OK')
        Run-Step 'verify-health.ps1' $verifyOptions 0 'PowerLimit OK'
        Run-Step 'verify-health.ps1' $verifyOptions 0 'start_count = 6 \(exempt\)'
        [IO.File]::WriteAllText($log, '0x80070005 E_ACCESSDENIED')
        Run-Step 'verify-health.ps1' $verifyOptions 1 'Access denied in log tail'
        [IO.File]::WriteAllText($log, 'FanCPU curve written')
        Run-Step 'verify-health.ps1' $verifyOptions 1 'Log contains custom fan-curve'
        [IO.File]::WriteAllText($log, 'GPU PowerLimit 60 OK')
        Add-Member -InputObject $applied -MemberType NoteProperty -Name 'fan_profile_gpu_2' -Value 'residual'
        Write-Json $config $applied
        Run-Step 'verify-health.ps1' $verifyOptions 1 'Residual fan profile'
        Pass "Health checks, runtime exemption and protected settings for $($case.Id)"

        Run-Step 'apply-patch.ps1' @() 0 'snapshots'
        $snapshots = @(Get-ChildItem -LiteralPath (Join-Path $backup 'snapshots') -Directory)
        Assert-True ($snapshots.Count -eq 1) 'Repeated apply did not create a snapshot.'
        $currentBackupHashes = @($manifest,$backupConfig,$gameModeBackup | ForEach-Object { Get-Sha256 $_ })
        Assert-True (($currentBackupHashes -join ',') -eq ($backupHashes -join ',')) 'Original backup files were modified.'
        $patchedHash = Get-Sha256 $config
        $enabledHash = Get-Sha256 $registry
        Run-Step 'restore-patch.ps1' @('-DryRun') 0 'Verified backup SHA-256'
        Assert-True ((Get-Sha256 $config) -eq $patchedHash -and (Get-Sha256 $registry) -eq $enabledHash) 'Dry run mutated settings.'

        $goodBackup = [IO.File]::ReadAllBytes($backupConfig)
        [IO.File]::AppendAllText($backupConfig, 'tampered')
        Run-Step 'restore-patch.ps1' @('-DryRun') 1 'SHA-256 mismatch'
        Assert-True ((Get-Sha256 $config) -eq $patchedHash -and (Get-Sha256 $registry) -eq $enabledHash) 'Bad backup changed settings.'
        [IO.File]::WriteAllBytes($backupConfig, $goodBackup)

        if (-not $case.Key) { [IO.File]::Delete($config) }
        Run-Step 'restore-patch.ps1' @() 0 'Restored original config SHA-256'
        $restored = Read-Json $registry
        Assert-True ((Get-Sha256 $config) -eq $before) 'Restore did not recover config bytes.'
        Assert-True ($restored.keyExists -eq $case.Key -and $restored.exists -eq $case.Exists -and
            $restored.value -eq $case.Value) 'Restore did not recover original registry state.'
        Run-Step 'verify-health.ps1' ($verifyOptions + '-Restored') 0 'Configuration checks passed'
        Pass "Repeat backup, tamper detection and restoration for $($case.Id)"
    }

    $blocked = @(
        ('10' + '772'), ('1100' + '448616'), ('MNH3' + '01CA3-1'), ('MTC8C' + '1084S1SC48BA1'),
        ('human factors' + ' engineering'), ('export' + '_word'), ('crimson' + '-desert-opt'),
        ('[A-Z]:' + '\\Ghelper\b'), ('Steam' + 'Library\\'), ('[A-Z]:' + '\\Users\\[^\\]+\\')
    ) -join '|'
    $repoFiles = @(Get-ChildItem -LiteralPath $root -Force | Where-Object { $_.Name -ne '.git' } | ForEach-Object {
        if ($_.PSIsContainer) { Get-ChildItem -LiteralPath $_.FullName -Recurse -File -Force }
        else { $_ }
    })
    foreach ($file in $repoFiles) {
        Assert-True ($file.Name -notmatch $blocked -and [IO.File]::ReadAllText($file.FullName) -notmatch $blocked) "Private identifier in $($file.Name)"
    }
    Pass "Privacy scan of $($repoFiles.Count) repository files"
} catch {
    [Console]::Error.WriteLine($_.ToString())
    $failed = $true
} finally {
    if ([IO.Directory]::Exists($sandbox)) {
        $safePath = (Resolve-Path -LiteralPath $sandbox).ProviderPath
        $expectedPrefix = $tempRoot.TrimEnd('\','/') + '\rog-ghelper-tests-'
        if (-not $safePath.StartsWith($expectedPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Unexpected sandbox path: $safePath"
        }
        Remove-Item -LiteralPath $safePath -Recurse -Force
        Assert-True (-not (Test-Path -LiteralPath $safePath)) 'Sandbox cleanup failed.'
    }
}
if ($failed) { exit 1 }
Write-Host "$passed passed, 0 failed, 0 skipped. Sandbox removed. No registry keys created."
exit 0
