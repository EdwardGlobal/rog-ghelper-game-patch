[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$BackupDir,
    [string]$RegistryPath,
    [string]$PlanPath,
    [string]$RegistryStateFile
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
try {
    if ($RegistryStateFile -and (-not $ConfigPath -or -not $BackupDir -or -not $PlanPath -or -not $RegistryPath)) {
        throw 'Simulation requires explicit ConfigPath, BackupDir, PlanPath and RegistryPath.'
    }
    $paths = Resolve-PatchPaths $ConfigPath $BackupDir $RegistryPath $PlanPath
    if ($RegistryStateFile) { $RegistryStateFile = Resolve-LocalPath $RegistryStateFile }
    Assert-PatchPaths $paths $RegistryStateFile
    $plan = Get-PatchPlan $paths.Plan $paths.Config
    if (-not $RegistryStateFile) { Assert-GHelperExited }
    $lock = Lock-PatchConfig $paths.Config
    try {
        $originalBytes = [IO.File]::ReadAllBytes($paths.Config)
        $config = Read-Json $paths.Config
        $originalMode = Read-GameMode $paths.Registry $RegistryStateFile

        if (Test-Path -LiteralPath $paths.Backup) {
            $null = Get-Backup $paths.Backup $paths $RegistryStateFile
            $snapshotId = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + [guid]::NewGuid().ToString('N')
            $backupTarget = Join-Path (Join-Path $paths.Backup 'snapshots') $snapshotId
        } else { $backupTarget = $paths.Backup }
        Save-Backup $backupTarget $paths $RegistryStateFile $originalBytes $originalMode
        Write-Host "Backup: $backupTarget"

        foreach ($setting in $plan.settings.PSObject.Properties) {
            if ($null -ne $config.PSObject.Properties[$setting.Name]) {
                $config.PSObject.Properties[$setting.Name].Value = $setting.Value
            } else {
                Add-Member -InputObject $config -MemberType NoteProperty -Name $setting.Name -Value $setting.Value
            }
        }
        foreach ($key in $script:FanKeys) { $config.PSObject.Properties.Remove($key) }

        $encoding = New-Object Text.UTF8Encoding($false)
        $newBytes = $encoding.GetBytes((ConvertTo-Json -InputObject $config -Depth 100) + [Environment]::NewLine)
        $newMode = [pscustomobject]@{ keyExists = $true; exists = $true; value = 1 }
        if (-not $RegistryStateFile) { Assert-GHelperExited }
        Set-PatchState $paths $RegistryStateFile $newBytes $newMode $originalBytes $originalMode {
            $issues = @(Compare-PatchSettings (Read-Json $paths.Config) $plan)
            if ($issues.Count) { throw ($issues -join [Environment]::NewLine) }
        }
    } finally { $lock.Dispose() }
    Show-RestartAndVerify $paths $RegistryStateFile

} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
