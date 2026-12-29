[CmdletBinding()]
param([string]$ConfigPath)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$paths = Resolve-PatchPaths $ConfigPath
$config = Read-Json $paths.Config
$performance = $config.performance_mode
if ($performance -eq 0 -and $null -ne $performance) {
    Write-Host 'GHelper config reports Balanced (0). Confirm it in the tray.'
} else {
    Write-Host "GHelper performance_mode: $performance. Select Balanced (0) in the tray before testing the game."
}
Get-SystemMetrics | Format-List | Out-Host
$gpu = @(Get-GpuMetrics)
if ($gpu.Count) {
    $gpu | Format-Table Name, TemperatureC, FreeMiB, TotalMiB -AutoSize | Out-Host
} else {
    Write-Host 'GPU telemetry unavailable. Check dedicated GPU memory in Task Manager and temperature in GHelper.'
}
Get-TopMemoryProcesses 8 | Format-Table -AutoSize | Out-Host
Write-Host 'Keep the browser open with Memory Saver or Sleeping Tabs. If idle browser pages still occupy VRAM, test disabling graphics acceleration and compare video performance after restarting the browser.'
