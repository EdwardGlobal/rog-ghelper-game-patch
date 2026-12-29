[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
$metrics = Get-SystemMetrics
$metrics | Format-List | Out-Host
Get-TopMemoryProcesses 10 | Format-Table -AutoSize | Out-Host
Show-HighCpuCandidates
if ($metrics.UptimeDays -ge 3) {
    Write-Warning 'Uptime exceeds 3 days. If responsiveness or commit usage is worsening after 3–5 days, save work and consider a restart.'
}
if ($metrics.PhysicalUsedPct -ge 85 -or $metrics.CommitUsedPct -ge 85) {
    Write-Warning 'Memory pressure is high. Review physical RAM and committed memory in Task Manager.'
}
