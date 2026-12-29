[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$BackupDir,
    [string]$RegistryPath,
    [string]$PlanPath,
    [string]$RegistryStateFile,
    [switch]$DryRun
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
    $backup = Get-Backup $paths.Backup $paths $RegistryStateFile
    if ($DryRun) {
        Write-Host "Verified backup SHA-256: $($backup.ConfigSha256)"
        Write-Host "Would restore $($paths.Config) and Game Mode state (exists=$($backup.State.exists), value=$($backup.State.value))."
        exit 0
    }
    if (-not $RegistryStateFile) { Assert-GHelperExited }
    $lock = Lock-PatchConfig $paths.Config
    try {
        $oldBytes = $null
        if ([IO.File]::Exists($paths.Config)) { $oldBytes = [IO.File]::ReadAllBytes($paths.Config) }
        $oldState = Read-GameMode $paths.Registry $RegistryStateFile
        $restoredBytes = [IO.File]::ReadAllBytes($backup.Config)
        if (-not $RegistryStateFile) { Assert-GHelperExited }
        Set-PatchState $paths $RegistryStateFile $restoredBytes $backup.State $oldBytes $oldState {
            if ((Get-Sha256 $paths.Config) -ne $backup.ConfigSha256) { throw 'Restored config SHA-256 mismatch.' }
        }
    } finally { $lock.Dispose() }
    Write-Host "Restored original config SHA-256: $($backup.ConfigSha256)"
    Show-RestartAndVerify $paths $RegistryStateFile -Restored

} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
