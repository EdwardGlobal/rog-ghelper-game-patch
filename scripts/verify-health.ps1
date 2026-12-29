[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$BackupDir,
    [string]$RegistryPath,
    [string]$PlanPath,
    [string]$RegistryStateFile,
    [string]$LogPath,
    [switch]$SkipTelemetry,
    [switch]$Restored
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
    $config = Read-Json $paths.Config
    $mode = Read-GameMode $paths.Registry $RegistryStateFile
    $issues = @()
    if ($Restored) {
        $backup = Get-Backup $paths.Backup $paths $RegistryStateFile
        $original = Read-Json $backup.Config
        foreach ($entry in $original.PSObject.Properties) {
            if ($entry.Name -cin $script:RuntimeKeys) { continue }
            $actual = $config.PSObject.Properties[$entry.Name]
            if ($null -eq $actual -or (ConvertTo-Json -InputObject $actual.Value -Compress -Depth 100) -cne
                (ConvertTo-Json -InputObject $entry.Value -Compress -Depth 100)) {
                $issues += "Restore mismatch: $($entry.Name)"
            }
        }
        foreach ($entry in $config.PSObject.Properties) {
            if ($entry.Name -cnotin $script:RuntimeKeys -and $null -eq $original.PSObject.Properties[$entry.Name]) {
                $issues += "Unexpected restored setting: $($entry.Name)"
            }
        }
        if ($mode.exists -ne $backup.State.exists -or $mode.value -ne $backup.State.value) {
            $issues += 'Game Mode differs from the original snapshot.'
        }
    } else {
        $plan = Get-PatchPlan $paths.Plan $paths.Config
        $issues += @(Compare-PatchSettings $config $plan)
        if (-not $mode.exists -or $mode.value -ne 1) { $issues += 'Windows Game Mode DWORD is not 1.' }
    }
    foreach ($key in $script:RuntimeKeys) {
        $property = $config.PSObject.Properties[$key]
        $value = '<missing>'
        if ($null -ne $property) { $value = ConvertTo-Json -InputObject $property.Value -Compress }
        Write-Host "Runtime $key = $value (exempt)"
    }

    if (-not $LogPath) { $LogPath = Join-Path (Split-Path -Parent $paths.Config) 'log.txt' }
    if (Test-Path -LiteralPath $LogPath -PathType Leaf) {
        $lines = @(Get-Content -LiteralPath $LogPath -Tail 40)
        $lines | ForEach-Object { Write-Host $_ }
        if ($lines -match 'E_ACCESSDENIED|0x80070005') {
            Write-Warning 'Access denied in log tail. Restart GHelper as administrator and recheck a fresh log.'
            if (-not $Restored) { $issues += 'Log contains access-denied evidence.' }
        }
        if ($lines -match '\bFan(?:CPU|GPU)\b') {
            Write-Warning 'FanCPU/FanGPU appears in the log tail. Confirm whether a custom curve is still being sent in mode 0 or 2.'
            if (-not $Restored) { $issues += 'Log contains custom fan-curve evidence.' }
        }
        if ($lines -match '\bPowerLimit\b.*\bOK\b') {
            Write-Host 'PowerLimit OK: driver-reported write found in the last 40 lines. Check its time against your mode switch.'
        } else {
            Write-Warning 'PowerLimit OK absent from log tail. Switch mode and check a fresh log for firmware-write evidence.'
        }
    } else { Write-Warning 'GHelper log missing. Firmware write is unconfirmed.' }

    if (-not $SkipTelemetry) {
        Get-SystemMetrics | Format-List | Out-Host
        $gpu = @(Get-GpuMetrics)
        if ($gpu.Count) { $gpu | Format-Table -AutoSize | Out-Host }
        else { Write-Host 'NVIDIA GPU telemetry unavailable. Check the active GPU in Task Manager or GHelper.' }
        Show-HighCpuCandidates
    }
    foreach ($issue in $issues) { Write-Warning $issue }
    if ($issues.Count) { exit 1 }
    Write-Host 'Configuration checks passed.'

} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
